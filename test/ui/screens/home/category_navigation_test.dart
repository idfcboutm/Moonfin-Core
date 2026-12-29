import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/data/models/media_category.dart';
import 'package:moonfin/data/repositories/seerr_repository.dart';
import 'package:moonfin/data/services/category_media.dart';
import 'package:moonfin/data/services/plugin_sync_service.dart';
import 'package:moonfin/data/services/seerr/seerr_api_models.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/preference/home_rows.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/navigation/destinations.dart';
import 'package:moonfin/ui/screens/home/category_home_screen.dart';
import 'package:moonfin/ui/screens/seerr/seerr_providers_screen.dart';
import 'package:server_core/server_core.dart'
    show MediaServerClient, ServerType;
import 'package:shared_preferences/shared_preferences.dart';

class _Repo extends Mock implements SeerrRepository {}

class _Client extends Mock implements MediaServerClient {}

class _Sync extends Mock implements PluginSyncService {}

void main() {
  late UserPreferences prefs;
  late _Repo repo;
  late _Sync sync;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final store = PreferenceStore();
    await store.init();
    prefs = UserPreferences(store);
    sync = _Sync();
    repo = _Repo();
    final client = _Client();
    when(() => client.serverType).thenReturn(ServerType.jellyfin);
    when(() => sync.seerrAvailable).thenReturn(true);
    when(() => repo.ensureInitialized()).thenAnswer((_) async {});
    when(() => repo.streamingRegion()).thenAnswer((_) async => 'DE');
    when(() => repo.watchProviders(tv: false, region: 'DE')).thenAnswer(
      (_) async => const [
        SeerrWatchProvider(id: 8, name: 'Netflix'),
        SeerrWatchProvider(id: 337, name: 'Disney+'),
      ],
    );
    when(() => repo.watchProviders(tv: true, region: 'DE')).thenAnswer(
      (_) async => const [SeerrWatchProvider(id: 8, name: 'TV provider')],
    );
    GetIt.I.registerSingleton<UserPreferences>(prefs);
    GetIt.I.registerSingleton<MediaServerClient>(client);
    GetIt.I.registerSingleton<PluginSyncService>(sync);
    GetIt.I.registerSingletonAsync<SeerrRepository>(() async => repo);
    await GetIt.I.allReady();
  });
  tearDown(() => GetIt.I.reset());

  testWidgets(
    'remote enters the selected provider grid and back restores its exact tile',
    (tester) async {
      await prefs.setHomeRows(
        const HomeRowsSettings(
          allType: HomeRowKind.modern,
          allDetails: true,
          categories: CategoryViews(
            defaults: CategoryLayout(flags: {CategoryOption.grid: true}),
          ),
        ),
      );
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const SeerrProvidersScreen()),
          GoRoute(
            path: Destinations.seerrBrowse,
            builder: (_, state) {
              final category = MediaCategory.seerr(state.uri.queryParameters)!;
              return CategoryEntry(
                uri: state.uri,
                category: category,
                grid: Scaffold(
                  body: Text(
                    'grid ${category.kind.name} ${category.mediaType} ${category.id}',
                  ),
                ),
              );
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Netflix'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('grid provider movie 337'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(Focus.of(tester.element(find.text('Disney+'))).hasFocus, isTrue);
      await tester.tap(find.text('Series'));
      await tester.pumpAndSettle();
      expect(find.text('TV provider'), findsOneWidget);
      await tester.tap(find.text('TV provider'));
      await tester.pumpAndSettle();
      expect(find.text('grid provider tv 8'), findsOneWidget);
      verify(() => repo.streamingRegion()).called(1);
      verify(() => repo.watchProviders(tv: false, region: 'DE')).called(1);
      verify(() => repo.watchProviders(tv: true, region: 'DE')).called(1);
    },
  );

  testWidgets(
    'a network grid switches to movies and restores the original network',
    (tester) async {
      final source = MediaCategory.seerr(const {
        'filterType': 'network',
        'filterName': 'Netflix',
        'filterId': '213',
        'mediaType': 'tv',
      })!;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CategoryEntry(
            uri: Uri.parse('/seerr/browse?grid=1'),
            category: source,
            grid: const SizedBox(),
            gridBuilder: (category, selector) => Scaffold(
              body: Column(
                children: [
                  selector,
                  Text(
                    '${category.kind.name} ${category.mediaType} ${category.id}',
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('network tv 213'), findsOneWidget);
      await tester.tap(find.text('Movies'));
      await tester.pumpAndSettle();
      expect(find.text('provider movie 8'), findsOneWidget);
      await tester.tap(find.text('Series'));
      await tester.pumpAndSettle();
      expect(find.text('network tv 213'), findsOneWidget);
      verify(() => repo.watchProviders(tv: false, region: 'DE')).called(1);
    },
  );

  testWidgets(
    'Disney+ switches from network to regional movies and back with the remote',
    (tester) async {
      final source = MediaCategory.seerr(const {
        'filterType': 'network',
        'filterName': 'Disney+',
        'filterId': '2739',
        'mediaType': 'tv',
      })!;
      when(() => repo.watchProviders(tv: false, region: 'DE')).thenAnswer(
        (_) async => const [SeerrWatchProvider(id: 337, name: 'Disney Plus')],
      );
      late MediaCategory selected;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('de'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CategoryEntry(
            uri: Uri.parse('/seerr/browse?grid=1'),
            category: source,
            grid: const SizedBox(),
            gridBuilder: (category, selector) {
              selected = category;
              return Scaffold(body: selector);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> choose(String label) async {
        Focus.of(tester.element(find.text(label))).requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }

      await choose('Filme');
      expect(find.text('Kein passender Filmkatalog verfügbar.'), findsNothing);
      expect(selected.kind, CategoryKind.provider);
      final movies = selected.query(
        CategoryRail.popular,
        DateTime(2026),
        region: 'DE',
      );
      expect(movies.path, 'discover/movies');
      expect(movies.params, containsPair('watchProviders', '337'));
      expect(movies.params, containsPair('watchRegion', 'DE'));
      expect(movies.params, isNot(contains('network')));
      await choose('Serien');
      expect(selected, same(source));
      verifyNever(() => repo.watchProviders(tv: false, region: 'DE'));
    },
  );

  test(
    'studio fallback accepts Disney Plus but rejects ambiguous matches',
    () async {
      final studio = MediaCategory.seerr(const {
        'filterType': 'studio',
        'filterName': 'Disney',
        'filterId': '2',
        'mediaType': 'movie',
      })!;
      final media = CategoryMedia(studio);
      final providers = [
        const SeerrWatchProvider(id: 337, name: 'Disney Plus'),
      ];
      when(() => repo.watchProviders(tv: true, region: 'DE'))
          .thenAnswer((_) async => providers);
      expect((await media.resolve('tv', seerr: repo))?.id, '337');
      providers.add(const SeerrWatchProvider(id: 999, name: 'Disney+'));
      expect(await media.resolve('tv', seerr: repo), isNull);
    },
  );

  testWidgets(
    'a missing film provider leaves the network and the selection intact',
    (tester) async {
      final source = MediaCategory.seerr(const {
        'filterType': 'network',
        'filterName': 'ABC',
        'filterId': '2',
        'mediaType': 'tv',
      })!;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CategoryEntry(
            uri: Uri.parse('/seerr/browse?grid=1'),
            category: source,
            grid: const SizedBox(),
            gridBuilder: (category, selector) => Scaffold(
              body: Column(children: [selector, Text(category.name)]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Movies'));
      await tester.pumpAndSettle();
      expect(find.text('ABC'), findsOneWidget);
      expect(
        find.text('No matching movie catalogue available.'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'explicit grid bypasses dynamic home, but cannot bypass Kids Mode or a disabled service',
    (tester) async {
      final category = MediaCategory.seerr(const {
        'filterType': 'studio',
        'filterName': 'Studio',
        'filterId': '2',
        'mediaType': 'movie',
      })!;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CategoryEntry(
            category: category,
            uri: Uri.parse('/seerr/browse?grid=1'),
            grid: const Scaffold(body: Text('original grid')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('original grid'), findsOneWidget);
      await prefs.set(UserPreferences.kidsModeEnabled, true);
      await tester.pumpAndSettle();
      expect(find.text('original grid'), findsNothing);
      when(() => sync.seerrAvailable).thenReturn(false);
      await prefs.set(UserPreferences.kidsModeEnabled, false);
      await tester.pumpAndSettle();
      expect(find.text('original grid'), findsNothing);
      verifyNever(() => repo.getCurrentUser());
    },
  );
}
