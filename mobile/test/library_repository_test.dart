import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ao3downloader_mobile/core/api_client.dart';
import 'package:ao3downloader_mobile/data/cache/app_database.dart';
import 'package:ao3downloader_mobile/data/cache/cache_store.dart';
import 'package:ao3downloader_mobile/data/models/search_filters.dart';
import 'package:ao3downloader_mobile/data/repositories/library_repository.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Handler = FutureOr<ResponseBody> Function(RequestOptions options, Object? body);

final class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  _Handler handler;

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
  late LibraryRepository repository;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    cache = CacheStore(db);
    adapter = _FakeAdapter((options, body) => _json({}));
    final dio = Dio(BaseOptions(baseUrl: 'http://test:8000'));
    dio.httpClientAdapter = adapter;
    repository = LibraryRepository(
      ApiClient(baseUrl: 'http://test:8000', dio: dio),
      cache,
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('searches library, caches works, and falls back to cached search', () async {
    adapter.handler = (options, body) => _json({
      'works': [
        {
          'id': 1001,
          'title': 'The First Work',
          'files': [
            {'format': 'html', 'size': 10, 'relative_path': 'a.html'},
          ],
        },
      ],
      'total': 1,
      'page': 1,
      'pages': 1,
      'per_page': 20,
      'filters': {'query': 'first', 'page': 1},
    });
    final filters = SearchFilters.fromJson({'query': 'first'});
    final live = await repository.search(filters);
    expect(live.works.single.title, 'The First Work');
    expect(live.fromCache, isFalse);

    final cachedWork = await cache.getLibraryWork('http://test:8000', 1001);
    expect(cachedWork, isNotNull);
    expect(cachedWork!['title'], 'The First Work');

    adapter.handler = (options, body) => throw DioException(
      requestOptions: options,
      type: DioExceptionType.connectionError,
    );
    final cached = await repository.search(filters);
    expect(cached.fromCache, isTrue);
    expect(cached.works.single.id, 1001);
  });

  test('caches facets and work details', () async {
    adapter.handler = (options, body) {
      if (options.path == '/api/library/facets') {
        return _json({
          'fandoms': [
            {'name': 'Example Fandom', 'count': 1},
          ],
          'total_works': 1,
        });
      }
      if (options.path == '/api/library/works/1001') {
        return _json({'id': 1001, 'title': 'The First Work', 'files': []});
      }
      return _json({'detail': 'not found'}, status: 404);
    };
    final facets = await repository.facets();
    expect(facets.fandoms.single.name, 'Example Fandom');
    final work = await repository.getWork(1001);
    expect(work.title, 'The First Work');

    adapter.handler = (options, body) => throw DioException(
      requestOptions: options,
      type: DioExceptionType.connectionError,
    );
    expect((await repository.facets()).fandoms.single.name, 'Example Fandom');
    expect((await repository.getWork(1001)).title, 'The First Work');
  });

  test('sends library mutations and parses conversion results', () async {
    final requests = <String>[];
    final bodies = <Map<String, dynamic>>[];
    adapter.handler = (options, body) {
      requests.add('${options.method} ${options.path}');
      if (body is Map) bodies.add(Map<String, dynamic>.from(body));
      return switch (options.path) {
        '/api/library/update' => _json({'id': 21, 'kind': 'update', 'status': 'queued', 'total': 1}),
        '/api/library/works/1001/files/html' => _json({'deleted': true}),
        '/api/library/works/1001' => _json({'deleted': true}),
        '/api/library/works/1001/convert-epub' => _json({
          'converted': true,
          'work': {
            'id': 1001,
            'title': 'The First Work',
            'files': [
              {'format': 'epub', 'size': 20, 'relative_path': 'a.epub', 'origin': 'converted'},
            ],
          },
        }),
        '/api/library/convert-epub' => _json({'id': 22, 'kind': 'convert', 'status': 'queued', 'total': 1}),
        _ => _json({'detail': 'not found'}, status: 404),
      };
    };
    final updateJob = await repository.updateWorks([1001], force: true);
    expect(updateJob.id, 21);
    await repository.deleteFile(1001, 'html');
    await repository.deleteWork(1001);
    final converted = await repository.convertSingle(1001);
    expect(converted.hasEpub, isTrue);
    expect(converted.files.single.origin, 'converted');
    final bulkJob = await repository.convertBulk(all: true, force: true);
    expect(bulkJob.id, 22);
    expect(bodies.last['all'], isTrue);
    expect(bodies.last['force'], isTrue);
    expect(requests, [
      'POST /api/library/update',
      'DELETE /api/library/works/1001/files/html',
      'DELETE /api/library/works/1001',
      'POST /api/library/works/1001/convert-epub',
      'POST /api/library/convert-epub',
    ]);
  });

  test('marks works finished or unread and updates works in progress', () async {
    final calls = <(String, String, Object?)>[];
    adapter.handler = (options, body) {
      calls.add((options.method, options.path, body));
      if (options.path == '/api/library/update') return _json({'job': {'id': 3}, 'id': 3});
      return _json({
        'id': 5,
        'source': 'ffn',
        'title': 'W',
        'chapters_current': 4,
        'progress': {'chapter_index': 1, 'scroll_percent': 50},
        'reading_status': 'reading',
      });
    };
    final work = await repository.getWork(5, source: 'ffn');
    expect(work.overallPercent, 37.5);
    calls.clear();
    await repository.setFinished(work, finished: true);
    expect(calls.first.$2, '/api/library/works/ffn/5/progress');
    expect(calls.first.$3, {'chapter_index': 3, 'scroll_percent': 100});
    calls.clear();
    await repository.setFinished(work, finished: false);
    expect(calls.first.$1, 'DELETE');
    calls.clear();
    await repository.updateIncomplete(source: 'ffn');
    expect(calls.single.$3, {'all_incomplete': true, 'only_source': 'ffn'});
  });
}
