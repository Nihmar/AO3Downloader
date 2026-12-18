import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ao3downloader_mobile/core/api_client.dart';
import 'package:ao3downloader_mobile/core/api_exception.dart';
import 'package:ao3downloader_mobile/data/cache/app_database.dart';
import 'package:ao3downloader_mobile/data/cache/cache_store.dart';
import 'package:ao3downloader_mobile/data/models/ao3_work.dart';
import 'package:ao3downloader_mobile/data/models/search_filters.dart';
import 'package:ao3downloader_mobile/data/repositories/search_repository.dart';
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
  late SearchRepository repository;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    cache = CacheStore(db);
    adapter = _FakeAdapter((options, body) => _json({}));
    final dio = Dio(BaseOptions(baseUrl: 'http://test:8000'));
    dio.httpClientAdapter = adapter;
    final client = ApiClient(baseUrl: 'http://test:8000', dio: dio);
    repository = SearchRepository(client, cache);
  });

  tearDown(() async {
    await db.close();
  });

  test('searches and falls back to cached response on network failure', () async {
    adapter.handler = (options, body) => _json({
      'works': [
        {'id': 1001, 'title': 'The First Work'},
      ],
      'total': 1,
      'page': 1,
      'pages': 1,
      'per_page': 20,
      'cached': false,
      'filters': {'query': 'test', 'page': 1},
    });
    final filters = SearchFilters.empty().withPage(1);
    final live = await repository.search(filters);
    expect(live.works.single.title, 'The First Work');
    expect(live.fromCache, isFalse);

    adapter.handler = (options, body) => throw DioException(
      requestOptions: options,
      type: DioExceptionType.connectionError,
    );
    final cached = await repository.search(filters);
    expect(cached.fromCache, isTrue);
    expect(cached.works.single.id, 1001);
  });

  test('parses URLs and wraps server errors', () async {
    adapter.handler = (options, body) {
      if (options.path == '/api/search/parse-url') {
        return _json({'kind': 'work', 'work_id': 555});
      }
      return _json({'detail': 'That URL does not point to archiveofourown.org.'}, status: 400);
    };
    final parsed = await repository.parseUrl('https://archiveofourown.org/works/555');
    expect(parsed, isA<ParsedWorkUrl>());
    expect((parsed as ParsedWorkUrl).workId, 555);

    adapter.handler = (options, body) => _json({'detail': 'Bad URL'}, status: 400);
    await expectLater(
      repository.parseUrl('https://example.com'),
      throwsA(isA<ApiException>().having((e) => e.message, 'message', 'Bad URL')),
    );
  });

  test('lists, creates, and deletes presets', () async {
    final calls = <String>[];
    adapter.handler = (options, body) {
      calls.add('${options.method} ${options.path}');
      if (options.method == 'GET' && options.path == '/api/presets') {
        return _json({
          'presets': [
            {'id': 1, 'name': 'Comfort', 'filters': {'query': 'fluff'}},
          ],
        });
      }
      if (options.method == 'POST' && options.path == '/api/presets') {
        expect(body, isA<Map>());
        expect((body! as Map)['name'], 'New');
        return _json({'id': 2, 'name': 'New', 'filters': {'query': 'cozy'}});
      }
      if (options.method == 'DELETE' && options.path == '/api/presets/2') {
        return _json({'deleted': true});
      }
      return _json({'detail': 'not found'}, status: 404);
    };
    final presets = await repository.listPresets();
    expect(presets.single.name, 'Comfort');
    final created = await repository.createPreset(
      'New',
      SearchFilters.fromJson({'query': 'cozy'}),
    );
    expect(created.id, 2);
    await repository.deletePreset(2);
    expect(calls, ['GET /api/presets', 'POST /api/presets', 'DELETE /api/presets/2']);

    adapter.handler = (options, body) => throw DioException(
      requestOptions: options,
      type: DioExceptionType.connectionError,
    );
    final cached = await repository.listPresets();
    expect(cached.single.name, 'Comfort');
  });

  test('submits single, batch, and bulk downloads with expected payloads', () async {
    final requests = <Map<String, dynamic>>[];
    adapter.handler = (options, body) {
      if (options.path == '/api/downloads') {
        requests.add({'path': options.path, 'body': body});
        return _json({'id': 11, 'kind': 'download', 'status': 'queued', 'total': 1});
      }
      if (options.path == '/api/downloads/bulk') {
        requests.add({'path': options.path, 'body': body});
        return _json({'id': 12, 'kind': 'bulk', 'status': 'queued', 'total': 0});
      }
      return _json({'detail': 'unexpected'}, status: 500);
    };
    final job = await repository.submitDownload(
      workIds: [1001],
      formats: ['html', 'epub'],
      titles: {'1001': 'The First Work'},
    );
    expect(job.id, 11);
    expect(job.kind, 'download');
    final bulk = await repository.submitBulk(
      filters: SearchFilters.fromJson({'query': 'test'}),
      formats: ['html'],
      limit: 50,
      offset: 19,
      skipExisting: true,
    );
    expect(bulk.id, 12);
    expect(bulk.kind, 'bulk');
    expect(requests, hasLength(2));
    final downloadBody = requests[0]['body'] as Map;
    expect(downloadBody['work_ids'], [1001]);
    expect(downloadBody['formats'], ['html', 'epub']);
    final bulkBody = requests[1]['body'] as Map;
    expect(bulkBody['limit'], 50);
    expect(bulkBody['offset'], 19);
    expect(bulkBody['skip_existing'], isTrue);
    expect((bulkBody['filters'] as Map)['query'], 'test');
  });

  test('autocomplete caches results and returns empty for blank query', () async {
    var calls = 0;
    adapter.handler = (options, body) {
      calls += 1;
      expect(options.queryParameters['type'], 'fandom');
      expect(options.queryParameters['q'], 'har');
      return _json({
        'results': ['Harry Potter'],
      });
    };
    expect(await repository.autocomplete('fandom', '  '), isEmpty);
    expect(await repository.autocomplete('fandom', 'har'), ['Harry Potter']);
    expect(await repository.autocomplete('fandom', 'HAR'), ['Harry Potter']);
    expect(calls, 1);
  });
}
