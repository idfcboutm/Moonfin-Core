import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moonfin/auth/services/tasterr_session.dart';
import 'package:moonfin/data/services/seerr/seerr_api_models.dart';
import 'package:moonfin/data/services/seerr/tasterr_feed.dart';
import 'package:moonfin/preference/preference_constants.dart';

void main() {
  const server = 'https://jellyfin.example';
  const all = SeerrRowType.values;
  late TasterrSession session;
  late Future<http.Response> Function(http.Request) reply;
  late List<http.Request> reads;
  http.Response feed(String id, {String? title}) => http.Response.bytes(
    utf8.encode(
      jsonEncode({
        'rails': [
          {
            'id': id,
            'title': title,
            'items': [
              {
                'id': 42,
                'media_type': 'movie',
                'title': 'Löwe',
                'poster_path': '/newPoster.jpg',
                'backdrop_path': '//wrong.example/path.jpg',
                'vote_average': 8,
                'year': 1994,
              },
              {'id': 42, 'media_type': 'tv', 'title': 'Serie', 'adult': true},
              {'id': 13, 'media_type': 'movie', 'title': 'Blocked'},
              {'id': 0, 'media_type': 'tv', 'title': 'Invalid'},
              {'id': 55, 'media_type': 'person', 'title': 'Person'},
              null,
            ],
          },
        ],
      }),
    ),
    200,
  );

  setUp(() async {
    reads = [];
    session = TasterrSession(
      endpoint: 'https://taste.example',
      jellyfin: server,
      clientFactory: () => MockClient((req) async {
        if (req.url.path.endsWith('/session')) {
          final id = jsonDecode(req.body)['user_id'];
          return http.Response(
            '',
            200,
            headers: {'set-cookie': 'tasterr_session=$id; Secure'},
          );
        }
        if (req.url.path.endsWith('/logout')) return http.Response('', 204);
        reads.add(req);
        if (req.url.path.endsWith('/availability')) {
          return http.Response(
            jsonEncode({
              'movie:42': {
                'known': true,
                'status': 'available',
                'regular_status': 'pending',
                'four_k_status': 'available',
              },
              'tv:42': {'known': true, 'status': 'pending'},
              'movie:13': {'known': true, 'blocklisted': true},
            }),
            200,
          );
        }
        return reply(req);
      }),
    );
    await session.signIn(server, 'A', 'token');
  });

  test(
    'localized feeds share one typed availability batch and cached reads',
    () async {
      reply = (req) async => req.url.path.endsWith('/home')
          ? feed('recommended-for-you')
          : feed('top-rated-tv');
      final rows = await loadTasterrFeed(session, all, 'de-DE', 25);
      expect(reads.length, 3);
      expect(reads.first.url.queryParameters['catalog_language'], 'de-DE');
      expect(
        reads.every(
          (r) =>
              r.headers['Cookie'] == 'tasterr_session=A' &&
              !r.followRedirects &&
              !r.headers.containsKey('Authorization'),
        ),
        isTrue,
      );
      expect(jsonDecode(reads.last.body)['items'], hasLength(3));
      final items = rows[SeerrRowType.tasterrRecommended]!.items;
      expect(items, hasLength(2));
      expect(items.first.displayTitle, 'Löwe');
      expect(items.first.isAvailable, isTrue);
      expect(items.first.posterPath, '/newPoster.jpg');
      expect(items.first.backdropPath, isNull);
      expect(items.last.mediaType, 'tv');
      expect(items.last.isNsfw, isTrue);
      expect(rows.containsKey(SeerrRowType.tasterrTv), isTrue);
      final home = await loadTasterrFeed(session, all, 'de-DE', 25, combined: true);
      final info = home[SeerrRowType.tasterrRecommended]!.items.first.mediaInfo!;
      expect(info.status, SeerrMediaStatus.pending);
      expect(info.status4k, SeerrMediaStatus.available);
      expect(reads.where((r) => r.method == 'GET'), hasLength(2));
      expect(reads.where((r) => r.method == 'POST'), hasLength(1));
    },
  );

  for (final (prefix, type) in [
    ('Because You Watched', SeerrRowType.tasterrWatched),
    ('More Like', SeerrRowType.tasterrSimilar),
  ]) {
    test('resolves $prefix separately and skips disabled feeds', () async {
      reply = (_) async => feed('more-like', title: '$prefix Film A');
      final rows = await loadTasterrFeed(session, [type], 'de-DE', 1);
      expect(rows.values.single.source, 'Film A');
      expect(rows.values.single.items, hasLength(1));
      expect(reads.length, 2);
    });
  }

  test(
    'stale profile cannot populate a new session or trigger badge calls',
    () async {
      final pending = Completer<http.Response>();
      final sent = Completer<void>();
      reply = (_) {
        sent.complete();
        return pending.future;
      };
      const types = [SeerrRowType.tasterrRecommended];
      final first = loadTasterrFeed(session, types, 'de-DE', 25);
      await sent.future;
      await session.signIn(server, 'B', 'other');
      pending.complete(feed('recommended-for-you'));
      expect(await first, isEmpty);
      expect(reads, hasLength(1));
      reply = (_) async => feed('recommended-for-you');
      expect(await loadTasterrFeed(session, types, 'de-DE', 25), isNotEmpty);
      expect(reads.last.headers['Cookie'], 'tasterr_session=B');
    },
  );

  test(
    'splits large feeds at 100 and omits titles lacking availability',
    () async {
      reply = (req) async {
        final home = req.url.path.endsWith('/home');
        return http.Response(
          jsonEncode({
            'rails': [
              {
                'id': home ? 'recommended-for-you' : 'top-rated-movie',
                'items': List.generate(
                  75,
                  (i) => {
                    'id': i + (home ? 1 : 76),
                    'media_type': 'movie',
                    'title': 'Film $i',
                  },
                ),
              },
            ],
          }),
          200,
        );
      };
      final rows = await loadTasterrFeed(session, all, 'de-DE', 75);
      expect(
        reads
            .where((r) => r.method == 'POST')
            .map((r) => (jsonDecode(r.body)['items'] as List).length),
        [100, 50],
      );
      expect(rows.values.single.items.single.id, 42);
    },
  );

  test(
    'top rated survives failed home and respects the selected locale',
    () async {
      reply = (req) async => req.url.path.endsWith('/home')
          ? http.Response('', 502)
          : feed('top-rated-movie');
      final rows = await loadTasterrFeed(session, all, 'de-DE', 25);
      expect(rows.keys.single, SeerrRowType.tasterrMovies);
      await loadTasterrFeed(session, [SeerrRowType.tasterrMovies], 'en-US', 25);
      expect(reads.where((r) => r.url.path.endsWith('/rails')), hasLength(2));
    },
  );

  test('offline and malformed responses leave no rows and can retry', () async {
    reply = (_) async => http.Response('', 503);
    expect(await loadTasterrFeed(session, all, 'de-DE', 25), isEmpty);
    reply = (_) async => http.Response('invalid', 200);
    expect(await loadTasterrFeed(session, all, 'de-DE', 25), isEmpty);
    reply = (_) async => feed('unexpected-picks');
    expect(await loadTasterrFeed(session, all, 'de-DE', 25), isNotEmpty);
    session.clear();
    expect(await loadTasterrFeed(session, all, 'de-DE', 25), isEmpty);
  });
}
