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
import 'package:moonfin/ui/screens/home/category_header.dart';
import 'package:moonfin/ui/screens/home/home_row_source.dart';
import 'package:moonfin/ui/screens/home/home_screen.dart';
import 'package:moonfin/ui/screensaver/screensaver_controller.dart';
import 'package:playback_core/playback_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:server_core/server_core.dart' show ImageApi;
import 'package:moonfin/data/services/plugin_sync_service.dart';

class _Images extends Mock implements ImageApi {}

class _Sync extends Mock implements PluginSyncService {}

class _Player extends Fake implements PlaybackManager {
  @override
  final PlayerState state = PlayerState();
}

class _Music extends Mock implements ThemeMusicService {}

class _Saver extends Mock implements ScreensaverController {}

class _Rows extends Mock implements HomeRowSource {}

void main() {
  testWidgets(
    'Up from the first category rail keeps the title and Down restores its card',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final store = PreferenceStore();
      await store.init();
      final prefs = UserPreferences(store);
      final sync = _Sync();
      when(() => sync.tmdbDetailsAvailable).thenReturn(false);
      when(() => sync.seerrAvailable).thenReturn(true);
      GetIt.I
        ..registerSingleton<PluginSyncService>(sync)
        ..registerSingleton<UserPreferences>(prefs)
        ..registerSingleton<PlaybackManager>(_Player())
        ..registerSingleton<ThemeMusicService>(_Music())
        ..registerSingleton<ScreensaverController>(_Saver())
        ..registerSingleton<PlaybackArbiter>(PlaybackArbiter());
      addTearDown(() => GetIt.I.reset());
      final source = _Rows();
      when(() => source.imageApiForServer(any())).thenReturn(_Images());
      const layout = CategoryLayout(kind: HomeRowKind.modern);
      final items = [
        for (var i = 1; i <= 5; i++)
          AggregatedItem(
            id: '$i',
            serverId: 'seerr',
            rawData: {'Id': '$i', 'Name': 'Title $i', 'Type': 'Movie'},
          ),
      ];
      when(() => source.rows).thenReturn([
        HomeRow(
          id: 'test-category',
          title: 'Popular',
          items: items,
          categoryLayout: layout,
          rowType: HomeRowType.pluginDynamic,
          followsAllRows: true,
        ),
      ]);
      when(() => source.loadMoreForRow(any())).thenAnswer((_) async {});
      when(() => source.isLoading).thenReturn(false);
      when(() => source.hasDeferredSections).thenReturn(false);
      final key = GlobalKey<HomeRowListState>();
      final all = FocusNode();
      final selected = ValueNotifier<AggregatedItem?>(items.first);
      addTearDown(all.dispose);
      addTearDown(selected.dispose);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: HomeRowList(
              key: key,
              viewModel: source,
              mediaBarViewModel: null,
              prefs: prefs,
              selectedItemNotifier: selected,
              onItemSelected: (item, {preserveBackground = false}) =>
                  selected.value = item,
              isHoverPausedNotifier: ValueNotifier(false),
              isScrolledToTopNotifier: ValueNotifier(true),
              hostRoute: Destinations.seerrBrowse,
              autofocusFirstRow: true,
              categoryLayout: layout,
              showRowSubtitles: false,
              onUpFromTop: all.requestFocus,
              topBarExtent: 200,
              topBar: ValueListenableBuilder<AggregatedItem?>(
                valueListenable: selected,
                builder: (_, card, _) => CategoryHeader(
                  name: 'Netflix',
                  layout: layout,
                  item: card,
                  allFocus: all,
                  onAll: () {},
                  onDown: () => key.currentState!.focusRows(),
                  onSettings: () {},
                  mediaSelector: CategoryMediaSelector(
                    selected: 'movie',
                    onChanged: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await settle();
      key.currentState!.focusRows();
      await settle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await settle();
      expect(selected.value?.id, '2');
      final lastCard = FocusManager.instance.primaryFocus;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await settle();
      expect(all.hasFocus, isTrue);
      expect(selected.value?.id, '2');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await settle();
      expect(FocusManager.instance.primaryFocus, same(lastCard));
      expect(selected.value?.id, '2');
      await tester.pumpWidget(const SizedBox());
    },
  );
}
