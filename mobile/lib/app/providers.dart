/// Riverpod providers for app-wide preferences, API access, and cached data.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../core/device_storage.dart';
import '../core/notifications.dart';
import '../core/preferences/app_preferences.dart';
import '../core/server_url.dart';
import '../data/cache/app_database.dart';
import '../data/cache/cache_store.dart';
import '../data/models/server_meta.dart';
import '../data/repositories/settings_repository.dart';

final preferencesProvider = Provider<AppPreferences>((ref) {
  throw UnimplementedError('preferencesProvider must be overridden in main().');
});

final databaseProvider = Provider<AppDatabase>((ref) {
  throw UnimplementedError('databaseProvider must be overridden in main().');
});

final cacheStoreProvider = Provider<CacheStore>((ref) {
  return CacheStore(ref.watch(databaseProvider));
});

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return SettingsRepository(ref.watch(apiClientProvider));
});

final notificationServiceProvider = Provider<JobNotificationService>((ref) {
  return JobNotificationService(ref.watch(preferencesProvider).prefs);
});

final deviceStorageProvider = Provider<UserFolderStorage>((ref) {
  return DeviceStorage();
});

final class DownloadFolderNotifier extends Notifier<DownloadFolder?> {
  @override
  DownloadFolder? build() => ref.watch(preferencesProvider).downloadFolder;

  Future<DownloadFolder?> pickFolder() async {
    final previous = state;
    final picked = await ref.read(deviceStorageProvider).pickFolder();
    if (picked == null) return null;
    await ref.read(preferencesProvider).setDownloadFolder(picked);
    state = picked;
    if (previous != null && previous.uri != picked.uri) {
      await ref.read(deviceStorageProvider).releaseFolder(previous.uri);
    }
    return picked;
  }

  Future<void> clear() async {
    final current = state;
    await ref.read(preferencesProvider).setDownloadFolder(null);
    state = null;
    if (current != null) {
      await ref.read(deviceStorageProvider).releaseFolder(current.uri);
    }
  }
}

final downloadFolderProvider = NotifierProvider<DownloadFolderNotifier, DownloadFolder?>(
  DownloadFolderNotifier.new,
);

final class ServerUrlNotifier extends Notifier<String?> {
  @override
  String? build() => ref.watch(preferencesProvider).serverUrl;

  Future<void> save(String raw) async {
    final normalized = ServerUrl.normalize(raw);
    await ref.read(preferencesProvider).setServerUrl(normalized);
    state = normalized;
  }

  Future<void> clear() async {
    await ref.read(preferencesProvider).setServerUrl(null);
    state = null;
  }
}

final serverUrlProvider = NotifierProvider<ServerUrlNotifier, String?>(
  ServerUrlNotifier.new,
);

final class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ref.watch(preferencesProvider).themeMode;

  Future<void> setMode(ThemeMode mode) async {
    await ref.read(preferencesProvider).setThemeMode(mode);
    state = mode;
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

typedef ServerProbe = Future<ServerMeta> Function(String baseUrl);

final serverProbeProvider = Provider<ServerProbe>((ref) {
  return (baseUrl) async {
    final client = ApiClient(baseUrl: baseUrl);
    try {
      return await client.fetchMeta();
    } finally {
      client.close();
    }
  };
});

typedef ServerConnectResult = ({String url, ServerMeta meta});
typedef ServerConnector = Future<ServerConnectResult> Function(String rawUrl);

final serverConnectorProvider = Provider<ServerConnector>((ref) {
  return (rawUrl) async {
    final url = ServerUrl.normalize(rawUrl);
    final meta = await ref.read(serverProbeProvider)(url);
    await ref.read(cacheStoreProvider).putResponse(metaCacheKey(url), meta.raw);
    return (url: url, meta: meta);
  };
});

String metaCacheKey(String serverUrl) => '$serverUrl|GET|/api/meta';

final apiClientProvider = Provider<ApiClient>((ref) {
  final url = ref.watch(serverUrlProvider);
  if (url == null) {
    throw StateError('No server configured.');
  }
  final client = ApiClient(baseUrl: url);
  ref.onDispose(client.close);
  return client;
});

final metaProvider = FutureProvider<ServerMeta>((ref) async {
  final url = ref.watch(serverUrlProvider);
  if (url == null) {
    throw StateError('No server configured.');
  }
  final client = ref.watch(apiClientProvider);
  final cache = ref.watch(cacheStoreProvider);
  final key = metaCacheKey(url);
  try {
    final meta = await client.fetchMeta();
    await cache.putResponse(key, meta.raw);
    return meta;
  } on Object {
    final cached = await cache.getResponse(key);
    if (cached != null) {
      return ServerMeta.fromJson(cached, fromCache: true);
    }
    rethrow;
  }
});
