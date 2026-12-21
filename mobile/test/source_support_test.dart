import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ao3downloader_mobile/core/api_client.dart';
import 'package:ao3downloader_mobile/data/cache/app_database.dart';
import 'package:ao3downloader_mobile/data/cache/cache_store.dart';
import 'package:ao3downloader_mobile/data/cache/file_cache.dart';
import 'package:ao3downloader_mobile/data/models/ao3_work.dart';
import 'package:ao3downloader_mobile/data/models/library_work.dart';
import 'package:ao3downloader_mobile/data/models/queue_job.dart';
import 'package:ao3downloader_mobile/data/models/search_filters.dart';
import 'package:ao3downloader_mobile/data/models/server_meta.dart';
import 'package:ao3downloader_mobile/data/repositories/library_repository.dart';
import 'package:ao3downloader_mobile/data/repositories/reader_repository.dart';
import 'package:ao3downloader_mobile/data/repositories/search_repository.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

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

final class _Harness {
  _Harness(this.db, this.cache, this.adapter, this.client) {
    final dio = Dio(BaseOptions(baseUrl: 'http://test:8000'));
    dio.httpClientAdapter = adapter;
    client = ApiClient(baseUrl: 'http://test:8000', dio: dio);
  }

  final AppDatabase db;
  final CacheStore cache;
  final _FakeAdapter adapter;
  late ApiClient client;
}

Future<_Harness> _harness() async {
  final db = AppDatabase(NativeDatabase.memory());
  final cache = CacheStore(db);
  final adapter = _FakeAdapter((options, body) => _json({}));
  final dio = Dio(BaseOptions(baseUrl: 'http://test:8000'));
  dio.httpClientAdapter = adapter;
  final client = ApiClient(baseUrl: 'http://test:8000', dio: dio);
  return _Harness(db, cache, adapter, client);
}

void main() {
  test('parses multi-source metadata, works, queue jobs, and URLs', () {
    final meta = ServerMeta.fromJson(const {
      'version': '0.2.0',
      'formats': ['html', 'epub'],
      'sources': [
        {
          'id': 'ao3',
          'name': 'Archive of Our Own',
          'enabled': true,
          'formats': ['html', 'epub', 'pdf'],
          'capabilities': {'search': true, 'bulk': true, 'autocomplete': true, 'auth': true},
          'min_interval': 5,
          'timeout': 40,
          'retries': 2,
          'concurrency': 2,
          'job_workers': 2,
          'bulk_limit': 50,
          'bulk_max': 200,
          'bulk_collect_max': 10000,
        },
        {
          'id': 'ffn',
          'name': 'FanFiction.Net',
          'enabled': true,
          'formats': ['html'],
          'capabilities': {'search': true, 'bulk': true, 'autocomplete': false, 'auth': false},
          'min_interval': 5,
          'timeout': 40,
          'retries': 2,
          'concurrency': 1,
          'job_workers': 1,
          'bulk_limit': 50,
          'bulk_max': 200,
          'bulk_collect_max': 10000,
          'filter_options': {
            'ratings': [
              {'id': 'T', 'name': 'T'},
            ],
          },
        },
      ],
    });
    expect(meta.ffnEnabled, isTrue);
    expect(meta.enabledSources.map((source) => source.id), ['ao3', 'ffn']);
    final ffn = meta.sourceById('ffn')!;
    expect(ffn.formats, ['html']);
    expect(ffn.supportsAutocomplete, isFalse);
    expect(ffn.supportsAuth, isFalse);
    expect(ffn.filterOptions['ratings'], isNotEmpty);
    expect(meta.asCached().ffnEnabled, isTrue);

    final work = Ao3Work.fromJson({
      'id': 2001,
      'source': 'ffn',
      'title': 'FFN Story',
      'authors': ['WriterA'],
      'fandoms': ['Example Fandom'],
      'rating': 'T',
      'url': 'https://www.fanfiction.net/s/2001/1/Test-Story',
      'source_meta': {
        'favorites': 7,
        'follows': 3,
        'reviews': 5,
        'genres': ['Fantasy'],
        'updated_ts': 1700100000,
      },
    });
    expect(work.source, 'ffn');
    expect(work.isFfn, isTrue);
    expect(work.genres, ['Fantasy']);
    expect(work.sourceMeta['favorites'], 7);
    expect(work.sourceHref, 'https://www.fanfiction.net/s/2001/1/Test-Story');
    final fallback = Ao3Work.fromJson({'id': 42, 'source': 'ffn', 'title': 'No URL'});
    expect(fallback.sourceHref, 'https://www.fanfiction.net/s/42/1/');

    final response = SearchResponse.fromJson({
      'source': 'ffn',
      'works': [
        {'id': 2001, 'source': 'ffn', 'title': 'FFN Story'},
      ],
      'total': 1,
      'page': 1,
      'pages': 1,
      'per_page': 50,
      'filters': {'source': 'ffn', 'query': 'test'},
    });
    expect(response.source, 'ffn');
    expect(response.works.single.source, 'ffn');

    final parsedWork = ParsedAo3Url.fromJson({
      'kind': 'work',
      'work_id': 2001,
      'source': 'ffn',
    });
    expect(parsedWork, isA<ParsedWorkUrl>());
    expect((parsedWork as ParsedWorkUrl).source, 'ffn');
    final parsedSearch = ParsedAo3Url.fromJson({
      'kind': 'search',
      'source': 'ffn',
      'category_path': '/book/Harry-Potter/',
    });
    expect((parsedSearch as ParsedSearchUrl).source, 'ffn');
    expect(parsedSearch.filters.ffnCategoryPath, '/book/Harry-Potter/');

    final preset = Preset.fromJson({
      'id': 1,
      'source': 'ffn',
      'name': 'FFN Preset',
      'filters': {'source': 'ffn', 'query': 'test'},
    });
    expect(preset.source, 'ffn');

    final job = QueueJob.fromJson({
      'id': 9,
      'source': 'ffn',
      'kind': 'download',
      'status': 'completed',
      'items': [
        {
          'id': 1,
          'job_id': 9,
          'source': 'ffn',
          'work_id': 2001,
          'status': 'done',
          'message': 'Chapter 2/2: Chapter Two',
        },
      ],
    });
    expect(job.source, 'ffn');
    expect(job.items!.single.source, 'ffn');
    expect(job.items!.single.message, 'Chapter 2/2: Chapter Two');

    final library = LibraryWork.fromJson({
      'id': 2001,
      'source': 'ffn',
      'title': 'FFN Story',
      'files': [
        {'format': 'html', 'relative_path': 'FanFiction.net/.../FFN Story.html', 'size': 10},
      ],
    });
    expect(library.source, 'ffn');
    expect(library.key, 'ffn:2001');
    expect(library.files.single.source, 'ffn');
  });

  test('FFN filters serialize separately and preserve AO3 JSON shape', () {
    final ao3 = SearchFilters.empty();
    expect(ao3.toJson().keys.toSet(), {
      ...scalarFilterKeys,
      'single_chapter',
      'page',
      ...listFilterKeys,
    });
    final ffn = SearchFilters.fromJson({
      'source': 'ffn',
      'query': 'harry',
      'fandom_names': ['Harry Potter'],
      'category_id': '224',
      'category_path': '/book/Harry-Potter/',
      'match': 'title',
      'genres': ['Fantasy', 'Adventure'],
      'rating': 'T',
      'status': 'complete',
      'language_id': '1',
      'words': '6',
      'sort': 'dateupdate',
      'format_filter': 'no_crossovers',
      'character_ids': ['1', '3'],
      'page': 2,
    });
    expect(ffn.isFfn, isTrue);
    expect(ffn.ffnQuery, 'harry');
    expect(ffn.ffnCategoryId, '224');
    expect(ffn.ffnList('_ffn_fandom_names'), ['Harry Potter']);
    expect(ffn.ffnActiveFilterCount, greaterThan(5));
    final json = ffn.toFfnJson();
    expect(json['source'], 'ffn');
    expect(json['query'], 'harry');
    expect(json['fandom_names'], ['Harry Potter']);
    expect(json['genres'], ['Fantasy', 'Adventure']);
    expect(json['page'], 2);
    final roundTrip = SearchFilters.fromJson(json);
    expect(roundTrip.toFfnJson(), json);
    expect(ffn.withPage(3).toFfnJson()['page'], 3);

    final library = SearchFilters.fromJson({
      'query': 'cozy',
      'genre_names': ['Fantasy', 'Hurt/Comfort'],
      'exclude_genre_names': ['Horror'],
    });
    expect(library.genreNames, ['Fantasy', 'Hurt/Comfort']);
    expect(library.excludeGenreNames, ['Horror']);
    final libraryJson = library.toJson();
    expect(libraryJson['genre_names'], ['Fantasy', 'Hurt/Comfort']);
    expect(libraryJson['exclude_genre_names'], ['Horror']);
    expect(SearchFilters.fromJson(libraryJson).genreNames, ['Fantasy', 'Hurt/Comfort']);
    final facets = LibraryFacets.fromJson({
      'genres': [
        {'name': 'Fantasy', 'count': 2},
      ],
      'total_works': 2,
    });
    expect(facets.suggest('genre', 'fan'), completion(['Fantasy']));
  });

  test('repositories route source-aware search, library, and reader APIs', () async {
    final h = await _harness();
    addTearDown(h.db.close);
    final search = SearchRepository(h.client, h.cache);
    final library = LibraryRepository(h.client, h.cache);
    final reader = ReaderRepository(
      h.client,
      h.cache,
      FileCache(client: h.client, cache: h.cache, directoryProvider: () async => Directory.systemTemp),
      isolateHtml: false,
    );
    final requests = <Map<String, dynamic>>[];
    h.adapter.handler = (options, body) {
      requests.add({
        'method': options.method,
        'path': options.path,
        'query': Map<String, dynamic>.from(options.queryParameters),
        'body': body is Map ? Map<String, dynamic>.from(body) : body,
      });
      if (options.path == '/api/search') {
        final requestBody = body is Map ? body : const {};
        final source = '${requestBody['source'] ?? 'ao3'}';
        return _json({
          'source': source,
          'works': [
            {'id': 2001, 'source': source, 'title': 'A Work'},
          ],
          'total': 1,
          'page': 1,
          'pages': 1,
          'per_page': 50,
          'filters': {
            'source': source,
            if (source == 'ffn') 'query': (requestBody['filters'] as Map?)?['query'] ?? '',
            'page': 1,
          },
        });
      }
      if (options.path == '/api/library/works/ffn/2001') {
        return _json({'id': 2001, 'source': 'ffn', 'title': 'FFN Story', 'files': []});
      }
      if (options.path == '/api/library/works/ffn/2001/convert-epub') {
        return _json({
          'converted': true,
          'work': {'id': 2001, 'source': 'ffn', 'title': 'FFN Story', 'files': []},
        });
      }
      if (options.path == '/api/library/facets') {
        return _json({'fandoms': [], 'total_works': 1});
      }
      if (options.path == '/api/library/search') {
        return _json({
          'works': [
            {'id': 2001, 'source': 'ffn', 'title': 'FFN Story', 'files': []},
          ],
          'total': 1,
          'page': 1,
          'pages': 1,
          'per_page': 20,
          'filters': {'source': 'ffn', 'page': 1},
        });
      }
      if (options.path == '/api/library/works/ffn/2001/reader') {
        return _json({
          'title': 'FFN Story',
          'authors': ['WriterA'],
          'intro_html': '<p>Summary.</p>',
          'chapters': [
            {'title': 'Chapter One', 'html': '<p>First chapter.</p>'},
          ],
          'work': {'id': 2001, 'source': 'ffn', 'title': 'FFN Story', 'authors': ['WriterA']},
        });
      }
      if (options.path.endsWith('/progress')) return _json({'chapter_index': 1});
      if (options.path.endsWith('/downloads')) {
        return _json({'id': 1, 'kind': 'download', 'status': 'queued', 'total': 1});
      }
      return _json({'id': 11, 'kind': 'download', 'status': 'queued', 'total': 1});
    };

    final ffnFilters = SearchFilters.fromJson({
      'source': 'ffn',
      'query': 'harry',
      'category_id': '224',
      'genres': ['Fantasy'],
      'rating': 'T',
      'status': 'complete',
      'words': '6',
      'sort': 'dateupdate',
    });
    final searchResponse = await search.search(ffnFilters, source: 'ffn');
    expect(searchResponse.source, 'ffn');
    final searchReq = requests.last;
    expect(searchReq['path'], '/api/search');
    final searchBody = searchReq['body'] as Map<String, dynamic>;
    expect(searchBody['source'], 'ffn');
    final ffnBody = searchBody['filters'] as Map;
    expect(ffnBody['query'], 'harry');
    expect(ffnBody['category_id'], '224');
    expect(ffnBody['genres'], ['Fantasy']);
    expect(ffnBody['rating'], 'T');
    expect(ffnBody.containsKey('rating_id'), isFalse);

    await search.search(SearchFilters.fromJson({'query': 'ao3'}), source: 'ao3');
    final ao3Body = (requests.last['body'] as Map)['filters'] as Map;
    expect(ao3Body.containsKey('category_id'), isFalse);
    expect(ao3Body['query'], 'ao3');

    await search.fetchWork(2001, source: 'ffn');
    expect(requests.last['path'], '/api/sources/ffn/work/2001');
    await search.fetchWork(1001, source: 'ao3');
    expect(requests.last['path'], '/api/ao3/work/1001');
    await search.fetchWork(1001);
    expect(requests.last['path'], '/api/ao3/work/1001');

    await search.submitDownload(
      workIds: [2001],
      formats: ['html'],
      titles: {'2001': 'FFN Story'},
      source: 'ffn',
    );
    expect((requests.last['body'] as Map)['source'], 'ffn');
    await search.submitBulk(
      filters: ffnFilters,
      formats: ['html'],
      limit: 10,
      offset: 0,
      source: 'ffn',
    );
    final bulkBody = requests.last['body'] as Map;
    expect(bulkBody['source'], 'ffn');
    expect((bulkBody['filters'] as Map)['category_id'], '224');

    await library.getWork(2001, source: 'ffn');
    expect(requests.last['path'], '/api/library/works/ffn/2001');
    await library.getWork(1001);
    expect(requests.last['path'], '/api/library/works/1001');
    await library.convertSingle(2001, source: 'ffn');
    expect(requests.last['path'], '/api/library/works/ffn/2001/convert-epub');
    await library.deleteFile(2001, 'html', source: 'ffn');
    expect(requests.last['path'], '/api/library/works/ffn/2001/files/html');
    await library.deleteWork(2001, source: 'ffn');
    expect(requests.last['path'], '/api/library/works/ffn/2001');
    await library.facets(source: 'ffn');
    expect(requests.last['query']['source'], 'ffn');
    await library.updateItems([
      {'source': 'ao3', 'id': 1001},
      {'source': 'ffn', 'id': 2001},
    ]);
    expect(requests.last['path'], '/api/library/update');
    expect((requests.last['body'] as Map)['items'], hasLength(2));
    final libraryResponse = await library.search(
      SearchFilters.fromJson({'source': 'ffn'}),
      source: 'ffn',
    );
    expect(libraryResponse.works.single.source, 'ffn');

    final book = await reader.fetchHtmlBook(2001, source: 'ffn');
    expect(requests.last['path'], '/api/library/works/ffn/2001/reader');
    expect(book.title, 'FFN Story');
    expect(book.chapters.single.markdown, contains('First chapter.'));
    await reader.saveProgress(
      workId: 2001,
      source: 'ffn',
      chapterIndex: 1,
      scrollPercent: 42,
      chapterTitle: 'Chapter Two',
    );
    expect(requests.last['path'], '/api/library/works/ffn/2001/progress');
    expect((requests.last['body'] as Map)['chapter_index'], 1);
    h.client.close();
  });

  test('cache and offline file stores isolate sources with colliding IDs', () async {
    final h = await _harness();
    addTearDown(() async {
      h.client.close();
      await h.db.close();
    });
    await h.cache.putLibraryWork('http://test:8000', 2001, {'title': 'AO3'}, source: 'ao3');
    await h.cache.putLibraryWork('http://test:8000', 2001, {'title': 'FFN'}, source: 'ffn');
    expect((await h.cache.getLibraryWork('http://test:8000', 2001, source: 'ao3'))!['title'], 'AO3');
    expect((await h.cache.getLibraryWork('http://test:8000', 2001, source: 'ffn'))!['title'], 'FFN');
    await h.cache.deleteLibraryWork('http://test:8000', 2001, source: 'ffn');
    expect(await h.cache.getLibraryWork('http://test:8000', 2001, source: 'ffn'), isNull);
    expect(await h.cache.getLibraryWork('http://test:8000', 2001, source: 'ao3'), isNotNull);

    await h.cache.putPendingProgress(
      serverUrl: 'http://test:8000',
      workId: 2001,
      source: 'ao3',
      chapterIndex: 1,
      scrollPercent: 10,
      chapterTitle: 'AO3 ch',
    );
    await h.cache.putPendingProgress(
      serverUrl: 'http://test:8000',
      workId: 2001,
      source: 'ffn',
      chapterIndex: 2,
      scrollPercent: 20,
      chapterTitle: 'FFN ch',
    );
    final pending = await h.cache.listPendingProgress('http://test:8000');
    expect(pending, hasLength(2));
    expect(pending.map((record) => record.source), containsAll(['ao3', 'ffn']));
    await h.cache.deletePendingProgress('http://test:8000', 2001, source: 'ffn');
    final afterDelete = await h.cache.listPendingProgress('http://test:8000');
    expect(afterDelete.single.source, 'ao3');

    final temp = Directory.systemTemp.createTempSync('source-cache-test-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final fileCache = FileCache(
      client: h.client,
      cache: h.cache,
      directoryProvider: () async => temp,
    );
    final paths = <String>[];
    h.adapter.handler = (options, body) {
      paths.add(options.path);
      return ResponseBody.fromBytes(
        utf8.encode('${options.path} content'),
        200,
        headers: {
          Headers.contentTypeHeader: ['text/html'],
        },
      );
    };
    final ao3File = await fileCache.download(2001, 'html', source: 'ao3');
    final ffnFile = await fileCache.download(2001, 'html', source: 'ffn');
    expect(paths, [
      '/api/library/works/2001/files/html',
      '/api/library/works/ffn/2001/files/html',
    ]);
    expect(ao3File.source, 'ao3');
    expect(ffnFile.source, 'ffn');
    expect(ao3File.localPath, isNot(ffnFile.localPath));
    expect(await File(ao3File.localPath).readAsString(), '/api/library/works/2001/files/html content');
    expect(await File(ffnFile.localPath).readAsString(), '/api/library/works/ffn/2001/files/html content');
    expect((await fileCache.existing(2001, 'html', source: 'ao3'))!.localPath, ao3File.localPath);
    expect((await fileCache.existing(2001, 'html', source: 'ffn'))!.localPath, ffnFile.localPath);
    await fileCache.delete(2001, 'html', source: 'ao3');
    expect(await fileCache.existing(2001, 'html', source: 'ao3'), isNull);
    expect(await fileCache.existing(2001, 'html', source: 'ffn'), isNotNull);
  });

  test('drift migration preserves AO3 cache rows and adds source keys', () async {
    final temp = Directory.systemTemp.createTempSync('drift-migration-test-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final file = File('${temp.path}/cache.db');
    final raw = sqlite.sqlite3.open(file.path);
    raw.execute('''
      CREATE TABLE cached_responses (
        cache_key TEXT NOT NULL PRIMARY KEY,
        body_json TEXT NOT NULL,
        fetched_at INTEGER NOT NULL
      )
    ''');
    raw.execute('''
      CREATE TABLE library_works_cache (
        server_url TEXT NOT NULL,
        work_id INTEGER NOT NULL,
        payload_json TEXT NOT NULL,
        updated_at INTEGER NOT NULL,
        PRIMARY KEY (server_url, work_id)
      )
    ''');
    raw.execute('''
      CREATE TABLE pending_progress (
        server_url TEXT NOT NULL,
        work_id INTEGER NOT NULL,
        chapter_index INTEGER NOT NULL DEFAULT 0,
        scroll_percent REAL NOT NULL DEFAULT 0,
        chapter_title TEXT,
        updated_at INTEGER NOT NULL,
        PRIMARY KEY (server_url, work_id)
      )
    ''');
    raw.execute('''
      CREATE TABLE offline_files (
        server_url TEXT NOT NULL,
        work_id INTEGER NOT NULL,
        format TEXT NOT NULL,
        local_path TEXT NOT NULL,
        size INTEGER NOT NULL,
        version TEXT NOT NULL DEFAULT '',
        downloaded_at INTEGER NOT NULL,
        PRIMARY KEY (server_url, work_id, format)
      )
    ''');
    raw.execute(
      'INSERT INTO cached_responses VALUES (?, ?, ?)',
      ['key', '{"ok":true}', 1700000000],
    );
    raw.execute(
      'INSERT INTO library_works_cache VALUES (?, ?, ?, ?)',
      ['http://host', 1001, '{"title":"Cached"}', 1700000000],
    );
    raw.execute(
      'INSERT INTO pending_progress VALUES (?, ?, ?, ?, ?, ?)',
      ['http://host', 1001, 2, 42.5, 'Ch 3', 1700000000],
    );
    raw.execute(
      'INSERT INTO offline_files VALUES (?, ?, ?, ?, ?, ?, ?)',
      ['http://host', 1001, 'html', '/tmp/file.html', 12, '1', 1700000000],
    );
    raw.execute('PRAGMA user_version = 3');
    raw.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final cache = CacheStore(db);
    expect(await cache.getResponse('key'), {'ok': true});
    final cachedWork = await cache.getLibraryWork('http://host', 1001);
    expect(cachedWork!['title'], 'Cached');
    final pending = await cache.listPendingProgress('http://host');
    expect(pending.single.chapterIndex, 2);
    expect(pending.single.source, 'ao3');
    final offline = await cache.getOfflineFile('http://host', 1001, 'html');
    expect(offline!.localPath, '/tmp/file.html');
    expect(offline.source, 'ao3');

    await cache.putLibraryWork('http://host', 1001, {'title': 'FFN'}, source: 'ffn');
    expect((await cache.getLibraryWork('http://host', 1001, source: 'ffn'))!['title'], 'FFN');
    expect((await cache.getLibraryWork('http://host', 1001, source: 'ao3'))!['title'], 'Cached');
    await cache.putOfflineFile(
      serverUrl: 'http://host',
      workId: 1001,
      format: 'html',
      localPath: '/tmp/ffn.html',
      size: 10,
      source: 'ffn',
    );
    expect((await cache.getOfflineFile('http://host', 1001, 'html', source: 'ffn'))!.localPath, '/tmp/ffn.html');
    expect((await cache.getOfflineFile('http://host', 1001, 'html', source: 'ao3'))!.localPath, '/tmp/file.html');
  });
}
