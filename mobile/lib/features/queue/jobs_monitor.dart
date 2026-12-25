/// App-wide queue polling and job completion notifications.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api_exception.dart';
import '../../data/models/queue_job.dart';
import '../reader/reader_providers.dart';
import 'queue_providers.dart';

final class JobsMonitorState {
  const JobsMonitorState({
    required this.jobs,
    required this.paused,
    required this.fromCache,
    required this.loading,
    required this.refreshing,
    required this.error,
    required this.updatedAt,
  });

  static const initial = JobsMonitorState(
    jobs: [],
    paused: false,
    fromCache: false,
    loading: true,
    refreshing: false,
    error: null,
    updatedAt: null,
  );

  final List<QueueJob> jobs;
  final bool paused;
  final bool fromCache;
  final bool loading;
  final bool refreshing;
  final String? error;
  final DateTime? updatedAt;

  JobsMonitorState copyWith({
    List<QueueJob>? jobs,
    bool? paused,
    bool? fromCache,
    bool? loading,
    bool? refreshing,
    String? error,
    bool clearError = false,
    DateTime? updatedAt,
  }) {
    return JobsMonitorState(
      jobs: jobs ?? this.jobs,
      paused: paused ?? this.paused,
      fromCache: fromCache ?? this.fromCache,
      loading: loading ?? this.loading,
      refreshing: refreshing ?? this.refreshing,
      error: clearError ? null : error ?? this.error,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

final class JobsMonitorNotifier extends Notifier<JobsMonitorState>
    with WidgetsBindingObserver {
  Timer? _pollTimer;
  bool _started = false;
  bool _refreshing = false;
  bool _refreshQueued = false;

  @override
  JobsMonitorState build() {
    ref.listen<String?>(serverUrlProvider, (previous, next) {
      if (!_started || previous == next) return;
      state = JobsMonitorState.initial;
      if (next != null) unawaited(refresh(initial: true));
    });
    ref.onDispose(() {
      _pollTimer?.cancel();
      _pollTimer = null;
      if (_started) {
        WidgetsBinding.instance.removeObserver(this);
        _started = false;
      }
    });
    return JobsMonitorState.initial;
  }

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    unawaited(refresh(initial: true));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(refresh());
      unawaited(ref.read(readerRepositoryProvider).flushPendingProgress());
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  Future<void> refreshNow() => refresh();

  Future<void> refresh({bool initial = false}) async {
    if (_refreshing) {
      _refreshQueued = true;
      return;
    }
    _refreshing = true;
    if (initial) {
      state = state.copyWith(loading: state.jobs.isEmpty, error: null, clearError: true);
    } else {
      state = state.copyWith(refreshing: true);
    }
    final serverUrl = ref.read(serverUrlProvider) ?? '';
    // A reply from the previous server must not overwrite the new one's queue.
    bool stale() => (ref.read(serverUrlProvider) ?? '') != serverUrl;
    try {
      final data = await ref.read(jobsRepositoryProvider).listAllJobs();
      if (stale()) throw const RequestCancelledException();
      final notifications = ref.read(notificationServiceProvider);
      var transitions = const <QueueJob>[];
      try {
        transitions = await notifications.recordAndFindFinished(serverUrl, data.jobs);
      } on Object {
        // Notification bookkeeping must never fail a queue refresh.
      }
      state = state.copyWith(
        jobs: data.jobs,
        paused: data.paused,
        fromCache: data.fromCache,
        loading: false,
        refreshing: false,
        error: null,
        clearError: true,
        updatedAt: DateTime.now(),
      );
      if (transitions.isNotEmpty) {
        unawaited(notifications.notifyFinished(transitions));
      }
    } on RequestCancelledException {
      _refreshQueued = true;
    } on ApiException catch (error) {
      state = state.copyWith(
        loading: false,
        refreshing: false,
        error: error.message,
        fromCache: state.jobs.isNotEmpty ? true : state.fromCache,
      );
    } on Object catch (error) {
      state = state.copyWith(
        loading: false,
        refreshing: false,
        error: 'Could not load the queue: $error',
      );
    }
    _refreshing = false;
    _schedulePoll();
    if (_refreshQueued) {
      _refreshQueued = false;
      unawaited(refresh());
    }
  }

  void _schedulePoll() {
    _pollTimer?.cancel();
    if (!_started) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed;
    if (lifecycle != AppLifecycleState.resumed) return;
    final pending = state.jobs.any((job) => job.isPending);
    _pollTimer = Timer(Duration(seconds: pending ? 4 : 15), () {
      _pollTimer = null;
      unawaited(refresh());
    });
  }
}

final jobsMonitorProvider = NotifierProvider<JobsMonitorNotifier, JobsMonitorState>(
  JobsMonitorNotifier.new,
);
