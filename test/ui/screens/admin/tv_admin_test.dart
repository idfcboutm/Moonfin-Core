import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:custom_tv_text_field/custom_tv_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/auth/models/user.dart';
import 'package:moonfin/auth/repositories/server_repository.dart';
import 'package:moonfin/auth/repositories/session_repository.dart';
import 'package:moonfin/auth/repositories/user_repository.dart';
import 'package:moonfin/data/repositories/seerr_repository.dart';
import 'package:moonfin/data/services/seerr/seerr_api_models.dart'
    show SeerrRootFolder, SeerrServiceServer, SeerrServiceServerDetails;
import 'package:moonfin/data/services/server_pin_service.dart';
import 'package:moonfin/data/services/socket_handler.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/navigation/destinations.dart';
import 'package:moonfin/ui/screens/admin/admin_routes.dart';
import 'package:moonfin/ui/screens/admin/admin_draft.dart';
import 'package:moonfin/ui/screens/admin/admin_nav.dart';
import 'package:moonfin/ui/screens/admin/tv/tv_admin_access.dart';
import 'package:moonfin/ui/screens/admin/tv/tv_admin_dashboard.dart';
import 'package:moonfin/ui/screens/admin/tv/tv_admin_info_dialog.dart';
import 'package:moonfin/ui/screens/admin/widgets/active_sessions_card.dart';
import 'package:moonfin/ui/screens/admin/widgets/session_detail_sheet.dart';
import 'package:moonfin/ui/theme/app_theme.dart';
import 'package:moonfin/util/platform_detection.dart';
import 'package:moonfin/util/pin_code_util.dart';
import 'package:moonfin/ui/widgets/pin_entry_dialog.dart';
import 'package:moonfin_design/moonfin_design.dart';
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Client extends Mock implements MediaServerClient {}

class _Session extends Mock implements SessionRepository {}

class _Servers extends Mock implements ServerRepository {}

class _Pin extends Mock implements ServerPinService {}

class _Me extends Mock implements UsersApi {}

class _System extends Mock implements SystemApi {}

class _Api extends Mock implements AdminSystemApi {}

class _Seerr extends Mock implements SeerrRepository {}

class _Sessions extends Mock implements SessionApi {}

class _Tasks extends Mock implements AdminTasksApi {}

class _Devices extends Mock implements AdminDevicesApi {}

class _Plugins extends Mock implements AdminPluginsApi {}

class _Users extends Mock implements AdminUsersApi {}

class _Socket extends Mock implements SocketHandler {}

final binding = TvAdminBinding(
  sha256.convert(utf8.encode('media:owner')).toString(),
);
// The client generates a local connection key even for a known Jellyfin ID.
const _serverKey = 'bd211221-0a6e-4d42-a491-67346ba3ebf2';
const owner = ServerUser(
  id: 'owner',
  serverId: 'media',
  name: 'Alex',
  policy: UserPolicy(isAdministrator: true),
);
final profile = PrivateUser(
  id: 'owner',
  name: 'Alex',
  serverId: _serverKey,
  accessToken: '',
  lastUsed: DateTime.utc(2025),
  isAdministrator: true,
);
const _home = 'Home fixture';

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 110));
  }
}

Future<void> key(WidgetTester t, LogicalKeyboardKey k) async {
  await t.sendKeyEvent(k);
  await settle(t);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = FontLoader('Roboto')
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'));
    await font.load();
  });
  final di = GetIt.instance;
  late UserRepository repo;
  late UserPreferences prefs;
  late _Me me;
  late _Client client;
  late _Session session;
  late _Sessions sessions;
  late _System system;
  late _Socket socket;
  late _Api api;
  late StreamController<ServerWebSocketMessage> events;
  late StreamController<SessionState> states;
  late GoRouter router;
  final capture = GlobalKey();

  setUp(() async {
    PlatformDetection.setInterfaceLayout(InterfaceLayout.tv);
    SharedPreferences.setMockInitialValues({});
    final store = PreferenceStore();
    await store.init();
    repo = UserRepository()..setCurrentUser(profile);
    prefs = UserPreferences(store);
    session = _Session();
    socket = _Socket();
    events = StreamController.broadcast();
    states = StreamController.broadcast();
    when(() => socket.events).thenAnswer((_) => events.stream);
    when(() => socket.connections).thenAnswer((_) => const Stream.empty());
    when(() => session.state).thenReturn(SessionState.ready);
    when(() => session.stateStream).thenAnswer((_) => states.stream);
    when(() => session.activeServerId).thenReturn(_serverKey);
    when(() => session.activeUserId).thenReturn('owner');
    client = _Client();
    me = _Me();
    system = _System();
    api = _Api();
    sessions = _Sessions();
    final tasks = _Tasks();
    final plugins = _Plugins();
    final users = _Users();
    when(() => client.userId).thenReturn('owner');
    when(() => client.serverType).thenReturn(ServerType.jellyfin);
    when(() => client.usersApi).thenReturn(me);
    when(() => me.getCurrentUser()).thenAnswer((_) async => owner);
    when(() => client.adminUsersApi).thenReturn(users);
    when(() => users.getUsers()).thenAnswer(
      (_) async => [
        owner,
        const ServerUser(
          id: 'guest',
          name: 'Mira',
          policy: UserPolicy(enableRemoteAccess: true),
        ),
        const ServerUser(
          id: 'other',
          name: 'Luca',
          policy: UserPolicy(isDisabled: true),
        ),
      ],
    );
    when(() => client.systemApi).thenReturn(system);
    when(() => system.getSystemInfo()).thenAnswer(
      (_) async => {
        'ServerName': 'Wohnzimmer',
        'Version': '10.11.0',
        'UptimeSeconds': 290700,
        'OperatingSystem': 'Linux',
        'HasPendingRestart': true,
      },
    );
    when(() => client.adminSystemApi).thenReturn(api);
    when(() => api.getLogFileContent('fixture.log')).thenAnswer(
      (_) async => List.generate(
        5000,
        (i) => '[12:05:12] [INF] Eintrag $i    Bibliothek wurde aktualisiert',
      ).join('\n'),
    );
    when(() => api.getServerConfiguration()).thenAnswer(
      (_) async => {
        'RemoteClientBitrateLimit': 5000000,
        'ServerName': 'Wohnzimmer',
        'QuickConnectAvailable': false,
        'UICulture': '',
      },
    );
    when(() => api.updateServerConfiguration(any())).thenAnswer((_) async {});
    when(() => api.getCultures()).thenAnswer((_) async => []);
    when(() => api.getCountries()).thenAnswer((_) async => []);
    when(() => api.getLocalizationOptions()).thenAnswer(
      (_) async => [
        {'Name': 'Deutsch', 'Value': 'de'},
        {'Name': 'English', 'Value': 'en'},
      ],
    );
    when(() => api.getItemCounts())
        .thenAnswer((_) async => {'MovieCount': 42, 'SeriesCount': 16});
    when(() => api.getStorageInfo()).thenAnswer(
      (_) async => const StorageInfo(
        programDataFolder: FolderStorageInfo(
          usedSpace: 3060 * 1073741824,
          freeSpace: 1036 * 1073741824,
        ),
      ),
    );
    when(
      () => api.getActivityLog(
        startIndex: 0,
        limit: any(named: 'limit'),
        minDate: any(named: 'minDate'),
        hasUserId: any(named: 'hasUserId'),
      ),
    ).thenAnswer(
      (_) async => ActivityLogResult(
        items: [
          ActivityLogEntry(
            id: '1',
            type: 'VideoPlayback',
            name: 'Mira hat eine Wiedergabe gestartet',
            date: DateTime.now().subtract(const Duration(minutes: 4)),
          ),
        ],
      ),
    );
    when(() => client.adminTasksApi).thenReturn(tasks);
    when(() => tasks.getTasks(isHidden: false)).thenAnswer(
      (_) async => [
        {
          'Id': 'scan',
          'Name': 'Bibliothek scannen',
          'Key': 'RefreshLibrary',
          'Category': 'Bibliothek',
          'State': 'Running',
          'CurrentProgressPercentage': 64.0,
        },
        {
          'Id': 'sync',
          'Name': 'Metadaten aktualisieren',
          'Category': 'Bibliothek',
          'State': 'Idle',
        },
        {
          'Id': 'clean',
          'Name': 'Temporäre Dateien bereinigen',
          'Category': 'Wartung',
          'State': 'Idle',
        },
      ],
    );
    when(() => client.adminPluginsApi).thenReturn(plugins);
    when(() => plugins.getInstalledPlugins()).thenAnswer((_) async => []);
    when(() => plugins.getAvailablePackages()).thenAnswer((_) async => []);
    when(() => client.sessionApi).thenReturn(sessions);
    when(() => sessions.getSessions(activeWithinSeconds: 95)).thenAnswer(
      (_) async => [
        for (final n in [1, 2])
          {
            'Id': 'session$n',
            'UserId': 'id$n',
            'DeviceId': 'd$n',
            'SupportsRemoteControl': true,
            'UserName': n == 1 ? 'Mira' : 'Luca',
            'DeviceName': n == 1 ? 'Fire TV 4K' : 'Tablet',
            'Client': n == 1 ? 'Moonbest' : 'Jellyfin',
            'LastActivityDate': DateTime.now().toUtc().toIso8601String(),
            'NowPlayingItem': {
              'Id': 'p$n',
              'Name': n == 1 ? 'Der rote Planet' : 'Das Observatorium',
              if (n == 2) 'SeriesName': 'Sternenpfade',
              'Bitrate': 12400000,
              'RunTimeTicks': 64000000000,
            },
            'PlayState': {
              'PositionTicks': n == 1 ? 24320000000 : 43520000000,
              'PlayMethod': n == 1 ? 'DirectPlay' : 'Transcode',
            },
            if (n == 2)
              'TranscodingInfo': {'VideoCodec': 'h264', 'Bitrate': 4850000},
          },
      ],
    );
    when(() => sessions.sendPlayStateCommand(any(), any()))
        .thenAnswer((_) async {});
    await di.reset();
    di
      ..registerSingleton<UserRepository>(repo)
      ..registerSingleton<SessionRepository>(session)
      ..registerSingleton<ServerRepository>(_Servers())
      ..registerSingleton<ServerPinService>(_Pin())
      ..registerSingleton<PreferenceStore>(store)
      ..registerSingleton<UserPreferences>(prefs)
      ..registerSingleton<SocketHandler>(socket)
      ..registerSingleton<MediaServerClient>(client);
  });
  tearDown(() async {
    PlatformDetection.setInterfaceLayout(InterfaceLayout.automatic);
    AdminDraft.active.value = null;
    await events.close();
    await states.close();
    repo.dispose();
    await di.reset();
  });

  Future<void> start(
    WidgetTester t, {
    String route = Destinations.admin,
    Size size = const Size(960, 540),
    String themeName = ThemeRegistry.moonfinId,
    TvAdminBinding? override,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    router = GoRouter(
      initialLocation: route,
      routes: [
        GoRoute(path: Destinations.home, builder: (_, _) => const Text(_home)),
        buildAdminShellRoute(override ?? binding),
      ],
    );
    addTearDown(router.dispose);
    ThemeRegistry.setActiveById(themeName);
    addTearDown(() => ThemeRegistry.setActiveById(ThemeRegistry.moonfinId));
    final theme = AppTheme.buildTheme(ThemeRegistry.resolveById(themeName));
    await t.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(
          routerConfig: router,
          theme: theme.copyWith(
            textTheme: theme.textTheme.apply(fontFamily: 'Roboto'),
          ),
          locale: const Locale('de'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          debugShowCheckedModeBanner: false,
          builder: (_, child) => RepaintBoundary(key: capture, child: child),
        ),
      ),
    );
    await settle(t);
  }

  test(
    'TV binding rejects a missing, mismatched or unprivileged identity',
    () async {
      expect(const TvAdminBinding('').allowsLocal(), isFalse);
      expect(binding.allowsLocal(), isTrue);
      expect(binding.matches('other', 'owner'), isFalse);
      expect(binding.matches('media', 'other'), isFalse);
      for (final user in [
        profile.copyWith(isAdministrator: false),
        profile.copyWith(id: 'other'),
        profile.copyWith(serverId: 'other'),
        null,
      ]) {
        repo.setCurrentUser(user);
        expect(binding.allowsLocal(), isFalse);
      }
      repo.setCurrentUser(profile);
      when(() => client.serverType).thenReturn(ServerType.emby);
      expect(binding.allowsLocal(), isFalse);
      when(() => client.serverType).thenReturn(ServerType.jellyfin);
      when(() => session.activeUserId).thenReturn('other');
      expect(binding.allowsLocal(), isFalse);
    },
  );
  test('binds to the remote Jellyfin ID, never the local server key', () async {
    expect(await binding.verify(client), isTrue);
    verifyNever(() => system.getPublicSystemInfo());
    final local = TvAdminBinding(
      sha256
          .convert(utf8.encode('${TvAdminBinding.canonical(_serverKey)}:owner'))
          .toString(),
    );
    expect(await local.verify(client), isFalse);
  });
  test('verifies a missing remote server ID via public server info', () async {
    when(() => me.getCurrentUser()).thenAnswer(
      (_) async => const ServerUser(
        id: 'owner',
        policy: UserPolicy(isAdministrator: true),
      ),
    );
    when(() => system.getPublicSystemInfo())
        .thenAnswer((_) async => {'Id': 'media'});
    expect(await binding.verify(client), isTrue);
    when(() => system.getPublicSystemInfo())
        .thenAnswer((_) async => {'Id': 'elsewhere'});
    expect(await binding.verify(client), isFalse);
    when(() => system.getPublicSystemInfo()).thenAnswer((_) async => {});
    expect(await binding.verify(client), isFalse);
  });
  test('denies a bound API response for a different local admin', () async {
    repo.setCurrentUser(profile.copyWith(id: 'second'));
    when(() => session.activeUserId).thenReturn('second');
    when(() => client.userId).thenReturn('second');
    expect(await binding.verify(client), isFalse);
  });
  test('rejects a response after changing the local connection', () async {
    final response = Completer<ServerUser>();
    when(() => me.getCurrentUser()).thenAnswer((_) => response.future);
    final result = binding.verify(client);
    repo.setCurrentUser(profile.copyWith(serverId: 'new-connection'));
    when(() => session.activeServerId).thenReturn('new-connection');
    response.complete(owner);
    expect(await result, isFalse);
  });
  testWidgets('a profile refresh keeps the verified connection open', (
    t,
  ) async {
    await start(t);
    repo.setCurrentUser(profile.copyWith(name: 'Renamed'));
    await settle(t);
    expect(find.text('Wohnzimmer'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  test('no invented uptime or direct-play fallback', () {
    expect(tvUptime({}, DateTime.utc(2026)), isNull);
    expect(tvUptime({'UptimeSeconds': 7260}, DateTime.utc(2026)), '2 h 1 min');
    expect(
      tvPlayMethod({
        'PlayState': {'PlayMethod': 'DirectStream'},
        'NowPlayingItem': {},
      }),
      'DirectStream',
    );
  });
  for (final failure in [
    'unbound',
    'child',
    'other admin',
    'revoked',
    'disabled',
    'wrong server',
  ]) {
    testWidgets('refuses deep link on $failure', (t) async {
      if (failure == 'child') {
        await prefs.set(UserPreferences.kidsModeEnabled, true);
      }
      if (failure == 'other admin') {
        repo.setCurrentUser(profile.copyWith(id: 'second'));
        when(() => session.activeUserId).thenReturn('second');
        when(() => client.userId).thenReturn('second');
        when(() => me.getCurrentUser()).thenAnswer(
          (_) async => const ServerUser(
            id: 'second',
            serverId: 'media',
            policy: UserPolicy(isAdministrator: true),
          ),
        );
      }
      if (failure == 'revoked' ||
          failure == 'disabled' ||
          failure == 'wrong server') {
        when(() => me.getCurrentUser()).thenAnswer(
          (_) async => ServerUser(
            id: 'owner',
            serverId: failure == 'wrong server' ? 'other' : 'media',
            policy: UserPolicy(
              isAdministrator: failure != 'revoked',
              isDisabled: failure == 'disabled',
            ),
          ),
        );
      }
      await start(
        t,
        route: Destinations.adminUsers,
        override: failure == 'unbound' ? const TvAdminBinding('') : binding,
      );
      expect(find.text(_home), findsOneWidget);
      verifyNever(() => client.adminUsersApi);
    });
  }
  for (final loss in [
    'switch',
    'server',
    'connection',
    'logout',
    'role',
    'child',
  ]) {
    testWidgets('closes protected dialog on $loss', (t) async {
      await start(t);
      expect(find.text('Wohnzimmer'), findsOneWidget);
      await key(t, LogicalKeyboardKey.contextMenu);
      expect(find.text('Bereiche'), findsOneWidget);
      switch (loss) {
        case 'switch':
          repo.setCurrentUser(profile.copyWith(id: 'other'));
        case 'server':
          states.add(SessionState.switching);
        case 'connection':
          when(() => session.activeServerId).thenReturn('new-connection');
          repo.setCurrentUser(profile.copyWith(serverId: 'new-connection'));
        case 'logout':
          repo.setCurrentUser(null);
        case 'child':
          await prefs.set(UserPreferences.kidsModeEnabled, true);
        case 'role':
          when(() => me.getCurrentUser()).thenAnswer(
            (_) async => const ServerUser(id: 'owner', serverId: 'media'),
          );
          events.add(const ServerEventMessage(type: 'UserUpdated'));
      }
      await settle(t);
      expect(find.text('Wohnzimmer'), findsNothing);
      expect(find.text('Bereiche'), findsNothing);
      expect(find.text(_home), findsOneWidget);
      expect(events.hasListener, isFalse);
      verify(() => socket.unsubscribe('Sessions')).called(1);
    });
  }
  testWidgets('profile PIN precedes protected navigation', (t) async {
    await PinCodeUtil(di<PreferenceStore>(), 'owner').setPin('8462');
    await start(t);
    expect(find.byType(PinEntryDialog), findsOneWidget);
    verifyNever(() => system.getSystemInfo());
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('unreachable Jellyfin hides data and offers retry', (t) async {
    when(() => me.getCurrentUser()).thenThrow(Exception('offline'));
    await start(t);
    expect(find.text('Wohnzimmer'), findsNothing);
    expect(find.byType(FilledButton), findsOneWidget);
    when(() => me.getCurrentUser()).thenAnswer((_) async => owner);
    await key(t, LogicalKeyboardKey.select);
    expect(find.text('Wohnzimmer'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('remote can leave seek without seeking during live updates', (
    t,
  ) async {
    await start(t);
    await key(t, LogicalKeyboardKey.arrowDown);
    await key(t, LogicalKeyboardKey.select);
    expect(find.byType(SessionDetailSheet), findsOneWidget);
    final pause = FocusManager.instance.primaryFocus;
    await key(t, LogicalKeyboardKey.arrowUp);
    final seek = FocusManager.instance.primaryFocus!;
    expect(seek.context!.findAncestorWidgetOfExactType<Slider>(), isNotNull);
    final session = t
        .widget<SessionDetailSheet>(find.byType(SessionDetailSheet))
        .session;
    Future<void> update(int seconds) async {
      events.add(
        SessionsMessage([
          {
            ...session,
            'LastActivityDate': DateTime.now().toUtc().toIso8601String(),
            'PlayState': {
              'PositionTicks': seconds * 10000000,
              'PlayMethod': 'DirectPlay',
            },
          },
        ]),
      );
      await settle(t);
    }

    await update(24);
    expect(FocusManager.instance.primaryFocus, same(seek));
    await key(t, LogicalKeyboardKey.arrowDown);
    expect(FocusManager.instance.primaryFocus, same(pause));
    await key(t, LogicalKeyboardKey.arrowRight);
    final message = FocusManager.instance.primaryFocus;
    expect(message, isNot(same(pause)));
    await update(25);
    await update(26);
    expect(FocusManager.instance.primaryFocus, same(message));
    await key(t, LogicalKeyboardKey.arrowUp);
    expect(FocusManager.instance.primaryFocus, same(seek));
    await key(t, LogicalKeyboardKey.arrowUp);
    expect(FocusManager.instance.primaryFocus, isNot(same(seek)));
    await key(t, LogicalKeyboardKey.arrowDown);
    expect(FocusManager.instance.primaryFocus, same(seek));
    verifyNever(
      () => sessions.sendPlayStateCommand(
        any(),
        any(),
        seekPositionTicks: any(named: 'seekPositionTicks'),
      ),
    );
    await key(t, LogicalKeyboardKey.escape);
    expect(find.byType(SessionDetailSheet), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('volume dialog releases focus and restores its opener', (
    t,
  ) async {
    await start(t);
    await key(t, LogicalKeyboardKey.arrowDown);
    final card = FocusManager.instance.primaryFocus;
    await key(t, LogicalKeyboardKey.select);
    await key(t, LogicalKeyboardKey.arrowDown);
    final focus = FocusManager.instance;
    bool onVolume() {
      final ctx = focus.primaryFocus?.context;
      return ctx != null &&
          find
              .descendant(
                of: find.byElementPredicate((e) => e == ctx),
                matching: find.text('Lautstärke'),
              )
              .evaluate()
              .isNotEmpty;
    }

    for (var i = 0; i < 7 && !onVolume(); i++) {
      await key(t, LogicalKeyboardKey.arrowRight);
    }
    expect(onVolume(), isTrue);
    final volume = focus.primaryFocus;
    await key(t, LogicalKeyboardKey.select);
    expect(find.text('Lautstärke einstellen'), findsOneWidget);
    final slider = focus.primaryFocus!;
    expect(slider.context!.findAncestorWidgetOfExactType<Slider>(), isNotNull);
    await key(t, LogicalKeyboardKey.arrowDown);
    expect(focus.primaryFocus, isNot(same(slider)));
    await key(t, LogicalKeyboardKey.arrowUp);
    expect(focus.primaryFocus, same(slider));
    await key(t, LogicalKeyboardKey.escape);
    expect(focus.primaryFocus, same(volume));
    verifyNever(
      () => sessions.sendGeneralCommand(
        any(),
        any(),
        arguments: any(named: 'arguments'),
      ),
    );
    await key(t, LogicalKeyboardKey.escape);
    expect(focus.primaryFocus, same(card));
    await t.pumpWidget(const SizedBox());
  });
  Future<void> remoteSession(WidgetTester t) async {
    await start(t);
    await key(t, LogicalKeyboardKey.arrowDown);
    await key(t, LogicalKeyboardKey.select);
    expect(find.byType(SessionDetailSheet), findsOneWidget);
  }

  Map<String, dynamic> openedSession(WidgetTester t) =>
      t.widget<SessionDetailSheet>(find.byType(SessionDetailSheet)).session;

  bool focusContains(Finder child) {
    final current = FocusManager.instance.primaryFocus?.context;
    return current != null &&
        find
            .descendant(
              of: find.byElementPredicate((e) => e == current),
              matching: child,
            )
            .evaluate()
            .isNotEmpty;
  }

  testWidgets('remote can focus every Jellyfin section and page', (t) async {
    await start(t);
    final l = await AppLocalizations.delegate.load(const Locale('de'));
    final origin = FocusManager.instance.primaryFocus;
    await key(t, LogicalKeyboardKey.contextMenu);
    await key(t, LogicalKeyboardKey.arrowLeft);
    for (final group in adminGroups) {
      if (group != adminGroups.first) {
        await key(t, LogicalKeyboardKey.arrowDown);
      }
      expect(
        focusContains(find.text(group.title(l))),
        isTrue,
        reason: group.id,
      );
      await key(t, LogicalKeyboardKey.arrowRight);
      final pages = group.pagesOn(ServerType.jellyfin);
      for (final page in pages) {
        if (page != pages.first) {
          await key(t, LogicalKeyboardKey.arrowDown);
        }
        expect(
          focusContains(find.text(page.title(l))),
          isTrue,
          reason: page.id,
        );
        expect(
          FocusManager.instance.primaryFocus!.rect.center.dy,
          inInclusiveRange(0, 540),
          reason: page.id,
        );
      }
      await key(t, LogicalKeyboardKey.arrowLeft);
    }
    await key(t, LogicalKeyboardKey.escape);
    expect(FocusManager.instance.primaryFocus, same(origin));
    await t.pumpWidget(const SizedBox());
  });

  void androidBack() {
    // Flutter's test scan-code table lacks Android's physical Back key.
    HardwareKeyboard.instance.handleKeyEvent(
      const KeyDownEvent(
        logicalKey: LogicalKeyboardKey.goBack,
        physicalKey: PhysicalKeyboardKey.browserBack,
        timeStamp: Duration.zero,
      ),
    );
    HardwareKeyboard.instance.handleKeyEvent(
      const KeyUpEvent(
        logicalKey: LogicalKeyboardKey.goBack,
        physicalKey: PhysicalKeyboardKey.browserBack,
        timeStamp: Duration(milliseconds: 80),
      ),
    );
  }

  testWidgets('Android Back leaves keyboard dismissal to the app', (t) async {
    await start(t, route: Destinations.adminSettingsStreaming);
    if (FocusManager.instance.primaryFocus?.debugLabel == 'Admin menu') {
      await key(t, LogicalKeyboardKey.arrowDown);
    }
    final opener = FocusManager.instance.primaryFocus;
    await key(t, LogicalKeyboardKey.select);
    expect(CustomTVTextField.hasOpenKeyboard, isTrue);
    androidBack();
    // GlobalShortcutScope must still see and claim this keyboard.
    expect(CustomTVTextField.closeTopKeyboard(), isTrue);
    await settle(t);
    expect(FocusManager.instance.primaryFocus, same(opener));
    expect(find.byType(CustomTVTextField), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Android Back and popRoute dismiss a single dialog', (t) async {
    await remoteSession(t);
    await key(t, LogicalKeyboardKey.arrowRight);
    await key(t, LogicalKeyboardKey.arrowRight);
    final opener = FocusManager.instance.primaryFocus;
    await key(t, LogicalKeyboardKey.select);
    expect(focusContains(find.text('Abbrechen')), isTrue);
    androidBack();
    await t.binding.handlePopRoute();
    await settle(t);
    expect(find.text('Wiedergabe beenden?'), findsNothing);
    expect(find.byType(SessionDetailSheet), findsOneWidget);
    expect(FocusManager.instance.primaryFocus, same(opener));
    verifyNever(() => sessions.sendPlayStateCommand(any(), 'Stop'));
    await t.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Devices starts on search and defaults to cancelling removal', (
    t,
  ) async {
    final devices = _Devices();
    when(() => client.adminDevicesApi).thenReturn(devices);
    when(() => client.deviceInfo).thenReturn(
      const DeviceInfo(
        id: 'local',
        name: 'TV',
        appName: 'Moonbest',
        appVersion: '1',
      ),
    );
    when(() => devices.getDevices()).thenAnswer(
      (_) async => const [
        DeviceInfoDto(id: 'remote', name: 'Tablet', appName: 'Jellyfin'),
      ],
    );
    await start(t, route: Destinations.adminDevices);
    if (FocusManager.instance.primaryFocus?.debugLabel == 'Admin menu') {
      await key(t, LogicalKeyboardKey.arrowDown);
    }
    expect(focusContains(find.byType(CustomTVTextField)), isTrue);
    await key(t, LogicalKeyboardKey.arrowUp);
    final opener = FocusManager.instance.primaryFocus;
    await key(t, LogicalKeyboardKey.select);
    expect(find.text('Alle Geräte löschen'), findsOneWidget);
    expect(focusContains(find.text('Abbrechen')), isTrue);
    await key(t, LogicalKeyboardKey.select);
    expect(FocusManager.instance.primaryFocus, same(opener));
    verifyNever(() => devices.deleteDevice(any()));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a held OK opens one dialog and sends no repeat', (t) async {
    await start(t);
    await key(t, LogicalKeyboardKey.arrowDown);
    await t.sendKeyDownEvent(LogicalKeyboardKey.select);
    await settle(t);
    for (var n = 0; n < 4; n++) {
      await t.sendKeyRepeatEvent(LogicalKeyboardKey.select);
      await settle(t);
    }
    await t.sendKeyUpEvent(LogicalKeyboardKey.select);
    expect(find.byType(SessionDetailSheet), findsOneWidget);
    verifyNever(() => sessions.sendPlayStateCommand(any(), any()));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'live reorder keeps session identity and removal picks its neighbour',
    (t) async {
      await start(t);
      await key(t, LogicalKeyboardKey.arrowDown);
      final firstNode = FocusManager.instance.primaryFocus;
      expect(focusContains(find.text('Der rote Planet')), isTrue);
      final rows = await sessions.getSessions(activeWithinSeconds: 95);
      events.add(
        SessionsMessage([
          {...rows.first, 'NowPlayingItem': null},
          rows.last,
        ]),
      );
      await settle(t);
      expect(FocusManager.instance.primaryFocus, same(firstNode));
      expect(focusContains(find.text('Mira')), isTrue);
      events.add(const SessionEndedMessage(sessionId: 'session1'));
      await settle(t);
      expect(focusContains(find.text('Luca')), isTrue);
      await key(t, LogicalKeyboardKey.select);
      expect(openedSession(t)['Id'], 'session2');
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    '65 playback updates preserve focus and geometry on each control',
    (t) async {
      await remoteSession(t);
      final first = openedSession(t);
      for (final k in [
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.arrowRight,
      ]) {
        await key(t, k);
        final active = FocusManager.instance.primaryFocus!;
        final rect = active.rect;
        for (var n = 0; n < 65; n++) {
          events.add(
            SessionsMessage([
              {
                ...first,
                'LastActivityDate': DateTime.now().toUtc().toIso8601String(),
                'PlayState': <dynamic, dynamic>{
                  ...first['PlayState'],
                  'PositionTicks': (500 + n) * 10000000,
                  'IsPaused': n.isOdd,
                  'PlayMethod': 'DirectPlay',
                  'VolumeLevel': n,
                },
              },
            ]),
          );
          await t.pump(const Duration(seconds: 1));
          await t.pump();
          expect(FocusManager.instance.primaryFocus, same(active));
          expect(active.rect.left, closeTo(rect.left, 1));
          expect(active.rect.top, closeTo(rect.top, 1));
        }
      }
      verifyNever(
        () => sessions.sendPlayStateCommand(
          any(),
          any(),
          seekPositionTicks: any(named: 'seekPositionTicks'),
        ),
      );
      verifyNever(
        () => sessions.sendGeneralCommand(
          any(),
          any(),
          arguments: any(named: 'arguments'),
        ),
      );
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final changed in ['device', 'user', 'episode', 'permission']) {
    testWidgets('confirmation cannot control a different $changed', (t) async {
      await remoteSession(t);
      final first = openedSession(t);
      await key(t, LogicalKeyboardKey.arrowRight);
      await key(t, LogicalKeyboardKey.arrowRight);
      await key(t, LogicalKeyboardKey.select);
      expect(find.text('Wiedergabe beenden?'), findsOneWidget);
      events.add(
        SessionsMessage([
          {
            ...first,
            if (changed == 'device') 'DeviceId': 'reconnected-device',
            if (changed == 'user') 'UserId': 'new-user',
            if (changed == 'episode')
              'NowPlayingItem': {'Id': 'next', 'Name': 'The next episode'},
            if (changed == 'permission') 'SupportsRemoteControl': false,
            'LastActivityDate': DateTime.now().toUtc().toIso8601String(),
          },
        ]),
      );
      await settle(t);
      await key(t, LogicalKeyboardKey.arrowRight);
      await key(t, LogicalKeyboardKey.select);
      verifyNever(() => sessions.sendPlayStateCommand(any(), 'Stop'));
      expect(find.text('Diese Sitzung ist beendet.'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'all transport and volume actions are reachable without sending commands',
    (t) async {
      await remoteSession(t);
      await key(t, LogicalKeyboardKey.arrowDown);
      for (final target in [
        find.byIcon(Icons.skip_previous),
        find.byIcon(Icons.replay_10),
        find.byIcon(Icons.forward_10),
        find.byIcon(Icons.skip_next),
        find.byIcon(Icons.volume_up),
        find.byIcon(Icons.remove),
        find.text('Lautstärke'),
        find.byIcon(Icons.add),
      ]) {
        if (!focusContains(target)) await key(t, LogicalKeyboardKey.arrowRight);
        expect(focusContains(target), isTrue, reason: target.toString());
      }
      await key(t, LogicalKeyboardKey.arrowDown);
      expect(
        focusContains(find.text('Startseite auf dem anderen Gerät öffnen')),
        isTrue,
      );
      final button = FocusManager.instance.primaryFocus;
      await key(t, LogicalKeyboardKey.select);
      expect(focusContains(find.text('Abbrechen')), isTrue);
      await key(t, LogicalKeyboardKey.select);
      expect(FocusManager.instance.primaryFocus, same(button));
      verifyNever(
        () => sessions.sendGeneralCommand(
          any(),
          any(),
          arguments: any(named: 'arguments'),
        ),
      );
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('sessions, stop confirmation, menu, back and focus', (t) async {
    await start(t);
    expect(find.text('Wohnzimmer'), findsOneWidget);
    expect(find.text('Der rote Planet'), findsOneWidget);
    expect(find.text('38 %'), findsOneWidget);
    await key(t, LogicalKeyboardKey.contextMenu);
    expect(find.text('Bereiche'), findsOneWidget);
    await key(t, LogicalKeyboardKey.escape);
    expect(find.text('Bereiche'), findsNothing);
    await key(t, LogicalKeyboardKey.arrowDown);
    await key(t, LogicalKeyboardKey.select);
    expect(find.byType(SessionDetailSheet), findsOneWidget);
    await key(t, LogicalKeyboardKey.select);
    verify(() => sessions.sendPlayStateCommand('session1', 'PlayPause'))
        .called(1);
    await key(t, LogicalKeyboardKey.arrowRight);
    await key(t, LogicalKeyboardKey.arrowRight);
    await key(t, LogicalKeyboardKey.select);
    expect(find.text('Wiedergabe beenden?'), findsOneWidget);
    await key(t, LogicalKeyboardKey.select);
    expect(find.text('Wiedergabe beenden?'), findsNothing);
    verifyNever(() => sessions.sendPlayStateCommand(any(), 'Stop'));
    await key(t, LogicalKeyboardKey.escape);
    expect(find.byType(SessionDetailSheet), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'remote enters people, opens users and restores dashboard focus',
    (t) async {
      await start(t);
      final menu = FocusManager.instance.primaryFocus;
      expect(menu?.debugLabel, 'Admin menu');
      for (final k in [
        LogicalKeyboardKey.select,
        LogicalKeyboardKey.arrowLeft,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.select,
      ]) {
        await key(t, k);
      }
      expect(find.text('Alex'), findsOneWidget);
      expect(find.text('Bereiche'), findsNothing);
      await key(t, LogicalKeyboardKey.escape);
      expect(find.text('Wohnzimmer'), findsOneWidget);
      expect(FocusManager.instance.primaryFocus, same(menu));
      await t.pumpWidget(const SizedBox());
    },
  );
  ScrollController detailScroll(WidgetTester t) => t
      .widget<SingleChildScrollView>(
        find.descendant(
          of: find.byType(TvAdminInfoDialog),
          matching: find.byType(SingleChildScrollView),
        ),
      )
      .controller!;

  testWidgets('server details scroll with the remote and restore both tiles', (
    t,
  ) async {
    final seerr = _Seerr();
    di.registerLazySingletonAsync<SeerrRepository>(() async => seerr);
    when(() => seerr.ensureInitialized()).thenAnswer((_) async {});
    when(() => seerr.isAvailable).thenReturn(true);
    const server = SeerrServiceServer(
      id: 1,
      name: 'HD',
      activeProfileId: 1,
      activeDirectory: '/data/filme',
    );
    when(() => seerr.getRadarrServers()).thenAnswer((_) async => [server]);
    when(() => seerr.getRadarrServerDetails(1)).thenAnswer(
      (_) async => SeerrServiceServerDetails(
        server: server,
        rootFolders: [
          SeerrRootFolder(
            id: 1,
            path: '/data/filme',
            freeSpace: 3520 * 1073741824,
            totalSpace: 12 * 1099511627776,
          ),
        ],
      ),
    );
    when(() => api.getStorageInfo()).thenAnswer(
      (_) async => const StorageInfo(
        programDataFolder: FolderStorageInfo(
          path: '/config',
          usedSpace: 1073741824,
          freeSpace: 2147483648,
        ),
        programDataPath: '/config',
        cachePath: '/cache',
        logPath: '/config/log',
        internalMetadataPath: '/config/metadata',
        transcodingTempPath: '/cache/transcodes',
      ),
    );
    await start(t);
    expect(find.text('2,0 GiB frei'), findsOneWidget);
    expect(find.text('3,44 TiB frei'), findsOneWidget);
    expect(find.text('8,56 TiB / 12,00 TiB belegt  ·  71 %'), findsOneWidget);
    expect(find.text('/mnt/data/jellyfin/media'), findsOneWidget);
    await key(t, LogicalKeyboardKey.arrowDown);
    await key(t, LogicalKeyboardKey.arrowRight);
    for (final title in ['Serverdaten', 'Jellyfin-Medien']) {
      expect(focusContains(find.text(title)), isTrue);
      final opener = FocusManager.instance.primaryFocus;
      final dashboard = t
          .widget<TvAdminDashboard>(find.byType(TvAdminDashboard))
          .controller;
      final initial = dashboard.offset;
      await key(t, LogicalKeyboardKey.select);
      expect(find.byType(TvAdminInfoDialog), findsOneWidget);
      final scroll = detailScroll(t);
      final back = FocusManager.instance.primaryFocus;
      expect(scroll.offset, 0);
      expect(focusContains(find.text('Zurück')), isTrue);
      await key(t, LogicalKeyboardKey.arrowDown);
      expect(scroll.offset, greaterThan(0));
      await key(t, LogicalKeyboardKey.arrowUp);
      expect(scroll.offset, closeTo(0, 0.1));
      await t.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
      await settle(t);
      for (var i = 0; i < 8; i++) {
        await t.sendKeyRepeatEvent(LogicalKeyboardKey.arrowDown);
        await settle(t);
      }
      await t.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
      expect(scroll.offset, scroll.position.maxScrollExtent);
      expect(t.getBottomLeft(find.text('/cache/transcodes')).dy, lessThan(540));
      expect(dashboard.offset, initial);
      expect(FocusManager.instance.primaryFocus, same(back));
      await key(t, LogicalKeyboardKey.pageUp);
      expect(scroll.offset, lessThan(scroll.position.maxScrollExtent));
      await key(
        t,
        title == 'Serverdaten'
            ? LogicalKeyboardKey.escape
            : LogicalKeyboardKey.select,
      );
      expect(find.byType(TvAdminInfoDialog), findsNothing);
      expect(FocusManager.instance.primaryFocus, same(opener));
      if (title == 'Serverdaten') await key(t, LogicalKeyboardKey.arrowDown);
    }
    verify(() => seerr.getRadarrServerDetails(1)).called(1);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('long activity details scroll while back stays focused', (
    t,
  ) async {
    when(
      () => api.getActivityLog(
        startIndex: 0,
        limit: any(named: 'limit'),
        minDate: any(named: 'minDate'),
        hasUserId: any(named: 'hasUserId'),
      ),
    ).thenAnswer(
      (_) async => ActivityLogResult(
        items: [
          ActivityLogEntry(
            id: '1',
            type: 'VideoPlayback',
            name: 'Testeintrag',
            date: DateTime.now(),
            overview: 'Langer Eintrag\n' * 52,
          ),
        ],
      ),
    );
    await start(t, route: Destinations.adminActivity);
    await t.tap(find.text('Testeintrag'));
    await settle(t);
    final scroll = detailScroll(t);
    await key(t, LogicalKeyboardKey.pageDown);
    expect(scroll.offset, greaterThan(0));
    expect(focusContains(find.text('Zurück')), isTrue);
    await key(t, LogicalKeyboardKey.escape);
    expect(find.byType(TvAdminInfoDialog), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'remote can reach the transcoding information below session controls',
    (t) async {
      await start(t);
      await key(t, LogicalKeyboardKey.arrowDown);
      await key(t, LogicalKeyboardKey.arrowDown);
      await key(t, LogicalKeyboardKey.select);
      final codec = find.text('h264');
      final info = find.ancestor(of: codec, matching: find.byType(Focus)).first;
      for (var i = 0; i < 4 && !focusContains(codec); i++) {
        await key(t, LogicalKeyboardKey.arrowDown);
      }
      expect(focusContains(codec), isTrue);
      expect(t.getBottomLeft(info).dy, lessThan(540));
      await key(t, LogicalKeyboardKey.arrowUp);
      expect(focusContains(codec), isFalse);
      verifyNever(() => sessions.sendPlayStateCommand(any(), any()));
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('remote reaches sessions and returns to a scrolled card', (
    t,
  ) async {
    await start(t);
    final active = FocusManager.instance;
    bool focused(String title) {
      final ctx = active.primaryFocus?.context;
      return ctx != null &&
          find
              .descendant(
                of: find.byElementPredicate((e) => e == ctx),
                matching: find.text(title),
              )
              .evaluate()
              .isNotEmpty;
    }

    for (var i = 0; i < 5 && !focused('Der rote Planet'); i++) {
      await key(t, LogicalKeyboardKey.arrowDown);
    }
    expect(focused('Der rote Planet'), isTrue);
    await key(t, LogicalKeyboardKey.arrowDown);
    expect(focused('Sternenpfade  ·  Das Observatorium'), isTrue);
    final card = active.primaryFocus;
    final rect = card!.rect;
    expect(rect.bottom, lessThanOrEqualTo(540.5));
    await key(t, LogicalKeyboardKey.select);
    expect(find.byType(SessionDetailSheet), findsOneWidget);
    await key(t, LogicalKeyboardKey.escape);
    expect(active.primaryFocus, same(card));
    expect(card.rect.top, closeTo(rect.top, 1));
    final activity = find.text('LETZTE AKTIVITÄT');
    for (var i = 0; i < 6; i++) {
      await key(t, LogicalKeyboardKey.arrowDown);
      if (activity.evaluate().isNotEmpty && t.getTopLeft(activity).dy < 480) {
        break;
      }
    }
    expect(t.getTopLeft(activity).dy, inInclusiveRange(70, 520));
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('remote editing uses TV keyboard and guards dirty drafts', (
    t,
  ) async {
    await start(t, route: Destinations.adminSettingsStreaming);
    expect(find.byType(CustomTVTextField), findsOneWidget);
    for (
      var i = 0;
      i < 3 && FocusManager.instance.primaryFocus?.debugLabel == 'Admin menu';
      i++
    ) {
      await key(t, LogicalKeyboardKey.arrowDown);
    }
    await key(t, LogicalKeyboardKey.select);
    expect(CustomTVTextField.isKeyboardVisibleNotifier.value, isTrue);
    await key(t, LogicalKeyboardKey.escape);
    expect(CustomTVTextField.isKeyboardVisibleNotifier.value, isFalse);
    expect(focusContains(find.byType(CustomTVTextField)), isTrue);
    t
            .widget<CustomTVTextField>(find.byType(CustomTVTextField))
            .controller
            .text =
        '8';
    await settle(t);
    expect(AdminDraft.active.value!.isDirty, isTrue);
    await key(t, LogicalKeyboardKey.escape);
    expect(find.text('Weiter bearbeiten'), findsOneWidget);
    await key(t, LogicalKeyboardKey.select);
    expect(AdminDraft.active.value!.isDirty, isTrue);
    expect(find.text('Weiter bearbeiten'), findsNothing);
    await key(t, LogicalKeyboardKey.arrowDown);
    if (!focusContains(find.text('Speichern'))) {
      await key(t, LogicalKeyboardKey.arrowRight);
    }
    expect(focusContains(find.text('Speichern')), isTrue);
    await key(t, LogicalKeyboardKey.select);
    expect(find.textContaining('Änderungen auf dem Server'), findsOneWidget);
    await key(t, LogicalKeyboardKey.select);
    verifyNever(() => api.updateServerConfiguration(any()));
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('log viewer lazily renders and scrolls a long log with arrows', (
    t,
  ) async {
    await start(t, route: Destinations.adminLogFile('fixture.log'));
    expect(find.textContaining('Eintrag 4999'), findsNothing);
    for (var i = 0; i < 7; i++) {
      await key(t, LogicalKeyboardKey.arrowDown);
    }
    expect(
      t
          .stateList<ScrollableState>(find.byType(Scrollable))
          .any((s) => s.position.pixels > 0),
      isTrue,
    );
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('a late successful server check cannot admit the next profile', (
    t,
  ) async {
    final result = Completer<ServerUser>();
    when(() => me.getCurrentUser()).thenAnswer((_) => result.future);
    await start(t);
    expect(find.text('Wohnzimmer'), findsNothing);
    repo.setCurrentUser(profile.copyWith(id: 'other'));
    await settle(t);
    result.complete(owner);
    await settle(t);
    expect(find.text(_home), findsOneWidget);
    verifyNever(() => system.getSystemInfo());
  });
  testWidgets('role loss without socket push revokes the active session', (
    t,
  ) async {
    await start(t);
    when(
      () => me.getCurrentUser(),
    ).thenAnswer((_) async => const ServerUser(id: 'owner', serverId: 'media'));
    await t.pump(const Duration(seconds: 61));
    await settle(t);
    expect(find.text(_home), findsOneWidget);
    expect(events.hasListener, isFalse);
  });
  testWidgets('ended sessions cannot receive confirmed stop commands', (
    t,
  ) async {
    await start(t);
    await key(t, LogicalKeyboardKey.arrowDown);
    await key(t, LogicalKeyboardKey.select);
    await key(t, LogicalKeyboardKey.arrowRight);
    await key(t, LogicalKeyboardKey.arrowRight);
    await key(t, LogicalKeyboardKey.select);
    expect(find.text('Wiedergabe beenden?'), findsOneWidget);
    events.add(const SessionEndedMessage(sessionId: 'session1'));
    await settle(t);
    await key(t, LogicalKeyboardKey.arrowRight);
    await key(t, LogicalKeyboardKey.select);
    verifyNever(() => sessions.sendPlayStateCommand(any(), 'Stop'));
    expect(find.text('Diese Sitzung ist beendet.'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('remote can edit a dropdown and switch without posting changes', (
    t,
  ) async {
    await start(t, route: Destinations.adminSettings);
    expect(find.byType(CustomTVTextField), findsWidgets);
    if (FocusManager.instance.primaryFocus?.debugLabel == 'Admin menu') {
      await key(t, LogicalKeyboardKey.arrowDown);
    }
    await key(t, LogicalKeyboardKey.arrowDown);
    await key(t, LogicalKeyboardKey.select);
    expect(find.text('Deutsch'), findsWidgets);
    await key(t, LogicalKeyboardKey.arrowDown);
    await key(t, LogicalKeyboardKey.select);
    expect(
      AdminDraft.active.value!.targets['main']!.working['UICulture'],
      'de',
    );
    await key(t, LogicalKeyboardKey.arrowDown);
    await key(t, LogicalKeyboardKey.select);
    expect(
      AdminDraft
          .active
          .value!
          .targets['main']!
          .working['QuickConnectAvailable'],
      true,
    );
    verifyNever(() => api.updateServerConfiguration(any()));
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('server restart can be cancelled by pressing OK', (t) async {
    await start(t);
    final l = await AppLocalizations.delegate.load(const Locale('de'));
    final restart = find.text(l.adminRestartServer);
    for (var i = 0; i < 15 && !focusContains(restart); i++) {
      await key(t, LogicalKeyboardKey.arrowDown);
    }
    expect(focusContains(restart), isTrue);
    await key(t, LogicalKeyboardKey.select);
    expect(find.text(l.adminRestartServerConfirmation), findsOneWidget);
    await key(t, LogicalKeyboardKey.select);
    expect(find.text(l.adminRestartServerConfirmation), findsNothing);
    verifyNever(() => api.restartServer());
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('a message goes only to the selected controllable session', (
    t,
  ) async {
    when(
      () => sessions.sendMessage(
        any(),
        any(),
        timeoutMs: any(named: 'timeoutMs'),
      ),
    ).thenAnswer((_) async {});
    await start(t);
    final l = await AppLocalizations.delegate.load(const Locale('de'));
    for (final k in [
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.select,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.select,
    ]) {
      await key(t, k);
    }
    t
            .widget<CustomTVTextField>(find.byType(CustomTVTextField))
            .controller
            .text =
        'Demo';
    await settle(t);
    await key(t, LogicalKeyboardKey.arrowDown);
    if (!focusContains(find.text(l.send))) {
      await key(t, LogicalKeyboardKey.arrowRight);
    }
    expect(focusContains(find.text(l.send)), isTrue);
    await key(t, LogicalKeyboardKey.select);
    verify(() => sessions.sendMessage('session1', 'Demo', timeoutMs: 5000))
        .called(1);
    verifyNever(
      () => sessions.sendMessage(
        'session2',
        any(),
        timeoutMs: any(named: 'timeoutMs'),
      ),
    );
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('profile change drops an open editor and its unsaved draft', (
    t,
  ) async {
    await start(t, route: Destinations.adminSettingsStreaming);
    t
            .widget<CustomTVTextField>(find.byType(CustomTVTextField))
            .controller
            .text =
        '8';
    await settle(t);
    expect(AdminDraft.active.value!.isDirty, isTrue);
    repo.setCurrentUser(profile.copyWith(id: 'visitor'));
    await settle(t);
    expect(find.text(_home), findsOneWidget);
    expect(AdminDraft.active.value, isNull);
    verifyNever(() => api.updateServerConfiguration(any()));
  });
  for (final theme in ThemeRegistry.builtInIds) {
    testWidgets('dashboard and sections on $theme', (t) async {
      await start(t, themeName: theme);
      expect(find.text('Wohnzimmer'), findsOneWidget);
      await key(t, LogicalKeyboardKey.contextMenu);
      expect(find.text('Bereiche'), findsOneWidget);
      await key(t, LogicalKeyboardKey.contextMenu);
      expect(find.text('Bereiche'), findsNothing);
      await t.pumpWidget(const SizedBox());
    });
  }
}
