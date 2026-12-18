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

  Future<SearchResponse> search(SearchFilters filters, {CancelToken? cancelToken}) async {
    final body = filters.toJson();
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

  Future<List<String>> autocomplete(String kind, String query) async {
    final term = query.trim();
    if (term.isEmpty) return const [];
    final cacheKey = '$kind:${term.toLowerCase()}';
    final cached = _autocompleteCache[cacheKey];
    if (cached != null) return cached;
    final json = await _client.getJson(
      '/api/autocomplete',
      query: {'type': kind, 'q': term},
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

  Future<Ao3WorkDetails> fetchAo3Work(int workId) async {
    final json = await _client.getJson('/api/ao3/work/$workId');
    return Ao3WorkDetails.fromJson(json);
  }

  Future<List<Preset>> listPresets() async {
    final key = _cacheKey('GET', '/api/presets');
    try {
      final json = await _client.getJson('/api/presets');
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

  Future<Preset> createPreset(String name, SearchFilters filters) async {
    final json = await _client.postJson(
      '/api/presets',
      body: {'name': name, 'filters': filters.toJson()},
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
    CancelToken? cancelToken,
  }) async {
    final json = await _client.postJson(
      '/api/downloads',
      body: {'work_ids': workIds, 'formats': formats, 'titles': titles},
      cancelToken: cancelToken,
    );
    return SubmittedJob.fromJson(json);
  }

  Future<SubmittedJob> submitBulk({
    required SearchFilters filters,
    required List<String> formats,
    required int limit,
    required int offset,
    bool skipExisting = false,
  }) async {
    final json = await _client.postJson(
      '/api/downloads/bulk',
      body: {
        'filters': filters.toJson(),
        'formats': formats,
        'limit': limit,
        'offset': offset,
        'skip_existing': skipExisting,
      },
    );
    return SubmittedJob.fromJson(json);
  }
}
