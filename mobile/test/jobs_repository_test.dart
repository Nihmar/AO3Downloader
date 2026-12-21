import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ao3downloader_mobile/core/api_client.dart';
import 'package:ao3downloader_mobile/data/cache/app_database.dart';
import 'package:ao3downloader_mobile/data/cache/cache_store.dart';
import 'package:ao3downloader_mobile/data/repositories/jobs_repository.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Handler = FutureOr<ResponseBody> Function(RequestOptions options);

final class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  _Handler handler;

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

ResponseBody _json(Object body, {int status = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
    },
  );
}

void main() {
  late AppDatabase db;
  late CacheStore cache;
  late _FakeAdapter adapter;
  late JobsRepository repository;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    cache = CacheStore(db);
    adapter = _FakeAdapter((options) => _json({}));
    final dio = Dio(BaseOptions(baseUrl: 'http://test:8000'));
    dio.httpClientAdapter = adapter;
    repository = JobsRepository(
      ApiClient(baseUrl: 'http://test:8000', dio: dio),
      cache,
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('lists jobs and falls back to cached snapshot when offline', () async {
    adapter.handler = (options) => _json({
      'jobs': [
        {'id': 1, 'kind': 'download', 'status': 'running', 'total': 2, 'completed': 1},
      ],
      'paused': false,
    });
    final live = await repository.listJobs();
    expect(live.jobs.single.id, 1);
    expect(live.fromCache, isFalse);

    adapter.handler = (options) => throw DioException(
      requestOptions: options,
      type: DioExceptionType.connectionError,
    );
    final cached = await repository.listJobs();
    expect(cached.fromCache, isTrue);
    expect(cached.jobs.single.status, 'running');
  });

  test('lists all jobs across pages when more than one page is pending', () async {
    final requests = <Map<String, dynamic>>[];
    adapter.handler = (options) {
      requests.add(Map<String, dynamic>.from(options.queryParameters));
      final offset = int.tryParse('${options.queryParameters['offset'] ?? 0}') ?? 0;
      final all = [
        {'id': 1, 'kind': 'download', 'status': 'queued', 'total': 1, 'completed': 0},
        {'id': 2, 'kind': 'download', 'status': 'queued', 'total': 1, 'completed': 0},
        {'id': 3, 'kind': 'download', 'status': 'queued', 'total': 1, 'completed': 0},
      ];
      final page = all.skip(offset).take(2).toList();
      return _json({'jobs': page, 'paused': false, 'total': all.length});
    };
    final page = await repository.listJobs(limit: 2);
    expect(page.total, 3);
    expect(page.jobs, hasLength(2));
    final all = await repository.listAllJobs(pageSize: 2);
    expect(all.jobs.map((job) => job.id), [1, 2, 3]);
    expect(requests.last['limit'], 2);
    expect(requests.last['offset'], 2);
  });

  test('loads job details and caches them', () async {
    var calls = 0;
    adapter.handler = (options) {
      calls += 1;
      expect(options.path, '/api/jobs/5');
      return _json({
        'id': 5,
        'kind': 'convert',
        'status': 'completed',
        'items': [
          {'id': 1, 'job_id': 5, 'work_id': 1001, 'status': 'done'},
        ],
      });
    };
    final detail = await repository.getJob(5);
    expect(detail.items!.single.workId, 1001);
    expect(calls, 1);

    adapter.handler = (options) => throw DioException(
      requestOptions: options,
      type: DioExceptionType.connectionError,
    );
    final cached = await repository.getJob(5);
    expect(cached.items!.single.workId, 1001);
  });

  test('requests job detail item pages with item_limit and item_offset', () async {
    adapter.handler = (options) {
      expect(options.path, '/api/jobs/5');
      expect(options.queryParameters['item_limit'], 100);
      expect(options.queryParameters['item_offset'], 100);
      return _json({
        'id': 5,
        'kind': 'convert',
        'status': 'running',
        'items_total': 250,
        'items': [
          {'id': 101, 'job_id': 5, 'work_id': 1101, 'status': 'queued'},
        ],
      });
    };
    final page = await repository.getJob(5, offset: 100, limit: 100);
    expect(page.itemsTotal, 250);
    expect(page.items!.single.workId, 1101);
  });

  test('sends queue control requests to the expected endpoints', () async {
    final requests = <String>[];
    adapter.handler = (options) {
      requests.add('${options.method} ${options.path}');
      return switch (options.path) {
        '/api/jobs/pause' => _json({'paused': true}),
        '/api/jobs/resume' => _json({'paused': false}),
        '/api/jobs/cancel' => _json({'cancelled': 3}),
        '/api/jobs/1/pause' || '/api/jobs/1/resume' || '/api/jobs/1/cancel' =>
          _json({'id': 1, 'kind': 'download', 'status': 'queued'}),
        '/api/jobs/1/move' => _json({'id': 1, 'kind': 'download', 'status': 'queued'}),
        '/api/jobs' => _json({'deleted': 2}),
        _ => _json({'detail': 'not found'}, status: 404),
      };
    };
    expect(await repository.pauseAll(), isTrue);
    expect(await repository.resumeAll(), isFalse);
    expect(await repository.cancelAll(), 3);
    await repository.pauseJob(1);
    await repository.resumeJob(1);
    await repository.cancelJob(1);
    await repository.moveJob(1, 'up');
    expect(await repository.clearFinished(), 2);
    expect(requests, [
      'POST /api/jobs/pause',
      'POST /api/jobs/resume',
      'POST /api/jobs/cancel',
      'POST /api/jobs/1/pause',
      'POST /api/jobs/1/resume',
      'POST /api/jobs/1/cancel',
      'POST /api/jobs/1/move',
      'DELETE /api/jobs',
    ]);
  });
}
