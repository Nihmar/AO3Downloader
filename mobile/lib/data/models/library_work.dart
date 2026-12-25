/// Library work, file, progress, and facet models.
library;

import 'dart:math' show max;

import 'ao3_work.dart';
import 'search_filters.dart';
import 'server_meta.dart';

final class LibraryFile {
  const LibraryFile({
    required this.format,
    required this.relativePath,
    required this.size,
    required this.downloadedAt,
    required this.origin,
    required this.openUrl,
    required this.downloadUrl,
    this.source = 'ao3',
  });

  factory LibraryFile.fromJson(Map<String, dynamic> json, {String? source}) {
    final format = '${json['format'] ?? ''}';
    final workId = json['work_id'];
    return LibraryFile(
      format: format,
      relativePath: '${json['relative_path'] ?? ''}',
      size: _asInt(json['size']) ?? 0,
      downloadedAt: _asString(json['downloaded_at']) ?? '',
      origin: _asString(json['origin']) ?? 'ao3',
      openUrl: _asString(json['open_url']) ??
          (workId == null ? '' : '/api/library/works/$workId/files/$format'),
      downloadUrl: _asString(json['download_url']) ??
          (workId == null ? '' : '/api/library/works/$workId/files/$format?download=1'),
      source: _source(json['source'] ?? source),
    );
  }

  final String format;
  final String relativePath;
  final int size;
  final String downloadedAt;
  final String origin;
  final String openUrl;
  final String downloadUrl;
  final String source;
}

final class ReadingProgress {
  const ReadingProgress({
    required this.chapterIndex,
    required this.scrollPercent,
    required this.chapterTitle,
    required this.updatedAt,
  });

  factory ReadingProgress.fromJson(Object? raw) {
    final json = raw is Map ? raw.map((key, value) => MapEntry('$key', value)) : const <String, dynamic>{};
    return ReadingProgress(
      chapterIndex: _asInt(json['chapter_index']) ?? 0,
      scrollPercent: _asDouble(json['scroll_percent']) ?? 0,
      chapterTitle: _asString(json['chapter_title']),
      updatedAt: _asString(json['updated_at']) ?? '',
    );
  }

  final int chapterIndex;
  final double scrollPercent;
  final String? chapterTitle;
  final String updatedAt;
}

final class LibraryWork {
  const LibraryWork({
    required this.work,
    required this.files,
    required this.progress,
    required this.folder,
    required this.firstDownloadedAt,
    required this.lastSyncedAt,
    this.readingStatus = 'unread',
  });

  factory LibraryWork.fromJson(Map<String, dynamic> json) {
    final rawFiles = json['files'];
    final files = rawFiles is List
        ? rawFiles
              .whereType<Map>()
              .map(
                (item) => LibraryFile.fromJson(
                  {
                    ...item.map((key, value) => MapEntry('$key', value)),
                    'work_id': json['id'],
                    if (item['source'] == null) 'source': json['source'] ?? 'ao3',
                  },
                ),
              )
              .toList(growable: false)
        : const <LibraryFile>[];
    return LibraryWork(
      work: Ao3Work.fromJson(json),
      files: files,
      progress: json['progress'] == null ? null : ReadingProgress.fromJson(json['progress']),
      folder: _asString(json['folder']),
      firstDownloadedAt: _asString(json['first_downloaded_at']),
      lastSyncedAt: _asString(json['last_synced_at']),
      readingStatus:
          _asString(json['reading_status']) ?? (json['progress'] == null ? 'unread' : 'reading'),
    );
  }

  final Ao3Work work;
  final List<LibraryFile> files;
  final ReadingProgress? progress;
  final String? folder;
  final String? firstDownloadedAt;
  final String? lastSyncedAt;

  /// `unread`, `reading`, or `finished`, computed by the server.
  final String readingStatus;

  bool get isFinished => readingStatus == 'finished';

  /// Reading position over the whole work (0-100), not just its last chapter.
  double get overallPercent {
    final current = progress;
    if (current == null) return 0;
    if (isFinished) return 100;
    final chapters = max(work.chaptersCurrent ?? 1, current.chapterIndex + 1);
    return ((current.chapterIndex + current.scrollPercent / 100) / chapters * 100)
        .clamp(0, 100)
        .toDouble();
  }

  int get id => work.id;
  String get title => work.title;
  String get source => work.source;
  String get key => '${work.source}:${work.id}';
  bool get isFfn => work.isFfn;
  bool get isWattpad => work.isWattpad;

  LibraryFile? file(String format) {
    for (final item in files) {
      if (item.format == format) return item;
    }
    return null;
  }

  bool get hasHtml => file('html') != null;
  bool get hasEpub => file('epub') != null;

  LibraryWork copyWith({Ao3Work? work, List<LibraryFile>? files, ReadingProgress? progress}) {
    return LibraryWork(
      work: work ?? this.work,
      files: files ?? this.files,
      progress: progress ?? this.progress,
      folder: folder,
      firstDownloadedAt: firstDownloadedAt,
      lastSyncedAt: lastSyncedAt,
      readingStatus: readingStatus,
    );
  }
}

final class LibrarySearchResponse {
  const LibrarySearchResponse({
    required this.works,
    required this.total,
    required this.page,
    required this.pages,
    required this.perPage,
    required this.filters,
    this.fromCache = false,
  });

  factory LibrarySearchResponse.fromJson(Map<String, dynamic> json, {bool fromCache = false}) {
    final rawWorks = json['works'];
    final works = rawWorks is List
        ? rawWorks
              .whereType<Map>()
              .map(
                (item) => LibraryWork.fromJson(
                  item.map((key, value) => MapEntry('$key', value)),
                ),
              )
              .toList(growable: false)
        : const <LibraryWork>[];
    final rawFilters = json['filters'];
    return LibrarySearchResponse(
      works: works,
      total: _asInt(json['total']) ?? 0,
      page: _asInt(json['page']) ?? 1,
      pages: _asInt(json['pages']) ?? 0,
      perPage: _asInt(json['per_page']) ?? 20,
      filters: SearchFilters.fromJson(
        rawFilters is Map ? rawFilters.map((key, value) => MapEntry('$key', value)) : null,
      ),
      fromCache: fromCache,
    );
  }

  final List<LibraryWork> works;
  final int total;
  final int page;
  final int pages;
  final int perPage;
  final SearchFilters filters;
  final bool fromCache;
}

final class FacetItem {
  const FacetItem({required this.name, required this.count});

  factory FacetItem.fromJson(Object? raw) {
    final json = raw is Map ? raw.map((key, value) => MapEntry('$key', value)) : const <String, dynamic>{};
    return FacetItem(
      name: '${json['name'] ?? ''}',
      count: _asInt(json['count']) ?? 0,
    );
  }

  final String name;
  final int count;
}

final class LanguageFacet {
  const LanguageFacet({required this.name, required this.code, required this.count});

  factory LanguageFacet.fromJson(Object? raw) {
    final json = raw is Map ? raw.map((key, value) => MapEntry('$key', value)) : const <String, dynamic>{};
    return LanguageFacet(
      name: '${json['name'] ?? ''}',
      code: _asString(json['code']),
      count: _asInt(json['count']) ?? 0,
    );
  }

  final String name;
  final String? code;
  final int count;
}

final class LibraryFacets {
  const LibraryFacets({
    required this.fandoms,
    required this.authors,
    required this.characters,
    required this.relationships,
    required this.freeform,
    required this.warnings,
    required this.categories,
    required this.ratings,
    this.genres = const [],
    this.sources = const [],
    required this.languages,
    required this.formats,
    required this.totalWorks,
  });

  factory LibraryFacets.fromJson(Map<String, dynamic> json) {
    List<T> listOf<T>(String key, T Function(Object?) parse) {
      final value = json[key];
      if (value is! List) return <T>[];
      return value.map(parse).toList(growable: false);
    }

    return LibraryFacets(
      fandoms: listOf('fandoms', FacetItem.fromJson),
      authors: listOf('authors', FacetItem.fromJson),
      characters: listOf('characters', FacetItem.fromJson),
      relationships: listOf('relationships', FacetItem.fromJson),
      freeform: listOf('freeform', FacetItem.fromJson),
      warnings: listOf('warnings', FacetItem.fromJson),
      categories: listOf('categories', FacetItem.fromJson),
      ratings: listOf('ratings', FacetItem.fromJson),
      genres: listOf('genres', FacetItem.fromJson),
      sources: listOf('sources', FacetItem.fromJson),
      languages: listOf('languages', LanguageFacet.fromJson),
      formats: listOf('formats', FacetItem.fromJson),
      totalWorks: _asInt(json['total_works']) ?? 0,
    );
  }

  final List<FacetItem> fandoms;
  final List<FacetItem> authors;
  final List<FacetItem> characters;
  final List<FacetItem> relationships;
  final List<FacetItem> freeform;
  final List<FacetItem> warnings;
  final List<FacetItem> categories;
  final List<FacetItem> ratings;
  final List<FacetItem> genres;
  final List<FacetItem> sources;
  final List<LanguageFacet> languages;
  final List<FacetItem> formats;
  final int totalWorks;

  Future<List<String>> suggest(String kind, String query) async {
    final q = query.trim().toLowerCase();
    final List<FacetItem> items = switch (kind) {
      'fandom' => fandoms,
      'character' => characters,
      'relationship' => relationships,
      'freeform' => freeform,
      'genre' => genres,
      _ => [
        ...fandoms,
        ...characters,
        ...relationships,
        ...freeform,
        ...genres,
        ...warnings,
        ...categories,
      ],
    };
    final seen = <String>{};
    final out = <String>[];
    for (final item in items) {
      if (q.isNotEmpty && !item.name.toLowerCase().contains(q)) continue;
      if (seen.add(item.name.toLowerCase())) {
        out.add(item.name);
        if (out.length >= 12) break;
      }
    }
    return out;
  }
}

const List<ValueLabelOption> librarySortColumns = [
  ValueLabelOption(value: '_score', label: 'Last updated'),
  ValueLabelOption(value: 'downloaded_at', label: 'Last downloaded'),
  ValueLabelOption(value: 'last_read', label: 'Last read'),
  ValueLabelOption(value: 'title_to_sort_on', label: 'Title'),
  ValueLabelOption(value: 'authors_to_sort_on', label: 'Author'),
  ValueLabelOption(value: 'fandom', label: 'Fandom'),
  ValueLabelOption(value: 'revised_at', label: 'Date updated'),
  ValueLabelOption(value: 'created_at', label: 'Date posted'),
  ValueLabelOption(value: 'word_count', label: 'Word count'),
  ValueLabelOption(value: 'chapters', label: 'Chapters'),
  ValueLabelOption(value: 'hits', label: 'Hits'),
  ValueLabelOption(value: 'kudos_count', label: 'Kudos'),
  ValueLabelOption(value: 'comments_count', label: 'Comments'),
  ValueLabelOption(value: 'bookmarks_count', label: 'Bookmarks'),
];

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}');
}

double? _asDouble(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse('${value ?? ''}');
}

String? _asString(Object? value) {
  if (value == null) return null;
  final text = '$value';
  return text.isEmpty ? null : text;
}


String _source(Object? value) {
  final text = '${value ?? ''}'.trim().toLowerCase();
  return text.isEmpty ? 'ao3' : text;
}
