import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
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
