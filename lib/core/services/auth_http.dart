import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'network_io.dart' if (dart.library.js_interop) 'network_web.dart';

class AuthHttp extends http.BaseClient {
  AuthHttp(
    this.base, {
    http.Client? client,
    this.probeFactory = http.Client.new,
    this.timeout = const Duration(seconds: 15),
    this.backoff = const Duration(milliseconds: 400),
    this.noNetwork = disconnected,
  }) : _client = client ?? http.Client();

  final Uri base;
  final http.Client _client;
  final http.Client Function() probeFactory;
  final Duration timeout;
  final Duration backoff;
  final Future<bool> Function() noNetwork;
  final offline = ValueNotifier(false);
  int _responses = 0;
  Future<bool>? _checking;

  void _connected() {
    _responses++;
    offline.value = false;
  }

  Future<bool> check() =>
      _checking ??= _probe().whenComplete(() => _checking = null);

  Future<bool> _probe() async {
    final before = _responses;
    final probe = probeFactory();
    try {
      // Even a gateway 401 proves the network path works. Never forward credentials.
      await probe
          .head(base.resolve('/auth/v1/health'))
          .timeout(const Duration(seconds: 3));
      _connected();
    } catch (_) {
      try {
        final down = await noNetwork().timeout(const Duration(seconds: 1));
        if (before == _responses) offline.value = down;
      } catch (_) {
        // An unavailable interface API cannot establish offline status.
        if (before == _responses) offline.value = false;
      }
    } finally {
      probe.close();
    }
    return offline.value;
  }

  Future<http.StreamedResponse> _attempt(http.BaseRequest request) async {
    final response = await _client.send(request);
    _connected();
    final bytes = await response.stream.toBytes();
    return http.StreamedResponse(
      Stream.value(bytes),
      response.statusCode,
      headers: response.headers,
      request: request,
      contentLength: bytes.length,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.origin != base.origin ||
        !request.url.path.startsWith('/auth/v1/')) {
      return _client.send(request);
    }
    // Only replay bodyless reads. Never resend an OTP or consume a code twice.
    final retry =
        request is http.Request &&
        request.bodyBytes.isEmpty &&
        const {'GET', 'HEAD'}.contains(request.method) &&
        const {
          '/auth/v1/user',
          '/auth/v1/settings',
          '/auth/v1/health',
        }.contains(request.url.path);
    for (var attempt = 0; ; attempt++) {
      final current = attempt == 0
          ? request
          : (http.Request(request.method, request.url)
              ..headers.addAll(request.headers)
              ..followRedirects = request.followRedirects
              ..maxRedirects = request.maxRedirects
              ..persistentConnection = request.persistentConnection);
      try {
        final result = await _attempt(current).timeout(timeout);
        if (!retry ||
            attempt > 0 ||
            !const {408, 500, 502, 503, 504}.contains(result.statusCode)) {
          return result;
        }
      } catch (error) {
        if (error is! http.ClientException && error is! TimeoutException) {
          rethrow;
        }
        if (!retry || attempt > 0) {
          if (await check()) throw http.ClientException('gz_device_offline');
          rethrow;
        }
      }
      await Future<void>.delayed(backoff);
    }
  }

  @override
  void close() => _client.close();
}
