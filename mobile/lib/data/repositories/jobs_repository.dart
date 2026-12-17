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

  Future<JobsListResponse> listJobs({int limit = 100}) async {
    final query = {'limit': limit};
    final key = _cacheKey('GET', '/api/jobs', query);
    try {
      final json = await _client.getJson('/api/jobs', query: {'limit': limit});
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
