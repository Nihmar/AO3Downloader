import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ao3downloader_mobile/core/api_client.dart';
import 'package:ao3downloader_mobile/data/repositories/settings_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  FutureOr<ResponseBody> Function(RequestOptions options, Object? body) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return handler(options, options.data);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body) => ResponseBody.fromString(
  jsonEncode(body),
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

void main() {
  test('loads, updates, and resets runtime settings', () async {
    final requests = <String>[];
    final adapter = _FakeAdapter((options, body) {
      requests.add('${options.method} ${options.path}');
      if (options.path == '/api/settings' && options.method == 'GET') {
        return _json({
          'runtime': {
            'min_interval': 5.0,
            'timeout': 40.0,
            'retries': 2,
            'concurrency': 2,
            'job_workers': 2,
            'bulk_limit': 50,
            'bulk_max': 200,
            'bulk_collect_max': 10000,
            'user_agent': 'TestAgent/1.0',
          },
        });
      }
      if (options.path == '/api/settings' && options.method == 'PUT') {
        expect((body as Map)['min_interval'], 3.5);
        return _json({'version': '0.1.0'});
      }
      if (options.path == '/api/settings/reset') return _json({'version': '0.1.0'});
      return _json({'detail': 'unexpected'});
    });
    final dio = Dio(BaseOptions(baseUrl: 'http://test:8000'));
    dio.httpClientAdapter = adapter;
    final repo = SettingsRepository(ApiClient(baseUrl: 'http://test:8000', dio: dio));
    final runtime = await repo.fetchRuntime();
    expect(runtime.minInterval, 5.0);
    expect(runtime.jobWorkers, 2);
    expect(runtime.userAgent, 'TestAgent/1.0');
    await repo.updateRuntime({'min_interval': 3.5, 'user_agent': 'NewAgent'});
    await repo.resetRuntime();
    expect(requests, ['GET /api/settings', 'PUT /api/settings', 'POST /api/settings/reset']);
  });

  test('drives AO3 auth status, login, cookie, verify, and logout', () async {
    final requests = <String>[];
    final adapter = _FakeAdapter((options, body) {
      requests.add('${options.method} ${options.path}');
      return switch (options.path) {
        '/api/auth/status' => _json({
          'authenticated': true,
          'username': 'tester',
          'cookie_count': 2,
        }),
        '/api/auth/login' => _json({'authenticated': true, 'username': 'tester'}),
        '/api/auth/cookie' => _json({'authenticated': true, 'username': 'cookie-user'}),
        '/api/auth/verify' => _json({
          'authenticated': true,
          'username': 'tester',
          'cookie_count': 2,
        }),
        '/api/auth/logout' => _json({
          'authenticated': false,
          'username': null,
          'cookie_count': 0,
        }),
        _ => _json({'detail': 'unexpected'}),
      };
    });
    final dio = Dio(BaseOptions(baseUrl: 'http://test:8000'));
    dio.httpClientAdapter = adapter;
    final repo = SettingsRepository(ApiClient(baseUrl: 'http://test:8000', dio: dio));
    final status = await repo.authStatus();
    expect(status.authenticated, isTrue);
    expect(status.username, 'tester');
    expect(status.cookieCount, 2);
    expect((await repo.login('tester', 'secret')).username, 'tester');
    expect((await repo.importCookie('_otwarchive_session=abc')).username, 'tester');
    expect((await repo.verify()).authenticated, isTrue);
    expect((await repo.logout()).authenticated, isFalse);
    expect(requests, [
      'GET /api/auth/status',
      'POST /api/auth/login',
      'GET /api/auth/status',
      'POST /api/auth/cookie',
      'GET /api/auth/status',
      'POST /api/auth/verify',
      'POST /api/auth/logout',
    ]);
  });
}
