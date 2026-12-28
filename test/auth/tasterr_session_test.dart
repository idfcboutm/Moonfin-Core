import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moonfin/auth/services/tasterr_session.dart';

void main() {
  const server = 'https://jellyfin.example';
  const endpoint = 'https://taste.example';
  final calls = <http.Request>[];
  late Future<http.Response> Function(http.Request) respond;
  TasterrSession session([String url = endpoint]) => TasterrSession(
    endpoint: url,
    jellyfin: server,
    clientFactory: () => MockClient((req) async {
      calls.add(req);
      if (req.url.path.endsWith('/logout')) return http.Response('', 204);
      return respond(req);
    }),
  );
  http.Response ok(String id) => http.Response(
    '{}',
    200,
    headers: {'set-cookie': 'tasterr_session=$id; HttpOnly; Secure; Path=/'},
  );
  setUp(() {
    calls.clear();
    respond = (_) async => ok('profileA');
  });

  test(
    'only the configured Jellyfin server can use the HTTPS exchange',
    () async {
      await session().signIn('$server.other', 'A', 'secret');
      await session('http://taste.example').signIn(server, 'A', 'secret');
      await session('').signIn(server, 'A', 'secret');
      expect(calls, isEmpty);
      final service = session();
      await service.signIn('$server/', 'A', 'secret');
      final login = calls.single;
      expect(login.url.toString(), '$endpoint/api/v1/auth/jellyfin/session');
      expect(login.followRedirects, isFalse);
      expect(login.headers['Authorization'], 'Bearer secret');
      expect(jsonDecode(login.body), {'user_id': 'A'});
      expect(service.status.value, TasterrStatus.connected);
      service.clear();
      await Future<void>.delayed(Duration.zero);
      expect(calls.last.headers['Cookie'], 'tasterr_session=profileA');
      expect(calls.last.headers['Authorization'], isNull);
      expect(service.status.value, TasterrStatus.inactive);
    },
  );

  test('late login from A is revoked without replacing B', () async {
    final pending = Completer<http.Response>();
    respond = (req) async =>
        req.body.contains('"A"') ? pending.future : ok('B');
    final service = session();
    final first = service.signIn(server, 'A', 'first');
    await service.signIn(server, 'B', 'second');
    pending.complete(ok('A'));
    await first;
    await Future<void>.delayed(Duration.zero);
    expect(calls.last.headers['Cookie'], 'tasterr_session=A');
    expect(service.status.value, TasterrStatus.connected);
    service.clear();
    await Future<void>.delayed(Duration.zero);
    expect(calls.last.headers['Cookie'], 'tasterr_session=B');
  });

  test('diagnostics omit secrets and reset on successful retry', () async {
    final service = session();
    respond = (_) async => http.Response('secret', 200);
    await service.signIn(server, 'A', 'secret');
    expect(service.failure, 'HTTP 200 · No session cookie');
    respond = (_) async => throw TimeoutException('secret');
    await service.signIn(server, 'A', 'secret');
    expect(service.failure, 'Timeout (15 s)');
    respond = (_) async => ok('A');
    await service.signIn(server, 'A', 'secret');
    expect(service.failure, isNull);
  });

  test('failed switch cannot reuse the previous profile', () async {
    final service = session();
    await service.signIn(server, 'A', 'first');
    respond = (_) async => http.Response('', 401);
    await service.signIn(server, 'B', 'second');
    expect(service.status.value, TasterrStatus.unavailable);
    expect(service.failure, 'HTTP 401');
    expect(calls.last.headers['Cookie'], isNull);
    expect(calls.where((r) => r.url.path.endsWith('/logout')), hasLength(1));
  });
}
