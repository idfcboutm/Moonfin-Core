import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/data/models/category_brand.dart';
import 'package:moonfin/data/models/media_category.dart';
import 'package:moonfin/data/repositories/seerr_repository.dart';
import 'package:moonfin/data/services/category_catalog.dart';
import 'package:moonfin/data/services/category_media.dart';
import 'package:moonfin/data/services/row_data_source.dart';
import 'package:moonfin/data/services/seerr/seerr_api_models.dart';
import 'package:moonfin/data/services/seerr/seerr_discover_sliders.dart';
import 'package:moonfin/data/viewmodels/category_home_view_model.dart';
import 'package:moonfin/data/viewmodels/seerr_browse_view_model.dart';
import 'package:moonfin/preference/home_rows.dart';
import 'package:moonfin/preference/preference_constants.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/screens/home/seerr_row_loader.dart';
import 'package:server_core/server_core.dart';

class _Repo extends Mock implements SeerrRepository {}

class _Client extends Mock implements MediaServerClient {}

class _Rows extends Mock implements RowDataSource {}

class _Library implements ItemsApi {
  final queries = <Map<Symbol, dynamic>>[];
  @override
  dynamic noSuchMethod(Invocation invocation) {
    final resume = invocation.memberName == #getResumeItems;
    if (!resume) queries.add(invocation.namedArguments);
    return Future.value(<String, dynamic>{
      'TotalRecordCount': 120,
      'Items': [
        if (resume) ...[
          <String, dynamic>{
            'Id': 'ep1',
            'Name': 'One',
            'Type': 'Episode',
            'SeriesId': 'show',
          },
          <String, dynamic>{
            'Id': 'ep2',
            'Name': 'Two',
            'Type': 'Episode',
            'SeriesId': 'unrelated',
          },
        ] else
          <String, dynamic>{
            'Id': 'show',
            'Name': 'Show',
            'Type': 'Series',
            'ProviderIds': {'Tmdb': '1'},
            'UserData': {'IsFavorite': true},
          },
      ],
    });
  }
}

class _Prefs extends Mock implements UserPreferences {}

MediaCategory category(
  String type,
  int id,
  String name, {
  String media = 'movie',
}) => MediaCategory.seerr({
  'filterType': type,
  'filterId': '$id',
  'filterName': name,
  'mediaType': media,
})!;
SeerrDiscoverItem movie(int id, {int? status}) => SeerrDiscoverItem(
  id: id,
  title: 'M$id',
  mediaType: 'movie',
  genreIds: const [28, 12],
  mediaInfo: SeerrMediaInfo(tmdbId: id, status: status),
);

void main() {
  final date = DateTime(2026, 12, 31);
  final disney = category('studio', 2, 'Disney');
  final netflix = category('network', 213, 'Netflix', media: 'tv');
  test(
    'network movies use a named regional provider, never the TV id',
    () async {
      final repo = _Repo();
      when(() => repo.streamingRegion()).thenAnswer((_) async => 'DE');
      when(() => repo.watchProviders(tv: false, region: 'DE')).thenAnswer(
        (_) async => const [
          SeerrWatchProvider(id: 213, name: 'Unrelated'),
          SeerrWatchProvider(id: 8, name: 'Netflix'),
        ],
      );
      final selection = CategoryMedia(netflix);
      final movies = await selection.resolve('movie', seerr: repo);
      final query = movies!.query(CategoryRail.popular, date, region: 'DE');
      expect(query.path, 'discover/movies');
      expect(query.params, containsPair('watchProviders', '8'));
      expect(query.params, containsPair('watchRegion', 'DE'));
      expect(query.params.containsKey('network'), isFalse);
      expect(await selection.resolve('tv'), same(netflix));
      expect(
        await CategoryMedia(category('network', 2, 'ABC', media: 'tv'))
            .resolve('movie', seerr: repo),
        isNull,
      );
    },
  );

  test(
    'provider and keyword filters stay intact when changing medium',
    () async {
      for (final (kind, key) in [
        ('provider', 'watchProviders'),
        ('keyword', 'keywords'),
      ]) {
        final original = category(kind, 8, 'Example');
        final series = await CategoryMedia(original).resolve('tv');
        final query = series!.query(CategoryRail.popular, date, region: 'DE');
        expect(query.path, 'discover/tv');
        expect(query.params, containsPair(key, '8'));
        expect(series.accepts(movie(42)), isFalse);
      }
    },
  );

  test('genre changes only use ids present on the other side', () async {
    final repo = _Repo();
    when(() => repo.getGenreSliderTv()).thenAnswer(
      (_) async => const [
        SeerrGenre(id: 10759, name: 'Action & Adventure'),
        SeerrGenre(id: 18, name: 'Drama'),
      ],
    );
    Future<MediaCategory?> switchGenre(int id) =>
        CategoryMedia(category('genre', id, 'Example'))
            .resolve('tv', seerr: repo);
    expect((await switchGenre(28))?.id, '10759');
    expect((await switchGenre(18))?.id, '18');
    expect(await switchGenre(27), isNull);
    when(() => repo.getGenreSliderMovies())
        .thenAnswer((_) async => const [SeerrGenre(id: 878, name: 'Sci-Fi')]);
    final films = await CategoryMedia(
      category('genre', 10765, 'Fantasy', media: 'tv'),
    ).resolve('movie', seerr: repo);
    expect(films?.id, '878');
  });

  test(
    'changing a Jellyfin category preserves library scope and identifier',
    () async {
      final original = MediaCategory.library(
        name: 'Drama',
        genreId: 'genre',
        parentId: 'lib',
        serverId: 'srv',
      );
      final selection = CategoryMedia(original);
      final movies = await selection.resolve('movie');
      expect(movies?.id, 'genre');
      expect(movies?.parentId, 'lib');
      expect(movies?.serverId, 'srv');
      expect(movies?.mediaType, 'movie');
      expect((await selection.resolve('tv'))?.mediaType, 'tv');
      expect(await selection.resolve('both'), same(original));
    },
  );

  test('studio, network and region-scoped provider have distinct filters', () {
    expect(disney.query(CategoryRail.popular, date).params['studio'], '2');
    expect(
      category(
        'studio',
        174,
        'Warner Bros.',
      ).query(CategoryRail.rated, date).params,
      containsPair('studio', '174'),
    );
    final query = netflix.query(CategoryRail.upcoming, date);
    expect(query.path, 'discover/tv');
    expect(query.params, containsPair('firstAirDateGte', '2027-01-01'));
    expect(query.params, containsPair('network', '213'));
    final provider = category('provider', 8, 'Netflix', media: 'tv');
    expect(provider.key, isNot(netflix.key));
    expect(() => provider.query(CategoryRail.popular, date), throwsStateError);
    expect(provider.query(CategoryRail.recent, date, region: 'DE').params, {
      'watchProviders': '8',
      'watchRegion': 'DE',
      'sortBy': 'first_air_date.desc',
      'firstAirDateLte': '2026-12-31',
    });
    expect(
      MediaCategory.slider(
        const SeerrDiscoverSlider(
          id: 1,
          type: 20,
          data: 'US,8|12',
          title: 'Both',
        ),
      ),
      isNull,
    );
    expect(
      MediaCategory.slider(
        const SeerrDiscoverSlider(
          id: 1,
          type: 20,
          data: 'US,8',
          title: 'Netflix',
        ),
      )!.query(CategoryRail.popular, date, region: 'DE').params['watchRegion'],
      'DE',
    );
  });

  test('genre intersection and typed ids reject unrelated results', () {
    final action = category('genre', 28, 'Action');
    final tv = category('genre', 28, 'Action', media: 'tv');
    expect(action.key, isNot(tv.key));
    expect(
      action
          .query(CategoryRail.relatedGenre, date, extraGenre: 12)
          .params['genre'],
      '28,12',
    );
    expect(tv.accepts(movie(42)), false);
    expect(action.accepts(movie(42)), true);
    expect(action.accepts(movie(42, status: 6)), false);
    expect(category('genre', 16, 'Animation').accepts(movie(42)), false);
  });

  late _Repo repo;
  late _Client client;
  late int calls;
  setUpAll(
    () => registerFallbackValue(const SeerrSliderQuery('discover/movies', {})),
  );
  setUp(() {
    calls = 0;
    repo = _Repo();
    client = _Client();
    when(() => client.serverType).thenReturn(ServerType.jellyfin);
    when(() => repo.discoverCategory(any(), page: any(named: 'page')))
        .thenAnswer((invocation) async {
          calls++;
          final page = invocation.namedArguments[#page] as int;
          return SeerrDiscoverPage(
            page: page,
            totalPages: 30,
            results: [
              for (var i = 1; i <= 20; i++)
                movie((page - 1) * 20 + i, status: page == 3 ? 2 : null),
              movie(1),
            ],
          );
        });
  });
  CategoryCatalog catalog({
    Future<CategoryTaste> Function()? taste,
    MediaCategory? scope,
  }) => CategoryCatalog(
    category: scope ?? disney,
    client: client,
    library: _Rows(),
    seerr: repo,
    loader: SeerrRowLoader(_Prefs(), combined: true),
    blockNsfw: true,
    active: () => true,
    taste: taste,
  );
  final plus = category('provider', 337, 'Disney+');
  test(
    'brands never cross namespaces, recurse or lose the provider on switch',
    () async {
      expect(category('network', 2739, 'Disney+', media: 'tv').brands, isEmpty);
      expect(disney.brands, isEmpty);
      expect(
        plus.brands,
        containsAll([
          CategoryBrand.marvel,
          CategoryBrand.pixar,
          CategoryBrand.starWars,
        ]),
      );
      expect(() => plus.forBrand(CategoryBrand.hbo), throwsArgumentError);
      final marvel = plus.forBrand(CategoryBrand.marvel);
      expect(marvel.brands, isEmpty);
      expect(marvel.key, isNot(plus.key));
      expect(marvel.query(CategoryRail.popular, date, region: 'DE').params, {
        'watchProviders': '337',
        'watchRegion': 'DE',
        'studio': '420',
        'sortBy': 'popularity.desc',
      });
      final pixar = plus.forBrand(CategoryBrand.pixar);
      expect(
        pixar.query(CategoryRail.recent, date, region: 'US').params,
        containsPair('studio', '3'),
      );
      final tv = (await CategoryMedia(marvel).resolve('tv'))!;
      expect(tv.layoutKey, marvel.layoutKey);
      expect(tv.key, isNot(marvel.key));
      expect(tv.query(CategoryRail.popular, date, region: 'US').params, {
        'watchProviders': '337',
        'watchRegion': 'US',
        'network': '2739',
        'sortBy': 'popularity.desc',
      });
      expect(
        () => tv.query(CategoryRail.popular, date, region: 'bad'),
        throwsStateError,
      );
      final unsupported = await CategoryMedia(
        plus.forBrand(CategoryBrand.century),
      ).resolve('tv');
      expect(
        (await catalog(scope: unsupported).page(CategoryRail.popular, 1)).items,
        isEmpty,
      );
      expect(calls, 0);
    },
  );

  test('company lookup requires an exact unique complete result', () {
    const name = 'Searchlight Pictures';
    const match = {'id': 42, 'name': name};
    SeerrStudio? find(List<Map> items, [int pages = 1]) =>
        SeerrRepository.uniqueCompany({
          'total_pages': pages,
          'results': items,
        }, name);
    expect(find([match])?.id, 42);
    expect(find([match, match]), isNull);
    expect(find([match], 2), isNull);
    expect(
      find([
        {'id': 42, 'name': 'Fox Searchlight Pictures'},
      ]),
      isNull,
    );
    expect(
      () => plus
          .forBrand(CategoryBrand.searchlight)
          .query(CategoryRail.popular, date, region: 'DE'),
      throwsStateError,
    );
  });

  test('Star Wars intersects Lucasfilm with collection, excludes other movies and reuses parts', () async {
    when(() => repo.streamingRegion()).thenAnswer((_) async => 'DE');
    when(() => repo.getCollectionDetails(10)).thenAnswer(
      (_) async => SeerrCollection(
        id: 10,
        parts: [
          movie(11),
          const SeerrDiscoverItem(id: 1, mediaType: 'tv'),
        ],
      ),
    );
    final source = catalog(scope: plus).forBrand(CategoryBrand.starWars);
    final page = await source.page(CategoryRail.popular, 1);
    expect(page.items.map((i) => i.id), ['11']);
    await source.page(CategoryRail.recent, 1);
    verify(() => repo.getCollectionDetails(10)).called(1);
    final query =
        verify(() => repo.discoverCategory(captureAny(), page: 1))
                .captured
                .first
            as SeerrSliderQuery;
    expect(query.params, containsPair('studio', '1'));
    expect(query.params, containsPair('watchProviders', '337'));
  });

  test(
    'typed series lists share network pages without sharing matches',
    () async {
      when(() => repo.streamingRegion()).thenAnswer((_) async => 'DE');
      when(() => repo.discoverCategory(any(), page: 1)).thenAnswer(
        (_) async => SeerrDiscoverPage(
          results: [
            for (final id in [84958, 82856, 114502, 42])
              SeerrDiscoverItem(id: id, name: 'Series', mediaType: 'tv'),
            movie(84958),
          ],
        ),
      );
      final parent = catalog(scope: await CategoryMedia(plus).resolve('tv'));
      final pages = await Future.wait([
        for (final b in [
          CategoryBrand.marvel,
          CategoryBrand.starWars,
          CategoryBrand.pixar,
        ])
          parent.forBrand(b).page(CategoryRail.popular, 1),
      ]);
      expect(pages.map((p) => p.items.single.id), ['84958', '82856', '114502']);
      verify(() => repo.discoverCategory(any(), page: 1)).called(1);
      verify(() => repo.streamingRegion()).called(1);
      parent.close();
      expect(parent.forBrand(CategoryBrand.marvel).current, isFalse);
    },
  );

  test('brand watchlist and taste require a studio and a regional subscription together', () async {
    when(() => repo.streamingRegion()).thenAnswer((_) async => 'DE');
    final items = [movie(700), movie(701), movie(702)];
    when(() => repo.getWatchlist(page: 1))
        .thenAnswer((_) async => SeerrDiscoverPage(results: items));
    when(() => repo.getMovieDetails(any())).thenAnswer((call) async {
      final id = call.positionalArguments.single as int;
      return SeerrMovieDetails(
        id: id,
        title: 'Verified',
        productionCompanies: [
          SeerrStudio(id: id == 700 ? 3 : 420, name: 'Studio'),
        ],
        watchProviders: [
          SeerrWatchRegion(
            region: id == 701 ? 'US' : 'DE',
            flatrate: const [SeerrWatchProvider(id: 337, name: 'Disney+')],
          ),
        ],
      );
    });
    final source = catalog(
      scope: plus.forBrand(CategoryBrand.marvel),
      taste: () async => {
        SeerrRowType.tasterrRecommended: (source: null, items: items),
      },
    );
    for (final rail in [CategoryRail.watchlist, CategoryRail.recommended]) {
      expect((await source.page(rail, 1)).items.single.id, '702');
    }
    verify(() => repo.getMovieDetails(any())).called(3);
  });

  test(
    'a failed brand page can retry without discarding successful pages',
    () async {
      final cursor = CategoryCursor(
        catalog(scope: plus).forBrand(CategoryBrand.marvel),
        CategoryRail.popular,
      );
      when(() => repo.streamingRegion()).thenAnswer((_) async => 'DE');
      var attempts = 0;
      when(() => repo.discoverCategory(any(), page: 1)).thenAnswer((_) async {
        if (++attempts == 1) throw StateError('timeout');
        return SeerrDiscoverPage(results: [movie(7)]);
      });
      await cursor.read();
      expect(cursor.failed, isTrue);
      expect(cursor.items, isEmpty);
      await cursor.read();
      expect(cursor.failed, isFalse);
      expect(cursor.items.single.id, '7');
      await cursor.catalog.page(CategoryRail.popular, 1);
      expect(attempts, 2);
    },
  );

  test(
    'only a resolved company enriches its own logo without a second lookup',
    () async {
      const name = 'Netflix Animation';
      when(() => repo.streamingRegion()).thenAnswer((_) async => 'GB');
      when(() => repo.exactCompany(name)).thenAnswer(
        (_) async =>
            const SeerrStudio(id: 42, name: name, logoPath: '/fixture.png'),
      );
      when(() => repo.discoverCategory(any(), page: 1))
          .thenAnswer((call) async {
            final query = call.positionalArguments.first as SeerrSliderQuery;
            expect(query.params, containsPair('studio', '42'));
            expect(query.params, containsPair('watchProviders', '8'));
            expect(query.params, containsPair('watchRegion', 'GB'));
            return const SeerrDiscoverPage();
          });
      final vm = CategoryHomeViewModel(
        () => catalog(scope: category('provider', 8, 'Netflix')),
        const CategoryLayout(order: []),
        (rail, _) => rail.name,
      );
      await vm.refresh();
      expect(vm.rows.single.items.single.rawData['BrandLogo'], '/fixture.png');
      verify(() => repo.exactCompany(name)).called(1);
      vm.dispose();
    },
  );

  test('the logo strip is immediate and deferred brand previews keep independent scope', () async {
    final slow = Completer<SeerrDiscoverPage>();
    when(() => repo.streamingRegion()).thenAnswer((_) async => 'DE');
    when(() => repo.discoverCategory(any(), page: 1)).thenAnswer((call) async {
      final query = call.positionalArguments.first as SeerrSliderQuery;
      return switch (query.params['studio']) {
        '420' => slow.future,
        '3' => const SeerrDiscoverPage(),
        '2' => throw StateError('isolated studio error'),
        _ => SeerrDiscoverPage(results: [movie(5)]),
      };
    });
    final vm = CategoryHomeViewModel(
      () => catalog(scope: plus),
      const CategoryLayout(
        order: [CategoryRail.popular],
        providerOrder: [
          'brands',
          'brand_marvel',
          'brand_pixar',
          'brand_disney',
          'popular',
        ],
        logoOrder: ['marvel', 'pixar'],
        hiddenLogos: {'marvel'},
        hiddenBrands: {
          'brand_starWars',
          'brand_nationalGeographic',
          'brand_century',
          'brand_searchlight',
        },
      ),
      (rail, _) => rail.name,
    );
    final loading = vm.refresh();
    expect(vm.rows.single.isBrandBar, isTrue);
    expect(vm.rows.single.items.first.name, 'Pixar');
    expect(vm.rows.single.items.map((i) => i.name), isNot(contains('Marvel')));
    slow.complete(SeerrDiscoverPage(results: [movie(1)]));
    await loading;
    expect(vm.rows.map((r) => r.title), ['Brands', 'Marvel', 'popular']);
    expect(vm.failed, isTrue);
    expect(vm.cursor(vm.rows[1])!.catalog.category.brand, CategoryBrand.marvel);
    expect(vm.cursor(vm.rows[2])!.catalog.category.brand, isNull);
    vm.dispose();
  });

  test(
    'refresh ignores delayed provider pages after a fast category change',
    () async {
      final old = Completer<SeerrDiscoverPage>();
      final sent = Completer<void>();
      when(() => repo.streamingRegion()).thenAnswer((_) async => 'DE');
      when(() => repo.discoverCategory(any(), page: 1))
          .thenAnswer((call) async {
            final query = call.positionalArguments.first as SeerrSliderQuery;
            if (query.params['studio'] == '420') {
              sent.complete();
              return old.future;
            }
            return SeerrDiscoverPage(results: [movie(2)]);
          });
      var brand = CategoryBrand.marvel;
      final vm = CategoryHomeViewModel(
        () => catalog(scope: plus.forBrand(brand)),
        const CategoryLayout(order: [CategoryRail.popular]),
        (r, _) => r.name,
      );
      final first = vm.refresh();
      await sent.future;
      brand = CategoryBrand.pixar;
      await vm.refresh();
      old.complete(SeerrDiscoverPage(results: [movie(1)]));
      await first;
      expect(vm.rows.single.items.single.id, '2');
      expect(
        vm.cursor(vm.rows.single)!.catalog.category.brand,
        CategoryBrand.pixar,
      );
      vm.dispose();
    },
  );

  test('unknown company, unsupported media and failed regions never widen to a provider page', () async {
    when(() => repo.streamingRegion()).thenAnswer((_) async => 'FR');
    when(() => repo.exactCompany(any())).thenAnswer((_) async => null);
    final parent = catalog(scope: plus);
    final unknown = parent.forBrand(CategoryBrand.searchlight);
    expect((await unknown.page(CategoryRail.popular, 1)).items, isEmpty);
    expect((await unknown.page(CategoryRail.recent, 1)).items, isEmpty);
    verify(() => repo.exactCompany('Searchlight Pictures')).called(1);
    when(() => repo.streamingRegion()).thenThrow(StateError('offline'));
    final invalid = catalog(scope: plus.forBrand(CategoryBrand.pixar));
    await expectLater(invalid.page(CategoryRail.popular, 1), throwsStateError);
    expect(calls, 0);
  });

  test(
    '600 titles, sparse status, cached parallel reads and grid continuation',
    () async {
      final source = catalog();
      final popular = CategoryCursor(source, CategoryRail.popular);
      final requests = CategoryCursor(source, CategoryRail.requested);
      await Future.wait([popular.read(), popular.read(), requests.read()]);
      expect(calls, 3);
      expect(requests.items.first.id, '41');
      expect(popular.items.length, 20);
      while (popular.more) {
        await popular.read();
      }
      expect(popular.items.length, 600);
      expect(calls, 30);
      popular.releaseGrid();
      expect(popular.items.length, 120);
      expect(popular.more, true);
      await popular.read();
      expect(popular.items.last.id, '140');
      expect(popular.items.length, 140);
    },
  );
  test('one item, failed watchlist and disabled recommendations leave one useful row', () async {
    when(() => repo.discoverCategory(any(), page: 1)).thenAnswer(
      (_) async =>
          SeerrDiscoverPage(results: [movie(2), movie(2)], totalPages: 1),
    );
    when(() => repo.getWatchlist(page: 1)).thenThrow(Exception('offline'));
    final model = CategoryHomeViewModel(
      () => catalog(),
      const CategoryLayout(
        order: [
          CategoryRail.watchlist,
          CategoryRail.popular,
          CategoryRail.rated,
        ],
      ),
      (r, _) => r.name,
    );
    await model.refresh();
    expect(model.failed, true);
    expect(model.rows.single.items.single.id, '2');
    model.dispose();
  });
  test(
    'Tasterr keeps ranking with typed verified IDs and no fallback',
    () async {
      when(() => repo.getMovieDetails(700)).thenAnswer(
        (_) async => const SeerrMovieDetails(
          id: 700,
          title: 'Other',
          productionCompanies: [SeerrStudio(id: 174, name: 'Other')],
        ),
      );
      final source = catalog(
        taste: () async => {
          SeerrRowType.tasterrRecommended: (
            source: null,
            items: [
              movie(45),
              movie(700),
              const SeerrDiscoverItem(id: 4, mediaType: 'tv'),
              movie(1),
            ],
          ),
        },
      );
      final page = await source.page(CategoryRail.recommended, 1);
      expect(page.items.map((i) => i.id), ['45', '1']);
    },
  );

  test(
    'Jellyfin parent, studio, genre, offsets and resumed episodes stay scoped',
    () async {
      final api = _Library();
      when(() => client.itemsApi).thenReturn(api);
      when(() => client.baseUrl).thenReturn('local');
      final source = catalog(
        scope: MediaCategory.library(
          name: 'Action',
          genreId: 'native',
          includeType: 'Series',
          parentId: 'tv-library',
        ),
      );
      final page = await source.page(CategoryRail.favorites, 3);
      expect(page.items.single.isFavorite, isTrue);
      expect(page.more, isTrue);
      final args = api.queries.single;
      expect(args[#genreIds], ['native']);
      expect(args[#parentId], 'tv-library');
      expect(args[#includeItemTypes], ['Series']);
      expect(args[#isFavorite], true);
      expect(args[#startIndex], 48);
      expect(args[#studios], isNull);
      final resume = await source.page(CategoryRail.resume, 1);
      expect(resume.items.single.id, 'ep1');
      final studio = catalog(
        scope: MediaCategory.library(name: 'Warner Bros.'),
      );
      await studio.page(CategoryRail.added, 1);
      expect(api.queries.last[#genreIds], isNull);
      expect(api.queries.last[#studios], ['Warner Bros.']);
      expect(api.queries.last[#sortBy], 'DateCreated');
      expect(calls, 0);
    },
  );

  test(
    'provider catalog and original paged grid both retain watch region and id',
    () async {
      when(() => repo.streamingRegion()).thenAnswer((_) async => 'DE');
      when(() => repo.ensureInitialized()).thenAnswer((_) async {});
      final provider = category('provider', 8, 'Netflix');
      final source = catalog(scope: provider);
      await source.page(CategoryRail.popular, 1);
      final grid = SeerrBrowseViewModel(
        repo,
        mediaType: 'movie',
        filterId: '8',
        filterType: 'provider',
      );
      await grid.load();
      await grid.loadMore();
      expect(grid.state.error, isNull);
      expect(grid.state.currentPage, 2);
      final queries = verify(
        () => repo.discoverCategory(captureAny(), page: any(named: 'page')),
      ).captured;
      expect(queries, hasLength(3));
      for (final query in queries.cast<SeerrSliderQuery>()) {
        expect(query.params['watchProviders'], '8');
        expect(query.params['watchRegion'], 'DE');
        expect(query.params.containsKey('network'), isFalse);
        expect(query.path, 'discover/movies');
      }
      grid.dispose();
    },
  );

  test(
    'only verified regional provider matches enrich a sparse watchlist',
    () async {
      when(() => repo.streamingRegion()).thenAnswer((_) async => 'DE');
      when(() => repo.getWatchlist(page: 1)).thenAnswer(
        (_) async => const SeerrDiscoverPage(
          totalPages: 1,
          results: [
            SeerrDiscoverItem(id: 800, mediaType: 'movie'),
            SeerrDiscoverItem(id: 801, mediaType: 'movie'),
          ],
        ),
      );
      when(() => repo.getMovieDetails(any())).thenAnswer((call) async {
        final id = call.positionalArguments.single as int;
        return SeerrMovieDetails(
          id: id,
          title: 'From details',
          watchProviders: [
            SeerrWatchRegion(
              region: id == 800 ? 'DE' : 'US',
              flatrate: const [SeerrWatchProvider(id: 8, name: 'Netflix')],
            ),
          ],
          mediaInfo: const SeerrMediaInfo(status: SeerrMediaStatus.pending),
        );
      });
      final source = catalog(scope: category('provider', 8, 'Netflix'));
      final page = await source.page(CategoryRail.watchlist, 1);
      expect(page.items.single.id, '800');
      expect(page.items.single.name, 'From details');
      expect(page.items.single.seerrStatus, SeerrMediaStatus.pending);
      verify(() => repo.streamingRegion()).called(1);
    },
  );

  test('date and vote rows reject missing or contradictory metadata', () async {
    when(() => repo.discoverCategory(any(), page: 1)).thenAnswer(
      (_) async => const SeerrDiscoverPage(
        totalPages: 1,
        results: [
          SeerrDiscoverItem(id: 1, title: 'No date', mediaType: 'movie'),
          SeerrDiscoverItem(
            id: 2,
            title: 'Future',
            mediaType: 'movie',
            releaseDate: '2999-01-01',
          ),
          SeerrDiscoverItem(
            id: 3,
            title: 'Older',
            mediaType: 'movie',
            releaseDate: '1980-03-19',
            voteCount: 55,
            voteAverage: 8,
          ),
        ],
      ),
    );
    final source = catalog();
    for (final rail in [
      CategoryRail.upcoming,
      CategoryRail.classics,
      CategoryRail.recent,
      CategoryRail.rated,
    ]) {
      final page = await source.page(rail, 1);
      expect(page.items.single.id, rail == CategoryRail.upcoming ? '2' : '3');
    }
  });

  testWidgets(
    'a slow feed never hides ready rows or loses a cursor when it arrives',
    (tester) async {
      final taste = Completer<CategoryTaste>();
      final model = CategoryHomeViewModel(
        () => catalog(taste: () => taste.future),
        const CategoryLayout(
          order: [CategoryRail.recommended, CategoryRail.popular],
        ),
        (r, _) => r.name,
      );
      final load = model.refresh();
      await tester.pump(const Duration(milliseconds: 350));
      expect(model.isLoading, true);
      expect(model.rows.single.id, 'category_popular');
      final cursor = model.cursor(model.rows.single)!;
      final card = cursor.items.first;
      model.updateItem(card, {'SeerrStatus': SeerrMediaStatus.pending});
      taste.complete({
        SeerrRowType.tasterrRecommended: (source: null, items: [movie(45)]),
      });
      await load;
      expect(model.rows.map((r) => r.id), [
        'category_recommended',
        'category_popular',
      ]);
      expect(model.cursor(model.rows.last), same(cursor));
      expect(model.rows.last.items.first.seerrStatus, SeerrMediaStatus.pending);
      expect(cursor.items.first.seerrStatus, SeerrMediaStatus.pending);
      model.dispose();
    },
  );

  test('closing a category invalidates an in-flight response', () async {
    final result = Completer<SeerrDiscoverPage>();
    when(() => repo.discoverCategory(any(), page: 1))
        .thenAnswer((_) => result.future);
    final source = catalog();
    final cursor = CategoryCursor(source, CategoryRail.popular);
    final read = cursor.read();
    source.close();
    result.complete(SeerrDiscoverPage(results: [movie(42)]));
    await read;
    expect(cursor.items, isEmpty);
  });
}
