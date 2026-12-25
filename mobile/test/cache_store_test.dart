import 'package:ao3downloader_mobile/data/cache/app_database.dart';
import 'package:ao3downloader_mobile/data/cache/cache_store.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late CacheStore store;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    store = CacheStore(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('stores, reads, and clears cached responses', () async {
    await store.putResponse('server|GET|/api/meta', {'version': '0.1.0'});
    expect(await store.getResponse('server|GET|/api/meta'), {'version': '0.1.0'});
    expect(await store.getResponse('missing'), isNull);

    final summary = await store.summary();
    expect(summary.responseEntries, 1);
    expect(summary.totalEntries, 1);

    await store.clear();
    expect(await store.getResponse('server|GET|/api/meta'), isNull);
  });

  test('clearing the cache keeps unsent reading progress', () async {
    await store.putPendingProgress(
      serverUrl: 'http://host:8000',
      workId: 1,
      chapterIndex: 2,
      scrollPercent: 40,
      chapterTitle: null,
    );
    await store.clear();
    expect(await store.listPendingProgress('http://host:8000'), hasLength(1));
  });

  test('keeps only the newest cached responses', () async {
    for (var i = 0; i < CacheStore.maxResponseEntries + 3; i++) {
      await store.putResponse('k$i', {'i': i});
    }
    expect((await store.summary()).responseEntries, CacheStore.maxResponseEntries);
    expect(await store.getResponse('k${CacheStore.maxResponseEntries + 2}'), isNotNull);
  });

  test('stores cached library work snapshots', () async {
    await store.putLibraryWork('http://host:8000', 1001, {'title': 'A work'});
    final summary = await store.summary();
    expect(summary.cachedWorks, 1);
  });
}
