import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ao3downloader_mobile/app/providers.dart';
import 'package:ao3downloader_mobile/core/api_client.dart';
import 'package:ao3downloader_mobile/core/notifications.dart';
import 'package:ao3downloader_mobile/core/preferences/app_preferences.dart';
import 'package:ao3downloader_mobile/data/cache/app_database.dart';
import 'package:ao3downloader_mobile/data/cache/cache_store.dart';
import 'package:ao3downloader_mobile/data/repositories/jobs_repository.dart';
import 'package:ao3downloader_mobile/features/queue/queue_providers.dart';
import 'package:ao3downloader_mobile/features/queue/queue_screen.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final FutureOr<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body) {
  return ResponseBody.fromString(
    jsonEncode(body),
    200,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
    },
  );
}

void main() {
  testWidgets('queue screen renders jobs, expands details, and pauses all', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    var paused = false;
    final requests = <String>[];
    final dio = Dio(BaseOptions(baseUrl: 'http://test:8000'));
    dio.httpClientAdapter = _FakeAdapter((options) {
      requests.add('${options.method} ${options.path}');
      if (options.path == '/api/jobs/pause' && options.method == 'POST') {
        paused = true;
        return _json({'paused': true});
      }
      if (options.path == '/api/jobs/resume' && options.method == 'POST') {
        paused = false;
        return _json({'paused': false});
      }
      if (options.path == '/api/jobs/1' && options.method == 'GET') {
        return _json({
          'id': 1,
          'kind': 'download',
          'status': 'running',
          'total': 1,
          'completed': 0,
          'failed': 0,
          'cancel_requested': false,
          'pause_requested': false,
          'sort_order': 1,
          'created_at': '2026-01-01T10:00:00+00:00',
          'updated_at': '2026-01-01T10:00:00+00:00',
          'payload': {'formats': ['html']},
          'items': [
            {
              'id': 1,
              'job_id': 1,
              'work_id': 1001,
              'title': 'The First Work',
              'formats': ['html'],
              'status': 'done',
              'files_created': ['html'],
              'updated_at': '2026-01-01T10:00:00+00:00',
            },
          ],
        });
      }
      if (options.path == '/api/jobs' && options.method == 'GET') {
        return _json({
          'paused': paused,
          'jobs': [
            {
              'id': 1,
              'kind': 'download',
              'status': paused ? 'paused' : 'running',
              'total': 1,
              'completed': 0,
              'failed': 0,
              'message': null,
              'error': null,
              'cancel_requested': false,
              'pause_requested': false,
              'sort_order': 1,
              'created_at': '2026-01-01T10:00:00+00:00',
              'updated_at': '2026-01-01T10:00:00+00:00',
              'payload': {'formats': ['html']},
            },
          ],
        });
      }
      return _json({'detail': 'unexpected ${options.method} ${options.path}'});
    });
    final repository = JobsRepository(
      ApiClient(baseUrl: 'http://test:8000', dio: dio),
      CacheStore(db),
    );
    SharedPreferences.setMockInitialValues({'server_url': 'http://test:8000'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          jobsRepositoryProvider.overrideWithValue(repository),
          preferencesProvider.overrideWithValue(AppPreferences(prefs)),
          notificationServiceProvider.overrideWithValue(
            JobNotificationService(prefs),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: QueueScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Queue'), findsOneWidget);
    expect(find.textContaining('Download'), findsOneWidget);
    expect(find.text('Pause all'), findsOneWidget);
    expect(find.text('Cancel all'), findsOneWidget);

    await tester.tap(find.text('1 work'));
    await tester.pumpAndSettle();
    expect(find.textContaining('The First Work'), findsOneWidget);

    await tester.tap(find.text('Pause all'));
    await tester.pumpAndSettle();
    expect(requests, contains('POST /api/jobs/pause'));
    expect(find.textContaining('Queue paused.'), findsOneWidget);
    expect(find.text('Resume all'), findsOneWidget);
  });
}
