import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

enum TasterrStatus { inactive, connecting, connected, unavailable }

/// One native client session. Never use a shared cookie jar across profiles.
class TasterrSession {
  TasterrSession({
    String endpoint = const String.fromEnvironment('TASTERR_URL'),
    String jellyfin = const String.fromEnvironment('TASTERR_JELLYFIN_URL'),
    http.Client Function()? clientFactory,
  }) : _endpoint = _url(endpoint),
       _jellyfin = _url(jellyfin),
       _clientFactory = clientFactory ?? http.Client.new;

  final Uri? _endpoint;
  final Uri? _jellyfin;
  final http.Client Function() _clientFactory;
  final status = ValueNotifier(TasterrStatus.inactive);
  String? _failure;
  String? get failure => _failure;
  int _generation = 0;
  String? _cookie;

  static Uri? _url(String value) {
    final uri = Uri.tryParse(value.replaceFirst(RegExp(r'/+$'), ''));
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !['https', 'http'].contains(uri.scheme)) {
      return null;
    }
    return uri;
  }

  Future<http.Response> _post(
    String path,
    Map<String, String> headers, [
    String body = '',
  ]) async {
    final client = _clientFactory();
    try {
      final request =
          http.Request('POST', Uri.parse('$_endpoint/api/v1/auth/$path'))
            ..followRedirects = false
            ..headers.addAll(headers)
            ..body = body;
      return await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 15));
    } finally {
      client.close();
    }
  }

  // Only the active session owns these responses. Coalesce concurrent
  // reads, including a refresh during a slow first catalog request.
  final _feeds =
      <String, ({DateTime until, Future<Map<String, dynamic>?> data})>{};
  int get generation => _generation;

  Future<Map<String, dynamic>?> readFeed({
    required bool topRated,
    required String language,
  }) async {
    final cookie = _cookie;
    if (cookie == null) return null;
    final path = topRated ? 'rails' : 'home';
    final key = '$path/$language';
    final now = DateTime.now();
    final cached = _feeds[key];
    if (cached != null && cached.until.isAfter(now)) return cached.data;
    final data = _read(path, cookie, language: language);
    _feeds.removeWhere((_, entry) => !entry.until.isAfter(now));
    _feeds[key] = (until: now.add(const Duration(minutes: 5)), data: data);
    final result = await data;
    if ((result?['rails'] is! List) && identical(_feeds[key]?.data, data)) {
      _feeds.remove(key);
    }
    return result;
  }

  // Switching between Home and Discover often requests the same batch.
  // Cache only successful reads, briefly enough for a new request to appear.
  final _badges =
      <String, ({DateTime until, Future<Map<String, dynamic>?> data})>{};

  Future<Map<String, dynamic>?> availability(
    List<Map<String, Object>> items,
  ) async {
    final cookie = _cookie;
    if (cookie == null || items.isEmpty || items.length > 100) return null;
    final key = jsonEncode({'items': items});
    final now = DateTime.now();
    _badges.removeWhere((_, batch) => !batch.until.isAfter(now));
    final cached = _badges[key];
    if (cached != null) return cached.data;
    if (_badges.length >= 6) _badges.remove(_badges.keys.first);
    final data = _read('availability', cookie, body: key);
    _badges[key] = (until: now.add(const Duration(seconds: 20)), data: data);
    final result = await data;
    if (result == null && identical(_badges[key]?.data, data)) {
      _badges.remove(key);
    }
    return result;
  }

  Future<Map<String, dynamic>?> _read(
    String path,
    String cookie, {
    String? language,
    String? body,
  }) async {
    final generation = _generation;
    final client = _clientFactory();
    try {
      final uri = Uri.parse('$_endpoint/api/v1/$path').replace(
        queryParameters: language == null
            ? null
            : {'catalog_language': language},
      );
      final request = http.Request(body == null ? 'GET' : 'POST', uri)
        ..followRedirects = false
        ..headers['Cookie'] = cookie;
      if (body != null) {
        request.headers['Content-Type'] = 'application/json';
        request.body = body;
      }
      final response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 25));
      if (_generation != generation || response.statusCode != 200) return null;
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      return data is Map<String, dynamic> ? data : null;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  void clear() {
    _badges.clear();
    _feeds.clear();
    _generation++;
    _failure = null;
    final cookie = _cookie;
    _cookie = null;
    status.value = TasterrStatus.inactive;
    if (cookie != null) unawaited(_revoke(cookie));
  }

  Future<void> _revoke(String cookie) async {
    try {
      await _post('logout', {'Cookie': cookie});
    } catch (_) {
      // Local logout is immediate even when the server is unreachable.
    }
  }

  Future<void> signIn(String server, String userId, String token) async {
    clear();
    if (kIsWeb ||
        _endpoint?.scheme != 'https' ||
        _jellyfin == null ||
        _url(server) != _jellyfin ||
        token.isEmpty ||
        userId.isEmpty) {
      return;
    }
    final generation = _generation;
    status.value = TasterrStatus.connecting;
    String reason;
    try {
      final response = await _post('jellyfin/session', {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      }, jsonEncode({'user_id': userId}));
      final cookie = RegExp(
        r'(?:^|,\s*)(tasterr_session=[a-zA-Z0-9_-]+)(?:;|$)',
      ).firstMatch(response.headers['set-cookie'] ?? '')?.group(1);
      if (response.statusCode == 200 && cookie != null) {
        if (generation != _generation) {
          unawaited(_revoke(cookie));
          return;
        }
        _cookie = cookie;
        status.value = TasterrStatus.connected;
        return;
      }
      reason = response.statusCode == 200
          ? 'HTTP 200 · No session cookie'
          : 'HTTP ${response.statusCode}';
    } on TimeoutException {
      reason = 'Timeout (15 s)';
    } on http.ClientException {
      reason = 'HTTP client';
    } catch (_) {
      // Never expose request headers, response bodies or exception messages.
      reason = 'Client';
    }
    if (generation == _generation) {
      _failure = reason;
      status.value = TasterrStatus.unavailable;
    }
  }

  void dispose() {
    clear();
    status.dispose();
  }
}
