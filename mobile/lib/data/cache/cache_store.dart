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

  Future<Map<String, dynamic>?> getLibraryWork(String serverUrl, int workId) async {
    final row = await (_db.select(_db.libraryWorksCache)
          ..where((table) => table.serverUrl.equals(serverUrl) & table.workId.equals(workId)))
        .getSingleOrNull();
    if (row == null) return null;
    try {
      final decoded = jsonDecode(row.payloadJson);
      if (decoded is Map) {
        return decoded.map((key, value) => MapEntry('$key', value));
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  Future<void> putOfflineFile({
    required String serverUrl,
    required int workId,
    required String format,
    required String localPath,
    required int size,
  }) async {
    await _db
        .into(_db.offlineFiles)
        .insertOnConflictUpdate(
          OfflineFilesCompanion(
            serverUrl: Value(serverUrl),
            workId: Value(workId),
            format: Value(format),
            localPath: Value(localPath),
            size: Value(size),
            downloadedAt: Value(DateTime.now().toUtc()),
          ),
        );
  }

  Future<OfflineFileRecord?> getOfflineFile(String serverUrl, int workId, String format) async {
    final row = await (_db.select(_db.offlineFiles)
          ..where(
            (table) =>
                table.serverUrl.equals(serverUrl) &
                table.workId.equals(workId) &
                table.format.equals(format),
          ))
        .getSingleOrNull();
    if (row == null) return null;
    return OfflineFileRecord(
      workId: row.workId,
      format: row.format,
      localPath: row.localPath,
      size: row.size,
      downloadedAt: row.downloadedAt,
    );
  }

  Future<List<OfflineFileRecord>> listOfflineFiles(String serverUrl, int workId) async {
    final rows = await (_db.select(_db.offlineFiles)
          ..where((table) => table.serverUrl.equals(serverUrl) & table.workId.equals(workId)))
        .get();
    return [
      for (final row in rows)
        OfflineFileRecord(
          workId: row.workId,
          format: row.format,
          localPath: row.localPath,
          size: row.size,
          downloadedAt: row.downloadedAt,
        ),
    ];
  }

  Future<void> deleteOfflineFile(String serverUrl, int workId, String format) async {
    await (_db.delete(_db.offlineFiles)
          ..where(
            (table) =>
                table.serverUrl.equals(serverUrl) &
                table.workId.equals(workId) &
                table.format.equals(format),
          ))
        .go();
  }


  Future<void> putPendingProgress({
    required String serverUrl,
    required int workId,
    required int chapterIndex,
    required double scrollPercent,
    required String? chapterTitle,
  }) async {
    await _db
        .into(_db.pendingProgress)
        .insertOnConflictUpdate(
          PendingProgressCompanion(
            serverUrl: Value(serverUrl),
            workId: Value(workId),
            chapterIndex: Value(chapterIndex),
            scrollPercent: Value(scrollPercent),
            chapterTitle: Value(chapterTitle),
            updatedAt: Value(DateTime.now().toUtc()),
          ),
        );
  }

  Future<List<PendingProgressRecord>> listPendingProgress(String serverUrl) async {
    final rows = await (_db.select(_db.pendingProgress)
          ..where((table) => table.serverUrl.equals(serverUrl))
          ..orderBy([(table) => OrderingTerm(expression: table.updatedAt)]))
        .get();
    return [
      for (final row in rows)
        PendingProgressRecord(
          workId: row.workId,
          chapterIndex: row.chapterIndex,
          scrollPercent: row.scrollPercent,
          chapterTitle: row.chapterTitle,
        ),
    ];
  }

  Future<void> deletePendingProgress(String serverUrl, int workId) async {
    await (_db.delete(_db.pendingProgress)
          ..where((table) => table.serverUrl.equals(serverUrl) & table.workId.equals(workId)))
        .go();
  }

  Future<CacheSummary> summary() async {
    final responses = await _db.select(_db.cachedResponses).get();
    final works = await _db.select(_db.libraryWorksCache).get();
    final pending = await _db.select(_db.pendingProgress).get();
    final offline = await _db.select(_db.offlineFiles).get();
    return CacheSummary(
      responseEntries: responses.length,
      cachedWorks: works.length,
      pendingProgress: pending.length,
      offlineFiles: offline.length,
    );
  }

  Future<void> clear() async {
    await _db.transaction(() async {
      await _db.delete(_db.cachedResponses).go();
      await _db.delete(_db.libraryWorksCache).go();
      await _db.delete(_db.pendingProgress).go();
      await _db.delete(_db.offlineFiles).go();
    });
  }
}

final class OfflineFileRecord {
  const OfflineFileRecord({
    required this.workId,
    required this.format,
    required this.localPath,
    required this.size,
    required this.downloadedAt,
  });

  final int workId;
  final String format;
  final String localPath;
  final int size;
  final DateTime downloadedAt;
}

final class PendingProgressRecord {
  const PendingProgressRecord({
    required this.workId,
    required this.chapterIndex,
    required this.scrollPercent,
    required this.chapterTitle,
  });

  final int workId;
  final int chapterIndex;
  final double scrollPercent;
  final String? chapterTitle;
}

final class CacheSummary {
  const CacheSummary({
    required this.responseEntries,
    required this.cachedWorks,
    required this.pendingProgress,
    this.offlineFiles = 0,
  });

  final int responseEntries;
  final int cachedWorks;
  final int pendingProgress;
  final int offlineFiles;

  int get totalEntries => responseEntries + cachedWorks;
}
