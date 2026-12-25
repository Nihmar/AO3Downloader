import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ao3downloader_mobile/app/providers.dart';
import 'package:ao3downloader_mobile/core/api_client.dart';
import 'package:ao3downloader_mobile/core/preferences/app_preferences.dart';
import 'package:ao3downloader_mobile/data/cache/app_database.dart';
import 'package:ao3downloader_mobile/data/cache/cache_store.dart';
import 'package:ao3downloader_mobile/data/cache/file_cache.dart';
import 'package:ao3downloader_mobile/data/repositories/reader_repository.dart';
import 'package:ao3downloader_mobile/features/reader/reader_providers.dart';
import 'package:ao3downloader_mobile/features/reader/reader_screen.dart';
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

void main() {
  testWidgets('reader renders HTML chapters, contents, and navigation', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final temp = Directory.systemTemp.createTempSync('ao3-reader-screen-test-');
    addTearDown(() => temp.deleteSync(recursive: true));
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final dio = Dio(BaseOptions(baseUrl: 'http://test:8000'));
    final saved = <Object?>[];
    dio.httpClientAdapter = _FakeAdapter((options) {
      if (options.path.endsWith('/progress')) saved.add(options.data);
      return ResponseBody.fromString(
        jsonEncode({
          'title': 'Test Work',
          'authors': ['Author One'],
          'intro_html': '<p>Short summary.</p>',
          'chapters': [
            {'title': 'Chapter 1: Start', 'html': '<p>First line.</p>'},
            {'title': 'Chapter 2: Finish', 'html': '<p>Final chapter text.</p>'},
          ],
          'progress': {'chapter_index': 0, 'scroll_percent': 0.0},
          'work': {
            'id': 1001,
            'title': 'Test Work',
            'authors': ['Author One'],
          },
        }),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    });
    final client = ApiClient(baseUrl: 'http://test:8000', dio: dio);
    final cache = CacheStore(db);
    final repo = ReaderRepository(
      client,
      cache,
      FileCache(client: client, cache: cache, directoryProvider: () async => temp),
      isolateHtml: false,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          preferencesProvider.overrideWithValue(AppPreferences(prefs)),
          readerRepositoryProvider.overrideWithValue(repo),
        ],
        child: const MaterialApp(home: ReaderScreen(workId: 1001)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Test Work'), findsOneWidget);
    expect(find.text('Chapter 1: Start'), findsOneWidget);
    expect(find.textContaining('First line.'), findsOneWidget);
    expect(find.text('Previous'), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);

    await tester.tap(find.byTooltip('Text and display'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sepia'));
    await tester.tap(find.text('Serif'));
    await tester.pumpAndSettle();
    expect(prefs.getString('reader_palette'), 'sepia');
    expect(prefs.getBool('reader_serif'), isTrue);
    expect(
      Theme.of(tester.element(find.text('Previous'))).scaffoldBackgroundColor,
      const Color(0xFFF4ECD8),
    );
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Chapter 2: Finish'), findsOneWidget);
    expect(find.textContaining('Final chapter text.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
    expect((saved.last! as Map)['chapter_index'], 1);
    expect((saved.last! as Map)['scroll_percent'], 100);
  });
}
