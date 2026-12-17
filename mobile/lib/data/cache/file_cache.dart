/// Bounded local storage for offline work files and reader images.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/api_client.dart';
import '../../core/api_exception.dart';
import 'cache_store.dart';

typedef CacheDirectoryProvider = Future<Directory> Function();

final class FileCache {
  FileCache({
    required this.client,
    required this.cache,
    CacheDirectoryProvider? directoryProvider,
  }) : directoryProvider = directoryProvider ?? _defaultRoot;

  static const Set<String> allowedFormats = {
    'html',
    'epub',
    'pdf',
    'mobi',
    'azw3',
  };
  static const int maxCacheBytes = 2 * 1024 * 1024 * 1024;
  static const int maxCachedItems = 500;

  final ApiClient client;
  final CacheStore cache;
  final CacheDirectoryProvider directoryProvider;
  final Map<String, Future<OfflineFileRecord>> _inFlight = {};

  static Future<Directory> _defaultRoot() async {
    final support = await getApplicationSupportDirectory();
    return Directory(p.join(support.path, 'offline_files'));
  }

  String get _serverKey {
    final bytes = utf8.encode(client.baseUrl);
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  String _validateFormat(String format) {
    final normalized = format.trim().toLowerCase();
    if (!allowedFormats.contains(normalized)) {
      throw ArgumentError.value(format, 'format', 'Unsupported format');
    }
    return normalized;
  }

  Future<String> _pathFor(int workId, String format) async {
    final root = await directoryProvider();
    final dir = Directory(p.join(root.path, _serverKey, 'work_$workId'));
    await dir.create(recursive: true);
    return p.join(dir.path, 'work_$workId.$format');
  }

  Future<OfflineFileRecord?> existing(int workId, String format) async {
    final record = await cache.getOfflineFile(client.baseUrl, workId, format);
    if (record == null) return null;
    if (await File(record.localPath).exists()) return record;
    await cache.deleteOfflineFile(client.baseUrl, workId, format);
    return null;
  }

  Future<List<OfflineFileRecord>> listForWork(int workId) async {
    final records = await cache.listOfflineFiles(client.baseUrl, workId);
    final existingRecords = <OfflineFileRecord>[];
    for (final record in records) {
      if (await File(record.localPath).exists()) {
        existingRecords.add(record);
      } else {
        await cache.deleteOfflineFile(client.baseUrl, workId, record.format);
      }
    }
    return existingRecords;
  }

  Future<OfflineFileRecord> download(
    int workId,
    String format, {
    String? version,
    void Function(int received, int total)? onProgress,
  }) {
    final safeFormat = _validateFormat(format);
    final key = '$workId:$safeFormat';
    final running = _inFlight[key];
    if (running != null) return running;
    final future = _download(
      workId,
      safeFormat,
      version: version,
      onProgress: onProgress,
    );
    _inFlight[key] = future;
    return future.whenComplete(() => _inFlight.remove(key));
  }

  Future<OfflineFileRecord> _download(
    int workId,
    String format, {
    String? version,
    void Function(int received, int total)? onProgress,
  }) async {
    final existingRecord = await existing(workId, format);
    final expected = version?.trim();
    if (existingRecord != null &&
        (expected == null || expected.isEmpty || existingRecord.version == expected)) {
      return existingRecord;
    }
    final savePath = await _pathFor(workId, format);
    final int size;
    try {
      size = await client.downloadToFile(
        '/api/library/works/$workId/files/$format',
        savePath,
        query: {'download': 1},
        onProgress: onProgress,
      );
    } on ApiException catch (error) {
      if (error.isNetworkError && existingRecord != null) {
        return existingRecord;
      }
      rethrow;
    }
    await cache.putOfflineFile(
      serverUrl: client.baseUrl,
      workId: workId,
      format: format,
      localPath: savePath,
      size: size,
      version: expected ?? '',
    );
    await _prune(keepPath: savePath);
    final record = await cache.getOfflineFile(client.baseUrl, workId, format);
    return record ??
        OfflineFileRecord(
          serverUrl: client.baseUrl,
          workId: workId,
          format: format,
          localPath: savePath,
          size: size,
          version: expected ?? '',
          downloadedAt: DateTime.now().toUtc(),
        );
  }

  Future<void> _prune({required String keepPath}) async {
    final records = await cache.listAllOfflineFiles();
    records.sort((a, b) => a.downloadedAt.compareTo(b.downloadedAt));
    var bytes = records.fold<int>(0, (sum, record) => sum + record.size);
    var count = records.length;
    for (final record in records) {
      if (bytes <= maxCacheBytes && count <= maxCachedItems) break;
      if (record.localPath == keepPath) continue;
      try {
        final file = File(record.localPath);
        if (await file.exists()) await file.delete();
      } on FileSystemException {
        // The record is removed even when the file was already gone.
      }
      await cache.deleteOfflineFile(
        record.serverUrl.isEmpty ? client.baseUrl : record.serverUrl,
        record.workId,
        record.format,
      );
      bytes -= record.size;
      count -= 1;
    }
  }

  Future<String> _readerImagePath(int workId, String src) async {
    final root = await directoryProvider();
    final dir = Directory(p.join(root.path, _serverKey, 'work_$workId', 'images'));
    await dir.create(recursive: true);
    final digest = sha1.convert(utf8.encode(src)).toString();
    return p.join(dir.path, '$digest.img');
  }

  /// Downloads and caches a reader image through the server proxy.
  Future<String> readerImage(int workId, String src) async {
    final path = await _readerImagePath(workId, src);
    final file = File(path);
    if (await file.exists() && await file.length() > 0) return path;
    await client.downloadToFile(
      '/api/library/works/$workId/reader/image',
      path,
      query: {'src': src},
    );
    return path;
  }

  Future<void> clear() async {
    final root = await directoryProvider();
    try {
      if (await root.exists()) await root.delete(recursive: true);
    } on FileSystemException {
      // Clearing is best-effort; the cache index is cleared by CacheStore.
    }
    try {
      final cacheDir = await getApplicationCacheDirectory();
      final epubDir = Directory(p.join(cacheDir.path, 'epub'));
      if (await epubDir.exists()) await epubDir.delete(recursive: true);
    } on Object {
      // EPUB picture cache prune also keeps this bounded.
    }
  }

  Future<void> delete(int workId, String format) async {
    final record = await cache.getOfflineFile(client.baseUrl, workId, format);
    if (record != null) {
      try {
        final file = File(record.localPath);
        if (await file.exists()) await file.delete();
      } on FileSystemException {
        // A missing file is still removed from the cache index.
      }
    }
    await cache.deleteOfflineFile(client.baseUrl, workId, format);
  }
}
