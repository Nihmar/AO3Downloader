import 'package:ao3downloader_mobile/core/notifications.dart';
import 'package:ao3downloader_mobile/data/models/queue_job.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

QueueJob job(int id, String status, {int completed = 0, int total = 1}) => QueueJob.fromJson({
  'id': id,
  'kind': 'download',
  'status': status,
  'total': total,
  'completed': completed,
});

void main() {
  test('detects pending to finished transitions and does not repeat them', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final service = JobNotificationService(prefs);
    const server = 'http://test:8000';

    expect(await service.recordAndFindFinished(server, [job(1, 'running')]), isEmpty);
    final finished = await service.recordAndFindFinished(server, [job(1, 'completed', completed: 1)]);
    expect(finished, hasLength(1));
    expect(finished.single.id, 1);

    expect(await service.recordAndFindFinished(server, [job(1, 'completed', completed: 1)]), isEmpty);
    // Different server snapshots do not interfere.
    expect(await service.recordAndFindFinished('http://other:8000', [job(2, 'failed')]), isEmpty);
    expect(await service.recordAndFindFinished(server, [job(1, 'completed'), job(3, 'queued')]), isEmpty);
  });

  test('detects failed and cancelled transitions too', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final service = JobNotificationService(prefs);
    const server = 'http://test:8000';
    await service.recordAndFindFinished(server, [job(1, 'paused'), job(2, 'queued')]);
    final finished = await service.recordAndFindFinished(server, [job(1, 'cancelled'), job(2, 'failed')]);
    expect(finished.map((item) => item.id), [1, 2]);
  });
}
