/// Reader payloads, EPUB parsing, PDF/file caching, and progress saving.
library;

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
  ReaderRepository(this._client, this._cache, this._fileCache);

  final ApiClient _client;
  final CacheStore _cache;
  final FileCache _fileCache;

  Future<ReaderBook> fetchHtmlBook(int workId) async {
    final key = '${_client.baseUrl}|GET|/api/library/works/$workId/reader';
    Map<String, dynamic> json;
    try {
      json = await _client.getJson('/api/library/works/$workId/reader');
      await _cache.putResponse(key, json);
    } on ApiException catch (error) {
      if (!error.isNetworkError) rethrow;
      final cached = await _cache.getResponse(key);
      if (cached == null) rethrow;
      json = cached;
    }

    final rawChapters = json['chapters'];
    final chapters = <ReaderChapter>[];
    if (rawChapters is List) {
      for (final raw in rawChapters.whereType<Map>()) {
        final map = raw.map((key, value) => MapEntry('$key', value));
        final html = '${map['html'] ?? ''}';
        final converted = _htmlMarkdown().convert(html);
        chapters.add(
          ReaderChapter(
            title: '${map['title'] ?? 'Chapter'}',
            markdown: converted.markdown,
            anchors: converted.anchors,
          ),
        );
      }
    }
    final introRaw = '${json['intro_html'] ?? ''}';
    final intro = introRaw.trim().isEmpty
        ? ''
        : _htmlMarkdown().convert(introRaw).markdown;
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
      language: workMap?['language_code'] as String?,
      introMarkdown: intro,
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

  HtmlMarkdown _htmlMarkdown() {
    return const HtmlMarkdown(
      picture: _htmlPicture,
      link: _htmlLink,
      embed: _embedMarkdownImage,
    );
  }

  Future<String> ensureEpubFile(
    int workId, {
    void Function(double?)? onProgress,
  }) async {
    final record = await _fileCache.download(
      workId,
      'epub',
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
    final record = await _fileCache.download(
      workId,
      'pdf',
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

String? _htmlPicture(String src) => src.trim().isEmpty ? null : src.trim();

String? _htmlLink(String href) => href.trim().isEmpty ? null : href.trim();

String _embedMarkdownImage(String target, String alt) => '![$alt](<$target>)';
