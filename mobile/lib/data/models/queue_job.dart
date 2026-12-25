/// Queue job models matching the backend `/api/jobs` payload.
library;

final class JobItem {
  const JobItem({
    required this.id,
    required this.jobId,
    required this.workId,
    required this.title,
    required this.formats,
    required this.status,
    required this.error,
    required this.filesCreated,
    required this.updatedAt,
    this.source = 'ao3',
    this.message,
  });

  factory JobItem.fromJson(Map<String, dynamic> json) {
    return JobItem(
      id: _asInt(json['id']) ?? 0,
      jobId: _asInt(json['job_id']) ?? 0,
      workId: _asInt(json['work_id']),
      title: _asString(json['title']),
      formats: _stringList(json['formats']),
      status: _asString(json['status']) ?? 'queued',
      error: _asString(json['error']),
      filesCreated: _stringList(json['files_created']),
      updatedAt: _asString(json['updated_at']) ?? '',
      source: _source(json['source']),
      message: _asString(json['message']),
    );
  }

  final int id;
  final int jobId;
  final int? workId;
  final String? title;
  final List<String> formats;
  final String status;
  final String? error;
  final List<String> filesCreated;
  final String updatedAt;
  final String source;
  final String? message;
}

final class QueueJob {
  const QueueJob({
    required this.id,
    required this.kind,
    required this.status,
    required this.total,
    required this.completed,
    required this.failed,
    required this.message,
    required this.error,
    required this.payload,
    required this.cancelRequested,
    required this.pauseRequested,
    required this.sortOrder,
    required this.createdAt,
    required this.updatedAt,
    this.source = 'ao3',
    this.items,
    this.itemsTotal,
  });

  factory QueueJob.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final rawPayload = json['payload'];
    return QueueJob(
      id: _asInt(json['id']) ?? 0,
      kind: _asString(json['kind']) ?? 'download',
      status: _asString(json['status']) ?? 'queued',
      total: _asInt(json['total']) ?? 0,
      completed: _asInt(json['completed']) ?? 0,
      failed: _asInt(json['failed']) ?? 0,
      message: _asString(json['message']),
      error: _asString(json['error']),
      payload: rawPayload is Map
          ? rawPayload.map((key, value) => MapEntry('$key', value))
          : const {},
      cancelRequested: json['cancel_requested'] == true,
      pauseRequested: json['pause_requested'] == true,
      sortOrder: _asInt(json['sort_order']) ?? 0,
      createdAt: _asString(json['created_at']) ?? '',
      updatedAt: _asString(json['updated_at']) ?? '',
      source: _source(json['source']),
      items: rawItems is List
          ? rawItems
                .whereType<Map>()
                .map(
                  (item) => JobItem.fromJson(
                    item.map((key, value) => MapEntry('$key', value)),
                  ),
                )
                .toList(growable: false)
          : null,
      itemsTotal: _asInt(json['items_total']) ??
          (rawItems is List ? rawItems.length : null),
    );
  }

  final int id;
  final String kind;
  final String status;
  final int total;
  final int completed;
  final int failed;
  final String? message;
  final String? error;
  final Map<String, dynamic> payload;
  final bool cancelRequested;
  final bool pauseRequested;
  final int sortOrder;
  final String createdAt;
  final String updatedAt;
  final String source;
  final List<JobItem>? items;
  final int? itemsTotal;

  bool get isFfn => source == 'ffn';

  QueueJob copyWithItems(List<JobItem> items, {int? itemsTotal}) {
    return QueueJob(
      id: id,
      kind: kind,
      status: status,
      total: total,
      completed: completed,
      failed: failed,
      message: message,
      error: error,
      payload: payload,
      cancelRequested: cancelRequested,
      pauseRequested: pauseRequested,
      sortOrder: sortOrder,
      createdAt: createdAt,
      updatedAt: updatedAt,
      source: source,
      items: items,
      itemsTotal: itemsTotal ?? this.itemsTotal,
    );
  }

  bool get isPending => status == 'queued' || status == 'running' || status == 'paused';
  bool get isActive => status == 'queued' || status == 'running';
  bool get canPause =>
      !cancelRequested && (status == 'queued' || (status == 'running' && !pauseRequested));
  bool get canResume =>
      !cancelRequested && (status == 'paused' || (status == 'running' && pauseRequested));
  bool get canCancel => isPending && !cancelRequested;
  bool get canRetry =>
      kind != 'bulk' && const {'partial', 'failed', 'cancelled'}.contains(status);
  bool get canMove => status == 'queued' || status == 'paused';

  int? get resultsStart {
    if (kind == 'download' && payload['source'] == 'bulk') {
      return _asInt(payload['results_start']);
    }
    return null;
  }

  int? get resultsEnd {
    if (kind == 'download' && payload['source'] == 'bulk') {
      return _asInt(payload['results_end']);
    }
    return null;
  }

  int? get bulkOffset => kind == 'bulk' ? _asInt(payload['offset']) : null;
  int? get bulkLimit => kind == 'bulk' ? _asInt(payload['limit']) : null;
}

final class JobsListResponse {
  const JobsListResponse({
    required this.jobs,
    required this.paused,
    this.total,
    this.fromCache = false,
  });

  factory JobsListResponse.fromJson(Map<String, dynamic> json, {bool fromCache = false}) {
    final rawJobs = json['jobs'];
    return JobsListResponse(
      jobs: rawJobs is List
          ? rawJobs
                .whereType<Map>()
                .map(
                  (item) => QueueJob.fromJson(
                    item.map((key, value) => MapEntry('$key', value)),
                  ),
                )
                .toList(growable: false)
          : const [],
      paused: json['paused'] == true,
      total: _asInt(json['total']),
      fromCache: fromCache,
    );
  }

  final List<QueueJob> jobs;
  final bool paused;
  final int? total;
  final bool fromCache;
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}');
}

String? _asString(Object? value) {
  if (value == null) return null;
  final text = '$value';
  return text.isEmpty ? null : text;
}

List<String> _stringList(Object? value) {
  if (value is! List) return const [];
  return value.map((item) => '$item').toList(growable: false);
}


String _source(Object? value) {
  final text = '${value ?? ''}'.trim().toLowerCase();
  return text.isEmpty ? 'ao3' : text;
}
