import 'package:ao3downloader_mobile/data/models/queue_job.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only finished non-bulk jobs with unfinished works can be retried', () {
    bool retry(String kind, String status) =>
        QueueJob.fromJson({'id': 1, 'kind': kind, 'status': status}).canRetry;
    expect(retry('download', 'partial'), isTrue);
    expect(retry('update', 'cancelled'), isTrue);
    expect(retry('bulk', 'failed'), isFalse);
    expect(retry('download', 'completed'), isFalse);
    expect(retry('download', 'running'), isFalse);
  });

  test('parses queue job summaries and list response', () {
    final job = QueueJob.fromJson({
      'id': 7,
      'kind': 'download',
      'status': 'running',
      'total': 2,
      'completed': 1,
      'failed': 0,
      'message': null,
      'error': null,
      'payload': {
        'source': 'bulk',
        'results_start': 201,
        'results_end': 400,
      },
      'cancel_requested': false,
      'pause_requested': true,
      'sort_order': 7,
      'created_at': '2026-01-01T10:00:00+00:00',
      'updated_at': '2026-01-01T10:05:00+00:00',
    });
    expect(job.id, 7);
    expect(job.isPending, isTrue);
    expect(job.isActive, isTrue);
    expect(job.canPause, isFalse);
    expect(job.canResume, isTrue);
    expect(job.canCancel, isTrue);
    expect(job.resultsStart, 201);
    expect(job.resultsEnd, 400);
    expect(job.items, isNull);

    final list = JobsListResponse.fromJson({
      'jobs': [
        {'id': 7, 'kind': 'download', 'status': 'running'},
      ],
      'paused': false,
    });
    expect(list.jobs.single.id, 7);
    expect(list.paused, isFalse);
    expect(list.fromCache, isFalse);
  });

  test('parses bulk jobs and job items', () {
    final bulk = QueueJob.fromJson({
      'id': 8,
      'kind': 'bulk',
      'status': 'paused',
      'total': 50,
      'completed': 12,
      'payload': {'offset': 20, 'limit': 50},
    });
    expect(bulk.bulkOffset, 20);
    expect(bulk.bulkLimit, 50);
    expect(bulk.canMove, isTrue);
    expect(bulk.canResume, isTrue);

    final detail = QueueJob.fromJson({
      'id': 9,
      'kind': 'convert',
      'status': 'completed',
      'total': 1,
      'completed': 1,
      'items': [
        {
          'id': 1,
          'job_id': 9,
          'work_id': 1001,
          'title': 'The First Work',
          'formats': ['epub'],
          'status': 'done',
          'error': null,
          'files_created': ['epub'],
          'updated_at': '2026-01-01T10:00:00+00:00',
        },
      ],
    });
    expect(detail.items, hasLength(1));
    expect(detail.items!.single.title, 'The First Work');
    expect(detail.items!.single.filesCreated, ['epub']);
    expect(detail.canCancel, isFalse);
  });
}
