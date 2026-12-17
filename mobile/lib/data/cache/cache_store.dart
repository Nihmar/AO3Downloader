/// Type-light read-through cache on top of [AppDatabase].
library;

import 'dart:convert';

import 'package:drift/drift.dart';

import 'app_database.dart';

final class CacheStore {
  CacheStore(this._db);

  final AppDatabase _db;

  Future<void> putResponse(String key, Map<String, dynamic> body) async {
    await _db
        .into(_db.cachedResponses)
        .insertOnConflictUpdate(
          CachedResponsesCompanion(
            cacheKey: Value(key),
            bodyJson: Value(jsonEncode(body)),
            fetchedAt: Value(DateTime.now().toUtc()),
          ),
        );
  }

  Future<Map<String, dynamic>?> getResponse(String key) async {
    final row = await (_db.select(
      _db.cachedResponses,
    )..where((table) => table.cacheKey.equals(key))).getSingleOrNull();
    if (row == null) return null;
    try {
      final decoded = jsonDecode(row.bodyJson);
      if (decoded is Map) {
        return decoded.map((key, value) => MapEntry('$key', value));
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  Future<void> putLibraryWork(String serverUrl, int workId, Map<String, dynamic> payload) async {
    await _db
        .into(_db.libraryWorksCache)
        .insertOnConflictUpdate(
          LibraryWorksCacheCompanion(
            serverUrl: Value(serverUrl),
            workId: Value(workId),
            payloadJson: Value(jsonEncode(payload)),
            updatedAt: Value(DateTime.now().toUtc()),
          ),
        );
  }

  Future<CacheSummary> summary() async {
    final responses = await _db.select(_db.cachedResponses).get();
    final works = await _db.select(_db.libraryWorksCache).get();
    final pending = await _db.select(_db.pendingProgress).get();
    return CacheSummary(
      responseEntries: responses.length,
      cachedWorks: works.length,
      pendingProgress: pending.length,
    );
  }

  Future<void> clear() async {
    await _db.transaction(() async {
      await _db.delete(_db.cachedResponses).go();
      await _db.delete(_db.libraryWorksCache).go();
      await _db.delete(_db.pendingProgress).go();
    });
  }
}

final class CacheSummary {
  const CacheSummary({
    required this.responseEntries,
    required this.cachedWorks,
    required this.pendingProgress,
  });

  final int responseEntries;
  final int cachedWorks;
  final int pendingProgress;

  int get totalEntries => responseEntries + cachedWorks;
}
