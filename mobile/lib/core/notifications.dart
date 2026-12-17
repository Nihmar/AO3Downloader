/// Job completion notifications and shared transition tracking.
library;

import 'dart:convert';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/models/queue_job.dart';

const String _channelId = 'ao3_jobs';
const String _channelName = 'Download jobs';
const String _channelDescription = 'Download, update, and EPUB conversion job results';
const String _icon = 'ic_stat_ao3';
const String _statusKeyPrefix = 'job_statuses:';

const Map<String, String> _kindLabels = {
  'download': 'Download',
  'bulk': 'Bulk download',
  'update': 'Library update',
  'convert': 'EPUB conversion',
};

const Set<String> _finishedStatuses = {'completed', 'partial', 'failed', 'cancelled'};

/// Posts local notifications for job transitions and remembers the last seen
/// status of each job per server URL so foreground and background pollers do
/// not notify twice.
final class JobNotificationService {
  JobNotificationService(
    this._prefs, {
    FlutterLocalNotificationsPlugin? plugin,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final SharedPreferences _prefs;
  final FlutterLocalNotificationsPlugin _plugin;
  bool _ready = false;

  Future<void> initialize({bool requestPermission = false}) async {
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings(_icon),
        ),
      );
      final android = _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          _channelId,
          _channelName,
          description: _channelDescription,
        ),
      );
      _ready = true;
      if (requestPermission) {
        await android?.requestNotificationsPermission();
      }
    } on Object {
      _ready = false;
    }
  }

  Future<void> requestPermission() async {
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
    } on Object {
      // Permission refusal is fine; in-app notifications still work.
    }
  }

  String _keyFor(String serverUrl) => '$_statusKeyPrefix$serverUrl';

  /// Stores the current statuses and returns jobs that moved from pending to
  /// finished since the previous poll.
  Future<List<QueueJob>> recordAndFindFinished(
    String serverUrl,
    List<QueueJob> jobs,
  ) async {
    final previous = <String, String>{};
    final raw = _prefs.getString(_keyFor(serverUrl));
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            previous['${entry.key}'] = '${entry.value}';
          }
        }
      } on FormatException {
        // Ignore a corrupt status snapshot.
      }
    }
    final next = <String, String>{};
    final finished = <QueueJob>[];
    for (final job in jobs) {
      final id = '${job.id}';
      final old = previous[id];
      final wasPending = old == 'queued' || old == 'running' || old == 'paused';
      if (wasPending && _finishedStatuses.contains(job.status)) {
        finished.add(job);
      }
      next[id] = job.status;
    }
    await _prefs.setString(_keyFor(serverUrl), jsonEncode(next));
    return finished;
  }

  Future<void> notifyFinished(List<QueueJob> jobs) async {
    if (!_ready) return;
    for (final job in jobs) {
      await _show(job);
    }
  }

  Future<void> _show(QueueJob job) async {
    final label = _kindLabels[job.kind] ?? 'Job';
    final title = switch (job.status) {
      'completed' => job.failed > 0
          ? '$label finished with errors'
          : '$label finished',
      'partial' => '$label finished with errors',
      'failed' => '$label failed',
      'cancelled' => '$label cancelled',
      _ => '$label finished',
    };
    final body = _bodyFor(job);
    try {
      await _plugin.show(
        id: job.id & 0x7fffffff,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            channelDescription: _channelDescription,
            icon: _icon,
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
          ),
        ),
        payload: 'job:${job.id}',
      );
    } on Object {
      // Notifications are best-effort.
    }
  }

  String _bodyFor(QueueJob job) {
    if (job.error != null && job.error!.isNotEmpty) return job.error!;
    if (job.message != null && job.message!.isNotEmpty) return job.message!;
    final total = job.total;
    final done = job.completed + job.failed;
    return total > 0 ? '$done of $total work${total == 1 ? '' : 's'} finished' : 'Job #${job.id}';
  }
}
