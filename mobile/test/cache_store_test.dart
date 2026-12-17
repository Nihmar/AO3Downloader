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

  test('stores cached library work snapshots', () async {
    await store.putLibraryWork('http://host:8000', 1001, {'title': 'A work'});
    final summary = await store.summary();
    expect(summary.cachedWorks, 1);
  });
}
