/// Queue polling, cached list/detail fallback, and job control actions.
library;

import '../../core/api_client.dart';
import '../../core/api_exception.dart';
import '../cache/cache_store.dart';
import '../models/queue_job.dart';

final class JobsRepository {
  JobsRepository(this._client, this._cache);

  final ApiClient _client;
  final CacheStore _cache;

  String _cacheKey(String method, String path, [Map<String, dynamic>? query]) {
    final suffix = query == null ? '' : '|${query.toString()}';
    return '${_client.baseUrl}|$method|$path$suffix';
  }

  Future<JobsListResponse> listJobs({int limit = 100, int offset = 0}) async {
    final query = <String, dynamic>{'limit': limit, if (offset > 0) 'offset': offset};
    final key = _cacheKey('GET', '/api/jobs', query);
    try {
      final json = await _client.getJson('/api/jobs', query: query);
      await _cache.putResponse(key, json);
      return JobsListResponse.fromJson(json);
    } on ApiException catch (error) {
      if (error.isNetworkError) {
        final cached = await _cache.getResponse(key);
        if (cached != null) return JobsListResponse.fromJson(cached, fromCache: true);
      }
      rethrow;
    }
  }

  Future<JobsListResponse> listAllJobs({int pageSize = 200}) async {
    final jobs = <QueueJob>[];
    var paused = false;
    var fromCache = false;
    var offset = 0;
    for (var page = 0; page < 100; page += 1) {
      final data = await listJobs(limit: pageSize, offset: offset);
      jobs.addAll(data.jobs);
      paused = data.paused;
      fromCache = fromCache || data.fromCache;
      final total = data.total;
      if (total == null || data.jobs.isEmpty || jobs.length >= total) break;
      if (data.fromCache) break;
      offset += data.jobs.length;
    }
    return JobsListResponse(
      jobs: List.unmodifiable(jobs),
      paused: paused,
      total: jobs.length,
      fromCache: fromCache,
    );
  }

  Future<QueueJob> getJob(int jobId, {int? offset, int? limit}) async {
    final query = <String, dynamic>{};
    if (limit != null) query['item_limit'] = limit;
    if (offset != null && offset > 0) query['item_offset'] = offset;
    final key = _cacheKey('GET', '/api/jobs/$jobId', query.isEmpty ? null : query);
    try {
      final json = await _client.getJson(
        '/api/jobs/$jobId',
        query: query.isEmpty ? null : query,
      );
      await _cache.putResponse(key, json);
      return QueueJob.fromJson(json);
    } on ApiException catch (error) {
      if (error.isNetworkError) {
        final cached = await _cache.getResponse(key);
        if (cached != null) return QueueJob.fromJson(cached);
      }
      rethrow;
    }
  }

  Future<bool> pauseAll() async {
    final json = await _client.postJson('/api/jobs/pause');
    return json['paused'] == true;
  }

  Future<bool> resumeAll() async {
    final json = await _client.postJson('/api/jobs/resume');
    return json['paused'] == true;
  }

  Future<int> cancelAll() async {
    final json = await _client.postJson('/api/jobs/cancel');
    final cancelled = json['cancelled'];
    return cancelled is int ? cancelled : int.tryParse('${cancelled ?? ''}') ?? 0;
  }

  Future<QueueJob> pauseJob(int jobId) async {
    final json = await _client.postJson('/api/jobs/$jobId/pause');
    return QueueJob.fromJson(json);
  }

  Future<QueueJob> resumeJob(int jobId) async {
    final json = await _client.postJson('/api/jobs/$jobId/resume');
    return QueueJob.fromJson(json);
  }

  Future<QueueJob> cancelJob(int jobId) async {
    final json = await _client.postJson('/api/jobs/$jobId/cancel');
    return QueueJob.fromJson(json);
  }

  /// Queues the failed and cancelled works of a finished job again.
  Future<QueueJob> retryJob(int jobId) async {
    final json = await _client.postJson('/api/jobs/$jobId/retry');
    return QueueJob.fromJson(json);
  }

  Future<QueueJob> moveJob(int jobId, String direction) async {
    final json = await _client.postJson(
      '/api/jobs/$jobId/move',
      body: {'direction': direction},
    );
    return QueueJob.fromJson(json);
  }

  Future<int> clearFinished() async {
    final json = await _client.deleteJson('/api/jobs');
    final deleted = json['deleted'];
    return deleted is int ? deleted : int.tryParse('${deleted ?? ''}') ?? 0;
  }
}
