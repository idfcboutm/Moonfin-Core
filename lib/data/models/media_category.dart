import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../preference/home_rows.dart';
import 'category_brand.dart';
import '../services/seerr/seerr_api_models.dart';
import '../services/seerr/seerr_discover_sliders.dart';

enum CategoryKind {
  studio,
  network,
  provider,
  genre,
  keyword,
  libraryGenre,
  libraryStudio,
}

/// Library ids and TMDB ids occupy different namespaces. A TV genre is never
/// widened into a movie query, even when both genres share the same name.
class MediaCategory {
  const MediaCategory._(
    this.kind,
    this.id,
    this.name,
    this.mediaType, {
    this.parentId,
    this.serverId,
    this.logo,
    this.brand,
    this.providerName,
  });

  final CategoryKind kind;
  final String id;
  final String name;
  final String mediaType;
  final String? parentId;
  final String? serverId;
  final String? logo;
  final CategoryBrand? brand;
  final String? providerName;
  String get heading => providerName == null ? name : '$providerName · $name';
  List<CategoryBrand> get brands =>
      kind == CategoryKind.provider && brand == null
      ? CategoryBrand.forProvider(id)
      : const [];

  MediaCategory forBrand(CategoryBrand value) {
    if (!brands.contains(value)) throw ArgumentError.value(value);
    return MediaCategory._(
      kind,
      id,
      value.label,
      mediaType,
      brand: value,
      providerName: name,
    );
  }

  MediaCategory withBrandMedia(String type) => MediaCategory._(
    kind,
    id,
    name,
    type,
    brand: brand,
    providerName: providerName,
  );

  // The same layout follows a brand when opened directly on either medium.
  String get layoutKey => brand == null ? key : withBrandMedia('movie').key;

  bool get local =>
      kind == CategoryKind.libraryGenre || kind == CategoryKind.libraryStudio;
  bool get tv => mediaType == 'tv';
  String get key => sha256
      .convert(
        utf8.encode(
          jsonEncode([
            kind.name,
            mediaType,
            id,
            parentId,
            serverId,
            ?brand?.name,
          ]),
        ),
      )
      .toString();

  factory MediaCategory.library({
    required String name,
    String? genreId,
    String? includeType,
    String? parentId,
    String? serverId,
  }) => MediaCategory._(
    genreId == null ? CategoryKind.libraryStudio : CategoryKind.libraryGenre,
    genreId ?? name,
    name,
    switch (includeType) {
      'Movie' => 'movie',
      'Series' => 'tv',
      _ => 'both',
    },
    parentId: parentId,
    serverId: serverId,
  );

  static MediaCategory? seerr(Map<String, String> params, {String? logo}) {
    final kind = CategoryKind.values.asNameMap()[params['filterType']];
    final type = params['mediaType'];
    final id = int.tryParse(params['filterId'] ?? '');
    final name = params['filterName']?.trim();
    if (kind == null ||
        id == null ||
        id <= 0 ||
        name == null ||
        name.isEmpty ||
        (type != 'movie' && type != 'tv') ||
        kind == CategoryKind.libraryGenre ||
        kind == CategoryKind.libraryStudio ||
        (kind == CategoryKind.studio && type != 'movie') ||
        (kind == CategoryKind.network && type != 'tv')) {
      return null;
    }
    return MediaCategory._(kind, '$id', name, type!, logo: logo);
  }

  static MediaCategory? slider(SeerrDiscoverSlider slider) {
    final query = slider.query;
    if (!slider.isSupported || query == null) return null;
    final type = switch (slider.type) {
      SeerrSliderType.movieStreaming ||
      SeerrSliderType.tvStreaming => 'provider',
      SeerrSliderType.movieKeyword || SeerrSliderType.tvKeyword => 'keyword',
      SeerrSliderType.movieGenre || SeerrSliderType.tvGenre => 'genre',
      SeerrSliderType.studio => 'studio',
      SeerrSliderType.network => 'network',
      _ => null,
    };
    if (type == null) return null;
    // Compound filters and open text searches have no unique category.
    final id = type == 'provider'
        ? slider.data.split(',').skip(1).join(',')
        : slider.data;
    return seerr({
      'filterType': type,
      'filterId': id,
      'filterName': slider.title,
      'mediaType': query.path.startsWith('discover/tv') ? 'tv' : 'movie',
    });
  }

  SeerrSliderQuery query(
    CategoryRail rail,
    DateTime now, {
    String? region,
    int? extraGenre,
    int? companyId,
  }) {
    final date = tv ? 'firstAirDate' : 'primaryReleaseDate';
    String iso(DateTime d) => d.toIso8601String().substring(0, 10);
    final today = DateTime.utc(now.year, now.month, now.day);
    final params = <String, String>{
      switch (kind) {
        CategoryKind.genre => 'genre',
        CategoryKind.keyword => 'keywords',
        CategoryKind.studio => 'studio',
        CategoryKind.network => 'network',
        CategoryKind.provider => 'watchProviders',
        _ => throw StateError('Library category cannot query Seerr'),
      }: id,
      'sortBy': 'popularity.desc',
    };
    if (kind == CategoryKind.provider) {
      if (region == null || !RegExp(r'^[A-Z]{2}$').hasMatch(region)) {
        throw StateError('Missing streaming region');
      }
      params['watchRegion'] = region;
      if (brand case final rule?) {
        final filter = tv ? rule.network : rule.studio ?? companyId;
        if (!rule.supports(tv) || filter == null || filter <= 0) {
          throw StateError('Missing brand filter');
        }
        params[tv ? 'network' : 'studio'] = '$filter';
      }
    }
    if (extraGenre != null) {
      params['genre'] = kind == CategoryKind.genre
          ? '$id,$extraGenre'
          : '$extraGenre';
    }
    switch (rail) {
      case CategoryRail.rated:
        params.addAll({
          'sortBy': 'vote_average.desc',
          'voteCountGte': '50',
          'voteAverageGte': '7',
        });
      case CategoryRail.recent:
        params['sortBy'] = tv
            ? 'first_air_date.desc'
            : 'primary_release_date.desc';
        params['${date}Lte'] = iso(today);
      case CategoryRail.upcoming:
        params['sortBy'] = tv
            ? 'first_air_date.asc'
            : 'primary_release_date.asc';
        params['${date}Gte'] = iso(today.add(const Duration(days: 1)));
      case CategoryRail.classics:
        params['${date}Lte'] = '${today.year - 25}-12-31';
        params['voteCountGte'] = '50';
      default:
        break;
    }
    return SeerrSliderQuery(tv ? 'discover/tv' : 'discover/movies', params);
  }

  bool accepts(SeerrDiscoverItem item, {int? extraGenre}) =>
      item.mediaType == mediaType &&
      item.id > 0 &&
      (!tv || (brand?.series?.contains(item.id) ?? true)) &&
      (item.mediaInfo?.tmdbId ?? item.id) == item.id &&
      !item.isBlacklisted &&
      item.mediaInfo?.status4k != SeerrMediaStatus.blocklisted &&
      (kind != CategoryKind.genre ||
          item.genreIds.isEmpty ||
          item.genreIds.contains(int.parse(id))) &&
      (extraGenre == null || item.genreIds.contains(extraGenre));
}
