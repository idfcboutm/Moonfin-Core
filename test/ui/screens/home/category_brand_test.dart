import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:file/memory.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/auth/repositories/session_repository.dart';
import 'package:moonfin/auth/services/tasterr_session.dart';
import 'package:moonfin/data/models/category_brand.dart';
import 'package:moonfin/data/models/media_category.dart';
import 'package:moonfin/data/repositories/seerr_repository.dart';
import 'package:moonfin/data/services/background_service.dart';
import 'package:moonfin/data/services/media_server_client_factory.dart';
import 'package:moonfin/data/services/plugin_sync_service.dart';
import 'package:moonfin/data/services/row_data_source.dart';
import 'package:moonfin/data/services/seerr/seerr_api_models.dart';
import 'package:moonfin/data/services/seerr/seerr_discover_sliders.dart';
import 'package:moonfin/data/services/theme_music_service.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/preference/home_rows.dart';
import 'package:moonfin/preference/preference_constants.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/navigation/destinations.dart';
import 'package:moonfin/ui/screens/home/category_brand_art.dart';
import 'package:moonfin/ui/screens/home/category_header.dart';
import 'package:moonfin/ui/screens/home/category_home_screen.dart';
import 'package:moonfin/ui/screens/home/category_row_grid.dart';
import 'package:moonfin/ui/screens/home/home_backdrop.dart';
import 'package:moonfin/ui/screens/home/home_screen.dart';
import 'package:moonfin/ui/screensaver/screensaver_controller.dart';
import 'package:moonfin/ui/widgets/media_card.dart';
import 'package:moonfin/ui/widgets/offline_aware_image.dart';
import 'package:moonfin/util/platform_detection.dart';
import 'package:playback_core/playback_core.dart';
import 'package:server_core/server_core.dart'
    show MediaServerClient, ServerType, ImageApi;

import '../../widgets/bottom_nav/bottom_nav_fakes.dart';

class _Factory extends Mock implements MediaServerClientFactory {}

class _Client extends Mock implements MediaServerClient {}

class _Repo extends Mock implements SeerrRepository {}

class _Sync extends Mock implements PluginSyncService {}

class _Rows extends Mock implements RowDataSource {}

class _Images extends Mock implements ImageApi {}

class _Saver extends Mock implements ScreensaverController {}

class _Music extends Mock implements ThemeMusicService {}

class _Session extends Mock implements SessionRepository {}

class _Offline extends Fake implements BaseCacheManager {
  // A local, transparent pixel exercises the cache-hit path without a
  // platform directory or a network connection.
  final file = MemoryFileSystem().file('fixture.png')
    ..writeAsBytesSync(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGNgAAIAAAUAAXpeqz8AAAAASUVORK5CYII=',
      ),
    );

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) {
    if (url.endsWith('/fixture.png') ||
        url.endsWith('/hUzeosd33nzE5MCNsZxCGEKTXaQ.png')) {
      return Stream.value(
        FileInfo(
          file,
          FileSource.Cache,
          DateTime.now().add(const Duration(days: 1)),
          url,
        ),
      );
    }
    return Stream.error(StateError('Missing logo'));
  }
}

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(
    () => registerFallbackValue(const SeerrSliderQuery('discover/movies', {})),
  );
  tearDown(tearDownBottomNav);
  testWidgets(
    'remote enters Marvel, changes media, opens its grid and returns to the selected logo',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final prefs = (await setUpBottomNav()).prefs;
      PlatformDetection.setInterfaceLayout(InterfaceLayout.tv);
      await prefs.set(UserPreferences.navbarPosition, NavbarPosition.top);
      final old = CachedNetworkImageProvider.defaultCacheManager;
      CachedNetworkImageProvider.defaultCacheManager = _Offline();
      addTearDown(() => CachedNetworkImageProvider.defaultCacheManager = old);
      final repo = _Repo();
      final sync = _Sync();
      final client = _Client();
      await GetIt.I.unregister<MediaServerClientFactory>();
      final factory = _Factory();
      when(() => factory.clientForServerOrActive(any())).thenReturn(client);
      GetIt.I.registerSingleton<MediaServerClientFactory>(factory);
      final session = _Session();
      when(() => session.tasterr).thenReturn(TasterrSession());
      when(() => client.serverType).thenReturn(ServerType.emby);
      when(() => client.imageApi).thenReturn(_Images());
      when(() => sync.tmdbThumbsAvailable).thenReturn(false);
      when(() => sync.tmdbDetailsAvailable).thenReturn(false);
      when(() => sync.pluginAvailable).thenReturn(false);
      when(() => sync.calendarAvailable).thenReturn(false);
      when(() => sync.seerrEntryAvailable).thenReturn(false);
      when(() => sync.seerrAvailable).thenReturn(true);
      when(() => repo.ensureInitialized()).thenAnswer((_) async {});
      when(() => repo.isAvailable).thenReturn(true);
      when(() => repo.streamingRegion()).thenAnswer((_) async => 'DE');
      when(() => repo.getWatchlist(page: 1))
          .thenAnswer((_) async => const SeerrDiscoverPage());
      when(() => repo.exactCompany(any())).thenAnswer((_) async => null);
      when(() => repo.getCollectionDetails(10))
          .thenAnswer((_) async => const SeerrCollection(id: 10));
      final queries = <SeerrSliderQuery>[];
      when(
        () => repo.discoverCategory(any(), page: any(named: 'page')),
      ).thenAnswer((call) async {
        final query = call.positionalArguments.first as SeerrSliderQuery;
        queries.add(query);
        if (query.path == 'discover/tv') {
          return const SeerrDiscoverPage(
            results: [
              SeerrDiscoverItem(id: 84958, mediaType: 'tv', name: 'Loki'),
              SeerrDiscoverItem(
                id: 82856,
                mediaType: 'tv',
                name: 'The Mandalorian',
              ),
            ],
          );
        }
        final studio = query.params['studio'];
        if (studio != null && !['420', '3', '2'].contains(studio)) {
          return const SeerrDiscoverPage();
        }
        const names = [
          'Spring',
          'Sintel',
          'Wing It',
          'Sprite Fright',
          'Glass Half',
          'Elephants Dream',
          'The Daily Dweebs',
          'Hero',
        ];
        return SeerrDiscoverPage(
          results: [
            for (final (i, name) in names.indexed)
              SeerrDiscoverItem(
                id: (int.tryParse(studio ?? '') ?? 1) * 100 + i,
                mediaType: 'movie',
                title: name,
                backdropPath: '/fixture.png',
                releaseDate: '2024-01-01',
                voteAverage: 8.1,
                voteCount: 200,
                overview: 'Eine Reise durch eine Welt voller Überraschungen.',
              ),
          ],
        );
      });
      await GetIt.I.unregister<PluginSyncService>();
      GetIt.I
        ..registerSingleton<PluginSyncService>(sync)
        ..registerSingleton<MediaServerClient>(client)
        ..registerSingleton<SessionRepository>(session)
        ..registerSingleton<RowDataSource>(_Rows())
        ..registerSingleton<BackgroundService>(BackgroundService())
        ..registerSingleton<ThemeMusicService>(_Music())
        ..registerSingleton<ScreensaverController>(_Saver())
        ..registerSingleton<PlaybackArbiter>(PlaybackArbiter())
        ..registerSingletonAsync<SeerrRepository>(() async => repo);
      await GetIt.I.allReady();
      final provider = MediaCategory.seerr(const {
        'filterType': 'provider',
        'filterId': '337',
        'filterName': 'Disney+',
        'mediaType': 'movie',
      })!;
      await prefs.setHomeRows(
        const HomeRowsSettings(
          allType: HomeRowKind.modern,
          allDetails: true,
          categories: CategoryViews(
            defaults: CategoryLayout(
              providerOrder: [
                'brands',
                'brand_marvel',
                'brand_pixar',
                'popular',
              ],
            ),
          ),
        ),
      );
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, state) => CategoryEntry(
              uri: state.uri,
              category: provider,
              grid: const SizedBox.shrink(),
            ),
          ),
          GoRoute(
            path: Destinations.seerrMediaDetail,
            builder: (_, state) => const Scaffold(body: Text('Detail')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          theme: ThemeData.dark(),
          locale: const Locale('de'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      );
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await _frames(tester);
      }

      Future<void> back() async {
        await tester.binding.handlePopRoute();
        await _frames(tester);
      }

      await _frames(tester);
      expect(find.byType(CategoryBrandArt), findsWidgets);
      tester.state<HomeRowListState>(find.byType(HomeRowList)).focusRows();
      await _frames(tester);
      await press(LogicalKeyboardKey.arrowRight);
      await press(LogicalKeyboardKey.arrowRight);
      bool selected(CategoryBrand brand) => tester
          .widget<MediaCard>(find.byKey(ValueKey(brand)))
          .externalIsFocused!;
      expect(selected(CategoryBrand.marvel), isTrue);
      final logo = tester.widget<OfflineAwareImage>(
        find.descendant(
          of: find.byKey(const ValueKey(CategoryBrand.marvel)),
          matching: find.byType(OfflineAwareImage),
        ),
      );
      expect(logo.fit, BoxFit.contain);
      expect(logo.imageUrl, endsWith('.png'));
      expect(find.byType(HomeBackdrop), findsOneWidget);
      expect(find.text('Star Wars'), findsWidgets);
      await press(LogicalKeyboardKey.arrowUp);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'categoryAll');
      await press(LogicalKeyboardKey.arrowDown);
      expect(selected(CategoryBrand.marvel), isTrue);
      final before = tester.getRect(
        find.byKey(const ValueKey(CategoryBrand.marvel)),
      );
      await press(LogicalKeyboardKey.enter);
      expect(find.byType(CategoryBrandArt), findsNothing);
      expect(
        tester.widget<CategoryHeader>(find.byType(CategoryHeader)).name,
        'Disney+ · Marvel',
      );
      await press(LogicalKeyboardKey.enter);
      expect(find.text('Detail'), findsOneWidget);
      await back();
      expect(
        tester.widget<CategoryHeader>(find.byType(CategoryHeader)).name,
        'Disney+ · Marvel',
      );
      await tester.tap(find.byKey(const ValueKey('category-type-tv')));
      await _frames(tester);
      expect(queries.last.params, containsPair('network', '2739'));
      expect(queries.last.params, containsPair('watchProviders', '337'));
      expect(find.text('Loki'), findsWidgets);
      expect(find.byType(HomeBackdrop), findsNothing);
      expect(find.text('The Mandalorian'), findsNothing);
      await tester.tap(
        find.descendant(
          of: find.byType(CategoryHeader),
          matching: find.text('Alle anzeigen'),
        ),
      );
      await _frames(tester);
      expect(find.byType(CategoryRowGrid), findsOneWidget);
      expect(
        tester
            .widget<CategoryRowGrid>(find.byType(CategoryRowGrid))
            .cursor
            .items
            .single
            .name,
        'Loki',
      );
      expect(
        tester
            .widget<CategoryRowGrid>(find.byType(CategoryRowGrid))
            .mediaSelector,
        isNotNull,
      );
      await tester.tap(find.byKey(const ValueKey('category-type-movie')));
      await _frames(tester);
      final grid = tester.widget<CategoryRowGrid>(find.byType(CategoryRowGrid));
      expect(grid.cursor.catalog.category.brand, CategoryBrand.marvel);
      expect(grid.cursor.items.first.type, 'Movie');
      expect(queries.last.params, containsPair('studio', '420'));
      await back();
      await back();
      expect(selected(CategoryBrand.marvel), isTrue);
      expect(
        tester.getRect(find.byKey(const ValueKey(CategoryBrand.marvel))),
        before,
      );
      // A provider preview has its own continuation and media switch.
      final model = tester
          .widget<HomeRowList>(find.byType(HomeRowList))
          .viewModel;
      final preview = model.rows.firstWhere((r) => r.title == 'Marvel');
      final end = find.text('Alle anzeigen').first;
      await tester.tap(end);
      await _frames(tester);
      final fromRow = tester.widget<CategoryRowGrid>(
        find.byType(CategoryRowGrid),
      );
      expect(fromRow.cursor.items.first, same(preview.items.first));
      expect(fromRow.cursor.previewBrand, CategoryBrand.marvel);
      await tester.tap(find.byKey(const ValueKey('category-type-tv')));
      await _frames(tester);
      expect(
        tester
            .widget<CategoryRowGrid>(find.byType(CategoryRowGrid))
            .cursor
            .items
            .single
            .name,
        'Loki',
      );
      await back();
      expect(find.byType(HomeBackdrop), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey(CategoryBrand.century)));
      await _frames(tester);
      expect(find.textContaining('Keine passenden Filme'), findsOneWidget);
      expect(find.byType(HomeBackdrop), findsNothing);
      await back();
      verifyNever(() => repo.search(any()));
      expect(tester.takeException(), isNull);
    },
  );
}
