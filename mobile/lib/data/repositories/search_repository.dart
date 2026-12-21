/// Search, presets, AO3 work metadata, and download submission.
library;

import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/api_client.dart';
import '../../core/api_exception.dart';
import '../cache/cache_store.dart';
import '../models/ao3_work.dart';
import '../models/search_filters.dart';

final class SearchRepository {
  SearchRepository(this._client, this._cache);

  static const _autocompleteCacheLimit = 250;

  final ApiClient _client;
  final CacheStore _cache;
  final Map<String, List<String>> _autocompleteCache = {};

  String _cacheKey(String method, String path, [Object? body]) {
    final suffix = body == null ? '' : '|${jsonEncode(body)}';
    return '${_client.baseUrl}|$method|$path$suffix';
  }

  Future<SearchResponse> search(
    SearchFilters filters, {
    String? source,
    CancelToken? cancelToken,
  }) async {
    final resolvedSource = _resolveSource(source ?? filters.source);
    final filtersBody = _filtersJson(resolvedSource, filters);
    final body = <String, dynamic>{
      'source': resolvedSource,
      'filters': filtersBody,
    };
    final key = _cacheKey('POST', '/api/search', body);
    try {
      final json = await _client.postJson('/api/search', body: body, cancelToken: cancelToken);
      await _cache.putResponse(key, json);
      return SearchResponse.fromJson(json);
    } on RequestCancelledException {
      rethrow;
    } on ApiException catch (error) {
      if (error.isNetworkError) {
        final cached = await _cache.getResponse(key);
        if (cached != null) return SearchResponse.fromJson(cached, fromCache: true);
      }
      rethrow;
    }
  }

  Map<String, dynamic> _filtersJson(String source, SearchFilters filters) {
    if (source == 'ffn') return filters.toFfnJson();
    if (source == 'wattpad') return filters.toWattpadJson();
    return filters.toJson();
  }

  String _resolveSource(String? source) {
    final normalized = (source ?? '').trim().toLowerCase();
    return normalized.isEmpty ? 'ao3' : normalized;
  }

  Future<List<String>> autocomplete(String kind, String query, {String source = 'ao3'}) async {
    final term = query.trim();
    if (term.isEmpty) return const [];
    final resolvedSource = _resolveSource(source);
    final cacheKey = '$resolvedSource:$kind:${term.toLowerCase()}';
    final cached = _autocompleteCache[cacheKey];
    if (cached != null) return cached;
    final json = await _client.getJson(
      '/api/autocomplete',
      query: {'type': kind, 'q': term, 'source': resolvedSource},
    );
    final raw = json['results'];
    final results = raw is List ? raw.map((item) => '$item').toList(growable: false) : const <String>[];
    if (_autocompleteCache.length >= _autocompleteCacheLimit) {
      _autocompleteCache.remove(_autocompleteCache.keys.first);
    }
    _autocompleteCache[cacheKey] = results;
    return results;
  }

  Future<ParsedAo3Url> parseUrl(String url) async {
    final json = await _client.postJson('/api/search/parse-url', body: {'url': url});
    return ParsedAo3Url.fromJson(json);
  }

  Future<Ao3WorkDetails> fetchWork(int workId, {String source = 'ao3'}) async {
    final src = _resolveSource(source);
    final path = src == 'ao3' ? '/api/ao3/work/$workId' : '/api/sources/$src/work/$workId';
    final json = await _client.getJson(path);
    return Ao3WorkDetails.fromJson({...json, 'source': json['source'] ?? src});
  }

  Future<Ao3WorkDetails> fetchAo3Work(int workId) => fetchWork(workId);

  Future<List<Preset>> listPresets({String? source}) async {
    final resolved = source == null ? null : _resolveSource(source);
    final path = '/api/presets';
    final query = resolved == null ? null : {'source': resolved};
    final key = _cacheKey(
      'GET',
      path,
      query == null ? null : {'query': query},
    );
    try {
      final json = await _client.getJson(path, query: query);
      await _cache.putResponse(key, json);
      return _parsePresets(json);
    } on ApiException catch (error) {
      if (error.isNetworkError) {
        final cached = await _cache.getResponse(key);
        if (cached != null) return _parsePresets(cached);
      }
      rethrow;
    }
  }

  List<Preset> _parsePresets(Map<String, dynamic> json) {
    final raw = json['presets'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((item) => Preset.fromJson(item.map((key, value) => MapEntry('$key', value))))
        .toList(growable: false);
  }

  Future<Preset> createPreset(
    String name,
    SearchFilters filters, {
    String source = 'ao3',
  }) async {
    final resolved = _resolveSource(source);
    final json = await _client.postJson(
      '/api/presets',
      body: {
        'name': name,
        'source': resolved,
        'filters': _filtersJson(resolved, filters),
      },
    );
    return Preset.fromJson(json);
  }

  Future<void> deletePreset(int presetId) async {
    await _client.deleteJson('/api/presets/$presetId');
  }

  Future<SubmittedJob> submitDownload({
    required List<int> workIds,
    required List<String> formats,
    Map<String, String> titles = const {},
    String source = 'ao3',
    List<Map<String, Object?>>? items,
    CancelToken? cancelToken,
  }) async {
    final body = <String, dynamic>{
      if (items != null && items.isNotEmpty)
        'items': items
      else
        'work_ids': workIds,
      'formats': formats,
      if (items == null || items.isEmpty) 'titles': titles,
      if (items == null || items.isEmpty) 'source': _resolveSource(source),
    };
    final json = await _client.postJson(
      '/api/downloads',
      body: body,
      cancelToken: cancelToken,
    );
    return SubmittedJob.fromJson(json);
  }

  Future<SubmittedJob> submitBulk({
    required SearchFilters filters,
    required List<String> formats,
    required int limit,
    required int offset,
    bool skipExisting = true,
    String source = 'ao3',
  }) async {
    final resolved = _resolveSource(source);
    final json = await _client.postJson(
      '/api/downloads/bulk',
      body: {
        'source': resolved,
        'filters': _filtersJson(resolved, filters),
        'formats': formats,
        'limit': limit,
        'offset': offset,
        'skip_existing': skipExisting,
      },
    );
    return SubmittedJob.fromJson(json);
  }
}
