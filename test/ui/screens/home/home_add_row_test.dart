import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/data/models/aggregated_item.dart';
import 'package:moonfin/data/models/home_row.dart';
import 'package:moonfin/data/services/theme_music_service.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/preference/home_rows.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/navigation/destinations.dart';
import 'package:moonfin/data/repositories/multi_server_repository.dart';
import 'package:moonfin/data/services/row_data_source.dart';
import 'package:moonfin/data/viewmodels/media_bar_view_model.dart';
import 'package:moonfin/preference/home_section_config.dart';
import 'package:moonfin/preference/preference_constants.dart';
import 'package:moonfin/ui/screens/home/home_view_model.dart';
import 'package:moonfin/util/platform_detection.dart';
import 'package:moonfin/ui/screens/home/home_screen.dart';
import 'package:moonfin/ui/screensaver/screensaver_controller.dart';
import 'package:playback_core/playback_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:server_core/server_core.dart' show ImageApi, MediaServerClient;
import 'package:moonfin/data/services/plugin_sync_service.dart';

class _Images extends Mock implements ImageApi {}

class _Sync extends Mock implements PluginSyncService {}

class _Player extends Fake implements PlaybackManager {
  @override
  final PlayerState state = PlayerState();
}

class _Music extends Mock implements ThemeMusicService {}

class _Saver extends Mock implements ScreensaverController {}

class _Client extends Mock implements MediaServerClient {}

class _Data extends Mock implements RowDataSource {}

class _Bar extends Mock implements MediaBarViewModel {}

class _Servers extends Mock implements MultiServerRepository {}

HomeSectionConfig _section(String name, {bool enabled = true}) =>
    HomeSectionConfig.pluginDynamic(
      serverId: 'http://fixture',
      pluginSource: HomeSectionPluginSource.custom,
      pluginSection: name,
      pluginDisplayText: name,
      enabled: enabled,
    );

// Substitute the media responses only. Use Home's actual visibility,
// persistence, list and focus handling.
class _Home extends HomeViewModel {
  _Home(this.prefs, MediaServerClient client)
    : super(
        dataSource: _Data(),
        client: client,
        prefs: prefs,
        mediaBarViewModel: _Bar(),
        multiServerRepo: _Servers(),
      ) {
    prefs.addListener(notifyListeners);
  }
  final UserPreferences prefs;
  @override
  List<HomeRow> get rows => [
    for (final section in prefs.activeHomeSectionConfigs)
      if (section.isPluginDynamic)
        HomeRow(
          id: section.stableId,
          title: section.pluginDisplayText!,
          rowType: HomeRowType.pluginDynamic,
          followsAllRows: true,
          items: [
            for (final title in [
              'Spring',
              'Sintel',
              'Wing It',
              'Glass Half',
              'Hero',
            ])
              AggregatedItem(
                id: '${section.pluginSection}-$title',
                serverId: 'fixture',
                rawData: {'Name': title, 'Type': 'Movie'},
              ),
          ],
        ),
  ];
  @override
  ImageApi imageApiForServer(String serverId) => _Images();
  @override
  Future<void> loadMoreForRow(int rowIndex) async {}
  @override
  void dispose() {
    prefs.removeListener(notifyListeners);
    super.dispose();
  }
}

void main() {
  late PreferenceStore store;
  late UserPreferences prefs;
  late _Home home;
  final a = _section('Abenteuer', enabled: false);
  final b = _section('Dokumentationen');
  final c = _section('Komödien', enabled: false);
  final d = _section('Klassiker');

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = PreferenceStore();
    await store.init();
    prefs = UserPreferences(store);
    await prefs.set(UserPreferences.mergeContinueWatchingNextUp, true);
    await prefs.set(UserPreferences.displayStudiosRows, false);
    await prefs.setHomeSectionsConfig(
      HomeSectionConfig.numbered([
        a,
        b,
        c,
        d,
        for (final section in HomeSectionConfig.defaults())
          section.copyWith(enabled: false),
      ]),
    );
    final sync = _Sync();
    when(() => sync.tmdbDetailsAvailable).thenReturn(false);
    when(() => sync.seerrAvailable).thenReturn(false);
    when(() => sync.pluginAvailable).thenReturn(false);
    final client = _Client();
    when(() => client.baseUrl).thenReturn('http://fixture');
    GetIt.I
      ..registerSingleton<PluginSyncService>(sync)
      ..registerSingleton<UserPreferences>(prefs)
      ..registerSingleton<PlaybackManager>(_Player())
      ..registerSingleton<ThemeMusicService>(_Music())
      ..registerSingleton<ScreensaverController>(_Saver())
      ..registerSingleton<PlaybackArbiter>(PlaybackArbiter());
    home = _Home(prefs, client);
  });
  tearDown(() async {
    home.dispose();
    await GetIt.I.reset();
  });

  test(
    'only disabled, eligible rows are offered, never an empty active row',
    () async {
      final ids = home.hiddenSections.map((row) => row.stableId);
      expect(ids, containsAll([a.stableId, c.stableId]));
      expect(ids, isNot(contains(b.stableId)));
      expect(
        home.hiddenSections.map((s) => s.type),
        isNot(
          anyElement(
            isIn([
              HomeSectionType.mediaBar,
              HomeSectionType.nextUp,
              HomeSectionType.studios,
              HomeSectionType.seerrTrending,
            ]),
          ),
        ),
      );
      expect(await home.addHiddenSection(d.stableId), isFalse);
      expect(await home.addHiddenSection('removed'), isFalse);
      await prefs.set(UserPreferences.kidsModeEnabled, true);
      expect(home.hiddenSections, isEmpty);
      expect(await home.addHiddenSection(a.stableId), isFalse);
    },
  );

  test(
    'two adds persist at the tail while other hidden positions stay fixed',
    () async {
      expect(await home.addHiddenSection(a.stableId), isTrue);
      final restored = UserPreferences(store);
      expect(restored.homeSectionsConfig[2].stableId, c.stableId);
      expect(restored.homeSectionsConfig[2].enabled, isFalse);
      expect(restored.activeHomeSectionConfigs.map((s) => s.stableId), [
        b.stableId,
        d.stableId,
        a.stableId,
      ]);
      expect(await home.addHiddenSection(a.stableId), isFalse);
      expect(await home.addHiddenSection(c.stableId), isTrue);
      expect(
        UserPreferences(store).activeHomeSectionConfigs.map((s) => s.stableId),
        [b.stableId, d.stableId, a.stableId, c.stableId],
      );
      expect(home.hiddenSections.where((s) => s.isPluginDynamic), isEmpty);
    },
  );

  test(
    'the individual rewatch preference follows a row enabled from Home',
    () async {
      await prefs.set(UserPreferences.displayRewatchRow, false);
      const rewatch = HomeSectionConfig(type: HomeSectionType.rewatch);
      expect(await home.addHiddenSection(rewatch.stableId), isTrue);
      expect(prefs.get(UserPreferences.displayRewatchRow), isTrue);
      expect(prefs.activeHomeSectionConfigs.last.type, HomeSectionType.rewatch);
    },
  );

  test('no choices remain once every row is enabled', () async {
    await prefs.setHomeSectionsConfig([
      for (final section in prefs.homeSectionsConfig)
        section.copyWith(enabled: true),
    ]);
    expect(home.hiddenSections, isEmpty);
  });

  testWidgets(
    'remote opens the footer, cancels and appends the first hidden row',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      PlatformDetection.setInterfaceLayout(InterfaceLayout.tv);
      await prefs.set(UserPreferences.navbarPosition, NavbarPosition.top);
      await prefs.setHomeRows(
        const HomeRowsSettings(allType: HomeRowKind.modern, allDetails: false),
      );
      final key = GlobalKey<HomeRowListState>();
      final selected = ValueNotifier<AggregatedItem?>(null);
      addTearDown(selected.dispose);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('de'),
          theme: ThemeData.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox.expand(
              child: HomeRowList(
                key: key,
                viewModel: home,
                mediaBarViewModel: null,
                prefs: prefs,
                selectedItemNotifier: selected,
                onItemSelected: (item, {preserveBackground = false}) =>
                    selected.value = item,
                isHoverPausedNotifier: ValueNotifier(false),
                isScrolledToTopNotifier: ValueNotifier(true),
                hostRoute: Destinations.seerrBrowse,
                autofocusFirstRow: true,
                showRowSubtitles: false,
              ),
            ),
          ),
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 9; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await settle();
      }

      await settle();
      key.currentState!.focusRows();
      await settle();
      await press(LogicalKeyboardKey.arrowDown);
      await press(LogicalKeyboardKey.arrowDown);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'homeAddRow');
      await press(LogicalKeyboardKey.enter);
      expect(find.byKey(ValueKey(a.stableId)), findsOneWidget);
      expect(find.byKey(ValueKey(b.stableId)), findsNothing);
      await press(LogicalKeyboardKey.arrowDown);
      await press(LogicalKeyboardKey.arrowUp);
      await tester.binding.handlePopRoute();
      await settle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'homeAddRow');
      expect(prefs.activeHomeSectionConfigs.length, 2);
      await press(LogicalKeyboardKey.enter);
      await press(LogicalKeyboardKey.enter);
      expect(prefs.activeHomeSectionConfigs.last.stableId, a.stableId);
      expect(find.text('Abenteuer'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-add-row')), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Abenteuer')).dy,
        lessThan(
          tester.getTopLeft(find.byKey(const ValueKey('home-add-row'))).dy,
        ),
      );
      expect(selected.value?.id, startsWith('Abenteuer-'));
      await press(LogicalKeyboardKey.arrowDown);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'homeAddRow');
      await press(LogicalKeyboardKey.arrowUp);
      expect(selected.value?.id, startsWith('Abenteuer-'));
      await tester.pumpWidget(const SizedBox());
    },
  );
}
