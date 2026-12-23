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

  testWidgets('select all filtered loads every result page', (tester) async {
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
      isTrue,
    );
  });
}
