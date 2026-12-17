import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ao3downloader_mobile/app/providers.dart';
import 'package:ao3downloader_mobile/core/api_client.dart';
import 'package:ao3downloader_mobile/data/cache/app_database.dart';
import 'package:ao3downloader_mobile/data/cache/cache_store.dart';
import 'package:ao3downloader_mobile/data/models/server_meta.dart';
import 'package:ao3downloader_mobile/data/repositories/search_repository.dart';
import 'package:ao3downloader_mobile/features/search/search_providers.dart';
import 'package:ao3downloader_mobile/features/search/search_screen.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

ServerMeta sampleMeta() => ServerMeta.fromJson(const {
  'version': '0.1.0',
  'host': '0.0.0.0',
  'port': 8000,
  'formats': ['html', 'epub', 'pdf', 'mobi', 'azw3'],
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

void main() {
  testWidgets('search screen shows results and selection actions', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final dio = Dio(BaseOptions(baseUrl: 'http://test:8000'));
    dio.httpClientAdapter = _FakeAdapter((options) {
      return ResponseBody.fromString(
        jsonEncode({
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
            },
          ],
          'total': 1,
          'page': 1,
          'pages': 1,
          'per_page': 20,
          'cached': false,
          'filters': {'query': '', 'page': 1},
        }),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    });
    final repository = SearchRepository(
      ApiClient(baseUrl: 'http://test:8000', dio: dio),
      CacheStore(db),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          searchRepositoryProvider.overrideWithValue(repository),
          metaProvider.overrideWith((ref) async => sampleMeta()),
        ],
        child: const MaterialApp(home: Scaffold(body: SearchScreen())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Search AO3'), findsOneWidget);
    expect(find.text('Paste AO3 link, search URL, or work ID'), findsOneWidget);
    expect(find.text('Find your next read'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Search'));
    await tester.pumpAndSettle();

    expect(find.text('The First Work'), findsOneWidget);
    expect(find.textContaining('1 result'), findsOneWidget);
    expect(find.textContaining('Download selected'), findsOneWidget);
  });
}
