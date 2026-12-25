/// Models returned by the search and AO3-work endpoints.
library;

import 'search_filters.dart';

final class Ao3Work {
  const Ao3Work({
    required this.id,
    required this.title,
    required this.authors,
    required this.fandoms,
    required this.rating,
    required this.archiveWarnings,
    required this.categories,
    required this.characters,
    required this.relationships,
    required this.additionalTags,
    required this.language,
    required this.languageCode,
    required this.wordCount,
    required this.chaptersCurrent,
    required this.chaptersTotal,
    required this.complete,
    required this.summary,
    required this.kudos,
    required this.hits,
    required this.bookmarks,
    required this.comments,
    required this.publishedAt,
    required this.updatedAt,
    required this.ao3UpdatedAt,
    required this.restricted,
    required this.url,
    this.source = 'ao3',
    this.sourceMeta = const <String, dynamic>{},
    this.libraryFormats = const [],
  });

  factory Ao3Work.fromJson(Map<String, dynamic> json) {
    return Ao3Work(
      id: _asInt(json['id']) ?? 0,
      title: '${json['title'] ?? 'Untitled'}',
      authors: _asStringList(json['authors']),
      fandoms: _asStringList(json['fandoms']),
      rating: _asString(json['rating']),
      archiveWarnings: _asStringList(json['archive_warnings']),
      categories: _asStringList(json['categories']),
      characters: _asStringList(json['characters']),
      relationships: _asStringList(json['relationships']),
      additionalTags: _asStringList(json['additional_tags']),
      language: _asString(json['language']),
      languageCode: _asString(json['language_code']),
      wordCount: _asInt(json['word_count']),
      chaptersCurrent: _asInt(json['chapters_current']),
      chaptersTotal: _asInt(json['chapters_total']),
      complete: json['complete'] is bool ? json['complete'] as bool : null,
      summary: _asString(json['summary']),
      kudos: _asInt(json['kudos']),
      hits: _asInt(json['hits']),
      bookmarks: _asInt(json['bookmarks']),
      comments: _asInt(json['comments']),
      publishedAt: _asString(json['published_at']),
      updatedAt: _asString(json['updated_at']),
      ao3UpdatedAt: _asInt(json['ao3_updated_at']),
      restricted: json['restricted'] == true,
      url: _asString(json['url']) ?? '',
      source: _normSource(json['source']),
      sourceMeta: json['source_meta'] is Map
          ? (json['source_meta'] as Map).map((key, value) => MapEntry('$key', value))
          : const <String, dynamic>{},
      libraryFormats: _asStringList(json['library_formats']),
    );
  }

  final int id;
  final String title;
  final List<String> authors;
  final List<String> fandoms;
  final String? rating;
  final List<String> archiveWarnings;
  final List<String> categories;
  final List<String> characters;
  final List<String> relationships;
  final List<String> additionalTags;
  final String? language;
  final String? languageCode;
  final int? wordCount;
  final int? chaptersCurrent;
  final int? chaptersTotal;
  final bool? complete;
  final String? summary;
  final int? kudos;
  final int? hits;
  final int? bookmarks;
  final int? comments;
  final String? publishedAt;
  final String? updatedAt;
  final int? ao3UpdatedAt;
  final bool restricted;
  final String url;
  final String source;
  final Map<String, dynamic> sourceMeta;

  /// Formats already downloaded; only filled in by the search endpoint.
  final List<String> libraryFormats;

  bool get isFfn => source == 'ffn';
  bool get isWattpad => source == 'wattpad';

  List<String> get genres {
    final raw = sourceMeta['genres'];
    if (raw is List) return raw.map((item) => '$item').toList(growable: false);
    return const [];
  }

  String get sourceHref {
    if (url.isNotEmpty) return url;
    if (source == 'ffn') return 'https://www.fanfiction.net/s/$id/1/';
    if (source == 'wattpad') return 'https://www.wattpad.com/story/$id';
    return 'https://archiveofourown.org/works/$id';
  }

  String get ao3Href => sourceHref;
}

final class SearchResponse {
  const SearchResponse({
    required this.works,
    required this.total,
    required this.page,
    required this.pages,
    required this.perPage,
    required this.searchUrl,
    required this.filters,
    required this.cached,
    this.source = 'ao3',
    this.fromCache = false,
  });

  factory SearchResponse.fromJson(Map<String, dynamic> json, {bool fromCache = false}) {
    final rawWorks = json['works'];
    final works = rawWorks is List
        ? rawWorks
              .whereType<Map>()
              .map((item) => Ao3Work.fromJson(item.map((key, value) => MapEntry('$key', value))))
              .toList(growable: false)
        : const <Ao3Work>[];
    final rawFilters = json['filters'];
    return SearchResponse(
      works: works,
      total: _asInt(json['total']) ?? 0,
      page: _asInt(json['page']) ?? 1,
      pages: _asInt(json['pages']) ?? 0,
      perPage: _asInt(json['per_page']) ?? 20,
      searchUrl: _asString(json['search_url']),
      filters: SearchFilters.fromJson(
        rawFilters is Map ? rawFilters.map((key, value) => MapEntry('$key', value)) : null,
      ),
      cached: json['cached'] == true,
      source: _normSource(json['source'] ?? _firstWorkSource(json)),
      fromCache: fromCache,
    );
  }

  final List<Ao3Work> works;
  final int total;
  final int page;
  final int pages;
  final int perPage;
  final String? searchUrl;
  final SearchFilters filters;
  final bool cached;
  final String source;
  final bool fromCache;
}

sealed class ParsedAo3Url {
  const ParsedAo3Url();

  factory ParsedAo3Url.fromJson(Map<String, dynamic> json) {
    final source = _normSource(json['source']);
    if (json['kind'] == 'work') {
      return ParsedWorkUrl(workId: _asInt(json['work_id']) ?? 0, source: source);
    }
    return ParsedSearchUrl(filters: SearchFilters.fromJson(json), source: source);
  }
}

final class ParsedWorkUrl extends ParsedAo3Url {
  const ParsedWorkUrl({required this.workId, this.source = 'ao3'});
  final int workId;
  final String source;
}

final class ParsedSearchUrl extends ParsedAo3Url {
  const ParsedSearchUrl({required this.filters, this.source = 'ao3'});
  final SearchFilters filters;
  final String source;
}

final class Ao3WorkDetails {
  const Ao3WorkDetails({
    required this.work,
    required this.formats,
    required this.ao3Url,
    this.source = 'ao3',
    this.chapterCount,
  });

  factory Ao3WorkDetails.fromJson(Map<String, dynamic> json) {
    final rawWork = json['work'];
    final source = _normSource(json['source'] ?? (rawWork is Map ? rawWork['source'] : null));
    return Ao3WorkDetails(
      work: Ao3Work.fromJson(
        rawWork is Map ? rawWork.map((key, value) => MapEntry('$key', value)) : const {},
      ),
      formats: _asStringList(json['formats']),
      ao3Url: _asString(json['ao3_url'] ?? json['ffn_url']) ?? '',
      source: source,
      chapterCount: _asInt(json['chapter_count']),
    );
  }

  final Ao3Work work;
  final List<String> formats;
  final String? ao3Url;
  final String source;
  final int? chapterCount;
}

final class Preset {
  const Preset({
    required this.id,
    required this.name,
    required this.filters,
    required this.createdAt,
    this.source = 'ao3',
  });

  factory Preset.fromJson(Map<String, dynamic> json) {
    final rawFilters = json['filters'];
    final filterMap = rawFilters is Map
        ? rawFilters.map((key, value) => MapEntry('$key', value))
        : <String, dynamic>{};
    final source = _normSource(json['source'] ?? filterMap['source']);
    if ((source == 'ffn' || source == 'wattpad') && filterMap['source'] == null) {
      filterMap['source'] = source;
    }
    return Preset(
      id: _asInt(json['id']) ?? 0,
      name: '${json['name'] ?? ''}',
      filters: SearchFilters.fromJson(filterMap),
      createdAt: _asString(json['created_at']) ?? '',
      source: source,
    );
  }

  final int id;
  final String name;
  final SearchFilters filters;
  final String createdAt;
  final String source;
}

final class SubmittedJob {
  const SubmittedJob({
    required this.id,
    required this.kind,
    required this.status,
    required this.total,
    this.message,
    this.source = 'ao3',
  });

  factory SubmittedJob.fromJson(Map<String, dynamic> json) {
    return SubmittedJob(
      id: _asInt(json['id']) ?? 0,
      kind: _asString(json['kind']) ?? '',
      status: _asString(json['status']) ?? 'queued',
      total: _asInt(json['total']) ?? 0,
      message: _asString(json['message']),
      source: _normSource(json['source'] ?? (json['jobs'] is List
          ? ((json['jobs'] as List).isNotEmpty && (json['jobs'] as List).first is Map
              ? ((json['jobs'] as List).first as Map)['source']
              : null)
          : null)),
    );
  }

  final int id;
  final String kind;
  final String status;
  final int total;
  final String? message;
  final String source;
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

List<String> _asStringList(Object? value) {
  if (value is! List) return const [];
  return value.map((item) => '$item').toList(growable: false);
}


String _normSource(Object? value) {
  final text = '${value ?? ''}'.trim().toLowerCase();
  return text.isEmpty ? 'ao3' : text;
}

Object? _firstWorkSource(Map<String, dynamic> json) {
  final works = json['works'];
  if (works is List && works.isNotEmpty && works.first is Map) {
    return (works.first as Map)['source'];
  }
  return null;
}
