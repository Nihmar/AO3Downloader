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

  String get ao3Href => url.isNotEmpty ? url : 'https://archiveofourown.org/works/$id';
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
  final bool fromCache;
}

sealed class ParsedAo3Url {
  const ParsedAo3Url();

  factory ParsedAo3Url.fromJson(Map<String, dynamic> json) {
    if (json['kind'] == 'work') {
      return ParsedWorkUrl(workId: _asInt(json['work_id']) ?? 0);
    }
    return ParsedSearchUrl(filters: SearchFilters.fromJson(json));
  }
}

final class ParsedWorkUrl extends ParsedAo3Url {
  const ParsedWorkUrl({required this.workId});
  final int workId;
}

final class ParsedSearchUrl extends ParsedAo3Url {
  const ParsedSearchUrl({required this.filters});
  final SearchFilters filters;
}

final class Ao3WorkDetails {
  const Ao3WorkDetails({required this.work, required this.formats, required this.ao3Url});

  factory Ao3WorkDetails.fromJson(Map<String, dynamic> json) {
    final rawWork = json['work'];
    return Ao3WorkDetails(
      work: Ao3Work.fromJson(
        rawWork is Map ? rawWork.map((key, value) => MapEntry('$key', value)) : const {},
      ),
      formats: _asStringList(json['formats']),
      ao3Url: _asString(json['ao3_url']) ?? '',
    );
  }

  final Ao3Work work;
  final List<String> formats;
  final String? ao3Url;
}

final class Preset {
  const Preset({required this.id, required this.name, required this.filters, required this.createdAt});

  factory Preset.fromJson(Map<String, dynamic> json) {
    final rawFilters = json['filters'];
    return Preset(
      id: _asInt(json['id']) ?? 0,
      name: '${json['name'] ?? ''}',
      filters: SearchFilters.fromJson(
        rawFilters is Map ? rawFilters.map((key, value) => MapEntry('$key', value)) : null,
      ),
      createdAt: _asString(json['created_at']) ?? '',
    );
  }

  final int id;
  final String name;
  final SearchFilters filters;
  final String createdAt;
}

final class SubmittedJob {
  const SubmittedJob({required this.id, required this.kind, required this.status, required this.total, this.message});

  factory SubmittedJob.fromJson(Map<String, dynamic> json) {
    return SubmittedJob(
      id: _asInt(json['id']) ?? 0,
      kind: _asString(json['kind']) ?? '',
      status: _asString(json['status']) ?? 'queued',
      total: _asInt(json['total']) ?? 0,
      message: _asString(json['message']),
    );
  }

  final int id;
  final String kind;
  final String status;
  final int total;
  final String? message;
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
