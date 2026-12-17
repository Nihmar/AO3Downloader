import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ao3downloader_mobile/core/api_client.dart';
import 'package:ao3downloader_mobile/data/cache/app_database.dart';
import 'package:ao3downloader_mobile/data/cache/cache_store.dart';
import 'package:ao3downloader_mobile/data/cache/file_cache.dart';
import 'package:ao3downloader_mobile/data/repositories/reader_repository.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  FutureOr<ResponseBody> Function(RequestOptions options) handler;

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
  late ReaderRepository repository;
  late Directory tempDir;
  late FileCache fileCache;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    cache = CacheStore(db);
    adapter = _FakeAdapter((options) => _json({}));
    final dio = Dio(BaseOptions(baseUrl: 'http://test:8000'));
    dio.httpClientAdapter = adapter;
    final client = ApiClient(baseUrl: 'http://test:8000', dio: dio);
    tempDir = Directory.systemTemp.createTempSync('ao3-reader-test-');
    addTearDown(() => tempDir.deleteSync(recursive: true));
    fileCache = FileCache(client: client, cache: cache, directoryProvider: () async => tempDir);
    repository = ReaderRepository(client, cache, fileCache);
  });

  tearDown(() async {
    await db.close();
  });

  test('fetches and converts HTML reader payload with cached fallback', () async {
    adapter.handler = (options) {
      expect(options.path, '/api/library/works/1001/reader');
      return _json({
        'title': 'Test Work',
        'authors': ['Author One'],
        'intro_html': '<p><strong>Summary</strong></p><blockquote>Short summary.</blockquote>',
        'chapters': [
          {
            'title': 'Chapter 1: Start',
            'html': '<p>First line.</p><p><em>emphasis</em> <a href="#endnotes1">note</a></p>'
                '<p id="endnotes1">End note text.</p>',
          },
        ],
        'progress': {
          'chapter_index': 0,
          'scroll_percent': 25.0,
          'chapter_title': 'Chapter 1: Start',
        },
        'work': {
          'id': 1001,
          'title': 'Test Work',
          'authors': ['Author One'],
        },
      });
    };
    final book = await repository.fetchHtmlBook(1001);
    expect(book.title, 'Test Work');
    expect(book.authors, ['Author One']);
    expect(book.chapters.single.title, 'Chapter 1: Start');
    expect(book.chapters.single.markdown, contains('First line.'));
    expect(book.chapters.single.markdown, contains('*emphasis*'));
    expect(book.chapters.single.anchors.containsKey('endnotes1'), isTrue);
    expect(book.introMarkdown, contains('Short summary.'));
    expect(book.progress!.scrollPercent, 25.0);

    adapter.handler = (options) => throw DioException(
      requestOptions: options,
      type: DioExceptionType.connectionError,
    );
    final cached = await repository.fetchHtmlBook(1001);
    expect(cached.title, 'Test Work');
    expect(cached.chapters.single.markdown, contains('First line.'));
  });

  test('rewrites remote HTML images through the server proxy and caches them', () async {
    final src = 'https://example.org/pic.png';
    var imageCalls = 0;
    adapter.handler = (options) {
      if (options.path == '/api/library/works/1001/reader') {
        return _json({
          'title': 'Test Work',
          'authors': ['Author One'],
          'intro_html': '',
          'chapters': [
            {
              'title': 'Chapter 1',
              'html': '<p>Text</p><p><img src="$src" alt="Pic"/></p>',
            },
          ],
          'work': {'id': 1001, 'title': 'Test Work'},
        });
      }
      if (options.path == '/api/library/works/1001/reader/image') {
        imageCalls += 1;
        expect(options.queryParameters['src'], src);
        return ResponseBody.fromBytes(
          [0x89, 0x50, 0x4e, 0x47],
          200,
          headers: {
            Headers.contentTypeHeader: ['image/png'],
          },
        );
      }
      return _json({'detail': 'unexpected'}, status: 404);
    };
    final book = await repository.fetchHtmlBook(1001);
    final encoded = Uri.encodeQueryComponent(src);
    expect(
      book.chapters.single.markdown,
      contains('/api/library/works/1001/reader/image?src=$encoded'),
    );
    final path = await repository.ensureReaderImage(1001, src);
    expect(File(path).existsSync(), isTrue);
    expect(imageCalls, 1);
    await repository.ensureReaderImage(1001, src);
    expect(imageCalls, 1);
  });

  test('queues progress offline and flushes it when the server returns', () async {
    adapter.handler = (options) => throw DioException(
      requestOptions: options,
      type: DioExceptionType.connectionError,
    );
    await repository.saveProgress(
      workId: 1001,
      chapterIndex: 1,
      scrollPercent: 42.0,
      chapterTitle: 'Chapter 2',
    );
    final pending = await cache.listPendingProgress('http://test:8000');
    expect(pending, hasLength(1));
    expect(pending.single.chapterIndex, 1);

    final requests = <String>[];
    adapter.handler = (options) {
      requests.add('${options.method} ${options.path}');
      return _json({'ok': true});
    };
    await repository.flushPendingProgress();
    expect(requests, ['POST /api/library/works/1001/progress']);
    expect(await cache.listPendingProgress('http://test:8000'), isEmpty);
  });
}
