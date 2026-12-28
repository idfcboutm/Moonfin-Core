import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/data/models/media_category.dart';
import 'package:moonfin/data/repositories/seerr_repository.dart';
import 'package:moonfin/data/services/category_catalog.dart';
import 'package:moonfin/data/services/row_data_source.dart';
import 'package:moonfin/data/services/seerr/seerr_api_models.dart';
import 'package:moonfin/data/services/seerr/seerr_discover_sliders.dart';
import 'package:moonfin/data/viewmodels/category_home_view_model.dart';
import 'package:moonfin/preference/home_rows.dart';
import 'package:moonfin/preference/preference_constants.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/screens/home/seerr_row_loader.dart';
import 'package:server_core/server_core.dart';

class _Repo extends Mock implements SeerrRepository {}

class _Client extends Mock implements MediaServerClient {}

class _Rows extends Mock implements RowDataSource {}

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
  CategoryCatalog catalog({Future<CategoryTaste> Function()? taste}) =>
      CategoryCatalog(
        category: disney,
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
