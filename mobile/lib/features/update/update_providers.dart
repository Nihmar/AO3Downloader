/// State of the in-app update: checks, download progress, and installation.
library;

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api_exception.dart';
import '../../core/app_update.dart';

final appUpdateServiceProvider = Provider<AppUpdateService>((ref) => AppUpdateService());

final appVersionProvider = FutureProvider<String?>(
  (ref) => ref.watch(appUpdateServiceProvider).currentVersion(),
);

final class AppUpdateState {
  const AppUpdateState({
    this.available,
    this.checking = false,
    this.downloading = false,
    this.progress,
    this.postponed = false,
    this.message,
  });

  final AppUpdate? available;
  final bool checking;
  final bool downloading;

  /// Downloaded share from 0 to 1, or null while unknown.
  final double? progress;

  /// "Later" was tapped: hides the banner until the app is opened again.
  final bool postponed;

  /// Outcome of the last manual check or failed update.
  final String? message;
}

final class AppUpdateNotifier extends Notifier<AppUpdateState> {
  static const _interval = Duration(hours: 6);

  DateTime? _lastAutomaticCheck;
  CancelToken? _cancelToken;

  @override
  AppUpdateState build() {
    ref.onDispose(() => _cancelToken?.cancel());
    return const AppUpdateState();
  }

  AppUpdateService get _service => ref.read(appUpdateServiceProvider);

  /// Quiet check at launch and when the app comes back, at most every 6 hours.
  Future<void> checkAutomatically() async {
    final last = _lastAutomaticCheck;
    if (last != null && DateTime.now().difference(last) < _interval) return;
    _lastAutomaticCheck = DateTime.now();
    if (last == null) await _service.clearDownloads();
    if (!ref.mounted || !ref.read(preferencesProvider).autoUpdateCheck) return;
    await _check(silent: true);
  }

  Future<void> check() => _check(silent: false);

  Future<void> _check({required bool silent}) async {
    if (state.checking || state.downloading) return;
    final before = state;
    state = AppUpdateState(
      available: before.available,
      postponed: before.postponed,
      checking: true,
    );
    AppUpdate? available = before.available;
    String? message;
    try {
      final current = await _service.currentVersion();
      if (current == null) {
        message = 'Could not read the installed version.';
      } else {
        available = await _service.check(current);
        if (available == null) message = 'You have the latest version.';
      }
    } on Object catch (error) {
      message = error is ApiException ? error.message : 'Could not check for updates.';
    }
    if (!ref.mounted) return;
    state = AppUpdateState(
      available: available,
      postponed: silent && before.postponed && available?.version == before.available?.version,
      message: silent ? null : message,
    );
  }

  void postpone() {
    if (state.downloading) return;
    state = AppUpdateState(available: state.available, postponed: true);
  }

  void cancelDownload() => _cancelToken?.cancel();

  /// Downloads the update and hands it to Android's installer.
  Future<void> install() async {
    final update = state.available;
    if (update == null || state.downloading || state.checking) return;
    final token = _cancelToken = CancelToken();
    state = AppUpdateState(available: update, downloading: true);
    String? message;
    try {
      final apk = await _service.download(
        update,
        cancelToken: token,
        onProgress: (received, total) {
          if (!ref.mounted || token.isCancelled) return;
          final size = total > 0 ? total : update.size;
          final progress = size > 0 ? (received / size).clamp(0.0, 1.0) : null;
          // One rebuild per percent, not per network chunk.
          if (progress != null && (progress * 100).floor() == ((state.progress ?? -1) * 100).floor()) {
            return;
          }
          state = AppUpdateState(available: update, downloading: true, progress: progress);
        },
      );
      if (token.isCancelled) throw const RequestCancelledException();
      await _service.install(apk);
    } on RequestCancelledException {
      // The user stopped it; the offer stays.
    } on Object catch (error) {
      message = error is ApiException ? error.message : 'Could not install the update.';
    }
    if (!ref.mounted) return;
    _cancelToken = null;
    state = AppUpdateState(available: update, message: message);
  }
}

final appUpdateProvider = NotifierProvider<AppUpdateNotifier, AppUpdateState>(AppUpdateNotifier.new);
