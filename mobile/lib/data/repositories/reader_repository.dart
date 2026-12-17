/// Reader payloads, EPUB parsing, PDF/file caching, and progress saving.
library;

import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/api_client.dart';
import '../../core/api_exception.dart';
import '../../src/markdown/from_html/html_markdown.dart';
import '../../src/reader/epub_reader.dart' as epub_reader;
import '../cache/cache_store.dart';
import '../cache/file_cache.dart';
import '../models/library_work.dart';
import '../models/reader_book.dart';

final class ReaderRepository {
  ReaderRepository(
    this._client,
    this._cache,
    this._fileCache, {
    this.isolateHtml = true,
  });

  final ApiClient _client;
  final CacheStore _cache;
  final FileCache _fileCache;
  final bool isolateHtml;

  Future<Map<String, dynamic>> _fetchReaderJson(int workId) async {
    final key = '${_client.baseUrl}|GET|/api/library/works/$workId/reader';
    try {
      final json = await _client.getJson('/api/library/works/$workId/reader');
      await _cache.putResponse(key, json);
      return json;
    } on ApiException catch (error) {
      if (!error.isNetworkError) rethrow;
      final cached = await _cache.getResponse(key);
      if (cached == null) rethrow;
      return cached;
    }
  }

  Future<ReaderBook> fetchHtmlBook(int workId) async {
    final json = await _fetchReaderJson(workId);
    final rawChapters = json['chapters'];
    final rawChapterList = <Map<String, String>>[];
    if (rawChapters is List) {
      for (final raw in rawChapters.whereType<Map>()) {
        final map = raw.map((key, value) => MapEntry('$key', value));
        rawChapterList.add({
          'title': '${map['title'] ?? 'Chapter'}',
          'html': '${map['html'] ?? ''}',
        });
      }
    }
    final introRaw = '${json['intro_html'] ?? ''}';
    final baseUrl = _client.baseUrl;
    Map<String, dynamic> convert() => _convertHtmlPayload(
      workId: workId,
      baseUrl: baseUrl,
      introHtml: introRaw,
      chapters: rawChapterList,
    );
    final converted = isolateHtml ? await Isolate.run(convert) : convert();
    final chapters = <ReaderChapter>[];
    for (final item in (converted['chapters'] as List?) ?? const []) {
      final map = item as Map;
      final rawAnchors = map['anchors'];
      chapters.add(
        ReaderChapter(
          title: '${map['title'] ?? 'Chapter'}',
          markdown: '${map['markdown'] ?? ''}',
          anchors: rawAnchors is Map
              ? rawAnchors.map((key, value) => MapEntry('$key', value as int))
              : const {},
        ),
      );
    }
    final rawAuthors = json['authors'];
    final authors = rawAuthors is List
        ? rawAuthors.map((item) => '$item').toList(growable: false)
        : const <String>[];
    final work = json['work'];
    final workMap = work is Map ? work.map((key, value) => MapEntry('$key', value)) : null;
    return ReaderBook(
      workId: workId,
      format: 'html',
      title: '${json['title'] ?? workMap?['title'] ?? 'Work $workId'}',
      authors: authors.isEmpty && workMap?['authors'] is List
          ? (workMap!['authors'] as List).map((item) => '$item').toList(growable: false)
          : authors,
      language: workMap?['language_code'] is String ? workMap!['language_code'] as String : null,
      introMarkdown: '${converted['intro'] ?? ''}',
      chapters: chapters,
      contents: [
        for (var i = 0; i < chapters.length; i++)
          ReaderContentsEntry(title: chapters[i].title, chapterIndex: i, depth: 0),
      ],
      pictures: const {},
      linkChapters: const [],
      progress: json['progress'] == null ? null : ReadingProgress.fromJson(json['progress']),
    );
  }

  Future<String> ensureReaderImage(int workId, String src) {
    return _fileCache.readerImage(workId, src);
  }

  /// Caches the HTML reader payload and its referenced images for offline use.
  Future<void> prefetchHtmlBook(int workId) async {
    final book = await fetchHtmlBook(workId);
    final pattern = RegExp(r'!\[[^\]]*\]\(<([^>]+)>\)');
    final sources = <String>{};
    for (final chapter in book.chapters) {
      for (final match in pattern.allMatches(chapter.markdown)) {
        final uri = Uri.tryParse(match.group(1) ?? '');
        final src = uri?.queryParameters['src'];
        if (src != null && src.isNotEmpty) sources.add(src);
        if (sources.length >= 40) break;
      }
      if (sources.length >= 40) break;
    }
    for (final src in sources) {
      try {
        await _fileCache.readerImage(workId, src);
      } on Object {
        // Images are best-effort for offline reading.
      }
    }
  }

  Future<String?> _remoteFileVersion(int workId, String format) async {
    try {
      final json = await _client.getJson('/api/library/works/$workId');
      final files = json['files'];
      if (files is! List) return null;
      for (final item in files.whereType<Map>()) {
        if ('${item['format']}' == format) {
          return '${item['size']}:${item['downloaded_at']}';
        }
      }
    } on Object {
      // Offline or unavailable: keep using any cached file we have.
    }
    return null;
  }

  Future<String> ensureEpubFile(
    int workId, {
    void Function(double?)? onProgress,
  }) async {
    final version = await _remoteFileVersion(workId, 'epub');
    final record = await _fileCache.download(
      workId,
      'epub',
      version: version,
      onProgress: (received, total) => onProgress?.call(total > 0 ? received / total : null),
    );
    return record.localPath;
  }

  Future<ReaderBook> openEpubBook(
    int workId, {
    void Function(double?)? onProgress,
  }) async {
    final path = await ensureEpubFile(workId, onProgress: onProgress);
    final cacheDir = await _epubCacheDir();
    return epub_reader.openEpubBook(workId: workId, path: path, cacheDir: cacheDir);
  }

  Future<String> _epubCacheDir() async {
    final cache = await getApplicationCacheDirectory();
    return p.join(cache.path, 'epub');
  }

  Future<String> ensurePdfFile(
    int workId, {
    void Function(double?)? onProgress,
  }) async {
    final version = await _remoteFileVersion(workId, 'pdf');
    final record = await _fileCache.download(
      workId,
      'pdf',
      version: version,
      onProgress: (received, total) => onProgress?.call(total > 0 ? received / total : null),
    );
    return record.localPath;
  }

  Future<void> saveProgress({
    required int workId,
    required int chapterIndex,
    required double scrollPercent,
    String? chapterTitle,
  }) async {
    final payload = <String, dynamic>{
      'chapter_index': chapterIndex,
      'scroll_percent': scrollPercent,
      'chapter_title': chapterTitle,
    };
    try {
      await _client.postJson('/api/library/works/$workId/progress', body: payload);
      await _cache.deletePendingProgress(_client.baseUrl, workId);
    } on ApiException catch (error) {
      if (!error.isNetworkError) return;
      await _cache.putPendingProgress(
        serverUrl: _client.baseUrl,
        workId: workId,
        chapterIndex: chapterIndex,
        scrollPercent: scrollPercent,
        chapterTitle: chapterTitle,
      );
    }
  }

  Future<void> flushPendingProgress() async {
    final pending = await _cache.listPendingProgress(_client.baseUrl);
    for (final record in pending) {
      try {
        await _client.postJson(
          '/api/library/works/${record.workId}/progress',
          body: {
            'chapter_index': record.chapterIndex,
            'scroll_percent': record.scrollPercent,
            'chapter_title': record.chapterTitle,
          },
        );
        await _cache.deletePendingProgress(_client.baseUrl, record.workId);
      } on ApiException {
        return;
      }
    }
  }
}

String? _htmlLink(String href) => href.trim().isEmpty ? null : href.trim();

String _embedMarkdownImage(String target, String alt) => '![$alt](<$target>)';

String? _htmlPictureProxy(String src, int workId, String baseUrl) {
  final trimmed = src.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed.startsWith('data:image/')) return trimmed;
  final uri = Uri.tryParse(trimmed);
  if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
    return '$baseUrl/api/library/works/$workId/reader/image'
        '?src=${Uri.encodeQueryComponent(trimmed)}';
  }
  return trimmed;
}

Map<String, dynamic> _convertHtmlPayload({
  required int workId,
  required String baseUrl,
  required String introHtml,
  required List<Map<String, String>> chapters,
}) {
  final markdown = HtmlMarkdown(
    picture: (src) => _htmlPictureProxy(src, workId, baseUrl),
    link: _htmlLink,
    embed: _embedMarkdownImage,
  );
  final convertedChapters = <Map<String, dynamic>>[];
  for (final chapter in chapters) {
    final result = markdown.convert(chapter['html'] ?? '');
    convertedChapters.add({
      'title': chapter['title'] ?? 'Chapter',
      'markdown': result.markdown,
      'anchors': result.anchors,
    });
  }
  final intro = introHtml.trim().isEmpty ? '' : markdown.convert(introHtml).markdown;
  return {'intro': intro, 'chapters': convertedChapters};
}
