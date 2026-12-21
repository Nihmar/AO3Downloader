/// WorkManager periodic background poll for finished queue jobs.
library;

import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../data/models/queue_job.dart';
import 'api_client.dart';
import 'notifications.dart';
import 'preferences/app_preferences.dart';
import 'server_url.dart';

const String backgroundJobTaskName = 'ao3-job-poll';
const String backgroundJobUniqueName = 'ao3_job_poll';

@pragma('vm:entry-point')
void backgroundJobCallbackDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    try {
      final shared = await SharedPreferences.getInstance();
      final prefs = AppPreferences(shared);
      final serverUrl = prefs.serverUrl;
      if (serverUrl == null) return true;
      final normalized = ServerUrl.tryNormalize(serverUrl);
      if (normalized == null) return true;
      final client = ApiClient(baseUrl: normalized);
      try {
        final jobs = <QueueJob>[];
        var offset = 0;
        for (var page = 0; page < 100; page += 1) {
          final json = await client.getJson(
            '/api/jobs',
            query: {'limit': 200, if (offset > 0) 'offset': offset},
          );
          final response = JobsListResponse.fromJson(json);
          jobs.addAll(response.jobs);
          final total = response.total;
          offset += response.jobs.length;
          if (total == null || response.jobs.isEmpty || jobs.length >= total) break;
        }
        final notifications = JobNotificationService(shared);
        await notifications.initialize();
        final finished = await notifications.recordAndFindFinished(
          normalized,
          jobs,
        );
        await notifications.notifyFinished(finished);
      } finally {
        client.close();
      }
    } on Object {
      // Return true to avoid tight retries; the next 15-minute run catches up.
    }
    return true;
  });
}

Future<void> registerBackgroundJobPolling() async {
  if (!Platform.isAndroid) return;
  try {
    await Workmanager().initialize(backgroundJobCallbackDispatcher);
    await Workmanager().registerPeriodicTask(
      backgroundJobUniqueName,
      backgroundJobTaskName,
      frequency: const Duration(minutes: 15),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
    );
  } on Object {
    // Background checks are best-effort and must never block startup.
  }
}
