import 'dart:async';

import 'package:server_core/server_core.dart';

import '../../preference/home_rows.dart';
import '../../preference/preference_constants.dart';
import '../../ui/screens/home/seerr_row_loader.dart';
import '../models/aggregated_item.dart';
import '../models/category_brand.dart';
import '../models/media_category.dart';
import '../repositories/seerr_repository.dart';
import '../utils/blocked_ratings.dart';
import '../utils/bounded_concurrency.dart';
import 'row_data_source.dart';
import 'seerr/seerr_api_models.dart';
import 'seerr/seerr_discover_sliders.dart';
import 'seerr/tasterr_feed.dart';

typedef CategoryPage = ({List<AggregatedItem> items, bool more});
typedef CategoryTaste = Map<SeerrRowType, TasterrRail>;
const emptyCategoryPage = (items: <AggregatedItem>[], more: false);

String categoryItemKey(AggregatedItem item) =>
    '${item.type}:${item.tmdbId ?? item.rawData['DiscoveryId'] ?? item.id}';

/// Per-route cache. Discovery pages are shared by status, progress and
/// recommendation rows. No history or results are saved to preferences.
class CategoryCatalog {
  CategoryCatalog({
    required this.category,
    required this.client,
    required this.library,
    required this.loader,
    required this.blockNsfw,
    required this.active,
    this.seerr,
    this.viewer,
    this.taste,
    CategoryCatalog? preview,
    DateTime? now,
  }) : today = now ?? DateTime.now() {
    // Share only raw requests across a pushed page. The caller still owns
    // its cursor, permissions, decoration and lifetime.
    if (preview != null &&
        preview.current &&
        preview.category.key == category.key &&
        identical(preview.client, client) &&
        identical(preview.seerr, seerr)) {
      _parent = preview._parent ?? preview;
      _company = preview._company;
      _collection = preview._collection;
    }
  }

  final MediaCategory category;
  final MediaServerClient client;
  final RowDataSource library;
  final SeerrRowLoader loader;
  final SeerrRepository? seerr;
  final Future<SeerrUser>? viewer;
  final bool blockNsfw;
  final bool Function() active;
  final Future<CategoryTaste> Function()? taste;
  final DateTime today;
  final _pages = <(CategoryRail, int), Future<CategoryPage>>{};
  final _genres = <int, int>{};
  final _matches = <int, Future<SeerrDiscoverItem?>>{};
  Future<CategoryTaste>? _feed;
  Future<String>? _region;
  Future<SeerrStudio?>? _company;
  String? _companyLogo;
  String? get companyLogo => _companyLogo;
  Future<Set<int>>? _collection;
  final _brands = <CategoryBrand, CategoryCatalog>{};
  final _responses = <(String, int), Future<SeerrDiscoverPage>>{};

  // Provider previews share the same region and raw discovery pages, even
  // when multiple franchises narrow the same network locally. Membership,
  // related genres and resolved pages always remain private to each brand.
  CategoryCatalog forBrand(CategoryBrand brand) =>
      _brands.putIfAbsent(brand, () {
        final child = CategoryCatalog(
          category: category.forBrand(brand),
          client: client,
          library: library,
          loader: loader,
          blockNsfw: blockNsfw,
          active: () => current,
          seerr: seerr,
          viewer: viewer,
          taste: taste,
          now: today,
        );
        child._parent = this;
        return child;
      });

  CategoryCatalog? _parent;
  Future<String> _streamingRegion() =>
      _parent?._streamingRegion() ??
      (_region ??= seerr!.streamingRegion(viewer: viewer));

  Future<int?> _studio() async {
    final brand = category.brand;
    if (category.tv || brand == null) return null;
    if (brand.company case final name?) {
      final match = await (_company ??= seerr!.exactCompany(name));
      final logo = match?.logoPath;
      if (logo != null &&
          RegExp(r'^/[a-zA-Z0-9_-]+[.](png|jpg|webp)$').hasMatch(logo)) {
        _companyLogo = logo;
      }
      return match?.id;
    }
    return brand.studio;
  }

  Future<Set<int>> _parts(int id) async {
    final collection = await seerr!.getCollectionDetails(id);
    if (collection.id != id) return const {};
    return {
      for (final movie in collection.parts)
        if (movie.mediaType == 'movie' && movie.id > 0) movie.id,
      // Rogue One is a separate film outside the numbered saga.
      if (id == 10) 330459,
    };
  }

  // Coalesce in-flight requests. Keep successful pages only so a retry
  // after a transient server error actually reaches the server.
  Future<T> _cachedPage<K, T>(
    Map<K, Future<T>> cache,
    K key,
    Future<T> Function() fetch,
  ) {
    final existing = cache[key];
    if (existing != null) return existing;
    if (cache.length >= 16) cache.remove(cache.keys.first);
    late final Future<T> request;
    request = fetch().onError((Object error, StackTrace stack) {
      if (identical(cache[key], request)) cache.remove(key);
      Error.throwWithStackTrace(error, stack);
    });
    return cache[key] = request;
  }

  Future<SeerrDiscoverPage> _response(SeerrSliderQuery query, int page) {
    final cache = (_parent ?? this)._responses;
    return _cachedPage(cache, (
      query.params.toString(),
      page,
    ), () => seerr!.discoverCategory(query, page: page));
  }

  Future<Map<String, AggregatedItem>>? _progress;
  Future<SeerrGenre?>? _related;
  String? relatedName;
  String? seed;
  bool _closed = false;
  void close() => _closed = true;
  bool get current => !_closed && active();

  static const _localRows = {
    CategoryRail.resume,
    CategoryRail.library,
    CategoryRail.recent,
    CategoryRail.added,
    CategoryRail.rated,
    CategoryRail.favorites,
    CategoryRail.unseen,
  };
  static const _personal = {CategoryRail.recommended, CategoryRail.similar};
  static const _fields =
      'ProviderIds,Overview,Genres,UserData,DateCreated,PremiereDate,OfficialRating,SeriesId,SeriesName,ParentBackdropItemId,ParentBackdropImageTags';

  bool supports(CategoryRail rail) {
    if (category.brand?.supports(category.tv) == false) return false;
    if (_personal.contains(rail)) return taste != null;
    if (category.local) return _localRows.contains(rail);
    if (seerr == null) return false;
    if (rail == CategoryRail.resume ||
        rail == CategoryRail.favorites ||
        rail == CategoryRail.unseen ||
        rail == CategoryRail.added) {
      return client.serverType == ServerType.jellyfin;
    }
    return true;
  }

  /// Page numbers are one-based, independent of Jellyfin's item offsets.
  Future<CategoryPage> page(CategoryRail rail, int number) async {
    if (!current ||
        !supports(rail) ||
        number < 1 ||
        (!category.local && number > 500)) {
      return emptyCategoryPage;
    }
    if (_personal.contains(rail)) return _recommendations(rail);
    if (category.local) return _cachedLocal(rail, number);
    if (rail == CategoryRail.watchlist) {
      final result = await seerr!.getWatchlist(page: number);
      final verified = await _verified(result.results);
      return (items: verified, more: number < result.totalPages);
    }
    if (rail == CategoryRail.added) return _added(number);

    final source = switch (rail) {
      CategoryRail.resume ||
      CategoryRail.favorites ||
      CategoryRail.library ||
      CategoryRail.unseen ||
      CategoryRail.requested => CategoryRail.popular,
      _ => rail,
    };
    final batch = await _discover(source, number);
    final items = batch.items;
    final more = batch.more;
    switch (rail) {
      case CategoryRail.library:
        return (
          items: items
              .where(
                (i) =>
                    i.serverId != 'seerr' || i.rawData['ProviderIds'] != null,
              )
              .toList(),
          more: more,
        );
      case CategoryRail.requested:
        return (
          items: items
              .where(
                (i) =>
                    i.seerrStatus == SeerrMediaStatus.pending ||
                    i.seerrStatus == SeerrMediaStatus.processing,
              )
              .toList(),
          more: more,
        );
      case CategoryRail.favorites:
        return (items: items.where((i) => i.isFavorite).toList(), more: more);
      case CategoryRail.unseen:
        return (
          items: items
              .where(
                (i) =>
                    i.serverId != 'seerr' &&
                    i.rawData['UserData']?['Played'] == false &&
                    (i.playbackPositionTicks ?? 0) <= 0,
              )
              .toList(),
          more: more,
        );
      case CategoryRail.resume:
        return (items: await _resuming(items), more: more);
      default:
        return batch;
    }
  }

  Future<CategoryPage> _discover(CategoryRail rail, int number) {
    return _cachedPage(_pages, (rail, number), () => _fetch(rail, number));
  }

  Future<CategoryPage> _fetch(CategoryRail rail, int number) async {
    final region = category.kind == CategoryKind.provider
        ? await _streamingRegion()
        : null;
    int? extra;
    if (rail == CategoryRail.relatedGenre) {
      final match = await (_related ??= _relatedGenre());
      if (match == null) return emptyCategoryPage;
      extra = match.id;
      relatedName = match.name;
    }
    if (!current) return emptyCategoryPage;
    final studio = await _studio();
    if (!current ||
        (!category.tv && category.brand != null && studio == null)) {
      return emptyCategoryPage;
    }
    final collection = category.tv ? null : category.brand?.collection;
    final parts = collection == null
        ? null
        : await (_collection ??= _parts(collection));
    if (!current || (parts?.isEmpty ?? false)) return emptyCategoryPage;
    final query = category.query(
      rail,
      today,
      region: region,
      companyId: studio,
      extraGenre: extra,
    );
    final result = await _response(query, number);
    if (!current) return emptyCategoryPage;
    final items = result.results
        .where(
          (i) =>
              category.accepts(i, extraGenre: extra) &&
              (parts == null || parts.contains(i.id)) &&
              _fitsRail(rail, i) &&
              i.displayTitle.trim().isNotEmpty &&
              !(blockNsfw && i.isNsfw),
        )
        .toList();
    if (rail == CategoryRail.popular && number == 1) {
      for (final item in items) {
        for (final genre in item.genreIds.toSet()) {
          _genres[genre] = (_genres[genre] ?? 0) + 1;
        }
      }
    }
    return (
      items: await resolveCards(items),
      more:
          result.results.isNotEmpty &&
          number < result.totalPages &&
          number < 500,
    );
  }

  // Some older backends omit release dates or ignore individual filters.
  // Keep the generic rows, but never label an undated card as a new release.
  bool _fitsRail(CategoryRail rail, SeerrDiscoverItem item) {
    if (rail == CategoryRail.rated) {
      return (item.voteAverage ?? 0) >= 7 && (item.voteCount ?? 0) >= 50;
    }
    if (rail != CategoryRail.recent &&
        rail != CategoryRail.upcoming &&
        rail != CategoryRail.classics) {
      return true;
    }
    final date = DateTime.tryParse(
      (category.tv ? item.firstAirDate : item.releaseDate) ?? '',
    );
    if (date == null) return false;
    if (rail == CategoryRail.classics) {
      return date.year <= today.year - 25 && (item.voteCount ?? 0) >= 50;
    }
    final future = date.isAfter(DateTime(today.year, today.month, today.day));
    return rail == CategoryRail.upcoming ? future : !future;
  }

  Future<SeerrGenre?> _relatedGenre() async {
    await _discover(CategoryRail.popular, 1);
    if (!current || _genres.isEmpty) return null;
    final genres = category.tv
        ? await seerr!.getGenreSliderTv()
        : await seerr!.getGenreSliderMovies();
    final candidates =
        genres
            .where(
              (g) =>
                  (category.kind != CategoryKind.genre ||
                      '${g.id}' != category.id) &&
                  (_genres[g.id] ?? 0) >= 2 &&
                  g.name.isNotEmpty,
            )
            .toList()
          ..sort((a, b) => _genres[b.id]!.compareTo(_genres[a.id]!));
    return candidates.firstOrNull;
  }

  Future<List<AggregatedItem>> resolveCards(
    List<SeerrDiscoverItem> items,
  ) async {
    final cards = loader.categoryItems(items, blockNsfw: blockNsfw);
    if (!current) return [];
    if (client.serverType == ServerType.jellyfin &&
        cards.any((i) => i.tmdbId != null)) {
      try {
        return withoutUnratedOrBlockedItems(
          await library.withLibraryCopies(
            client.baseUrl,
            cards,
            discovery: true,
          ),
        );
      } catch (_) {
        // Preserve the typed Seerr route when the library is offline.
      }
    }
    return withoutUnratedOrBlockedItems(cards);
  }

  Future<CategoryPage> _cachedLocal(CategoryRail rail, int page) {
    return _cachedPage(_pages, (rail, page), () => _local(rail, page));
  }

  Future<CategoryPage> _local(CategoryRail rail, int page) async {
    const limit = 24;
    final result = await client.itemsApi.getItems(
      parentId: category.parentId,
      genreIds: category.kind == CategoryKind.libraryGenre
          ? [category.id]
          : null,
      studios: category.kind == CategoryKind.libraryStudio
          ? [category.name]
          : null,
      includeItemTypes: [
        if (category.mediaType != 'tv') 'Movie',
        if (category.mediaType != 'movie') 'Series',
      ],
      collapseBoxSetItems: false,
      recursive: true,
      isFavorite: rail == CategoryRail.favorites ? true : null,
      filters: rail == CategoryRail.unseen ? ['IsUnplayed'] : null,
      sortBy: switch (rail) {
        CategoryRail.recent => 'PremiereDate',
        CategoryRail.added => 'DateCreated',
        CategoryRail.rated => 'CommunityRating',
        CategoryRail.resume => 'DatePlayed',
        _ => 'SortName',
      },
      sortOrder:
          {
            CategoryRail.library,
            CategoryRail.favorites,
            CategoryRail.unseen,
          }.contains(rail)
          ? 'Ascending'
          : 'Descending',
      fields: _fields,
      startIndex: (page - 1) * limit,
      limit: limit,
      enableUserData: true,
      enableTotalRecordCount: true,
    );
    final raw = result['Items'] as List? ?? const [];
    var cards = _libraryCards(raw);
    if (rail == CategoryRail.resume) cards = await _resuming(cards);
    if (rail == CategoryRail.rated) {
      cards = cards.where((i) => (i.communityRating ?? 0) >= 7).toList();
    }
    if (rail == CategoryRail.recent) {
      cards = cards.where((i) {
        final date = DateTime.tryParse(
          i.rawData['PremiereDate'] as String? ?? '',
        );
        return date != null && !date.isAfter(today);
      }).toList();
    }
    if (rail == CategoryRail.unseen) {
      cards = cards
          .where((i) => !i.isPlayed && (i.playbackPositionTicks ?? 0) <= 0)
          .toList();
    }
    final total = result['TotalRecordCount'] as int?;
    return (
      items: cards,
      more:
          raw.isNotEmpty &&
          (total == null ? raw.length == limit : page * limit < total),
    );
  }

  List<AggregatedItem> _libraryCards(List raw) => withoutBlockedItems([
    for (final entry in raw.whereType<Map<String, dynamic>>())
      if (entry['Id'] is String &&
          (entry['Id'] as String).isNotEmpty &&
          entry['Name'] is String &&
          (entry['Name'] as String).trim().isNotEmpty)
        AggregatedItem(
          id: entry['Id'],
          serverId: client.baseUrl,
          rawData: entry,
        ),
  ]);

  Future<Map<String, AggregatedItem>> _resumeItems() async {
    final data = await client.itemsApi.getResumeItems(
      parentId: category.parentId,
      mediaTypes: 'Video',
      fields: _fields,
      limit: 100,
    );
    return {
      for (final item in _libraryCards(data['Items'] as List? ?? const []))
        (item.rawData['SeriesId'] as String? ?? item.id): item,
    };
  }

  Future<List<AggregatedItem>> _resuming(List<AggregatedItem> cards) async {
    final progress = await (_progress ??= _resumeItems());
    return [
      for (final card in cards)
        if (card.serverId != 'seerr')
          if (progress[card.id] case final item?)
            item
          else if ((card.playbackPositionTicks ?? 0) > 0)
            card,
    ]..sort(
      (a, b) => (b.lastPlayedDate?.millisecondsSinceEpoch ?? 0).compareTo(
        a.lastPlayedDate?.millisecondsSinceEpoch ?? 0,
      ),
    );
  }

  /// Local dates are meaningful only on the active server. Intersect the
  /// actual newest additions with confirmed category membership.
  Future<CategoryPage> _added(int page) async {
    const limit = 50;
    final data = await client.itemsApi.getItems(
      includeItemTypes: [category.tv ? 'Series' : 'Movie'],
      recursive: true,
      collapseBoxSetItems: false,
      enableUserData: true,
      sortBy: 'DateCreated',
      sortOrder: 'Descending',
      fields: _fields,
      startIndex: (page - 1) * limit,
      limit: limit,
      enableTotalRecordCount: true,
    );
    final raw = data['Items'] as List? ?? const [];
    final known = await _known();
    final items = _libraryCards(raw)
        .where((i) => known.containsKey((category.mediaType, i.tmdbId)))
        .toList();
    return (
      items: items,
      more:
          raw.isNotEmpty &&
          page * limit < (data['TotalRecordCount'] as int? ?? 0),
    );
  }

  Future<Map<(String?, String?), AggregatedItem>>? _knownItems;
  Future<Map<(String?, String?), AggregatedItem>> _known() =>
      _knownItems ??= _sample();
  Future<Map<(String?, String?), AggregatedItem>> _sample() async {
    final result = <(String?, String?), AggregatedItem>{};
    for (var n = 1; n <= 3 && current; n++) {
      final batch = category.local
          ? await _cachedLocal(CategoryRail.library, n)
          : await _discover(CategoryRail.popular, n);
      for (final item in batch.items) {
        final id = item.serverId == 'seerr' ? item.id : item.tmdbId;
        if (id != null) {
          result[(item.type == 'Series' ? 'tv' : 'movie', id)] = item;
        }
      }
      if (!batch.more) break;
    }
    return result;
  }

  Future<CategoryPage> _recommendations(CategoryRail rail) async {
    final feed = await (_feed ??= taste!());
    final group = rail == CategoryRail.recommended
        ? feed[SeerrRowType.tasterrRecommended]
        : feed[SeerrRowType.tasterrWatched] ??
              feed[SeerrRowType.tasterrSimilar];
    if (group == null || !current) return emptyCategoryPage;
    if (rail == CategoryRail.similar) seed = group.source;
    return (items: await _verified(group.items), more: false);
  }

  /// Tasterr has no category endpoint. Keep its ranking, but only admit an
  /// exact typed catalog match or a positive ID check on Seerr details.
  Future<List<AggregatedItem>> _verified(
    List<SeerrDiscoverItem> candidates,
  ) async {
    final known = await _known();
    if (!current) return [];
    final wanted = candidates
        .where(
          (i) =>
              i.id > 0 &&
              !i.isBlacklisted &&
              (!blockNsfw || !i.isNsfw) &&
              (category.local || category.accepts(i)),
        )
        .toList();
    final missing = wanted
        .where((i) => !known.containsKey((i.mediaType, '${i.id}')))
        .toList();
    final verified = category.local
        ? <SeerrDiscoverItem>[]
        : (await mapBounded<SeerrDiscoverItem, SeerrDiscoverItem>(
            missing.take(8).toList(),
            2,
            (i) async {
              if (!current ||
                  (_matches.length >= 24 && !_matches.containsKey(i.id))) {
                return null;
              }
              try {
                return await (_matches[i.id] ??= _member(i));
              } catch (_) {
                return null;
              }
            },
          )).nonNulls.toList();
    final extra = {
      for (final item in await resolveCards(verified))
        categoryItemKey(item): item,
    };
    return [
      for (final i in wanted)
        ?(known[(i.mediaType, '${i.id}')] ??
            extra['${i.mediaType == 'tv' ? 'Series' : 'Movie'}:${i.id}']),
    ];
  }

  Future<SeerrDiscoverItem?> _member(SeerrDiscoverItem item) async {
    final id = int.parse(category.id);
    final tv = category.tv ? await seerr!.getTvDetails(item.id) : null;
    final movie = category.tv ? null : await seerr!.getMovieDetails(item.id);
    final info = tv?.mediaInfo ?? movie?.mediaInfo;
    if (!current ||
        (tv?.id ?? movie?.id) != item.id ||
        (info?.tmdbId ?? item.id) != item.id ||
        info?.status == SeerrMediaStatus.blocklisted ||
        info?.status4k == SeerrMediaStatus.blocklisted) {
      return null;
    }
    final region = category.kind == CategoryKind.provider
        ? await _streamingRegion()
        : null;
    final matches = switch (category.kind) {
      CategoryKind.studio => movie!.productionCompanies.any((s) => s.id == id),
      CategoryKind.network => tv!.networks.any((s) => s.id == id),
      CategoryKind.keyword => (tv?.keywords ?? movie!.keywords).any(
        (k) => k.id == id,
      ),
      CategoryKind.genre => (tv?.genres ?? movie!.genres).any(
        (g) => g.id == id,
      ),
      CategoryKind.provider =>
        (tv?.watchProviders ?? movie!.watchProviders).any(
          (r) => r.region == region && r.flatrate.any((p) => p.id == id),
        ),
      _ => false,
    };
    if (!matches) return null;
    if (category.brand case final brand?) {
      if (tv != null) {
        if (!tv.networks.any((n) => n.id == brand.network)) return null;
      } else {
        final studio = await _studio();
        if (studio == null ||
            !movie!.productionCompanies.any((s) => s.id == studio)) {
          return null;
        }
        if (brand.collection case final collection?) {
          final parts = await (_collection ??= _parts(collection));
          if (!parts.contains(item.id)) return null;
        }
      }
    }
    if (!current) return null;
    final title = tv?.name ?? tv?.title ?? movie?.title ?? item.displayTitle;
    if (title.trim().isEmpty) return null;
    final result = SeerrDiscoverItem(
      id: item.id,
      mediaType: item.mediaType,
      title: title,
      releaseDate: movie?.releaseDate ?? item.releaseDate,
      firstAirDate: tv?.firstAirDate ?? item.firstAirDate,
      posterPath: tv?.posterPath ?? movie?.posterPath ?? item.posterPath,
      backdropPath:
          tv?.backdropPath ?? movie?.backdropPath ?? item.backdropPath,
      overview: tv?.overview ?? movie?.overview ?? item.overview,
      voteAverage: tv?.voteAverage ?? movie?.voteAverage ?? item.voteAverage,
      mediaInfo: info ?? item.mediaInfo,
      adult: item.adult,
    );
    return blockNsfw && result.isNsfw ? null : result;
  }
}
