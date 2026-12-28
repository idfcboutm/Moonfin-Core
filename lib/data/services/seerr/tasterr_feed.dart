import '../../../auth/services/tasterr_session.dart';
import '../../../preference/preference_constants.dart';
import 'seerr_api_models.dart';

String tasterrLanguage(String code, String? region) {
    final country =
        region ??
        const {
          'en': 'US',
          'ja': 'JP',
          'ko': 'KR',
          'zh': 'CN',
          'pt': 'BR',
          'uk': 'UA',
          'cs': 'CZ',
          'sv': 'SE',
          'da': 'DK',
          'nb': 'NO',
        }[code] ??
        code.toUpperCase();
    return '$code-$country';
}

typedef TasterrRail = ({String? source, List<SeerrDiscoverItem> items});
typedef _Key = ({String media, int id});

const _types = {
  'recommended-for-you': SeerrRowType.tasterrRecommended,
  'unexpected-picks': SeerrRowType.tasterrUnexpected,
  'top-rated-movie': SeerrRowType.tasterrMovies,
  'top-rated-tv': SeerrRowType.tasterrTv,
};

const _status = {
  'pending': SeerrMediaStatus.pending,
  'processing': SeerrMediaStatus.processing,
  'partial': SeerrMediaStatus.partiallyAvailable,
  'available': SeerrMediaStatus.available,
  'not_requested': SeerrMediaStatus.unknown,
};

String? _text(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

String? _art(Object? value) {
  final path = _text(value);
  return path != null &&
          RegExp(r'^/[a-zA-Z0-9_-]+\.[a-zA-Z0-9]+$').hasMatch(path)
      ? path
      : null;
}

Future<Map<SeerrRowType, TasterrRail>> loadTasterrFeed(
  TasterrSession session,
  Iterable<SeerrRowType> enabled,
  String language,
  int limit, {
  bool combined = false,
}) async {
  final generation = session.generation;
  final feeds = await Future.wait([
    for (final top
        in enabled
            .where((t) => t.isTasterr)
            .map(
              (t) =>
                  t == SeerrRowType.tasterrMovies ||
                  t == SeerrRowType.tasterrTv,
            )
            .toSet())
      session.readFeed(topRated: top, language: language),
  ]);
  if (generation != session.generation) return {};
  final sources = <SeerrRowType, String?>{};
  final rows = <SeerrRowType, Map<_Key, Map>>{};
  for (final feed in feeds) {
    final rails = feed?['rails'];
    if (rails is! List) continue;
    for (final rail in rails.whereType<Map>()) {
      var type = _types[rail['id']];
      String? source;
      // Tasterr chooses one of two seed kinds for its single more-like rail.
      if (rail['id'] == 'more-like') {
        final title = _text(rail['title']) ?? '';
        for (final entry in const {
          'Because You Watched ': SeerrRowType.tasterrWatched,
          'More Like ': SeerrRowType.tasterrSimilar,
        }.entries) {
          if (!title.startsWith(entry.key)) continue;
          source = _text(title.substring(entry.key.length));
          if (source != null) type = entry.value;
        }
      }
      final items = rail['items'];
      if (type == null || !enabled.contains(type) || items is! List) continue;
      sources[type] = source;
      final cards = rows[type] = {};
      for (final item in items.whereType<Map>()) {
        final id = item['id'];
        final media = item['media_type'];
        if (id is! int ||
            id <= 0 ||
            media is! String ||
            (media != 'movie' && media != 'tv') ||
            _text(item['title']) == null) {
          continue;
        }
        cards[(media: media, id: id)] = item;
        if (cards.length >= limit) break;
      }
    }
  }
  final keys = rows.values.expand((row) => row.keys).toSet().toList();
  final badges = <String, dynamic>{};
  for (var i = 0; i < keys.length; i += 100) {
    final batch = await session.availability([
      for (final key in keys.skip(i).take(100))
        {'media_type': key.media, 'id': key.id},
    ]);
    if (generation != session.generation) return {};
    if (batch != null) badges.addAll(batch);
  }
  final result = <SeerrRowType, TasterrRail>{};
  for (final row in rows.entries) {
    final items = <SeerrDiscoverItem>[];
    for (final entry in row.value.entries) {
      final (:media, :id) = entry.key;
      final badge = badges['$media:$id'];
      if (badge is! Map ||
          badge['known'] != true ||
          badge['blocklisted'] == true) {
        continue;
      }
      final raw = entry.value;
      final tv = media == 'tv';
      final year = raw['year'] is int ? raw['year'].toString() : null;
      final vote = raw['vote_average'];
      items.add(
        SeerrDiscoverItem(
          id: id,
          mediaType: media,
          title: tv ? null : _text(raw['title']),
          name: tv ? _text(raw['title']) : null,
          overview: _text(raw['overview']),
          posterPath: _art(raw['poster_path']),
          backdropPath: _art(raw['backdrop_path']),
          releaseDate: tv ? null : year,
          firstAirDate: tv ? year : null,
          voteAverage: vote is num ? vote.toDouble() : null,
          adult: raw['adult'] == true,
          mediaInfo: SeerrMediaInfo(
            tmdbId: id,
            status: _status[combined
                ? badge['regular_status'] ?? badge['status']
                : badge['status']],
            status4k: combined ? _status[badge['four_k_status']] : null,
          ),
        ),
      );
    }
    if (items.isNotEmpty) {
      result[row.key] = (source: sources[row.key], items: items);
    }
  }
  return result;
}
