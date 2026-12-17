/// Unified models for the native HTML/EPUB reader.
library;

import 'library_work.dart';

final class ReaderChapter {
  const ReaderChapter({
    required this.title,
    required this.markdown,
    this.anchors = const {},
  });

  final String title;
  final String markdown;
  final Map<String, int> anchors;
}

final class ReaderContentsEntry {
  const ReaderContentsEntry({
    required this.title,
    required this.chapterIndex,
    required this.depth,
  });

  final String title;
  final int chapterIndex;
  final int depth;
}

final class ReaderLinkTarget {
  const ReaderLinkTarget({required this.chapterIndex, this.line});

  final int chapterIndex;
  final int? line;
}

final class ReaderBook {
  const ReaderBook({
    required this.workId,
    required this.format,
    required this.title,
    required this.authors,
    required this.language,
    required this.introMarkdown,
    required this.chapters,
    required this.contents,
    required this.pictures,
    required this.linkChapters,
    required this.progress,
  });

  final int workId;
  final String format;
  final String title;
  final List<String> authors;
  final String? language;
  final String introMarkdown;
  final List<ReaderChapter> chapters;
  final List<ReaderContentsEntry> contents;
  final Map<String, String> pictures;
  final List<ReaderLinkTarget?> linkChapters;
  final ReadingProgress? progress;

  ReaderBook withProgress(ReadingProgress? progress) {
    return ReaderBook(
      workId: workId,
      format: format,
      title: title,
      authors: authors,
      language: language,
      introMarkdown: introMarkdown,
      chapters: chapters,
      contents: contents,
      pictures: pictures,
      linkChapters: linkChapters,
      progress: progress,
    );
  }
}
