/// Small device-local preferences (server address and theme).
library;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

final class AppPreferences {
  AppPreferences(this._prefs);

  static const _serverUrlKey = 'server_url';
  static const _themeModeKey = 'theme_mode';

  final SharedPreferences _prefs;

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
}
