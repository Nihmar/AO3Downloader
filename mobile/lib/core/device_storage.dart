/// Android Storage Access Framework bridge for user-chosen download folders.
library;

import 'package:flutter/services.dart';

final class DownloadFolder {
  const DownloadFolder({required this.uri, required this.name});

  final String uri;
  final String name;
}

final class SavedFolderFile {
  const SavedFolderFile({required this.uri, required this.name});

  final String uri;
  final String name;
}

final class DeviceStorageException implements Exception {
  const DeviceStorageException(this.message, {this.permissionDenied = false});

  final String message;
  final bool permissionDenied;

  @override
  String toString() => message;
}

abstract interface class UserFolderStorage {
  Future<DownloadFolder?> pickFolder();

  Future<SavedFolderFile> saveFile({
    required String treeUri,
    required String sourcePath,
    required String fileName,
    required String mimeType,
  });

  Future<void> releaseFolder(String treeUri);
}

final class DeviceStorage implements UserFolderStorage {
  DeviceStorage({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('dev.nihmar.ao3downloader/storage');

  final MethodChannel _channel;

  @override
  Future<DownloadFolder?> pickFolder() async {
    try {
      final raw = await _channel.invokeMethod<Object?>('pickFolder');
      if (raw is! Map || raw['uri'] is! String) return null;
      final uri = raw['uri'] as String;
      final name = raw['name'] is String ? raw['name'] as String : 'Selected folder';
      return DownloadFolder(uri: uri, name: name);
    } on PlatformException catch (error) {
      throw DeviceStorageException(
        error.message ?? 'Could not open the folder picker.',
        permissionDenied: error.code == 'permission_denied',
      );
    } on MissingPluginException {
      throw const DeviceStorageException('Folder selection is only available on Android.');
    }
  }

  @override
  Future<SavedFolderFile> saveFile({
    required String treeUri,
    required String sourcePath,
    required String fileName,
    required String mimeType,
  }) async {
    try {
      final raw = await _channel.invokeMethod<Object?>('saveFile', {
        'treeUri': treeUri,
        'sourcePath': sourcePath,
        'fileName': fileName,
        'mimeType': mimeType,
      });
      if (raw is! Map || raw['uri'] is! String) {
        throw const DeviceStorageException('Could not save the file to the selected folder.');
      }
      final uri = raw['uri'] as String;
      final name = raw['name'] is String ? raw['name'] as String : fileName;
      return SavedFolderFile(uri: uri, name: name);
    } on PlatformException catch (error) {
      throw DeviceStorageException(
        error.message ?? 'Could not save the file to the selected folder.',
        permissionDenied: error.code == 'permission_denied',
      );
    } on MissingPluginException {
      throw const DeviceStorageException('Folder saving is only available on Android.');
    }
  }

  @override
  Future<void> releaseFolder(String treeUri) async {
    try {
      await _channel.invokeMethod<void>('releaseFolder', {'treeUri': treeUri});
    } on PlatformException {
      // The persisted permission may already have been revoked by the system.
    } on MissingPluginException {
      // No-op outside Android (for example widget tests).
    }
  }
}
