import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ao3downloader_mobile/app/providers.dart';
import 'package:ao3downloader_mobile/core/api_client.dart';
import 'package:ao3downloader_mobile/data/cache/app_database.dart';
import 'package:ao3downloader_mobile/data/cache/cache_store.dart';
import 'package:ao3downloader_mobile/data/cache/file_cache.dart';
import 'package:ao3downloader_mobile/data/models/server_meta.dart';
import 'package:ao3downloader_mobile/data/repositories/library_repository.dart';
import 'package:ao3downloader_mobile/features/library/library_providers.dart';
import 'package:ao3downloader_mobile/features/library/library_screen.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

ServerMeta sampleMeta() => ServerMeta.fromJson(const {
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

ResponseBody _json(Object body) {
  return ResponseBody.fromString(
    jsonEncode(body),
    200,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
    },
  );
}

Map<String, dynamic> _workJson(int id) {
  return {
    'id': id,
    'title': 'Work $id',
    'authors': ['alice'],
    'fandoms': ['Example Fandom'],
    'rating': 'Explicit',
    'archive_warnings': [],
    'categories': ['M/M'],
    'characters': [],
    'relationships': [],
    'additional_tags': ['Fluff'],
    'word_count': 1000,
    'chapters_current': 1,
    'chapters_total': 1,
    'complete': true,
    'summary': 'Summary $id.',
    'kudos': 10,
    'hits': 20,
    'bookmarks': 1,
    'comments': 1,
    'restricted': false,
    'url': 'https://archiveofourown.org/works/$id',
    'folder': 'Example Fandom/alice/Work $id ($id)',
    'files': [
      {
        'format': 'html',
        'relative_path': 'Example Fandom/alice/Work $id ($id)/Work $id.html',
        'size': 100,
        'downloaded_at': '2026-01-01T10:00:00+00:00',
        'origin': 'ao3',
      },
    ],
  };
}

void main() {
  testWidgets('library screen lists works and opens details with files', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final temp = Directory.systemTemp.createTempSync('ao3-library-test-');
    addTearDown(() => temp.deleteSync(recursive: true));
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
      return _json({'detail': 'unexpected'});
    });
    final client = ApiClient(baseUrl: 'http://test:8000', dio: dio);
    final cache = CacheStore(db);
    final repository = LibraryRepository(client, cache);
    final fileCache = FileCache(
      client: client,
      cache: cache,
      directoryProvider: () async => temp,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          metaProvider.overrideWith((ref) async => sampleMeta()),
          libraryRepositoryProvider.overrideWithValue(repository),
          fileCacheProvider.overrideWithValue(fileCache),
        ],
        child: const MaterialApp(home: Scaffold(body: LibraryScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Library'), findsOneWidget);
    expect(find.text('The First Work'), findsOneWidget);
    expect(find.text('Details'), findsOneWidget);
    expect(find.text('Read'), findsOneWidget);

    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();
    expect(find.text('Files'), findsOneWidget);
    expect(find.text('Save offline'), findsOneWidget);
    expect(find.text('Save to folder'), findsOneWidget);
    expect(find.text('Convert EPUB'), findsWidgets);
  });

  for (final oldServer in [false, true]) {
    testWidgets('select all filtered covers every page (old server: $oldServer)', (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final temp = Directory.systemTemp.createTempSync('ao3-library-select-all-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final searchBodies = <Map<String, dynamic>>[];
      final dio = Dio(BaseOptions(baseUrl: 'http://test:8000'));
      dio.httpClientAdapter = _FakeAdapter((options) {
        if (options.path == '/api/library/search') {
          final body = Map<String, dynamic>.from(options.data as Map);
          searchBodies.add(body);
          final page = body['page'] as int? ?? 1;
          final perPage = body['per_page'] as int? ?? 20;
          final all = [for (var id = 1001; id <= 1025; id += 1) _workJson(id)];
          final start = (page - 1) * perPage;
          final works = start >= all.length
              ? const <Map<String, dynamic>>[]
              : all.skip(start).take(perPage).toList();
          return _json({
            'works': works,
            'total': all.length,
            'page': page,
            'pages': (all.length + perPage - 1) ~/ perPage,
            'per_page': perPage,
            'filters': {'page': page},
          });
        }
        if (options.path == '/api/library/select') {
          if (oldServer) return ResponseBody.fromString('{"detail":"Not Found"}', 404);
          return _json({
            'works': [
              for (var id = 1001; id <= 1025; id += 1)
                {
                  'source': 'ao3',
                  'id': id,
                  'title': 'Work $id',
                  'files': [
                    {'format': 'html'},
                  ],
                },
            ],
          });
        }
        if (options.path == '/api/library/facets') {
          return _json({'fandoms': [], 'total_works': 25});
        }
        return _json({'detail': 'unexpected'});
      });
      final client = ApiClient(baseUrl: 'http://test:8000', dio: dio);
      final cache = CacheStore(db);
      final repository = LibraryRepository(client, cache);
      final fileCache = FileCache(
        client: client,
        cache: cache,
        directoryProvider: () async => temp,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            metaProvider.overrideWith((ref) async => sampleMeta()),
            libraryRepositoryProvider.overrideWithValue(repository),
            fileCacheProvider.overrideWithValue(fileCache),
          ],
          child: const MaterialApp(home: Scaffold(body: LibraryScreen())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Select all filtered'), findsOneWidget);
      await tester.tap(find.text('Select all filtered'));
      await tester.pumpAndSettle();

      expect(find.text('Convert selected (25)'), findsOneWidget);
      expect(find.text('Save selected (25)'), findsOneWidget);
      expect(
        searchBodies.any((body) => body['per_page'] == 100 && body['page'] == 1),
        oldServer,
      );
    });
  }

  testWidgets('shelf, quick search, reading status, and tags drive the filters', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final searches = <Map<String, dynamic>>[];
    final dio = Dio(BaseOptions(baseUrl: 'http://test:8000'));
    dio.httpClientAdapter = _FakeAdapter((options) {
      if (options.path != '/api/library/search') {
        return _json({'fandoms': [], 'total_works': 1});
      }
      final body = Map<String, dynamic>.from(options.data as Map);
      final filters = Map<String, dynamic>.from(body['filters'] as Map);
      if (body['per_page'] != 10) searches.add(filters);
      return _json({
        'works': [
          {
            ..._workJson(1),
            'chapters_current': 2,
            'progress': {'chapter_index': 0, 'scroll_percent': 50, 'chapter_title': 'Start'},
            'reading_status': 'reading',
          },
        ],
        'total': 1,
        'page': 1,
        'pages': 1,
        'per_page': body['per_page'],
        'filters': filters,
      });
    });
    final client = ApiClient(baseUrl: 'http://test:8000', dio: dio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          metaProvider.overrideWith((ref) async => sampleMeta()),
          libraryRepositoryProvider.overrideWithValue(LibraryRepository(client, CacheStore(db))),
        ],
        child: const MaterialApp(home: Scaffold(body: LibraryScreen())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('25% · Start'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'moon');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(searches.last['query'], 'moon');
    expect(find.text('Filters (1)'), findsOneWidget);
    expect(find.textContaining('25% · Start'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Finished'));
    await tester.pumpAndSettle();
    expect(searches.last['reading_status'], 'finished');
    expect(searches.last['query'], 'moon');

    await tester.scrollUntilVisible(
      find.text('Fluff'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Fluff'));
    await tester.pumpAndSettle();
    expect(searches.last['freeform_names'], ['Fluff']);
    expect(searches.last['query'], '');
    expect(searches.last['reading_status'], '');
  });

  testWidgets('updating a large selection asks first', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    var updates = 0;
    final dio = Dio(BaseOptions(baseUrl: 'http://test:8000'));
    dio.httpClientAdapter = _FakeAdapter((options) {
      if (options.path == '/api/library/update') updates += 1;
      if (options.path == '/api/library/select') {
        return _json({
          'works': [
            for (var id = 1; id <= 150; id += 1) {'source': 'ao3', 'id': id, 'title': 'Work $id'},
          ],
        });
      }
      return _json({
        'works': [_workJson(1)],
        'total': 150,
        'page': 1,
        'pages': 8,
        'per_page': 20,
        'filters': {'page': 1},
      });
    });
    final client = ApiClient(baseUrl: 'http://test:8000', dio: dio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          metaProvider.overrideWith((ref) async => sampleMeta()),
          libraryRepositoryProvider.overrideWithValue(LibraryRepository(client, CacheStore(db))),
        ],
        child: const MaterialApp(home: Scaffold(body: LibraryScreen())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select all filtered'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Update selected (150)'));
    await tester.tap(find.text('Update selected (150)'));
    await tester.pumpAndSettle();
    expect(find.text('Update 150 works?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(updates, 0);
  });
}
