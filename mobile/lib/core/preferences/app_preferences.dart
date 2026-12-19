/// Small device-local preferences (server address and theme).
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../device_storage.dart';

final class AppPreferences {
  AppPreferences(this._prefs);

  static const _serverUrlKey = 'server_url';
  static const _themeModeKey = 'theme_mode';
  static const _readerFontSizeKey = 'reader_font_size';
  static const _downloadFolderUriKey = 'download_folder_uri';
  static const _downloadFolderNameKey = 'download_folder_name';
  static const _lastSearchSourceKey = 'last_search_source';

  final SharedPreferences _prefs;

  SharedPreferences get prefs => _prefs;

  String? get serverUrl {
    final value = _prefs.getString(_serverUrlKey)?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  Future<void> setServerUrl(String? url) async {
    if (url == null || url.isEmpty) {
      await _prefs.remove(_serverUrlKey);
    } else {
      await _prefs.setString(_serverUrlKey, url);
    }
  }

  ThemeMode get themeMode {
    return switch (_prefs.getString(_themeModeKey)) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  Future<void> setThemeMode(ThemeMode mode) {
    return _prefs.setString(_themeModeKey, mode.name);
  }

  DownloadFolder? get downloadFolder {
    final uri = _prefs.getString(_downloadFolderUriKey)?.trim();
    if (uri == null || uri.isEmpty) return null;
    final name = _prefs.getString(_downloadFolderNameKey)?.trim();
    return DownloadFolder(
      uri: uri,
      name: name == null || name.isEmpty ? 'Selected folder' : name,
    );
  }

  Future<void> setDownloadFolder(DownloadFolder? folder) async {
    if (folder == null) {
      await _prefs.remove(_downloadFolderUriKey);
      await _prefs.remove(_downloadFolderNameKey);
      return;
    }
    await _prefs.setString(_downloadFolderUriKey, folder.uri);
    await _prefs.setString(_downloadFolderNameKey, folder.name);
  }

  double get readerFontSize {
    final size = _prefs.getDouble(_readerFontSizeKey);
    if (size == null || size < 14 || size > 32) return 18;
    return size;
  }

  Future<void> setReaderFontSize(double size) {
    return _prefs.setDouble(_readerFontSizeKey, size.clamp(14, 32));
  }

  String get lastSearchSource {
    final value = _prefs.getString(_lastSearchSourceKey)?.trim().toLowerCase();
    return value == null || value.isEmpty ? 'ao3' : value;
  }

  Future<void> setLastSearchSource(String source) {
    return _prefs.setString(_lastSearchSourceKey, source.trim().toLowerCase());
  }

  String _progressKey(int workId, String format, String source) {
    final normalized = source.trim().toLowerCase();
    return normalized == 'ao3' || normalized.isEmpty
        ? 'reader_progress:$format:$workId'
        : 'reader_progress:$format:$normalized:$workId';
  }

  ({int chapterIndex, double scrollPercent, String? chapterTitle})? getReaderProgress(
    int workId,
    String format, {
    String source = 'ao3',
  }) {
    final raw = _prefs.getString(_progressKey(workId, format, source));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final index = decoded['chapter_index'];
        final percent = decoded['scroll_percent'];
        final title = decoded['chapter_title'];
        return (
          chapterIndex: index is int ? index : 0,
          scrollPercent: percent is num ? percent.toDouble() : 0,
          chapterTitle: title is String ? title : null,
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  Future<void> setReaderProgress(
    int workId,
    String format, {
    required int chapterIndex,
    required double scrollPercent,
    String? chapterTitle,
    String source = 'ao3',
  }) {
    return _prefs.setString(
      _progressKey(workId, format, source),
      jsonEncode({
        'chapter_index': chapterIndex,
        'scroll_percent': scrollPercent,
        'chapter_title': chapterTitle,
      }),
    );
  }
}
