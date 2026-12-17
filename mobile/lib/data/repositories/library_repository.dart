/// Library search/facets/details and mutation endpoints with cache fallback.
library;

import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/api_client.dart';
import '../../core/api_exception.dart';
import '../cache/cache_store.dart';
import '../models/ao3_work.dart';
import '../models/library_work.dart';
import '../models/search_filters.dart';

final class LibraryRepository {
  LibraryRepository(this._client, this._cache);

  final ApiClient _client;
  final CacheStore _cache;

  String get _baseUrl => _client.baseUrl;

  String _cacheKey(String method, String path, [Object? body]) {
    final suffix = body == null ? '' : '|${jsonEncode(body)}';
    return '$_baseUrl|$method|$path$suffix';
  }

  Future<LibrarySearchResponse> search(
    SearchFilters filters, {
    int? page,
    int perPage = 20,
    CancelToken? cancelToken,
  }) async {
    final requestedPage = page ?? filters.page;
    final body = {
      'filters': filters.withPage(requestedPage).toJson(),
      'page': requestedPage,
      'per_page': perPage,
    };
    final key = _cacheKey('POST', '/api/library/search', body);
    try {
      final json = await _client.postJson(
        '/api/library/search',
        body: body,
        cancelToken: cancelToken,
      );
      await _cache.putResponse(key, json);
      await _cacheWorks(json);
      return LibrarySearchResponse.fromJson(json);
    } on RequestCancelledException {
      rethrow;
    } on ApiException catch (error) {
      if (error.isNetworkError) {
        final cached = await _cache.getResponse(key);
        if (cached != null) return LibrarySearchResponse.fromJson(cached, fromCache: true);
      }
      rethrow;
    }
  }

  Future<void> _cacheWorks(Map<String, dynamic> response) async {
    final rawWorks = response['works'];
    if (rawWorks is! List) return;
    for (final item in rawWorks.whereType<Map>()) {
      final map = item.map((key, value) => MapEntry('$key', value));
      final workId = map['id'];
      if (workId is int) {
        await _cache.putLibraryWork(_baseUrl, workId, map);
      }
    }
  }

  Future<LibraryFacets> facets() async {
    final key = _cacheKey('GET', '/api/library/facets');
    try {
      final json = await _client.getJson('/api/library/facets');
      await _cache.putResponse(key, json);
      return LibraryFacets.fromJson(json);
    } on ApiException catch (error) {
      if (error.isNetworkError) {
        final cached = await _cache.getResponse(key);
        if (cached != null) return LibraryFacets.fromJson(cached);
      }
      rethrow;
    }
  }

  Future<LibraryWork> getWork(int workId) async {
    try {
      final json = await _client.getJson('/api/library/works/$workId');
      await _cache.putLibraryWork(_baseUrl, workId, json);
      return LibraryWork.fromJson(json);
    } on ApiException catch (error) {
      if (error.isNetworkError) {
        final cached = await _cache.getLibraryWork(_baseUrl, workId);
        if (cached != null) return LibraryWork.fromJson(cached);
      }
      rethrow;
    }
  }

  Future<void> _invalidateLibraryCache({int? deletedWorkId}) async {
    await _cache.deleteResponsePrefix('$_baseUrl|POST|/api/library/search');
    await _cache.deleteResponsePrefix('$_baseUrl|GET|/api/library/facets');
    if (deletedWorkId != null) {
      await _cache.deleteLibraryWork(_baseUrl, deletedWorkId);
    }
  }

  Future<SubmittedJob> updateWorks(List<int> workIds, {bool force = false}) async {
    final json = await _client.postJson(
      '/api/library/update',
      body: {'work_ids': workIds, 'force': force},
    );
    await _invalidateLibraryCache();
    return SubmittedJob.fromJson(json);
  }

  Future<void> deleteWork(int workId) async {
    await _client.deleteJson('/api/library/works/$workId');
    await _invalidateLibraryCache(deletedWorkId: workId);
  }

  Future<void> deleteFile(int workId, String format) async {
    await _client.deleteJson('/api/library/works/$workId/files/$format');
    await _invalidateLibraryCache();
  }

  Future<LibraryWork> convertSingle(int workId) async {
    final json = await _client.postJson('/api/library/works/$workId/convert-epub');
    final rawWork = json['work'];
    final workMap = rawWork is Map
        ? rawWork.map((key, value) => MapEntry('$key', value))
        : <String, dynamic>{};
    final work = LibraryWork.fromJson(workMap);
    await _cache.putLibraryWork(_baseUrl, work.id, workMap);
    await _invalidateLibraryCache();
    return work;
  }

  Future<SubmittedJob> convertBulk({List<int>? workIds, bool all = false}) async {
    final json = await _client.postJson(
      '/api/library/convert-epub',
      body: {'work_ids': workIds, 'all': all},
    );
    await _invalidateLibraryCache();
    return SubmittedJob.fromJson(json);
  }
}
