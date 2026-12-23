import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ao3downloader_mobile/app/providers.dart';
import 'package:ao3downloader_mobile/core/api_client.dart';
import 'package:ao3downloader_mobile/core/api_exception.dart';
import 'package:ao3downloader_mobile/core/device_storage.dart';
import 'package:ao3downloader_mobile/core/preferences/app_preferences.dart';
import 'package:ao3downloader_mobile/data/cache/app_database.dart';
import 'package:ao3downloader_mobile/data/cache/cache_store.dart';
import 'package:ao3downloader_mobile/data/cache/file_cache.dart';
import 'package:ao3downloader_mobile/data/models/library_work.dart';
import 'package:ao3downloader_mobile/data/models/server_meta.dart';
import 'package:ao3downloader_mobile/data/repositories/library_repository.dart';
import 'package:ao3downloader_mobile/data/services/library_file_exporter.dart';
import 'package:ao3downloader_mobile/features/library/library_providers.dart';
import 'package:ao3downloader_mobile/features/library/library_screen.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ServerMeta _sampleMeta() => ServerMeta.fromJson(const {
  'version': '0.1.0',
  'host': '0.0.0.0',
  'port': 8000,
  'formats': ['html', 'epub'],
  'default_formats': ['html'],
  'bulk_limit': 50,
  'bulk_max': 200,
  'bulk_collect_max': 10000,
  'job_workers': 2,
  'concurrency': 2,
  'min_interval': 5,
  'timeout': 30,
  'retries': 2,
  'user_agent': 'TestAgent',
  'ratings': [],
  'warnings': [],
  'categories': [],
  'languages': [],
  'sort_columns': [],
  'sort_directions': [],
});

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

ResponseBody _json(Object body) => ResponseBody.fromString(
  jsonEncode(body),
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

final class _FakeStorage implements UserFolderStorage {
  int pickCalls = 0;

  @override
  Future<DownloadFolder?> pickFolder() async {
    pickCalls += 1;
    return const DownloadFolder(uri: 'content://tree/books', name: 'AO3 Books');
  }

  @override
  Future<SavedFolderFile> saveFile({
    required String treeUri,
    required String sourcePath,
    required String fileName,
    required String mimeType,
  }) async {
    return SavedFolderFile(uri: '$treeUri/$fileName', name: fileName);
  }

  @override
  Future<void> releaseFolder(String treeUri) async {}
}

final class _FakeExporter extends LibraryFileExporter {
  _FakeExporter({required super.client, required super.fileCache, required super.storage});

  String? exportedTreeUri;
  String? exportedFolderName;
  String? exportedWorkTitle;
  String? exportedFormat;
  List<Map<String, Object?>>? archiveItems;
  String? archiveFormat;
  String? archiveFolderUri;
  bool? archiveFlat;
  Completer<ExportedLibraryArchive>? archiveCompleter;
  CancelToken? lastCancelToken;

  @override
  Future<ExportedLibraryArchive> exportArchive({
    required List<Map<String, Object?>> items,
    required String format,
    required DownloadFolder folder,
    bool flat = false,
    void Function(double? progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    archiveItems = items;
    archiveFormat = format;
    archiveFolderUri = folder.uri;
    archiveFlat = flat;
    lastCancelToken = cancelToken;
    if (archiveCompleter != null) {
      cancelToken?.whenCancel.then((_) {
        if (!archiveCompleter!.isCompleted) {
          archiveCompleter!.completeError(const RequestCancelledException());
        }
      });
      return archiveCompleter!.future;
    }
    onProgress?.call(1);
    return ExportedLibraryArchive(
      fileName: 'ao3downloader-$format.zip',
      folderName: folder.name,
      uri: '${folder.uri}/archive.zip',
      exportedWorks: items.length,
      skippedWorks: 0,
    );
  }

  @override
  Future<ExportedLibraryFile> export({
    required LibraryWork work,
    required LibraryFile file,
    required DownloadFolder folder,
    void Function(double? progress)? onProgress,
  }) async {
    onProgress?.call(1);
    exportedTreeUri = folder.uri;
    exportedFolderName = folder.name;
    exportedWorkTitle = work.title;
    exportedFormat = file.format;
    return ExportedLibraryFile(
      fileName: LibraryFileExporter.exportFileName(work, file),
      folderName: folder.name,
      uri: '${folder.uri}/export',
    );
  }
}

void main() {
  testWidgets('library details saves a file to a user-chosen folder', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final temp = Directory.systemTemp.createTempSync('ao3-folder-export-test-');
    addTearDown(() => temp.deleteSync(recursive: true));
    SharedPreferences.setMockInitialValues({});
    final prefs = AppPreferences(await SharedPreferences.getInstance());

    final dio = Dio(BaseOptions(baseUrl: 'http://test:8000'));
    dio.httpClientAdapter = _FakeAdapter((options) {
      if (options.path == '/api/library/search') {
        return _json({
          'works': [
            {
              'id': 1001,
              'title': 'The First Work',
              'authors': ['alice'],
              'fandoms': ['Example Fandom'],
              'rating': 'Explicit',
              'archive_warnings': [],
              'categories': ['M/M'],
              'characters': [],
              'relationships': [],
              'additional_tags': ['Fluff'],
              'word_count': 12345,
              'chapters_current': 3,
              'chapters_total': 3,
              'complete': true,
              'summary': 'A summary of the first work.',
              'kudos': 200,
              'hits': 4000,
              'bookmarks': 30,
              'comments': 10,
              'restricted': false,
              'url': 'https://archiveofourown.org/works/1001',
              'folder': 'Example Fandom/alice/The First Work (1001)',
              'files': [
                {
                  'format': 'html',
                  'relative_path': 'Example Fandom/alice/The First Work (1001)/The First Work.html',
                  'size': 1234,
                  'downloaded_at': '2026-01-01T10:00:00+00:00',
                  'origin': 'ao3',
                },
              ],
            },
          ],
          'total': 1,
          'page': 1,
          'pages': 1,
          'per_page': 20,
          'filters': {'page': 1},
        });
      }
      if (options.path == '/api/library/facets') {
        return _json({
          'fandoms': [
            {'name': 'Example Fandom', 'count': 1},
          ],
          'total_works': 1,
        });
      }
      if (options.path == '/api/library/works/1001/files/html') {
        return ResponseBody.fromBytes(
          utf8.encode('<html>book</html>'),
          200,
          headers: {
            Headers.contentTypeHeader: ['text/html'],
          },
        );
      }
      return _json({'detail': 'unexpected ${options.path}'});
    });

    final client = ApiClient(baseUrl: 'http://test:8000', dio: dio);
    final cache = CacheStore(db);
    final repository = LibraryRepository(client, cache);
    final fileCache = FileCache(
      client: client,
      cache: cache,
      directoryProvider: () async => Directory('${temp.path}/offline'),
    );
    final storage = _FakeStorage();
    final exporter = _FakeExporter(client: client, fileCache: fileCache, storage: storage);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          preferencesProvider.overrideWithValue(prefs),
          metaProvider.overrideWith((ref) async => _sampleMeta()),
          libraryRepositoryProvider.overrideWithValue(repository),
          fileCacheProvider.overrideWithValue(fileCache),
          deviceStorageProvider.overrideWithValue(storage),
          fileExporterProvider.overrideWithValue(exporter),
        ],
        child: const MaterialApp(home: Scaffold(body: LibraryScreen())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save to folder'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(storage.pickCalls, 1);
    expect(exporter.exportedTreeUri, 'content://tree/books');
    expect(exporter.exportedFolderName, 'AO3 Books');
    expect(exporter.exportedWorkTitle, 'The First Work');
    expect(exporter.exportedFormat, 'html');
    expect(prefs.downloadFolder?.name, 'AO3 Books');
    expect(find.textContaining('AO3 Books'), findsWidgets);
  });

  testWidgets('library screen saves selected works as one archive', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final temp = Directory.systemTemp.createTempSync('ao3-selected-archive-test-');
    addTearDown(() => temp.deleteSync(recursive: true));
    SharedPreferences.setMockInitialValues({});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    final dio = Dio(BaseOptions(baseUrl: 'http://test:8000'));
    dio.httpClientAdapter = _FakeAdapter((options) {
      if (options.path == '/api/library/search') {
        return _json({
          'works': [
            {
              'id': 1001,
              'title': 'The First Work',
              'authors': ['alice'],
              'fandoms': ['Example Fandom'],
              'rating': 'Explicit',
              'archive_warnings': [],
              'categories': ['M/M'],
              'characters': [],
              'relationships': [],
              'additional_tags': ['Fluff'],
              'word_count': 12345,
              'chapters_current': 3,
              'chapters_total': 3,
              'complete': true,
              'summary': 'A summary of the first work.',
              'kudos': 200,
              'hits': 4000,
              'bookmarks': 30,
              'comments': 10,
              'restricted': false,
              'url': 'https://archiveofourown.org/works/1001',
              'folder': 'Example Fandom/alice/The First Work (1001)',
              'files': [
                {
                  'format': 'html',
                  'relative_path': 'Example Fandom/alice/The First Work (1001)/The First Work.html',
                  'size': 1234,
                  'downloaded_at': '2026-01-01T10:00:00+00:00',
                  'origin': 'ao3',
                },
              ],
            },
          ],
          'total': 1,
          'page': 1,
          'pages': 1,
          'per_page': 20,
          'filters': {'page': 1},
        });
      }
      if (options.path == '/api/library/facets') {
        return _json({'fandoms': [], 'total_works': 1});
      }
      return _json({'detail': 'unexpected ${options.path}'});
    });
    final client = ApiClient(baseUrl: 'http://test:8000', dio: dio);
    final cache = CacheStore(db);
    final repository = LibraryRepository(client, cache);
    final fileCache = FileCache(
      client: client,
      cache: cache,
      directoryProvider: () async => Directory('${temp.path}/offline'),
    );
    final storage = _FakeStorage();
    final exporter = _FakeExporter(client: client, fileCache: fileCache, storage: storage);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          preferencesProvider.overrideWithValue(prefs),
          metaProvider.overrideWith((ref) async => _sampleMeta()),
          libraryRepositoryProvider.overrideWithValue(repository),
          fileCacheProvider.overrideWithValue(fileCache),
          deviceStorageProvider.overrideWithValue(storage),
          fileExporterProvider.overrideWithValue(exporter),
        ],
        child: const MaterialApp(home: Scaffold(body: LibraryScreen())),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Checkbox).last);
    await tester.pump();
    expect(find.text('Save selected (1)'), findsOneWidget);
    await tester.tap(find.text('Save selected (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Format'), findsOneWidget);
    await tester.tap(find.text('Save ZIP'));
    await tester.pumpAndSettle();

    expect(exporter.archiveFormat, 'html');
    expect(exporter.archiveFlat, isFalse);
    expect(exporter.archiveFolderUri, 'content://tree/books');
    expect(exporter.archiveItems, [
      {'source': 'ao3', 'id': 1001},
    ]);
    expect(find.textContaining('ao3downloader-html.zip'), findsWidgets);
  });

  testWidgets('library screen can cancel saving selected works', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final temp = Directory.systemTemp.createTempSync('ao3-selected-archive-cancel-test-');
    addTearDown(() => temp.deleteSync(recursive: true));
    SharedPreferences.setMockInitialValues({});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    final dio = Dio(BaseOptions(baseUrl: 'http://test:8000'));
    dio.httpClientAdapter = _FakeAdapter((options) {
      if (options.path == '/api/library/search') {
        return _json({
          'works': [
            {
              'id': 1001,
              'title': 'The First Work',
              'authors': ['alice'],
              'fandoms': ['Example Fandom'],
              'rating': 'Explicit',
              'archive_warnings': [],
              'categories': ['M/M'],
              'characters': [],
              'relationships': [],
              'additional_tags': ['Fluff'],
              'word_count': 12345,
              'chapters_current': 3,
              'chapters_total': 3,
              'complete': true,
              'summary': 'A summary of the first work.',
              'kudos': 200,
              'hits': 4000,
              'bookmarks': 30,
              'comments': 10,
              'restricted': false,
              'url': 'https://archiveofourown.org/works/1001',
              'folder': 'Example Fandom/alice/The First Work (1001)',
              'files': [
                {
                  'format': 'html',
                  'relative_path': 'Example Fandom/alice/The First Work (1001)/The First Work.html',
                  'size': 1234,
                  'downloaded_at': '2026-01-01T10:00:00+00:00',
                  'origin': 'ao3',
                },
              ],
            },
          ],
          'total': 1,
          'page': 1,
          'pages': 1,
          'per_page': 20,
          'filters': {'page': 1},
        });
      }
      if (options.path == '/api/library/facets') {
        return _json({'fandoms': [], 'total_works': 1});
      }
      return _json({'detail': 'unexpected ${options.path}'});
    });
    final client = ApiClient(baseUrl: 'http://test:8000', dio: dio);
    final cache = CacheStore(db);
    final repository = LibraryRepository(client, cache);
    final fileCache = FileCache(
      client: client,
      cache: cache,
      directoryProvider: () async => Directory('${temp.path}/offline'),
    );
    final storage = _FakeStorage();
    final exporter = _FakeExporter(client: client, fileCache: fileCache, storage: storage)
      ..archiveCompleter = Completer<ExportedLibraryArchive>();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          preferencesProvider.overrideWithValue(prefs),
          metaProvider.overrideWith((ref) async => _sampleMeta()),
          libraryRepositoryProvider.overrideWithValue(repository),
          fileCacheProvider.overrideWithValue(fileCache),
          deviceStorageProvider.overrideWithValue(storage),
          fileExporterProvider.overrideWithValue(exporter),
        ],
        child: const MaterialApp(home: Scaffold(body: LibraryScreen())),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Checkbox).last);
    await tester.pump();
    await tester.tap(find.text('Save selected (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save ZIP'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Cancel save'), findsOneWidget);
    await tester.tap(find.text('Cancel save'));
    await tester.pumpAndSettle();

    expect(exporter.lastCancelToken?.isCancelled, isTrue);
    expect(find.textContaining('Save cancelled'), findsOneWidget);
    expect(find.text('Save selected (1)'), findsOneWidget);
  });
}
