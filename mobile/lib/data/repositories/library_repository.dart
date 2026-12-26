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

  String _normSource(String? source) {
    final normalized = (source ?? '').trim().toLowerCase();
    return normalized.isEmpty ? 'ao3' : normalized;
  }

  String _workApi(String source, int workId, [String suffix = '']) {
    final src = _normSource(source);
    return src == 'ao3'
        ? '/api/library/works/$workId$suffix'
        : '/api/library/works/$src/$workId$suffix';
  }

  Future<LibrarySearchResponse> search(
    SearchFilters filters, {
    String? source,
    int? page,
    int perPage = 20,
    CancelToken? cancelToken,
  }) async {
    final requestedPage = page ?? filters.page;
    final resolvedFilters = source == null
        ? filters.withPage(requestedPage)
        : filters.withSource(source).withPage(requestedPage);
    final body = {
      'filters': resolvedFilters.toJson(),
      'page': requestedPage,
      'per_page': perPage,
      if (source != null) 'source': _normSource(source),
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

  /// Every work matching [filters], on all pages. Works carry only what bulk
  /// actions need: source, id, title, and file formats.
  Future<List<LibraryWork>> selectAll(SearchFilters filters, {CancelToken? cancelToken}) async {
    try {
      final json = await _client.postJson(
        '/api/library/select',
        body: {'filters': filters.toJson()},
        cancelToken: cancelToken,
      );
      return [
        for (final work in (json['works'] as List).whereType<Map>())
          LibraryWork.fromJson(work.cast<String, dynamic>()),
      ];
    } on ApiException catch (error) {
      if (error.statusCode != 404 && error.statusCode != 405) rethrow;
    }
    // Servers before 0.3.8 can only list the works page by page.
    final works = <LibraryWork>[];
    for (var page = 1, pages = 1; page <= pages; page += 1) {
      final data = await search(filters, page: page, perPage: 100, cancelToken: cancelToken);
      works.addAll(data.works);
      pages = data.pages;
    }
    return works;
  }

  Future<void> _cacheWorks(Map<String, dynamic> response) async {
    final rawWorks = response['works'];
    if (rawWorks is! List) return;
    for (final item in rawWorks.whereType<Map>()) {
      final map = item.map((key, value) => MapEntry('$key', value));
      final workId = map['id'];
      if (workId is int) {
        final source = _normSource('${map['source'] ?? 'ao3'}');
        await _cache.putLibraryWork(_baseUrl, workId, map, source: source);
      }
    }
  }

  Future<LibraryFacets> facets({String? source}) async {
    final resolved = source == null ? null : _normSource(source);
    final key = _cacheKey(
      'GET',
      '/api/library/facets',
      resolved == null ? null : {'source': resolved},
    );
    try {
      final json = await _client.getJson(
        '/api/library/facets',
        query: resolved == null ? null : {'source': resolved},
      );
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

  Future<LibraryWork> getWork(int workId, {String source = 'ao3'}) async {
    final src = _normSource(source);
    try {
      final json = await _client.getJson(_workApi(src, workId));
      await _cache.putLibraryWork(_baseUrl, workId, json, source: src);
      return LibraryWork.fromJson(json);
    } on ApiException catch (error) {
      if (error.isNetworkError) {
        final cached = await _cache.getLibraryWork(_baseUrl, workId, source: src);
        if (cached != null) return LibraryWork.fromJson(cached);
      }
      rethrow;
    }
  }

  Future<void> _invalidateLibraryCache({String? deletedSource, int? deletedWorkId}) async {
    await _cache.deleteResponsePrefix('$_baseUrl|POST|/api/library/search');
    await _cache.deleteResponsePrefix('$_baseUrl|GET|/api/library/facets');
    if (deletedWorkId != null) {
      await _cache.deleteLibraryWork(
        _baseUrl,
        deletedWorkId,
        source: _normSource(deletedSource),
      );
    }
  }

  Future<SubmittedJob> updateWorks(
    List<int> workIds, {
    bool force = false,
    String source = 'ao3',
  }) async {
    final json = await _client.postJson(
      '/api/library/update',
      body: {'source': _normSource(source), 'work_ids': workIds, 'force': force},
    );
    await _invalidateLibraryCache();
    return SubmittedJob.fromJson(json);
  }

  Future<SubmittedJob> updateItems(
    List<Map<String, Object?>> items, {
    bool force = false,
  }) async {
    final json = await _client.postJson(
      '/api/library/update',
      body: {'items': items, 'force': force},
    );
    await _invalidateLibraryCache();
    return SubmittedJob.fromJson(json);
  }

  /// Updates every work in progress, optionally only those of [source].
  Future<SubmittedJob> updateIncomplete({String source = ''}) async {
    final json = await _client.postJson(
      '/api/library/update',
      body: {'all_incomplete': true, if (source.isNotEmpty) 'only_source': source},
    );
    await _invalidateLibraryCache();
    return SubmittedJob.fromJson(json);
  }

  /// Marks a work as finished or unread and returns its refreshed payload.
  Future<LibraryWork> setFinished(LibraryWork work, {required bool finished}) async {
    final path = _workApi(work.source, work.id, '/progress');
    if (finished) {
      final chapters = work.work.chaptersCurrent ?? 1;
      await _client.postJson(
        path,
        body: {'chapter_index': chapters < 1 ? 0 : chapters - 1, 'scroll_percent': 100},
      );
    } else {
      await _client.deleteJson(path);
    }
    await _cache.deletePendingProgress(_baseUrl, work.id, source: work.source);
    await _invalidateLibraryCache();
    return getWork(work.id, source: work.source);
  }

  Future<void> deleteWork(int workId, {String source = 'ao3'}) async {
    final src = _normSource(source);
    await _client.deleteJson(_workApi(src, workId));
    await _invalidateLibraryCache(deletedWorkId: workId, deletedSource: src);
  }

  Future<void> deleteFile(int workId, String format, {String source = 'ao3'}) async {
    final src = _normSource(source);
    await _client.deleteJson(_workApi(src, workId, '/files/$format'));
    await _invalidateLibraryCache();
  }

  Future<LibraryWork> convertSingle(int workId, {String source = 'ao3'}) async {
    final src = _normSource(source);
    final json = await _client.postJson(_workApi(src, workId, '/convert-epub'));
    final rawWork = json['work'];
    final workMap = rawWork is Map
        ? rawWork.map((key, value) => MapEntry('$key', value))
        : <String, dynamic>{};
    final work = LibraryWork.fromJson(workMap);
    await _cache.putLibraryWork(_baseUrl, work.id, workMap, source: work.source);
    await _invalidateLibraryCache();
    return work;
  }

  Future<SubmittedJob> convertBulk({
    List<int>? workIds,
    bool all = false,
    bool force = false,
    String? source,
    List<Map<String, Object?>>? items,
  }) async {
    final json = await _client.postJson(
      '/api/library/convert-epub',
      body: {
        if (items != null && items.isNotEmpty) 'items': items,
        if (items == null || items.isEmpty) 'work_ids': workIds,
        if (source != null && (items == null || items.isEmpty)) 'source': _normSource(source),
        'all': all,
        'force': force,
      },
    );
    await _invalidateLibraryCache();
    return SubmittedJob.fromJson(json);
  }
}
