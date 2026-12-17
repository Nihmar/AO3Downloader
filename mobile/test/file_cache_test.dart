import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ao3downloader_mobile/core/api_client.dart';
import 'package:ao3downloader_mobile/data/cache/app_database.dart';
import 'package:ao3downloader_mobile/data/cache/cache_store.dart';
import 'package:ao3downloader_mobile/data/cache/file_cache.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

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

void main() {
  test('downloads a work file into the offline cache and removes it', () async {
    final temp = await Directory.systemTemp.createTemp('ao3-file-cache-test-');
    addTearDown(() => temp.delete(recursive: true));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final dio = Dio(BaseOptions(baseUrl: 'http://test:8000'));
    dio.httpClientAdapter = _FakeAdapter((options) {
      expect(options.path, '/api/library/works/1001/files/html');
      expect(options.queryParameters['download'], 1);
      return ResponseBody.fromBytes(
        utf8.encode('<html>cached</html>'),
        200,
        headers: {
          Headers.contentTypeHeader: ['text/html'],
        },
      );
    });
    final cache = CacheStore(db);
    final fileCache = FileCache(
      client: ApiClient(baseUrl: 'http://test:8000', dio: dio),
      cache: cache,
      directoryProvider: () async => temp,
    );
    final record = await fileCache.download(1001, 'html');
    expect(await File(record.localPath).exists(), isTrue);
    expect(await File(record.localPath).readAsString(), '<html>cached</html>');
    expect(record.size, utf8.encode('<html>cached</html>').length);
    expect((await cache.summary()).offlineFiles, 1);
    expect((await fileCache.existing(1001, 'html'))?.localPath, record.localPath);

    await fileCache.delete(1001, 'html');
    expect(await File(record.localPath).exists(), isFalse);
    expect(await fileCache.existing(1001, 'html'), isNull);
  });
}
