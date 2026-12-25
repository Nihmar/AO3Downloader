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

  String _normSource(String? source) {
    final normalized = (source ?? '').trim().toLowerCase();
    return normalized.isEmpty ? 'ao3' : normalized;
  }

  String _workApi(String source, int workId, String suffix) {
    final src = _normSource(source);
    return src == 'ao3'
        ? '/api/library/works/$workId$suffix'
        : '/api/library/works/$src/$workId$suffix';
  }

  Future<Map<String, dynamic>> _fetchReaderJson(
    int workId, {
    String source = 'ao3',
  }) async {
    final src = _normSource(source);
    final path = _workApi(src, workId, '/reader');
    final key = '${_client.baseUrl}|GET|$path';
    try {
      final json = await _client.getJson(path);
      await _cache.putResponse(key, json);
      return json;
    } on ApiException catch (error) {
      if (!error.isNetworkError) rethrow;
      final cached = await _cache.getResponse(key);
      if (cached == null) rethrow;
      return cached;
    }
  }

  Future<ReaderBook> fetchHtmlBook(int workId, {String source = 'ao3'}) async {
    final src = _normSource(source);
    // Unsent offline progress is newer than whatever the server returns.
    final pending = (await _cache.listPendingProgress(_client.baseUrl, source: src))
        .where((record) => record.workId == workId)
        .firstOrNull;
    final json = await _fetchReaderJson(workId, source: src);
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
      source: src,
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
      progress: pending != null
          ? ReadingProgress(
              chapterIndex: pending.chapterIndex,
              scrollPercent: pending.scrollPercent,
              chapterTitle: pending.chapterTitle,
              updatedAt: '',
            )
          : json['progress'] == null
          ? null
          : ReadingProgress.fromJson(json['progress']),
    );
  }

  Future<String> ensureReaderImage(
    int workId,
    String src, {
    String source = 'ao3',
  }) {
    return _fileCache.readerImage(workId, src, source: source);
  }

  /// Caches the HTML reader payload and its referenced images for offline use.
  Future<void> prefetchHtmlBook(int workId, {String source = 'ao3'}) async {
    final sourceId = _normSource(source);
    final book = await fetchHtmlBook(workId, source: sourceId);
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
    for (final imageSrc in sources) {
      try {
        await _fileCache.readerImage(workId, imageSrc, source: sourceId);
      } on Object {
        // Images are best-effort for offline reading.
      }
    }
  }

  Future<String?> _remoteFileVersion(
    int workId,
    String format, {
    String source = 'ao3',
  }) async {
    try {
      final json = await _client.getJson(_workApi(source, workId, ''));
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
    String source = 'ao3',
    void Function(double?)? onProgress,
  }) async {
    final src = _normSource(source);
    final version = await _remoteFileVersion(workId, 'epub', source: src);
    final record = await _fileCache.download(
      workId,
      'epub',
      source: src,
      version: version,
      onProgress: (received, total) => onProgress?.call(total > 0 ? received / total : null),
    );
    return record.localPath;
  }

  Future<ReaderBook> openEpubBook(
    int workId, {
    String source = 'ao3',
    void Function(double?)? onProgress,
  }) async {
    final src = _normSource(source);
    final path = await ensureEpubFile(workId, source: src, onProgress: onProgress);
    final cacheDir = await _epubCacheDir(src);
    return epub_reader.openEpubBook(workId: workId, path: path, cacheDir: cacheDir);
  }

  Future<String> _epubCacheDir(String source) async {
    final cache = await getApplicationCacheDirectory();
    return p.join(cache.path, source == 'ao3' ? 'epub' : 'epub_$source');
  }

  Future<String> ensurePdfFile(
    int workId, {
    String source = 'ao3',
    void Function(double?)? onProgress,
  }) async {
    final src = _normSource(source);
    final version = await _remoteFileVersion(workId, 'pdf', source: src);
    final record = await _fileCache.download(
      workId,
      'pdf',
      source: src,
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
    String source = 'ao3',
  }) async {
    final src = _normSource(source);
    final payload = <String, dynamic>{
      'chapter_index': chapterIndex,
      'scroll_percent': scrollPercent,
      'chapter_title': chapterTitle,
    };
    try {
      await _client.postJson(_workApi(src, workId, '/progress'), body: payload);
      await _cache.deletePendingProgress(_client.baseUrl, workId, source: src);
    } on ApiException catch (error) {
      if (!error.isNetworkError) return;
      await _cache.putPendingProgress(
        serverUrl: _client.baseUrl,
        source: src,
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
          _workApi(record.source, record.workId, '/progress'),
          body: {
            'chapter_index': record.chapterIndex,
            'scroll_percent': record.scrollPercent,
            'chapter_title': record.chapterTitle,
          },
        );
        await _cache.deletePendingProgress(
          _client.baseUrl,
          record.workId,
          source: record.source,
        );
      } on ApiException catch (error) {
        final status = error.statusCode ?? 0;
        if (status < 400 || status >= 500) return;
        // The server rejected this record (e.g. deleted work): drop it so it
        // does not block the others forever.
        await _cache.deletePendingProgress(
          _client.baseUrl,
          record.workId,
          source: record.source,
        );
      }
    }
  }
}

String? _htmlLink(String href) => href.trim().isEmpty ? null : href.trim();

String _embedMarkdownImage(String target, String alt) => '![$alt](<$target>)';

String? _htmlPictureProxy(String src, int workId, String baseUrl, String source) {
  final trimmed = src.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed.startsWith('data:image/')) return trimmed;
  final uri = Uri.tryParse(trimmed);
  if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
    final prefix = source == 'ao3'
        ? '$baseUrl/api/library/works/$workId/reader/image'
        : '$baseUrl/api/library/works/$source/$workId/reader/image';
    return '$prefix?src=${Uri.encodeQueryComponent(trimmed)}';
  }
  return trimmed;
}

Map<String, dynamic> _convertHtmlPayload({
  required int workId,
  required String source,
  required String baseUrl,
  required String introHtml,
  required List<Map<String, String>> chapters,
}) {
  final markdown = HtmlMarkdown(
    picture: (src) => _htmlPictureProxy(src, workId, baseUrl, source),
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
