import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ao3downloader_mobile/core/api_client.dart';
import 'package:ao3downloader_mobile/core/device_storage.dart';
import 'package:ao3downloader_mobile/data/cache/app_database.dart';
import 'package:ao3downloader_mobile/data/cache/cache_store.dart';
import 'package:ao3downloader_mobile/data/cache/file_cache.dart';
import 'package:ao3downloader_mobile/data/models/library_work.dart';
import 'package:ao3downloader_mobile/data/services/library_file_exporter.dart';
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

final class _FakeFolderStorage implements UserFolderStorage {
  String? savedTreeUri;
  String? savedFileName;
  String? savedMimeType;
  String? savedSourcePath;
  String? savedContent;
  final List<String> releasedUris = [];

  @override
  Future<DownloadFolder?> pickFolder() async => null;

  @override
  Future<SavedFolderFile> saveFile({
    required String treeUri,
    required String sourcePath,
    required String fileName,
    required String mimeType,
  }) async {
    savedTreeUri = treeUri;
    savedFileName = fileName;
    savedMimeType = mimeType;
    savedSourcePath = sourcePath;
    savedContent = await File(sourcePath).readAsString();
    return SavedFolderFile(uri: 'content://tree/folder/$fileName', name: fileName);
  }

  @override
  Future<void> releaseFolder(String treeUri) async {
    releasedUris.add(treeUri);
  }
}

LibraryWork _work({int id = 1001, String title = 'The First Work', String format = 'epub'}) {
  return LibraryWork.fromJson({
    'id': id,
    'title': title,
    'authors': ['alice'],
    'files': [
      {
        'format': format,
        'relative_path': 'Example Fandom/alice/$title ($id)/$title.$format',
        'size': 12,
        'downloaded_at': '2026-01-01T10:00:00+00:00',
        'origin': 'ao3',
      },
    ],
  });
}

void main() {
  test('downloads a file to a temporary path and saves it to the chosen folder', () async {
    final temp = await Directory.systemTemp.createTemp('ao3-export-test-');
    addTearDown(() => temp.delete(recursive: true));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    var calls = 0;
    final dio = Dio(BaseOptions(baseUrl: 'http://test:8000'));
    dio.httpClientAdapter = _FakeAdapter((options) {
      calls += 1;
      expect(options.path, '/api/library/works/1001/files/epub');
      expect(options.queryParameters['download'], 1);
      return ResponseBody.fromBytes(
        utf8.encode('epub-bytes'),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/epub+zip'],
        },
      );
    });
    final client = ApiClient(baseUrl: 'http://test:8000', dio: dio);
    final cache = CacheStore(db);
    final fileCache = FileCache(
      client: client,
      cache: cache,
      directoryProvider: () async => Directory('${temp.path}/offline'),
    );
    final storage = _FakeFolderStorage();
    final exportDir = Directory('${temp.path}/exports');
    final exporter = LibraryFileExporter(
      client: client,
      fileCache: fileCache,
      storage: storage,
      tempDirectoryProvider: () async => exportDir,
    );
    final work = _work();
    final result = await exporter.export(
      work: work,
      file: work.files.single,
      folder: const DownloadFolder(uri: 'content://tree/folder', name: 'AO3 Books'),
    );
    expect(calls, 1);
    expect(result.fileName, 'The First Work (1001).epub');
    expect(result.folderName, 'AO3 Books');
    expect(storage.savedTreeUri, 'content://tree/folder');
    expect(storage.savedMimeType, 'application/epub+zip');
    expect(storage.savedContent, 'epub-bytes');
    expect(storage.savedSourcePath, contains('${temp.path}/exports'));
    expect(exportDir.existsSync() ? exportDir.listSync() : const [], isEmpty);
    expect((await cache.summary()).offlineFiles, 0);
  });

  test('exports an existing offline cache copy without contacting the server', () async {
    final temp = await Directory.systemTemp.createTemp('ao3-export-cache-test-');
    addTearDown(() => temp.delete(recursive: true));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    var serverCalls = 0;
    final dio = Dio(BaseOptions(baseUrl: 'http://test:8000'));
    dio.httpClientAdapter = _FakeAdapter((options) {
      serverCalls += 1;
      if (serverCalls == 1) {
        return ResponseBody.fromBytes(
          utf8.encode('cached-epub'),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/epub+zip'],
          },
        );
      }
      throw StateError('The server should not be called for a cached file.');
    });
    final client = ApiClient(baseUrl: 'http://test:8000', dio: dio);
    final cache = CacheStore(db);
    final fileCache = FileCache(
      client: client,
      cache: cache,
      directoryProvider: () async => Directory('${temp.path}/offline'),
    );
    final work = _work();
    final file = work.files.single;
    final cached = await fileCache.download(
      work.id,
      file.format,
      version: '${file.size}:${file.downloadedAt}',
    );
    final storage = _FakeFolderStorage();
    final exporter = LibraryFileExporter(
      client: client,
      fileCache: fileCache,
      storage: storage,
      tempDirectoryProvider: () async => Directory('${temp.path}/exports'),
    );
    await exporter.export(
      work: work,
      file: file,
      folder: const DownloadFolder(uri: 'content://tree/folder', name: 'Books'),
    );
    expect(serverCalls, 1);
    expect(storage.savedSourcePath, cached.localPath);
    expect(File(storage.savedSourcePath!).existsSync(), isTrue);
  });

  test('downloads selected works as one ZIP archive', () async {
    final temp = await Directory.systemTemp.createTemp('ao3-export-archive-test-');
    addTearDown(() => temp.delete(recursive: true));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    var calls = 0;
    final dio = Dio(BaseOptions(baseUrl: 'http://test:8000'));
    dio.httpClientAdapter = _FakeAdapter((options) {
      calls += 1;
      expect(options.path, '/api/library/export');
      expect(options.method, 'POST');
      final body = options.data as Map;
      expect(body['format'], 'html');
      expect(body['flat'], isTrue);
      expect((body['items'] as List), hasLength(2));
      final bytes = utf8.encode('PK-zip-bytes');
      return ResponseBody.fromBytes(
        Uint8List.fromList(bytes),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/zip'],
          'x-exported-works': ['2'],
          'x-skipped-works': ['1'],
        },
      );
    });
    final client = ApiClient(baseUrl: 'http://test:8000', dio: dio);
    final cache = CacheStore(db);
    final fileCache = FileCache(
      client: client,
      cache: cache,
      directoryProvider: () async => Directory('${temp.path}/offline'),
    );
    final storage = _FakeFolderStorage();
    final exportDir = Directory('${temp.path}/exports');
    final exporter = LibraryFileExporter(
      client: client,
      fileCache: fileCache,
      storage: storage,
      tempDirectoryProvider: () async => exportDir,
    );
    final result = await exporter.exportArchive(
      items: [
        {'source': 'ao3', 'id': 1001},
        {'source': 'ffn', 'id': 2001},
      ],
      format: 'html',
      flat: true,
      folder: const DownloadFolder(uri: 'content://tree/folder', name: 'AO3 Books'),
    );
    expect(calls, 1);
    expect(result.fileName, 'ao3downloader-html.zip');
    expect(result.folderName, 'AO3 Books');
    expect(result.exportedWorks, 2);
    expect(result.skippedWorks, 1);
    expect(storage.savedMimeType, 'application/zip');
    expect(storage.savedContent, 'PK-zip-bytes');
    expect(exportDir.existsSync() ? exportDir.listSync() : const [], isEmpty);
  });

  test('builds safe, collision-resistant export file names', () {
    final work = _work(id: 42, title: 'A/B: C?');
    final file = work.files.single;
    expect(LibraryFileExporter.exportFileName(work, file), contains('(42).epub'));
    expect(LibraryFileExporter.exportFileName(work, file), isNot(contains('/')));
  });

  test('long export names keep the work id', () {
    final work = _work(id: 42, title: '長' * 300);
    final file = LibraryFile.fromJson(const {'format': 'epub'});
    final name = LibraryFileExporter.exportFileName(work, file);
    expect(name, endsWith('(42).epub'));
    expect(utf8.encode(name).length, lessThan(255));
  });
}
