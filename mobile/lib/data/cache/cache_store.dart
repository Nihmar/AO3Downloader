/// Type-light read-through cache on top of [AppDatabase].
library;

import 'dart:convert';

import 'package:drift/drift.dart';

import 'app_database.dart';

final class CacheStore {
  CacheStore(this._db);

  final AppDatabase _db;

  static const int maxResponseEntries = 500;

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
    await _pruneResponses();
  }

  Future<void> _pruneResponses() async {
    final rows = await (_db.select(_db.cachedResponses)
          ..orderBy([(table) => OrderingTerm(expression: table.fetchedAt)]))
        .get();
    final overflow = rows.length - maxResponseEntries;
    if (overflow <= 0) return;
    for (final row in rows.take(overflow)) {
      await (_db.delete(_db.cachedResponses)
            ..where((table) => table.cacheKey.equals(row.cacheKey)))
          .go();
    }
  }

  Future<void> deleteResponsePrefix(String prefix) async {
    final rows = await (_db.select(_db.cachedResponses)
          ..where((table) => table.cacheKey.like('$prefix%')))
        .get();
    for (final row in rows) {
      await (_db.delete(_db.cachedResponses)
            ..where((table) => table.cacheKey.equals(row.cacheKey)))
          .go();
    }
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

  Future<void> putLibraryWork(
    String serverUrl,
    int workId,
    Map<String, dynamic> payload, {
    String? source,
  }) async {
    final resolvedSource = _normSource(source ?? payload['source']);
    await _db
        .into(_db.libraryWorksCache)
        .insertOnConflictUpdate(
          LibraryWorksCacheCompanion(
            serverUrl: Value(serverUrl),
            source: Value(resolvedSource),
            workId: Value(workId),
            payloadJson: Value(jsonEncode(payload)),
            updatedAt: Value(DateTime.now().toUtc()),
          ),
        );
  }

  Future<void> deleteLibraryWork(
    String serverUrl,
    int workId, {
    String source = 'ao3',
  }) async {
    await (_db.delete(_db.libraryWorksCache)
          ..where(
            (table) =>
                table.serverUrl.equals(serverUrl) &
                table.source.equals(_normSource(source)) &
                table.workId.equals(workId),
          ))
        .go();
  }

  Future<Map<String, dynamic>?> getLibraryWork(
    String serverUrl,
    int workId, {
    String source = 'ao3',
  }) async {
    final row = await (_db.select(_db.libraryWorksCache)
          ..where(
            (table) =>
                table.serverUrl.equals(serverUrl) &
                table.source.equals(_normSource(source)) &
                table.workId.equals(workId),
          ))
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
    String version = '',
    String source = 'ao3',
  }) async {
    await _db
        .into(_db.offlineFiles)
        .insertOnConflictUpdate(
          OfflineFilesCompanion(
            serverUrl: Value(serverUrl),
            source: Value(_normSource(source)),
            workId: Value(workId),
            format: Value(format),
            localPath: Value(localPath),
            size: Value(size),
            version: Value(version),
            downloadedAt: Value(DateTime.now().toUtc()),
          ),
        );
  }

  Future<OfflineFileRecord?> getOfflineFile(
    String serverUrl,
    int workId,
    String format, {
    String source = 'ao3',
  }) async {
    final row = await (_db.select(_db.offlineFiles)
          ..where(
            (table) =>
                table.serverUrl.equals(serverUrl) &
                table.source.equals(_normSource(source)) &
                table.workId.equals(workId) &
                table.format.equals(format),
          ))
        .getSingleOrNull();
    if (row == null) return null;
    return OfflineFileRecord(
      serverUrl: row.serverUrl,
      source: row.source,
      workId: row.workId,
      format: row.format,
      localPath: row.localPath,
      size: row.size,
      version: row.version,
      downloadedAt: row.downloadedAt,
    );
  }

  Future<List<OfflineFileRecord>> listOfflineFiles(
    String serverUrl,
    int workId, {
    String source = 'ao3',
  }) async {
    final rows = await (_db.select(_db.offlineFiles)
          ..where(
            (table) =>
                table.serverUrl.equals(serverUrl) &
                table.source.equals(_normSource(source)) &
                table.workId.equals(workId),
          ))
        .get();
    return [
      for (final row in rows)
        OfflineFileRecord(
          serverUrl: row.serverUrl,
          source: row.source,
          workId: row.workId,
          format: row.format,
          localPath: row.localPath,
          size: row.size,
          version: row.version,
          downloadedAt: row.downloadedAt,
        ),
    ];
  }

  Future<void> deleteOfflineFile(
    String serverUrl,
    int workId,
    String format, {
    String source = 'ao3',
  }) async {
    await (_db.delete(_db.offlineFiles)
          ..where(
            (table) =>
                table.serverUrl.equals(serverUrl) &
                table.source.equals(_normSource(source)) &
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
    String source = 'ao3',
  }) async {
    await _db
        .into(_db.pendingProgress)
        .insertOnConflictUpdate(
          PendingProgressCompanion(
            serverUrl: Value(serverUrl),
            source: Value(_normSource(source)),
            workId: Value(workId),
            chapterIndex: Value(chapterIndex),
            scrollPercent: Value(scrollPercent),
            chapterTitle: Value(chapterTitle),
            updatedAt: Value(DateTime.now().toUtc()),
          ),
        );
  }

  Future<List<PendingProgressRecord>> listPendingProgress(
    String serverUrl, {
    String? source,
  }) async {
    final query = _db.select(_db.pendingProgress)
      ..where((table) => table.serverUrl.equals(serverUrl))
      ..orderBy([(table) => OrderingTerm(expression: table.updatedAt)]);
    if (source != null) {
      query.where((table) => table.source.equals(_normSource(source)));
    }
    final rows = await query.get();
    return [
      for (final row in rows)
        PendingProgressRecord(
          workId: row.workId,
          source: row.source,
          chapterIndex: row.chapterIndex,
          scrollPercent: row.scrollPercent,
          chapterTitle: row.chapterTitle,
        ),
    ];
  }

  Future<void> deletePendingProgress(
    String serverUrl,
    int workId, {
    String source = 'ao3',
  }) async {
    await (_db.delete(_db.pendingProgress)
          ..where(
            (table) =>
                table.serverUrl.equals(serverUrl) &
                table.source.equals(_normSource(source)) &
                table.workId.equals(workId),
          ))
        .go();
  }

  Future<List<OfflineFileRecord>> listAllOfflineFiles() async {
    final rows = await _db.select(_db.offlineFiles).get();
    return [
      for (final row in rows)
        OfflineFileRecord(
          serverUrl: row.serverUrl,
          source: row.source,
          workId: row.workId,
          format: row.format,
          localPath: row.localPath,
          size: row.size,
          version: row.version,
          downloadedAt: row.downloadedAt,
        ),
    ];
  }

  Future<CacheSummary> summary() async {
    Future<int> count(String table) async {
      final row = await _db.customSelect('SELECT COUNT(*) AS c FROM $table').getSingle();
      return row.data['c'] as int? ?? 0;
    }

    return CacheSummary(
      responseEntries: await count('cached_responses'),
      cachedWorks: await count('library_works_cache'),
      pendingProgress: await count('pending_progress'),
      offlineFiles: await count('offline_files'),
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
    this.serverUrl = '',
    this.source = 'ao3',
    this.version = '',
    required this.downloadedAt,
  });

  final String serverUrl;
  final String source;
  final int workId;
  final String format;
  final String localPath;
  final int size;
  final String version;
  final DateTime downloadedAt;
}

final class PendingProgressRecord {
  const PendingProgressRecord({
    required this.workId,
    required this.chapterIndex,
    required this.scrollPercent,
    required this.chapterTitle,
    this.source = 'ao3',
  });

  final int workId;
  final String source;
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


String _normSource(Object? value) {
  final text = '${value ?? ''}'.trim().toLowerCase();
  return text.isEmpty ? 'ao3' : text;
}
