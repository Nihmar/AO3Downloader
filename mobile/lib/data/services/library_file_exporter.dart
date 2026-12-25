/// Exports library work files to a user-chosen Android folder via SAF.
library;

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/api_client.dart';
import '../../core/api_exception.dart';
import '../../core/device_storage.dart';
import '../cache/file_cache.dart';
import '../models/library_work.dart';

typedef ExportTempDirectoryProvider = Future<Directory> Function();

final class ExportedLibraryFile {
  const ExportedLibraryFile({
    required this.fileName,
    required this.folderName,
    required this.uri,
  });

  final String fileName;
  final String folderName;
  final String uri;
}

final class ExportedLibraryArchive {
  const ExportedLibraryArchive({
    required this.fileName,
    required this.folderName,
    required this.uri,
    required this.exportedWorks,
    required this.skippedWorks,
  });

  final String fileName;
  final String folderName;
  final String uri;
  final int exportedWorks;
  final int skippedWorks;
}

class LibraryFileExporter {
  LibraryFileExporter({
    required this.client,
    required this.fileCache,
    required this.storage,
    ExportTempDirectoryProvider? tempDirectoryProvider,
  }) : tempDirectoryProvider = tempDirectoryProvider ?? _defaultTempDir;

  final ApiClient client;
  final FileCache fileCache;
  final UserFolderStorage storage;
  final ExportTempDirectoryProvider tempDirectoryProvider;

  static const Map<String, String> mimeTypes = {
    'html': 'text/html',
    'epub': 'application/epub+zip',
    'pdf': 'application/pdf',
    'mobi': 'application/x-mobipocket-ebook',
    'azw3': 'application/vnd.amazon.ebook',
  };

  static Future<Directory> _defaultTempDir() async {
    final cache = await getTemporaryDirectory();
    return Directory(p.join(cache.path, 'exports'));
  }

  static String exportFileName(LibraryWork work, LibraryFile file) {
    final format = file.format.trim().toLowerCase();
    final rawBase = p.posix.basenameWithoutExtension(file.relativePath).trim();
    final base = rawBase.isEmpty ? work.title : rawBase;
    final prefix = work.isFfn
        ? 'FFN - '
        : work.isWattpad ? 'Wattpad - ' : '';
    var cleaned = '$prefix$base'
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .replaceFirst(RegExp(r'[. ]+$'), '');
    if (cleaned.isEmpty) cleaned = 'work';
    // File systems limit names to 255 bytes; always keep the ID and extension.
    if (utf8.encode(cleaned).length > 200) {
      final kept = StringBuffer();
      var bytes = 0;
      for (final rune in cleaned.runes) {
        final char = String.fromCharCode(rune);
        bytes += utf8.encode(char).length;
        if (bytes > 200) break;
        kept.write(char);
      }
      cleaned = kept.toString().trim();
    }
    return '$cleaned (${work.id}).$format';
  }

  Future<ExportedLibraryFile> export({
    required LibraryWork work,
    required LibraryFile file,
    required DownloadFolder folder,
    void Function(double? progress)? onProgress,
  }) async {
    final format = file.format.trim().toLowerCase();
    if (!FileCache.allowedFormats.contains(format)) {
      throw ArgumentError.value(file.format, 'format', 'Unsupported format');
    }
    final source = work.source;
    final version = '${file.size}:${file.downloadedAt}';
    final cached = await fileCache.existing(work.id, format, source: source);
    String? sourcePath;
    File? tempFile;

    if (cached != null && (version.isEmpty || cached.version == version)) {
      sourcePath = cached.localPath;
    } else {
      final tempDir = await tempDirectoryProvider();
      await tempDir.create(recursive: true);
      tempFile = File(
        p.join(
          tempDir.path,
          'export_${source}_${work.id}_${format}_${DateTime.now().microsecondsSinceEpoch}.part',
        ),
      );
      try {
        final path = source == 'ao3'
            ? '/api/library/works/${work.id}/files/$format'
            : '/api/library/works/$source/${work.id}/files/$format';
        await client.downloadToFile(
          path,
          tempFile.path,
          query: {'download': 1},
          onProgress: (received, total) {
            onProgress?.call(total > 0 ? received / total : null);
          },
        );
        sourcePath = tempFile.path;
      } on ApiException catch (error) {
        if (error.isNetworkError && cached != null) {
          sourcePath = cached.localPath;
        } else {
          rethrow;
        }
      }
    }

    try {
      final fileName = exportFileName(work, file);
      final mimeType = mimeTypes[format] ?? 'application/octet-stream';
      final saved = await storage.saveFile(
        treeUri: folder.uri,
        sourcePath: sourcePath,
        fileName: fileName,
        mimeType: mimeType,
      );
      return ExportedLibraryFile(
        fileName: saved.name,
        folderName: folder.name,
        uri: saved.uri,
      );
    } finally {
      if (tempFile != null) {
        try {
          if (await tempFile.exists()) await tempFile.delete();
        } on FileSystemException {
          // Best-effort cleanup of the temporary download.
        }
      }
    }
  }

  /// Downloads one server-generated ZIP archive with the selected works in
  /// [format] and saves it into [folder] via SAF.
  Future<ExportedLibraryArchive> exportArchive({
    required List<Map<String, Object?>> items,
    required String format,
    required DownloadFolder folder,
    bool flat = false,
    void Function(double? progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final normalizedFormat = format.trim().toLowerCase();
    if (!FileCache.allowedFormats.contains(normalizedFormat)) {
      throw ArgumentError.value(format, 'format', 'Unsupported format');
    }
    final tempDir = await tempDirectoryProvider();
    await tempDir.create(recursive: true);
    final tempFile = File(
      p.join(
        tempDir.path,
        'export_selected_${normalizedFormat}_${DateTime.now().microsecondsSinceEpoch}.zip',
      ),
    );
    try {
      final result = await client.postDownloadToFile(
        '/api/library/export',
        tempFile.path,
        body: {'items': items, 'format': normalizedFormat, 'flat': flat},
        onProgress: (received, total) {
          onProgress?.call(total > 0 ? received / total : null);
        },
        cancelToken: cancelToken,
      );
      final fileName = 'ao3downloader-$normalizedFormat.zip';
      final saved = await storage.saveFile(
        treeUri: folder.uri,
        sourcePath: tempFile.path,
        fileName: fileName,
        mimeType: 'application/zip',
      );
      int headerInt(String key) {
        final value = int.tryParse(result.headers[key] ?? '');
        return value ?? 0;
      }

      return ExportedLibraryArchive(
        fileName: saved.name,
        folderName: folder.name,
        uri: saved.uri,
        exportedWorks: headerInt('x-exported-works'),
        skippedWorks: headerInt('x-skipped-works'),
      );
    } finally {
      try {
        if (await tempFile.exists()) await tempFile.delete();
      } on FileSystemException {
        // Best-effort cleanup of the temporary download.
      }
    }
  }
}
