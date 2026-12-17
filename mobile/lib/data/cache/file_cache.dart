/// Bounded local storage for offline work files.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/api_client.dart';
import 'cache_store.dart';

typedef CacheDirectoryProvider = Future<Directory> Function();

final class FileCache {
  FileCache({
    required this.client,
    required this.cache,
    CacheDirectoryProvider? directoryProvider,
  }) : directoryProvider = directoryProvider ?? _defaultRoot;

  final ApiClient client;
  final CacheStore cache;
  final CacheDirectoryProvider directoryProvider;

  static Future<Directory> _defaultRoot() async {
    final support = await getApplicationSupportDirectory();
    return Directory(p.join(support.path, 'offline_files'));
  }

  String get _serverKey {
    final bytes = utf8.encode(client.baseUrl);
    return base64Url.encode(bytes).replaceAll('=', '');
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

  Future<List<OfflineFileRecord>> listForWork(int workId) {
    return cache.listOfflineFiles(client.baseUrl, workId);
  }

  Future<OfflineFileRecord> download(
    int workId,
    String format, {
    void Function(int received, int total)? onProgress,
  }) async {
    final existingRecord = await existing(workId, format);
    if (existingRecord != null) return existingRecord;
    final savePath = await _pathFor(workId, format);
    final size = await client.downloadToFile(
      '/api/library/works/$workId/files/$format',
      savePath,
      query: {'download': 1},
      onProgress: onProgress,
    );
    await cache.putOfflineFile(
      serverUrl: client.baseUrl,
      workId: workId,
      format: format,
      localPath: savePath,
      size: size,
    );
    final record = await cache.getOfflineFile(client.baseUrl, workId, format);
    return record ??
        OfflineFileRecord(
          workId: workId,
          format: format,
          localPath: savePath,
          size: size,
          downloadedAt: DateTime.now().toUtc(),
        );
  }


  Future<void> clear() async {
    final root = await directoryProvider();
    try {
      if (await root.exists()) await root.delete(recursive: true);
    } on FileSystemException {
      // Clearing is best-effort; the cache index is cleared by CacheStore.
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
