import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ao3downloader_mobile/app/providers.dart';
import 'package:ao3downloader_mobile/core/api_client.dart';
import 'package:ao3downloader_mobile/core/preferences/app_preferences.dart';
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
import 'package:shared_preferences/shared_preferences.dart';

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

ServerMeta _multiSourceMeta() => ServerMeta.fromJson(const {
  'version': '0.2.0',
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
  'sources': [
    {
      'id': 'ao3',
      'name': 'Archive of Our Own',
      'enabled': true,
      'formats': ['html', 'epub'],
      'capabilities': {'search': true, 'bulk': true, 'autocomplete': true, 'auth': true},
      'min_interval': 5,
      'timeout': 30,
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
      'timeout': 30,
      'retries': 2,
      'concurrency': 1,
      'job_workers': 1,
      'bulk_limit': 50,
      'bulk_max': 200,
      'bulk_collect_max': 10000,
    },
  ],
});

void main() {
  testWidgets('search screen switches to FanFiction.Net and shows source badge', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    SharedPreferences.setMockInitialValues({});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    final bodies = <Map<String, dynamic>>[];
    final dio = Dio(BaseOptions(baseUrl: 'http://test:8000'));
    dio.httpClientAdapter = _FakeAdapter((options) {
      if (options.path == '/api/search') {
        final body = options.data is Map
            ? Map<String, dynamic>.from(options.data as Map)
            : <String, dynamic>{};
        bodies.add(body);
        final source = '${body['source'] ?? 'ao3'}';
        return ResponseBody.fromString(
          jsonEncode({
            'source': source,
            'works': [
              {
                'id': source == 'ffn' ? 2001 : 1001,
                'source': source,
                'title': source == 'ffn' ? 'FFN Story' : 'AO3 Story',
                'authors': ['Writer'],
                'fandoms': ['Example Fandom'],
                'rating': 'T',
                'chapters_current': 1,
                'chapters_total': 1,
                'complete': true,
                'url': source == 'ffn'
                    ? 'https://www.fanfiction.net/s/2001/1/Test-Story'
                    : 'https://archiveofourown.org/works/1001',
              },
            ],
            'total': 1,
            'page': 1,
            'pages': 1,
            'per_page': 50,
            'cached': false,
            'filters': {'source': source, 'page': 1},
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      }
      return ResponseBody.fromString(
        jsonEncode({'results': []}),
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
          preferencesProvider.overrideWithValue(prefs),
          searchRepositoryProvider.overrideWithValue(repository),
          metaProvider.overrideWith((ref) async => _multiSourceMeta()),
        ],
        child: const MaterialApp(home: Scaffold(body: SearchScreen())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Search AO3'), findsOneWidget);
    expect(find.text('FanFiction.Net'), findsOneWidget);

    await tester.tap(find.text('FanFiction.Net'));
    await tester.pumpAndSettle();
    expect(find.text('Search FanFiction.Net'), findsOneWidget);
    expect(prefs.lastSearchSource, 'ffn');

    await tester.tap(find.widgetWithText(OutlinedButton, 'Filters'));
    await tester.pumpAndSettle();
    expect(find.text('FanFiction.Net filters'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Search'));
    await tester.pumpAndSettle();
    expect(find.text('FFN Story'), findsOneWidget);
    expect(find.text('FFN'), findsOneWidget);
    expect(bodies.last['source'], 'ffn');
    final ffnFilters = bodies.last['filters'] as Map;
    expect(ffnFilters['source'], 'ffn');
  });
}
