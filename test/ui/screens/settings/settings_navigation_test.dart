import 'package:moonfin/data/repositories/mdblist_repository.dart';
import 'package:moonfin/data/repositories/tmdb_repository.dart';
import 'package:moonfin/data/services/background_service.dart';
import 'package:moonfin/data/services/media_server_client_factory.dart';
import 'package:moonfin/data/services/row_data_source.dart';
import 'package:moonfin/data/viewmodels/library_browse_view_model.dart';
import 'package:moonfin/preference/preference_constants.dart'
    show ImageType, LibraryScrollDirection, LibraryStyle, PosterSize;
import 'package:moonfin/ui/screens/browse/library_browse_screen.dart';
import 'package:moonfin/ui/screens/settings/live_preview/settings_live_preview.dart';
import 'package:moonfin/auth/services/tasterr_session.dart';
import 'package:moonfin/preference/seerr_preferences.dart';
import 'package:moonfin/ui/widgets/settings/preference_tiles.dart';
import 'package:moonfin/ui/widgets/settings/settings_panel.dart';
import 'package:custom_tv_text_field/custom_tv_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/di/providers.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/screens/settings/settings_side_panel.dart';
import 'package:moonfin/util/platform_detection.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:moonfin/ui/theme/app_theme.dart';
import 'package:moonfin/auth/repositories/session_repository.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/data/services/plugin_sync_service.dart';
import 'package:moonfin/data/services/achievements_service.dart';
import 'package:server_core/server_core.dart'
    show MediaServerClient, ItemsApi, ServerType, ImageApi;

class Client extends Mock implements MediaServerClient {}

class Items extends Mock implements ItemsApi {}

class Sync extends Mock implements PluginSyncService {}

class Ach extends Mock implements AchievementsService {}

class Status extends Mock implements TasterrSession {}

class Session extends Mock implements SessionRepository {}

class _Factory extends Mock implements MediaServerClientFactory {}

/// A movie library of eighteen titles.
class _MoviesItemsApi extends Fake implements ItemsApi {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #getItem) {
      return Future.value(const {
        'Id': 'lib-1',
        'Name': 'Filme',
        'Type': 'CollectionFolder',
        'CollectionType': 'movies',
      });
    }
    return Future.value({
      'Items': [
        for (var i = 0; i < 18; i++)
          {
            'Id': 'movie-$i',
            'Name': 'Movie $i',
            'Type': 'Movie',
            'ServerId': 'server',
            'ProductionYear': 2000 + i,
            'UserData': {'Played': false, 'IsFavorite': false},
          },
      ],
      'TotalRecordCount': 18,
    });
  }
}

class _MockImageApi extends Mock implements ImageApi {}

class _FakeBackgroundService extends Fake implements BackgroundService {
  @override
  Stream<String?> get backgroundStream => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Future<void> _setUpSettings(WidgetTester t) async {
  SharedPreferences.setMockInitialValues({});
  final store = PreferenceStore();
  await store.init();
  GetIt.I.registerSingleton<PreferenceStore>(store);
  GetIt.I.registerSingleton<UserPreferences>(UserPreferences(store));
  final s = Session();
  final tasterr = Status();
  when(() => s.tasterr).thenReturn(tasterr);
  when(() => tasterr.status).thenReturn(ValueNotifier(TasterrStatus.inactive));
  when(() => s.activeUserIsAutoLoginTarget).thenReturn(true);
  GetIt.I.registerSingleton<SessionRepository>(s);

  GetIt.I.registerSingleton<SeerrPreferences>(SeerrPreferences(store, s));
  final sync = Sync();
  when(() => sync.seerrEntryAvailable).thenReturn(false);
  final ac = Ach();
  final client = Client();
  when(() => sync.seerrAvailable).thenReturn(false);
  when(() => sync.tmdbAvailable).thenReturn(false);
  when(() => sync.pluginAvailable).thenReturn(false);
  when(() => sync.calendarAvailable).thenReturn(false);
  when(() => sync.calendarRemindersAvailable).thenReturn(false);
  when(() => sync.notificationsOffered).thenReturn(false);
  when(() => sync.notificationCenter).thenReturn(false);
  when(() => ac.socialAvailable).thenReturn(false);
  when(() => ac.available).thenReturn(false);
  when(() => client.serverType).thenReturn(ServerType.jellyfin);
  when(() => client.itemsApi).thenReturn(Items());
  GetIt.I.registerSingleton<MediaServerClient>(client);
  GetIt.I.registerSingleton<AchievementsService>(ac);
  GetIt.I.registerSingleton<PluginSyncService>(sync);
  addTearDown(() async {
    PlatformDetection.setInterfaceLayout(InterfaceLayout.automatic);
    t.view.reset();
    await GetIt.I.reset();
  });
  PlatformDetection.setInterfaceLayout(InterfaceLayout.tv);
}

void main() {
  testWidgets('search returns to results and then to the original TV tab', (
    t,
  ) async {
    await _setUpSettings(t);
    Future<void> settle() async {
      for (int i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
    }

    Future<void> keypress(LogicalKeyboardKey k) async {
      await t.sendKeyEvent(k);
      for (int i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 110));
      }
    }

    t.view.physicalSize = const Size(1152, 648);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          kidsModeProvider.overrideWithValue(false),
          isAdminProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme.copyWith(
            textTheme: AppTheme.darkTheme.textTheme.apply(fontFamily: 'Roboto'),
          ),
          locale: const Locale('de'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const SettingsListTypography(child: SettingsSidePanel()),
        ),
      ),
    );
    await settle();

    await keypress(LogicalKeyboardKey.arrowRight);
    await settle();
    await keypress(LogicalKeyboardKey.arrowDown);
    await settle();
    await keypress(LogicalKeyboardKey.arrowUp);
    final field = t.widget<CustomTVTextField>(find.byType(CustomTVTextField));
    final node = FocusManager.instance.rootScope.descendants.firstWhere(
      (n) => n.debugLabel == 'SettingsSearchField',
    );
    node.requestFocus();
    await settle();
    field.controller.text = 'Ton';
    await settle();
    expect(find.text('Audio'), findsWidgets);
    expect(
      find.byKey(const ValueKey('navigation.pref_show_shuffle_button')),
      findsNothing,
    );
    field.controller.text = 'Sprache';
    await settle();
    await keypress(LogicalKeyboardKey.arrowDown);
    await keypress(LogicalKeyboardKey.enter);
    await settle();
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<StringPickerPreferenceTile>()
          ?.preference,
      UserPreferences.languageOverride,
    );
    final language = GetIt.I<UserPreferences>().get(
      UserPreferences.languageOverride,
    );
    await keypress(LogicalKeyboardKey.enter);
    expect(find.byType(SettingsPickerDialog), findsOneWidget);
    await keypress(LogicalKeyboardKey.arrowDown);
    await keypress(LogicalKeyboardKey.escape);
    await settle();
    expect(
      GetIt.I<UserPreferences>().get(UserPreferences.languageOverride),
      language,
    );
    expect(SettingsPanel.backHandlers.reversed.any((fn) => fn()), isTrue);
    await settle();
    expect(field.controller.text, 'Sprache');
    expect(SettingsPanel.backHandlers.reversed.any((fn) => fn()), isTrue);
    await settle();
    expect(field.controller.text, isEmpty);
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'SettingsCategoryPill',
    );
    expect(find.text('Allgemein'), findsWidgets);

    final prefs = GetIt.I<UserPreferences>();
    Future<void> open(String title) async {
      node.requestFocus();
      await settle();
      field.controller.text = title;
      await settle();
      await keypress(LogicalKeyboardKey.arrowDown);
      await keypress(LogicalKeyboardKey.enter);
      await settle();
    }

    Future<void> backTo(String title) async {
      expect(SettingsPanel.backHandlers.reversed.any((fn) => fn()), isTrue);
      await settle();
      expect(field.controller.text, title);
    }

    Future<void> choose(
      String title,
      Preference<String> pref,
      String value,
    ) async {
      await open(title);
      final tile = FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<StringPickerPreferenceTile>();
      expect(tile?.preference, pref);
      await keypress(LogicalKeyboardKey.enter);
      final option = find.descendant(
        of: find.byType(SettingsPickerDialog),
        matching: find.text(tile!.options[value]!),
      );
      await t.ensureVisible(option);
      await settle();
      await t.tap(option);
      await settle();
      expect(prefs.get(pref), value);
      await backTo(title);
    }

    await choose('Sprache der App', UserPreferences.languageOverride, 'de');
    await choose(
      'Bevorzugte Audiosprache',
      UserPreferences.defaultAudioLanguage,
      'deu',
    );
    await choose(
      'Alternative Audiosprache',
      UserPreferences.fallbackAudioLanguage,
      'eng',
    );
    expect(prefs.get(UserPreferences.defaultAudioLanguage), 'deu');

    const size = 'Untertitelgröße';
    await open(size);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'SubtitleSizeOuter');
    final initial = prefs.get(UserPreferences.subtitlesTextSize);
    await keypress(LogicalKeyboardKey.arrowRight);
    expect(prefs.get(UserPreferences.subtitlesTextSize), initial + 2);
    expect(find.text('Standard'), findsWidgets);
    await backTo(size);

    const autoplay = 'Nächste Folge automatisch starten';
    final previous = prefs.get(UserPreferences.autoplayNextEpisode);
    await open(autoplay);
    await keypress(LogicalKeyboardKey.enter);
    expect(prefs.get(UserPreferences.autoplayNextEpisode), !previous);
    await backTo(autoplay);

    const order = 'Reihenfolge der Seitenleiste';
    await open(order);
    await keypress(LogicalKeyboardKey.enter);
    expect(find.text('Sortiermodus aktiv'), findsOneWidget);
    await keypress(LogicalKeyboardKey.arrowDown);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'buttonRow search');
    await keypress(LogicalKeyboardKey.arrowRight);
    expect(
      prefs.get(UserPreferences.tvSidebarOrder),
      startsWith('home,search'),
    );
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'buttonRow search');
    await backTo(order);

    node.requestFocus();
    await settle();
    await keypress(LogicalKeyboardKey.arrowLeft);
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'SettingsCategoryPill',
    );
    expect(field.controller.text, isEmpty);
    await keypress(LogicalKeyboardKey.arrowDown);
    final firstControl = FocusManager.instance.primaryFocus;
    await t.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
    await settle();
    await t.sendKeyRepeatEvent(LogicalKeyboardKey.arrowDown);
    await settle();
    await t.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
    expect(FocusManager.instance.primaryFocus, isNotNull);
    expect(FocusManager.instance.primaryFocus, isNot(same(firstControl)));
    await t.pumpWidget(const SizedBox());
    await t.pump();
  });

  testWidgets(
    'library gear previews options before committing the display change',
    (t) async {
      await _setUpSettings(t);
      final client = GetIt.I<MediaServerClient>();
      when(() => client.baseUrl).thenReturn('http://server');
      when(() => client.userId).thenReturn('user-1');
      when(() => client.itemsApi).thenReturn(_MoviesItemsApi());
      when(() => client.imageApi).thenReturn(_MockImageApi());
      final factory = _Factory();
      when(() => factory.clientForServerOrActive(any())).thenReturn(client);
      GetIt.I
        ..registerSingleton<MediaServerClientFactory>(factory)
        ..registerSingleton<MdbListRepository>(
          MdbListRepository(client, TmdbRepository(client)),
        )
        ..registerSingleton<RowDataSource>(RowDataSource(client))
        ..registerSingleton<BackgroundService>(_FakeBackgroundService());
      final prefs = GetIt.I<UserPreferences>();
      await prefs.set(UserPreferences.libraryStyle, LibraryStyle.classic);
      t.view.physicalSize = const Size(960, 540);
      t.view.devicePixelRatio = 1;
      Future<void> settle() async {
        for (var i = 0; i < 9; i++) {
          await t.pump(const Duration(milliseconds: 115));
        }
      }

      Future<void> press(LogicalKeyboardKey key) async {
        await t.sendKeyEvent(key);
        await settle();
      }

      await t.pumpWidget(
        ProviderScope(
          overrides: [
            kidsModeProvider.overrideWithValue(false),
            isAdminProvider.overrideWithValue(false),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme.copyWith(
              textTheme: AppTheme.darkTheme.textTheme.apply(
                fontFamily: 'Roboto',
              ),
            ),
            locale: const Locale('de'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const LibraryBrowseScreen(libraryId: 'lib-1'),
          ),
        ),
      );
      await settle();
      final gear = Focus.of(t.element(find.byIcon(Icons.settings).first));
      gear.requestFocus();
      await settle();
      await press(LogicalKeyboardKey.enter);
      await settle();
      expect(find.byType(SettingsSidePanel), findsOneWidget);
      expect(find.byType(SettingsLivePreview), findsOneWidget);
      final preview = find.descendant(
        of: find.byType(SettingsLivePreview),
        matching: find.byType(LibraryBrowseScreen),
      );
      LibraryDisplayPreview shown() =>
          t.widget<LibraryBrowseScreen>(preview).previewDisplay!;
      expect(shown().source.libraryName, 'Filme');
      expect(shown().imageType, ImageType.poster);
      await press(LogicalKeyboardKey.arrowDown);
      await press(LogicalKeyboardKey.enter);
      expect(find.byType(SettingsPickerDialog), findsOneWidget);
      await press(LogicalKeyboardKey.arrowDown);
      expect(shown().direction, LibraryScrollDirection.horizontal);
      expect(shown().source.scrollDirection, LibraryScrollDirection.vertical);
      await press(LogicalKeyboardKey.escape);
      expect(shown().direction, LibraryScrollDirection.vertical);
      await press(LogicalKeyboardKey.arrowDown);
      await press(LogicalKeyboardKey.arrowDown);
      await press(LogicalKeyboardKey.enter);
      await press(LogicalKeyboardKey.arrowDown);
      expect(shown().posterSize, PosterSize.large);
      expect(shown().source.posterSize, PosterSize.medium);
      await press(LogicalKeyboardKey.escape);
      expect(shown().posterSize, PosterSize.medium);
      await press(LogicalKeyboardKey.arrowUp);
      await press(LogicalKeyboardKey.enter);
      await press(LogicalKeyboardKey.arrowDown);
      expect(shown().imageType, ImageType.thumb);
      expect(shown().source.imageType, ImageType.poster);
      await press(LogicalKeyboardKey.arrowDown);
      expect(shown().imageType, ImageType.banner);
      await press(LogicalKeyboardKey.enter);
      expect(
        prefs.get(UserPreferences.libraryImageType('lib-1')),
        ImageType.banner,
      );
      expect(find.byKey(const ValueKey('libraryDisplay:size')), findsNothing);
      expect(shown().source.imageType, ImageType.banner);
      await t.binding.handlePopRoute();
      await settle();
      await t.binding.handlePopRoute();
      await settle();
      expect(find.byType(SettingsSidePanel), findsNothing);
      expect(find.byType(LibraryBrowseScreen), findsOneWidget);
      expect(gear.hasFocus, isTrue);
      await t.pumpWidget(const SizedBox());
      await settle();
    },
  );

  testWidgets('playlist display keeps grouping and type filters', (t) async {
    await _setUpSettings(t);
    final client = GetIt.I<MediaServerClient>();
    final vm = LibraryBrowseViewModel(
      libraryId: 'playlists',
      includeItemTypes: const ['Playlist'],
      client: client,
      prefs: GetIt.I<UserPreferences>(),
      mdbListRepository: MdbListRepository(client, TmdbRepository(client)),
    );
    addTearDown(vm.dispose);
    t.view.physicalSize = const Size(960, 1080);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        locale: const Locale('de'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: LibraryDisplayScreen(
          vm: vm,
          name: 'Playlists',
          preview: (_) => const SizedBox.shrink(),
        ),
      ),
    );
    final labels = AppLocalizations.of(
      t.element(find.byType(LibraryDisplayScreen)),
    );
    expect(find.text(labels.imageType), findsNothing);
    expect(find.text(labels.posterSize), findsOneWidget);
    final grouped = vm.groupByType;
    await t.tap(find.text(labels.groupByType));
    await t.pumpAndSettle();
    expect(vm.groupByType, !grouped);
    await t.tap(find.text(labels.playlistTypeVideo));
    await t.pumpAndSettle();
    expect(vm.playlistTypeFilters, isNot(contains('Video')));
  });
}
