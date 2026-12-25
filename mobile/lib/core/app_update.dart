/// Finds, downloads, and installs new versions of this app from the project's
/// public GitHub releases. This is the only thing the app fetches from a host
/// other than the user's own server.
library;

import 'dart:ffi' show Abi;
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'api_exception.dart';

final Uri appReleasesPage = Uri.parse('https://github.com/Nihmar/AO3Downloader/releases');

// ponytail: the newest 30 releases of both lines; page through the API if the
// server ever gets 30 releases in a row without an app one.
const String _releasesApi =
    'https://api.github.com/repos/Nihmar/AO3Downloader/releases?per_page=30';

final class AppUpdate {
  const AppUpdate({
    required this.version,
    required this.fileName,
    required this.url,
    required this.sha256,
    required this.size,
  });

  final String version;
  final String fileName;
  final String url;

  /// Lowercase hex digest published by GitHub for the APK.
  final String sha256;
  final int size;
}

List<int>? _parseVersion(String raw) {
  final match = RegExp(r'^(\d+)\.(\d+)\.(\d+)$').firstMatch(raw.trim());
  if (match == null) return null;
  return [for (var i = 1; i <= 3; i += 1) int.parse(match.group(i)!)];
}

int _compareVersions(List<int> a, List<int> b) {
  for (var i = 0; i < 3; i += 1) {
    if (a[i] != b[i]) return a[i].compareTo(b[i]);
  }
  return 0;
}

/// Picks the newest app release above [current], or null when up to date.
///
/// The repository publishes `server-v*` and `mobile-v*` releases side by side,
/// so GitHub's "latest" release may be a server one. On arm64 phones only the
/// arm64 APK is offered: its version code is higher than the universal APK's,
/// and Android refuses to go from the former to the latter.
AppUpdate? findAppUpdate(List<Object?> releases, {required String current, required bool arm64}) {
  var newest = _parseVersion(current);
  if (newest == null) return null;
  AppUpdate? update;
  for (final release in releases) {
    if (release is! Map || release['draft'] == true || release['prerelease'] == true) continue;
    final tag = '${release['tag_name']}';
    if (!tag.startsWith('mobile-v')) continue;
    final version = _parseVersion(tag.substring('mobile-v'.length));
    if (version == null || _compareVersions(version, newest!) <= 0) continue;
    final name = 'ao3downloader-mobile-${version.join('.')}-${arm64 ? 'arm64-v8a' : 'universal'}.apk';
    final assets = release['assets'];
    for (final asset in assets is List ? assets : const <Object?>[]) {
      if (asset is! Map || asset['name'] != name) continue;
      final url = asset['browser_download_url'];
      final digest = '${asset['digest']}'.toLowerCase();
      // An APK that cannot be verified is never offered.
      if (url is! String || !RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(digest)) continue;
      newest = version;
      update = AppUpdate(
        version: version.join('.'),
        fileName: name,
        url: url,
        sha256: digest.substring('sha256:'.length),
        size: asset['size'] is int ? asset['size'] as int : 0,
      );
    }
  }
  return update;
}

Future<String> _hashFile(String path) => Isolate.run(
  () async => (await sha256.bind(File(path).openRead()).first).toString(),
);

base class AppUpdateService {
  AppUpdateService({Dio? dio, Future<Directory> Function()? directory, bool? arm64})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 30),
              headers: const {'User-Agent': 'ao3downloader-mobile-update'},
            ),
          ),
      _directory = directory ?? _defaultDirectory,
      _arm64 = arm64 ?? Abi.current() == Abi.androidArm64;

  static const _channel = MethodChannel('dev.nihmar.ao3downloader/update');

  final Dio _dio;
  final Future<Directory> Function() _directory;
  final bool _arm64;

  /// Shared with the system installer through `res/xml/file_paths.xml`.
  static Future<Directory> _defaultDirectory() async =>
      Directory(p.join((await getApplicationSupportDirectory()).path, 'updates'));

  /// The installed version, or null where Android is not there to tell.
  Future<String?> currentVersion() async {
    try {
      return await _channel.invokeMethod<String>('appVersion');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<AppUpdate?> check(String current) async {
    try {
      final response = await _dio.get<List<Object?>>(
        _releasesApi,
        options: Options(headers: const {'Accept': 'application/vnd.github+json'}),
      );
      return findAppUpdate(response.data ?? const [], current: current, arm64: _arm64);
    } on DioException {
      throw const ApiException(
        'Could not check for updates. Check the internet connection and try again.',
        kind: ApiErrorKind.network,
      );
    }
  }

  /// Downloads and verifies the APK; a verified copy already there is reused.
  Future<File> download(
    AppUpdate update, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final directory = await _directory();
    final file = File(p.join(directory.path, update.fileName));
    final part = File('${file.path}.part');
    try {
      await directory.create(recursive: true);
      if (await file.exists() && await _hashFile(file.path) == update.sha256) return file;
      await _dio.download(
        update.url,
        part.path,
        cancelToken: cancelToken,
        onReceiveProgress: onProgress,
      );
      if (await _hashFile(part.path) != update.sha256) {
        throw const ApiException(
          'The downloaded update is damaged and was deleted. Try again.',
          kind: ApiErrorKind.invalidResponse,
        );
      }
      if (cancelToken?.isCancelled ?? false) throw const RequestCancelledException();
      return await part.rename(file.path);
    } on DioException catch (error) {
      if (error.type == DioExceptionType.cancel) throw const RequestCancelledException();
      throw const ApiException('Could not download the update.', kind: ApiErrorKind.network);
    } on FileSystemException catch (error) {
      throw ApiException('Could not save the update: ${error.message}');
    } finally {
      try {
        if (await part.exists()) await part.delete();
      } on FileSystemException {
        // Removed by clearDownloads() at the next launch.
      }
    }
  }

  /// Opens Android's installer, which asks the user to confirm (and to allow
  /// installs from this app the first time).
  Future<void> install(File apk) async {
    try {
      await _channel.invokeMethod<void>('installApk', {'path': apk.path});
    } on PlatformException {
      throw const ApiException('Could not open the Android installer.');
    } on MissingPluginException {
      throw const ApiException('Updates can only be installed on Android.');
    }
  }

  /// Removes APKs left by earlier updates.
  Future<void> clearDownloads() async {
    try {
      final directory = await _directory();
      if (await directory.exists()) await directory.delete(recursive: true);
    } on Object {
      // Best effort: the next launch tries again.
    }
  }
}
