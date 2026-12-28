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

  void clear() {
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
