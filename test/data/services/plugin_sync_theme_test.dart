import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/auth/repositories/session_repository.dart';
import 'package:moonfin/data/services/plugin_sync_service.dart';
import 'package:moonfin/data/services/storage_path_service.dart';
import 'package:moonfin/data/services/synced_fields.dart';
import 'package:moonfin/data/services/theme_store_service.dart';
import 'package:moonfin/preference/preference_constants.dart';
import 'package:moonfin/preference/seerr_preferences.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/preference/home_section_config.dart';
import 'package:moonfin/preference/home_rows.dart';
import 'package:moonfin/util/platform_detection.dart';
import 'package:moonfin_design/moonfin_design.dart';
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockClient extends Mock implements MediaServerClient {}

class _MockSessionRepository extends Mock implements SessionRepository {}

Map<String, dynamic> _theme(String id) =>
    ThemeRegistry.resolveById(ThemeRegistry.moonfinId).toJson()
      ..['id'] = id
      ..['displayName'] = id;

/// The plugin endpoints a sync touches, plus the theme catalog.
class _Adapter implements HttpClientAdapter {
  Map<String, dynamic> resolvedProfile = {};
  Object? serverThemes = const [];
  Future<void> Function()? beforeCatalog;
  bool rejectThemeWrites = false;
  final Map<String, Object> catalog = {};
  final List<Uri> requests = [];
  Map<String, dynamic>? pushedProfile;
  int pushCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final uri = options.uri;
    requests.add(uri);
    final path = uri.path;
    if (rejectThemeWrites && path.contains('/Moonfin/Admin/Themes')) {
      return ResponseBody.fromString('', 403);
    }
    Object? body;
    if (uri.host == 'raw.githubusercontent.com') {
      body = catalog[path.split('/main/').last];
    } else if (path.endsWith('/Moonfin/Ping')) {
      body = {'installed': true, 'settingsSyncEnabled': true};
    } else if (path.contains('/Moonfin/Settings/Resolved/')) {
      body = resolvedProfile;
    } else if (path.contains('/Moonfin/Settings/Profile/')) {
      if (options.method == 'POST') {
        pushCount++;
        pushedProfile = Map<String, dynamic>.from(
          (options.data as Map)['profile'] as Map,
        );
      }
      body = {};
    } else if (path.endsWith('/Moonfin/Admin/Themes') &&
        options.method == 'POST') {
      final payload = options.data as Map;
      serverThemes = [
        for (final t in serverThemes as List)
          if (t['id'] != payload['id']) t,
        payload,
      ];
      body = {'success': true};
    } else if (path.contains('/Moonfin/Admin/Themes/') &&
        options.method == 'DELETE') {
      serverThemes = [
        for (final t in serverThemes as List)
          if (t['id'] != uri.pathSegments.last) t,
      ];
      body = {'success': true};
    } else if (path.endsWith('/Moonfin/Themes')) {
      await beforeCatalog?.call();
      body = serverThemes;
    }

    if (body == null) return ResponseBody.fromString('', 404);
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Adapter adapter;
  late UserPreferences prefs;
  late PluginSyncService service;
  late _MockClient client;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'pref_last_server_id': 'srv1'});
    final store = PreferenceStore();
    await store.init();
    prefs = UserPreferences(store);

    final session = _MockSessionRepository();
    when(() => session.activeUserId).thenReturn('user1');
    GetIt.instance.registerSingleton<SeerrPreferences>(
      SeerrPreferences(store, session),
    );

    client = _MockClient();
    when(() => client.baseUrl).thenReturn('http://plugin.test');
    when(() => client.accessToken).thenReturn('token');
    when(() => client.serverType).thenReturn(ServerType.jellyfin);
    when(() => client.deviceInfo).thenReturn(
      const DeviceInfo(
        id: 'dev1',
        name: 'test',
        appName: 'moonfin',
        appVersion: '0.0.0',
      ),
    );

    adapter = _Adapter();
    final dio = Dio()..httpClientAdapter = adapter;
    service = PluginSyncService(
      prefs,
      store,
      dio: dio,
      themeStore: ThemeStoreService(_DirStorage(Directory.systemTemp), dio: dio),
    );

    await prefs.set(UserPreferences.pluginSyncEnabled, true);
    expect(await service.refreshAvailability(client), isTrue);
    GetIt.instance.registerSingleton<MediaServerClient>(client);
  });

  tearDown(() async {
    ThemeRegistry.replaceCustomThemes(const []);
    for (final spec in ThemeRegistry.storeThemes) {
      ThemeRegistry.removeStoreTheme(spec.id);
    }
    await GetIt.instance.reset();
  });

  Future<void> pull(Map<String, dynamic> profile) async {
    adapter.resolvedProfile = profile;
    await service.handleServerEvent(client, {'type': 'settingsUpdated'});
  }

  test('shared server presets only change appearance on the active account', () async {
    GetIt.instance.registerSingleton<UserPreferences>(prefs);
    final store = await SharedPreferences.getInstance();
    await store.setString('pref_last_user_id', 'user1');
    final base = ThemeRegistry.resolveById(ThemeRegistry.moonfinId);
    await prefs.set(UserPreferences.tvSidebarOrder, 'home,search');
    await prefs.set(UserPreferences.detailButtonsPerRowTv, 6);
    await prefs.set(UserPreferences.navbarOpacity, 37);
    await service.saveAppearancePreset(client, base, 'Abends');
    expect(prefs.get(UserPreferences.customThemeId), isEmpty);
    final preset = ThemeRegistry.customThemes.single;
    expect(preset.displayName, 'Abends');
    final json = preset.toStoredJson();
    final appearance = json[AppearancePresets.marker]['appearance'] as Map;
    expect(appearance, isNot(contains('hiddenContinueWatchingItems')));
    appearance['confirmExit'] = true;
    await store.setString('pref_last_user_id', 'user2');
    await prefs.set(UserPreferences.tvSidebarOrder, 'search,home');
    await prefs.set(UserPreferences.confirmExit, false);
    await store.setString('pref_last_user_id', 'user1');
    await prefs.set(UserPreferences.navbarOpacity, 89);
    await store.setString('pref_last_user_id', 'user2');
    await service.applyAppearancePreset(ThemeSpec.fromJson(json));
    expect(prefs.get(UserPreferences.navbarOpacity), 37);
    expect(prefs.get(UserPreferences.confirmExit), isFalse);
    expect(prefs.get(UserPreferences.detailButtonsPerRowTv), 6);
    expect(prefs.get(UserPreferences.tvSidebarOrder), 'home,search');
    expect(prefs.get(UserPreferences.customThemeId), preset.id);
    await store.setString('pref_last_user_id', 'user1');
    expect(prefs.get(UserPreferences.navbarOpacity), 89);
    expect(prefs.get(UserPreferences.customThemeId), isEmpty);
  });

  test('Orbit and profile sync restore categories, legacy profiles preserve them', () async {
    final store = await SharedPreferences.getInstance();
    await store.setString('pref_last_user_id', 'user1');
    final original = prefs.homeRowsSettings;
    final id = 'a' * 64;
    final category = const CategoryViews(
      defaults: CategoryLayout(limit: 4, size: 65),
    ).update(id, const CategoryLayout(
      kind: HomeRowKind.compact, hidden: {CategoryRail.watchlist},
      providerOrder: ['brand_pixar', 'recent', 'brand_marvel', 'brands'],
      hiddenBrands: {'brand_marvel'}, logoOrder: ['marvel', 'pixar'],
      hiddenLogos: {'pixar'},
    ));
    final edited = original.withCategories(category);
    await prefs.setHomeRows(edited);
    final preset = service.captureAppearance(ThemeRegistry.resolveById(ThemeRegistry.orbitId), 'Private');
    await prefs.setHomeRows(original);
    await service.applyAppearancePreset(ThemeSpec.fromJson(preset));
    expect(prefs.homeRowsSettings.categories, category);
    await prefs.setHomeRows(original);
    await pull({'homeRowTypes': edited.encode()});
    expect(prefs.homeRowsSettings.categories, category);
    await pull({'homeRowTypes': original.withCategories(null).encode()});
    expect(prefs.homeRowsSettings.categories, category);
  });

  test('Orbit presets retain Compact overrides and their custom sizes', () async {
    final store = await SharedPreferences.getInstance();
    await store.setString('pref_last_user_id', 'user1');
    const networks = HomeSectionConfig(type: HomeSectionType.seerrNetworks);
    const entry = HomeRowEntry(
      type: HomeRowKind.compact,
      details: false,
      compactSizePercent: 50,
    );
    final original = prefs.homeRowsSettings;
    await prefs.setHomeRows(original.withRow(networks, entry));
    final json = service.captureAppearance(ThemeRegistry.resolveById(ThemeRegistry.orbitId), 'Blue');
    final preset = ThemeSpec.fromJson(json);
    expect(preset.compactHomeRows, isTrue);
    await prefs.setHomeRows(original);
    await service.applyAppearancePreset(preset);
    expect(prefs.homeRowsSettings.entryFor(networks), entry);
    final encoded = prefs.homeRowsSettings.encode();
    await prefs.setHomeRows(original);
    await pull({'homeRowTypes': encoded});
    expect(prefs.homeRowsSettings.entryFor(networks), entry);
  });

  test('network size survives appearance presets and the profile wire format', () async {
    final store = await SharedPreferences.getInstance();
    await store.setString('pref_last_user_id', 'user1');
    const networks = HomeSectionConfig(type: HomeSectionType.seerrNetworks);
    final original = prefs.homeRowsSettings;
    final resized = original.withRow(networks, const HomeRowEntry(tileSizePercent: 50));
    await prefs.setHomeRows(resized);
    final preset = service.captureAppearance(ThemeRegistry.resolveById(ThemeRegistry.moonfinId), 'Tiles');
    await prefs.setHomeRows(original);
    await service.applyAppearancePreset(ThemeSpec.fromJson(preset));
    expect(prefs.homeRowsSettings.entryFor(networks).tileSizePercent, 50);
    await prefs.setHomeRows(original);
    await pull({'homeRowTypes': resized.encode()});
    expect(prefs.homeRowsSettings.entryFor(networks).tileSizePercent, 50);
  });

  test('combined order, disabled slots and styles survive preset and sync', () async {
    final store = await SharedPreferences.getInstance();
    await store.setString('pref_last_user_id', 'user1');
    final layout = prefs.homeSectionsConfig.toList();
    final hidden = layout.removeAt(1).copyWith(enabled: false);
    layout.insert(4, hidden);
    final rows = HomeSectionConfig.numbered(layout);
    await prefs.setHomeSectionsConfig(rows);
    await prefs.setHomeRows(prefs.homeRowsSettings.withRow(
      hidden, const HomeRowEntry(type: HomeRowKind.classic),
    ));
    final base = ThemeRegistry.resolveById(ThemeRegistry.moonfinId);
    final json = service.captureAppearance(base, 'Layout');
    await prefs.setHomeSectionsConfig(HomeSectionConfig.defaults());
    await service.applyAppearancePreset(ThemeSpec.fromJson(json));
    expect(prefs.homeSectionsConfig[4].stableId, hidden.stableId);
    expect(prefs.homeSectionsConfig[4].enabled, isFalse);
    expect(prefs.homeRowsSettings.kindFor(hidden), HomeRowKind.classic);
    await prefs.setHomeSectionsConfig(HomeSectionConfig.defaults());
    await pull({'homeSections': rows.map((r) => r.toJson()).toList()});
    expect(prefs.homeSectionsConfig[4].stableId, hidden.stableId);
    expect(prefs.homeSectionsConfig[4].enabled, isFalse);
    final preset = json[AppearancePresets.marker] as Map;
    preset.remove('homeVersion');
    preset['rows'] = <String, dynamic>{};
    await service.applyAppearancePreset(ThemeSpec.fromJson(json));
    expect(prefs.homeSectionsConfig[4].stableId, hidden.stableId);
    expect(prefs.homeRowsSettings.kindFor(hidden), HomeRowKind.classic);
  });

  group('complete theme presets', () {
    late SharedPreferences store;
    late ThemeSpec base;

    setUp(() async {
      GetIt.instance.registerSingleton<UserPreferences>(prefs);
      store = await SharedPreferences.getInstance();
      await store.setString('pref_last_user_id', 'user1');
      base = ThemeRegistry.resolveById(ThemeRegistry.moonfinId);
    });

    test(
      'restores Home, categories, Seerr, player controls, audio and subtitles',
      () async {
        final seerr = GetIt.instance<SeerrPreferences>();
        final original = seerr.rowsConfig;
        await seerr.setRowsConfig([
          original.first.copyWith(enabled: false),
          ...original.skip(1),
        ]);
        final views = const CategoryViews().update(
          'a' * 64,
          const CategoryLayout(size: 120, hidden: {CategoryRail.recent}),
        );
        await prefs.setHomeRows(prefs.homeRowsSettings.withCategories(views));
        final settings = <Preference<dynamic>, Object>{
          UserPreferences.homeBackdropEnabled: false,
          UserPreferences.autoplayNextEpisode: false,
          UserPreferences.skipForwardLength: 15000,
          UserPreferences.controlsHideDelay: 8000,
          UserPreferences.osdButtonOrderTv: 'audio,subtitles,chapters',
          UserPreferences.suggestionButtonOrderTv: 'trailer,seerrWatchlist',
          UserPreferences.hiddenSuggestionButtonsTv: 'seerrManage',
          UserPreferences.suggestionButtonOrderMobile: 'seerrWatchlist,trailer',
          UserPreferences.hiddenSuggestionButtonsMobile: 'trailer',
          UserPreferences.suggestionButtonOrderDesktop: 'seerrManage,trailer',
          UserPreferences.hiddenSuggestionButtonsDesktop: 'seerrReportIssue',
          UserPreferences.defaultAudioLanguage: 'deu',
          UserPreferences.subtitlesTextSize: 33.5,
          UserPreferences.subtitlesHdrSeparate: true,
          UserPreferences.secondarySubtitleSizeAdjustment: 2.5,
          UserPreferences.mediaBarContentType: 'movies',
        };
        for (final entry in settings.entries) {
          await prefs.set(entry.key, entry.value);
        }
        await service.saveAppearancePreset(client, base, 'Cinema');
        for (final pref in settings.keys) {
          await prefs.set(pref, pref.defaultValue);
        }
        await prefs.setHomeRows(prefs.homeRowsSettings.withCategories(null));
        await seerr.setRowsConfig(original);
        await service.applyAppearancePreset(ThemeRegistry.customThemes.single);
        for (final entry in settings.entries) {
          expect(prefs.get(entry.key), entry.value, reason: entry.key.key);
        }
        expect(prefs.homeRowsSettings.categories, views);
        expect(seerr.rowsConfig.first.enabled, isFalse);
      },
    );

    test('only an explicit reset in a preset clears suggestion actions', () async {
      final order = UserPreferences.suggestionButtonOrderTv;
      final hidden = UserPreferences.hiddenSuggestionButtonsTv;
      await prefs.set(order, 'trailer,seerrWatchlist');
      await prefs.set(hidden, 'seerrWatchlist');
      await service.saveAppearancePreset(client, base, 'Cinema');
      final original = ThemeRegistry.customThemes.single;

      await prefs.set(order, '');
      await prefs.set(hidden, '');
      await service.overwriteAppearancePreset(client, original, base);
      final updated = ThemeRegistry.customThemes.single;
      await service.applyAppearancePreset(original);
      expect(prefs.get(order), 'trailer,seerrWatchlist');
      expect(prefs.get(hidden), 'seerrWatchlist');

      final legacy = service.captureAppearance(base, 'Legacy');
      final extra = legacy[AppearancePresets.marker]['extra'] as Map;
      extra.remove(order.key);
      extra.remove(hidden.key);
      await service.applyAppearancePreset(ThemeSpec.fromJson(legacy));
      expect(prefs.get(order), 'trailer,seerrWatchlist');
      expect(prefs.get(hidden), 'seerrWatchlist');

      await service.applyAppearancePreset(updated);
      expect(prefs.get(order), isEmpty);
      expect(prefs.get(hidden), isEmpty);
    });

    test('local row sources and device settings stay private and require the matching revision', () async {
      final row = HomeSectionConfig.pluginDynamic(
        serverId: 'srv1',
        pluginSection: 'private-plugin-row',
        pluginAdditionalData: 'https://private.example/list',
      );
      await prefs.setHomeSectionsConfig([row, ...prefs.homeSectionsConfig]);
      await prefs.set(UserPreferences.tmdbApiKey, 'private-key');
      await prefs.set(UserPreferences.hiddenNavigationLibraries, 'private-id');
      await prefs.set(UserPreferences.audioDelayDecoded, 125);
      await prefs.set(
        UserPreferences.audioPassthroughMode,
        AudioPassthroughMode.manual,
      );
      await service.saveAppearancePreset(client, base, 'Speaker');
      final theme = ThemeRegistry.customThemes.single;
      expect(jsonEncode(adapter.serverThemes), isNot(contains('private')));
      expect(
        jsonEncode(adapter.serverThemes),
        isNot(contains(UserPreferences.audioDelayDecoded.key)),
      );
      expect(service.hasDeviceSettings(theme), isTrue);
      await prefs.set(UserPreferences.tmdbApiKey, 'new');
      await prefs.set(UserPreferences.hiddenNavigationLibraries, '');
      await prefs.setHomeSectionsConfig(HomeSectionConfig.defaults());
      await prefs.set(UserPreferences.audioDelayDecoded, 0);
      await prefs.set(
        UserPreferences.audioPassthroughMode,
        AudioPassthroughMode.disabled,
      );
      await prefs.set(UserPreferences.ac3PassthroughEnabled, true);
      await service.applyAppearancePreset(theme);
      expect(prefs.get(UserPreferences.tmdbApiKey), 'new');
      expect(
        prefs.get(UserPreferences.hiddenNavigationLibraries),
        'private-id',
      );
      expect(
        prefs.homeSectionsConfig.any((r) => r.stableId == row.stableId),
        isTrue,
      );
      expect(prefs.get(UserPreferences.audioDelayDecoded), 0);
      expect(prefs.get(UserPreferences.ac3PassthroughEnabled), isTrue);
      await service.applyAppearancePreset(theme, includeDevice: true);
      expect(prefs.get(UserPreferences.audioDelayDecoded), 125);
      expect(
        prefs.get(UserPreferences.audioPassthroughMode),
        AudioPassthroughMode.manual,
      );
      expect(
        prefs.containsPreference(UserPreferences.ac3PassthroughEnabled),
        isFalse,
      );

      await store.setString('pref_last_user_id', 'user2');
      expect(service.hasDeviceSettings(theme), isFalse);
      await prefs.set(UserPreferences.audioDelayDecoded, 42);
      await service.applyAppearancePreset(theme, includeDevice: true);
      expect(prefs.get(UserPreferences.audioDelayDecoded), 42);
      expect(prefs.get(UserPreferences.hiddenNavigationLibraries), isEmpty);
      expect(
        prefs.homeSectionsConfig.any((r) => r.stableId == row.stableId),
        isFalse,
      );

      await store.setString('pref_last_user_id', 'user1');
      final changed = theme.toStoredJson();
      changed[AppearancePresets.marker]['revision'] = 'another-device';
      expect(service.hasDeviceSettings(ThemeSpec.fromJson(changed)), isFalse);
    });

    test('rename preserves the snapshot, overwrite keeps the ID and delete only removes its target', () async {
      await prefs.set(UserPreferences.controlsHideDelay, 7000);
      await service.saveAppearancePreset(client, base, 'Night');
      final saved = ThemeRegistry.customThemes.single;
      final data = saved.toStoredJson()[AppearancePresets.marker];
      await prefs.set(UserPreferences.controlsHideDelay, 3000);
      await service.renameAppearancePreset(client, saved, ' Cinema ');
      final renamed = ThemeRegistry.customThemes.single;
      expect(renamed.displayName, 'Cinema');
      expect(renamed.id, saved.id);
      expect(renamed.toStoredJson()[AppearancePresets.marker], data);
      expect(service.hasDeviceSettings(renamed), isTrue);
      final brands = const CategoryViews().update('b' * 64,
        const CategoryLayout(logoOrder: ['starWars', 'pixar'],
          hiddenBrands: {'brands'}, providerOrder: ['recent', 'brand_marvel']));
      await prefs.setHomeRows(prefs.homeRowsSettings.withCategories(brands));
      await service.overwriteAppearancePreset(client, renamed, base);
      final replaced = ThemeRegistry.customThemes.single;
      expect(replaced.id, saved.id);
      expect(replaced.displayName, 'Cinema');
      expect(
        replaced.toStoredJson()[AppearancePresets.marker]['revision'],
        isNot(data['revision']),
      );
      await prefs.set(UserPreferences.controlsHideDelay, 2000);
      await prefs.setHomeRows(prefs.homeRowsSettings.withCategories(null));
      await service.applyAppearancePreset(replaced);
      expect(prefs.homeRowsSettings.categories, brands);
      expect(prefs.get(UserPreferences.controlsHideDelay), 3000);
      await service.saveAppearancePreset(client, base, 'Day');
      await expectLater(
        service.saveAppearancePreset(client, base, ' day '),
        throwsA(isA<PresetNameTaken>()),
      );
      await expectLater(
        service.renameAppearancePreset(client, replaced, 'DAY'),
        throwsA(isA<PresetNameTaken>()),
      );
      await expectLater(
        service.deleteAppearancePreset(client, renamed),
        throwsStateError,
      );
      await expectLater(
        service.overwriteAppearancePreset(client, base, replaced),
        throwsStateError,
      );
      expect(ThemeRegistry.customThemes, hasLength(2));
      await service.deleteAppearancePreset(client, replaced);
      expect(prefs.get(UserPreferences.customThemeId), isEmpty);
      expect(service.hasDeviceSettings(replaced), isFalse);
      expect(ThemeRegistry.customThemes.single.displayName, 'Day');
    });

    test(
      'old appearance-only themes leave player and device settings untouched',
      () async {
        final json = _theme('mf-legacy')
          ..[AppearancePresets.marker] = {
            'appearance': {
              'navbarOpacity': 43,
              'autoplayNextEpisode': false,
              'tmdbApiKey': 'injected',
              'osdButtonOrderTv': [1],
            },
            'hiddenLibraries': 'library',
            'device': {UserPreferences.audioDelayDecoded.key: 100},
          };
        await service.applyAppearancePreset(
          ThemeSpec.fromJson(json),
          includeDevice: true,
        );
        expect(prefs.get(UserPreferences.navbarOpacity), 43);
        expect(prefs.get(UserPreferences.hiddenNavigationLibraries), 'library');
        expect(prefs.get(UserPreferences.autoplayNextEpisode), isTrue);
        expect(prefs.get(UserPreferences.tmdbApiKey), isEmpty);
        expect(prefs.get(UserPreferences.audioDelayDecoded), 0);
      },
    );

    test(
      'rejected writes keep the active theme and its local settings',
      () async {
        await prefs.set(UserPreferences.audioDelayDecoded, 80);
        await service.saveAppearancePreset(client, base, 'TV');
        final theme = ThemeRegistry.customThemes.single;
        await service.applyAppearancePreset(theme);
        await prefs.set(UserPreferences.audioDelayDecoded, 0);
        adapter.rejectThemeWrites = true;
        await expectLater(
          service.overwriteAppearancePreset(client, theme, base),
          throwsA(isA<DioException>()),
        );
        await expectLater(
          service.deleteAppearancePreset(client, theme),
          throwsA(isA<DioException>()),
        );
        expect(prefs.get(UserPreferences.customThemeId), theme.id);
        await service.applyAppearancePreset(
          ThemeRegistry.customThemes.single,
          includeDevice: true,
        );
        expect(prefs.get(UserPreferences.audioDelayDecoded), 80);
      },
    );

    test(
      'shared preset input cannot inject device, account or safety changes',
      () async {
        final json = service.captureAppearance(base, 'Shared');
        final data = json[AppearancePresets.marker] as Map;
        final injected = {
          UserPreferences.audioDelayDecoded.key: 100,
          UserPreferences.tmdbApiKey.key: 'invalid',
          UserPreferences.kidsModeEnabled.key: true,
          UserPreferences.hiddenNavigationLibraries.key: 'other',
          'allowSelfSignedCerts': true,
        };
        (data['appearance'] as Map).addAll(injected);
        data['extra'] = injected;
        data['device'] = injected;
        data['hiddenLibraries'] = 'other';
        await service.applyAppearancePreset(
          ThemeSpec.fromJson(json),
          includeDevice: true,
        );
        expect(prefs.get(UserPreferences.audioDelayDecoded), 0);
        expect(prefs.get(UserPreferences.tmdbApiKey), isEmpty);
        expect(prefs.get(UserPreferences.kidsModeEnabled), isFalse);
        expect(prefs.get(UserPreferences.hiddenNavigationLibraries), isEmpty);
        expect(prefs.get(UserPreferences.allowSelfSignedCerts), isFalse);
      },
    );

    test('a profile switch during catalog refresh cancels the write', () async {
      adapter.beforeCatalog = () =>
          store.setString('pref_last_user_id', 'user2');
      await expectLater(
        service.saveAppearancePreset(client, base, 'Test'),
        throwsStateError,
      );
      expect(adapter.serverThemes, isEmpty);
      expect(
        adapter.requests.where((r) => r.path.contains('/Admin/')),
        isEmpty,
      );
    });
  });

  group('visualTheme', () {
    test('accepts the snake ids older Smart-TV builds send', () async {
      await pull({'visualTheme': 'neon_pulse'});
      expect(prefs.get(UserPreferences.visualTheme), VisualThemeId.neonPulse);

      await pull({'visualTheme': '8bit_hero'});
      expect(prefs.get(UserPreferences.visualTheme), VisualThemeId.eightbitHero);
    });

    test('accepts the camelCase names', () async {
      await pull({'visualTheme': 'eightbitHero'});
      expect(prefs.get(UserPreferences.visualTheme), VisualThemeId.eightbitHero);

      await pull({'visualTheme': 'glass'});
      expect(prefs.get(UserPreferences.visualTheme), VisualThemeId.glass);
    });

    test('goes out in camelCase with the snake id beside it', () async {
      await prefs.set(UserPreferences.visualTheme, VisualThemeId.neonPulse);
      await prefs.set(UserPreferences.customThemeId, 'neon_pulse');

      await service.pushSettings(client, force: true);

      expect(adapter.pushedProfile?['visualTheme'], 'neonPulse');
      expect(adapter.pushedProfile?['customThemeId'], 'neon_pulse');
    });
  });

  group('focusColor', () {
    test("an empty value means Theme Default and goes back out as ''",
        () async {
      await pull({'focusColor': ''});
      expect(prefs.get(UserPreferences.focusColor), AppTheme.themeDefault);

      await service.pushSettings(client, force: true);
      expect(adapter.pushedProfile?['focusColor'], '');
    });

    test('a named color still round trips by name', () async {
      await pull({'focusColor': 'moonfinCyan'});
      expect(prefs.get(UserPreferences.focusColor), AppTheme.moonfinCyan);

      await service.pushSettings(client, force: true);
      expect(adapter.pushedProfile?['focusColor'], 'moonfinCyan');
    });
  });

  test('server themes are asked for in version 2', () async {
    await service.handleServerEvent(client, {'type': 'themesChanged'});

    final themes = adapter.requests.where(
      (u) => u.path.endsWith('/Moonfin/Themes'),
    );
    expect(themes.single.queryParameters['schemaVersion'], '2');
  });

  test('a server theme is cached as it was sent, unknown keys included',
      () async {
    final dir = Directory.systemTemp.createTempSync('theme_cache_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    GetIt.instance.registerSingleton<StoragePathService>(_DirStorage(dir));
    adapter.serverThemes = [
      _theme('server_raw')..['someFutureField'] = 'kept',
    ];

    await service.handleServerEvent(client, {'type': 'themesChanged'});

    final cached = dir
        .listSync(recursive: true)
        .whereType<File>()
        .singleWhere((f) => f.path.endsWith('server_raw.json'));
    expect(jsonDecode(cached.readAsStringSync())['someFutureField'], 'kept');
  });

  test("the last server's cached themes register before sign-in", () async {
    final dir = Directory.systemTemp.createTempSync('theme_cache_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    GetIt.instance.registerSingleton<StoragePathService>(_DirStorage(dir));
    Directory('${dir.path}/srv1').createSync();
    File('${dir.path}/srv1/cached_theme.json')
        .writeAsStringSync(jsonEncode(_theme('cached_theme')));

    await PluginSyncService.hydrateCachedThemesForStartup('srv1');

    expect(ThemeRegistry.availableThemes, contains('cached_theme'));
  });

  group('a missing theme never clears the choice', () {
    test('when the server no longer has it', () async {
      await pull({'customThemeId': 'gone_theme'});
      adapter.serverThemes = const [];

      await service.handleServerEvent(client, {'type': 'themesChanged'});
      await Future<void>.delayed(Duration.zero);

      expect(prefs.get(UserPreferences.customThemeId), 'gone_theme');
    });

    test('when the theme list fails to load', () async {
      await pull({'customThemeId': 'gone_theme'});
      adapter.serverThemes = null;

      await service.handleServerEvent(client, {'type': 'themesChanged'});
      await Future<void>.delayed(Duration.zero);

      expect(prefs.get(UserPreferences.customThemeId), 'gone_theme');
    });

    test('a store pick from another device is found in the catalog', () async {
      adapter.catalog['index-v2.json'] = {
        'themes': [
          {
            'id': 'catalog_pick',
            'displayName': 'Catalog pick',
            'file': 'themes/catalog_pick.theme.json',
          },
        ],
      };
      adapter.catalog['themes/catalog_pick.theme.json'] = _theme(
        'catalog_pick',
      );

      await pull({'customThemeId': 'catalog_pick'});
      for (var i = 0; i < 10 && ThemeRegistry.storeThemes.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }

      expect(prefs.get(UserPreferences.customThemeId), 'catalog_pick');
      expect(ThemeRegistry.storeThemes.map((s) => s.id), ['catalog_pick']);
    });
  });

  group('theme layouts', () {
    tearDown(() {
      PlatformDetection.setInterfaceLayout(InterfaceLayout.automatic);
    });

    test("merges global, then this device's own scope", () {
      // Tests run as a phone.
      final changes = service.themeLayoutChanges({
        'global': {'detailScreenStyle': 'premiere', 'posterSize': 'small'},
        'mobile': {'posterSize': 'large'},
        'tv': {'posterSize': 'medium', 'sidebarStyle': 'reel'},
        'desktop': {'topNavbarStyle': 'atlas'},
      });

      expect(changes, {'detailScreenStyle': 'premiere', 'posterSize': 'large'});
    });

    test('a TV reads the tv scope and skips the bottom bar', () {
      PlatformDetection.setInterfaceLayout(InterfaceLayout.tv);

      final changes = service.themeLayoutChanges({
        'global': {'navbarPosition': 'bottom', 'bottomNavbarStyle': 'split'},
        'mobile': {'libraryStyle': 'docked'},
        'tv': {'sidebarStyle': 'reel'},
      });

      expect(changes, {'sidebarStyle': 'reel'});
    });

    test('skips unknown keys and unsupported values one at a time', () {
      final changes = service.themeLayoutChanges({
        'global': {
          'detailScreenStyle': 'sideways',
          'mediaBarMode': 'spinner',
          'homeBackdropStyle': 'everywhere',
          'calendarStyle': 3,
          // A synced setting, but not one a layout may set.
          'focusColor': 'neonPulseMagenta',
          'someFutureKey': 'x',
          'libraryStyle': 'docked',
          'detailsScreenBlur': 20,
          'browsingBlur': '4',
          'mediaBarRowPeek': true,
        },
      });

      expect(changes, {
        'libraryStyle': 'docked',
        'detailsScreenBlur': '20',
        'browsingBlur': '4',
        'mediaBarRowPeek': true,
      });
    });

    test('an integral double blur goes out as an int, not "12.0"', () {
      // The text reader drops '12.0', so a 12.0 blur has to go out as '12'.
      final changes = service.themeLayoutChanges({
        'global': {'detailsScreenBlur': 12.0},
      });

      expect(changes, {'detailsScreenBlur': '12'});
    });

    test('leaves out what already matches, so nothing is asked', () async {
      await prefs.set(UserPreferences.libraryStyle, LibraryStyle.docked);

      expect(
        service.themeLayoutChanges({
          'global': {'libraryStyle': 'docked'},
        }),
        isEmpty,
      );
      expect(service.themeLayoutChanges(null), isEmpty);
      expect(service.themeLayoutChanges({'global': 'nope'}), isEmpty);
    });

    test('Use its layout keeps a snapshot that Restore writes back', () async {
      await prefs.set(UserPreferences.mediaBarMode, 'makd');
      final before = prefs.get(UserPreferences.detailScreenStyle);

      await service.applyThemeLayout(
        service.themeLayoutChanges({
          'global': {
            'detailScreenStyle': 'premiere',
            'mediaBarMode': 'off',
            'homeBackdropStyle': 'off',
            'browsingBlur': 5,
          },
        }),
      );

      expect(prefs.get(UserPreferences.detailScreenStyle), DetailScreenStyle.premiere);
      expect(prefs.get(UserPreferences.mediaBarMode), 'off');
      expect(prefs.get(UserPreferences.mediaBarEnabled), isFalse);
      expect(prefs.get(UserPreferences.homeBackdropStyle), 'off');
      expect(prefs.get(UserPreferences.homeBackdropEnabled), isFalse);
      expect(prefs.get(UserPreferences.browsingBackgroundBlurAmount), 5);
      expect(service.hasThemeLayoutSnapshot, isTrue);

      await service.restoreThemeLayout();

      expect(prefs.get(UserPreferences.detailScreenStyle), before);
      expect(prefs.get(UserPreferences.mediaBarMode), 'makd');
      expect(prefs.get(UserPreferences.mediaBarEnabled), isTrue);
      expect(
        prefs.get(UserPreferences.homeBackdropStyle),
        UserPreferences.homeBackdropFullScreen,
      );
      expect(prefs.get(UserPreferences.homeBackdropEnabled), isTrue);
      expect(prefs.get(UserPreferences.browsingBackgroundBlurAmount), 10);
      expect(service.hasThemeLayoutSnapshot, isFalse);
    });

    test('a newer layout replaces the older snapshot', () async {
      await service.applyThemeLayout({'posterSize': 'small'});
      await service.applyThemeLayout({'posterSize': 'large'});

      await service.restoreThemeLayout();

      expect(prefs.get(UserPreferences.posterSize), PosterSize.small);
    });

    test('Restore undoes only the last theme, leaving the first one\'s values '
        'and switches in place', () async {
      // Theme A takes both tree switches and sets a value.
      await service.applyThemeLayout(
        {'posterSize': 'small'},
        screens: true,
        mediaBar: true,
      );
      // Theme B changes only a value and its trees match, so it takes no
      // switches and its snapshot holds no switch keys.
      await service.applyThemeLayout({'posterSize': 'large'});

      await service.restoreThemeLayout();

      // Restore undoes B only, so A's value is back and its switches stay on.
      expect(prefs.get(UserPreferences.posterSize), PosterSize.small);
      expect(prefs.get(UserPreferences.themeScreenLayouts), isTrue);
      expect(prefs.get(UserPreferences.themeMediaBarLayout), isTrue);
      expect(service.hasThemeLayoutSnapshot, isFalse);
    });

    test('an old snapshot with only the screens switch turns both back', () async {
      await prefs.set(UserPreferences.themeScreenLayouts, true);
      await prefs.set(UserPreferences.themeMediaBarLayout, true);
      // A snapshot from before the media bar had its own switch.
      await prefs.set(
        UserPreferences.themeLayoutSnapshot,
        jsonEncode({'localThemeScreenLayouts': false}),
      );

      await service.restoreThemeLayout();

      expect(prefs.get(UserPreferences.themeScreenLayouts), isFalse);
      expect(prefs.get(UserPreferences.themeMediaBarLayout), isFalse);
    });

    test("taking a theme's screens is undone by Restore too", () async {
      await service.applyThemeLayout({'posterSize': 'small'}, screens: true);

      expect(prefs.get(UserPreferences.themeScreenLayouts), isTrue);

      await service.restoreThemeLayout();

      expect(prefs.get(UserPreferences.themeScreenLayouts), isFalse);
      expect(prefs.get(UserPreferences.posterSize), PosterSize.medium);
      expect(service.hasThemeLayoutSnapshot, isFalse);
    });

    test('screens alone are taken and restored with no other change', () async {
      await prefs.set(UserPreferences.themeMediaBarLayout, true);
      await service.applyThemeLayout({}, screens: true);

      expect(prefs.get(UserPreferences.themeScreenLayouts), isTrue);
      expect(service.hasThemeLayoutSnapshot, isTrue);

      await service.restoreThemeLayout();

      expect(prefs.get(UserPreferences.themeScreenLayouts), isFalse);
      expect(prefs.get(UserPreferences.themeMediaBarLayout), isTrue);
    });

    test("taking a theme's media bar layout is undone by Restore too", () async {
      await service.applyThemeLayout({'posterSize': 'small'}, mediaBar: true);

      expect(prefs.get(UserPreferences.themeMediaBarLayout), isTrue);

      await service.restoreThemeLayout();

      expect(prefs.get(UserPreferences.themeMediaBarLayout), isFalse);
      expect(prefs.get(UserPreferences.posterSize), PosterSize.medium);
      expect(service.hasThemeLayoutSnapshot, isFalse);
    });

    test('screens and the media bar are taken and restored together', () async {
      await service.applyThemeLayout({}, screens: true, mediaBar: true);

      expect(prefs.get(UserPreferences.themeScreenLayouts), isTrue);
      expect(prefs.get(UserPreferences.themeMediaBarLayout), isTrue);
      expect(service.hasThemeLayoutSnapshot, isTrue);

      await service.restoreThemeLayout();

      expect(prefs.get(UserPreferences.themeScreenLayouts), isFalse);
      expect(prefs.get(UserPreferences.themeMediaBarLayout), isFalse);
    });

    test('the snapshot stays on the device, per server and user', () async {
      final shared = await SharedPreferences.getInstance();
      await shared.setString('pref_last_user_id', 'user1');

      await service.applyThemeLayout({'posterSize': 'small'});

      expect(shared.getString('pref_theme_layout_snapshot_srv1_user1'), isNotEmpty);
      expect(shared.containsKey('pref_theme_layout_snapshot'), isFalse);
      expect(
        syncedFields.map((f) => f.pref.key),
        isNot(contains(UserPreferences.themeLayoutSnapshot.key)),
      );
    });

    test('Use its layout pushes once, like a change made in settings', () async {
      await service.applyThemeLayout(
        service.themeLayoutChanges({
          'global': {'detailScreenStyle': 'premiere', 'posterSize': 'small'},
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 1300));

      expect(adapter.pushCount, 1);
      expect(adapter.pushedProfile?['detailScreenStyle'], 'premiere');
      expect(adapter.pushedProfile?['posterSize'], 'small');
      expect(adapter.pushedProfile, isNot(contains('themeLayoutSnapshot')));
    });

    test('a sync never applies a theme layout', () async {
      final before = prefs.get(UserPreferences.detailScreenStyle);
      adapter.serverThemes = [
        _theme('laid_out')
          ..['layout'] = {
            'global': {'detailScreenStyle': 'premiere', 'posterSize': 'small'},
          },
      ];

      await service.handleServerEvent(client, {'type': 'themesChanged'});
      await pull({'customThemeId': 'laid_out'});
      await Future<void>.delayed(Duration.zero);

      expect(prefs.get(UserPreferences.customThemeId), 'laid_out');
      expect(ThemeRegistry.availableThemes['laid_out']?.layout, isNotNull);
      expect(prefs.get(UserPreferences.detailScreenStyle), before);
      expect(prefs.get(UserPreferences.posterSize), PosterSize.medium);
      expect(service.hasThemeLayoutSnapshot, isFalse);
    });
  });
}

class _DirStorage extends StoragePathService {
  _DirStorage(this.dir);
  final Directory dir;

  @override
  Future<Directory> getThemeCacheDir() async => dir;
}
