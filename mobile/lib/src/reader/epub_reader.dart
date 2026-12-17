/// Native EPUB reader bridge over the MIT-licensed Niman EPUB/Markdown stack.
library;

import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart' show InputFileStream;
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../../data/models/reader_book.dart';
import '../epub/epub_archive.dart';
import '../epub/epub_book.dart';
import '../epub/epub_picture_cache.dart';

String _pictureDirOf(String path, String cacheDir) {
  final stat = File(path).statSync();
  final key = '$path\n${stat.size}\n${stat.modified.microsecondsSinceEpoch}';
  return p.join(cacheDir, sha1.convert(key.codeUnits).toString());
}

Future<ReaderBook> openEpubBook({
  required int workId,
  required String path,
  required String cacheDir,
}) {
  return Isolate.run(() => _readEpub(workId, path, cacheDir));
}

ReaderBook _readEpub(int workId, String path, String cacheDir) {
  final input = InputFileStream(path);
  try {
    final book = parseEpub(EpubArchive.open(input));
    final pictureDir = _pictureDirOf(path, cacheDir);
    final pictures = _extractPictures(book, pictureDir);
    pruneEpubCache(cacheDir, keep: pictureDir);

    final chapterIndexByFile = <String, int>{};
    final chapterIndexByChapterFile = <String, int>{};
    for (var i = 0; i < book.chapters.length; i++) {
      chapterIndexByChapterFile[book.chapters[i].file] = i;
    }
    int? nextIndex;
    for (var i = book.spine.length - 1; i >= 0; i--) {
      final file = book.spine[i];
      final direct = chapterIndexByChapterFile[file];
      if (direct != null) nextIndex = direct;
      if (nextIndex != null) chapterIndexByFile[file] = nextIndex;
    }
    chapterIndexByFile.addAll(chapterIndexByChapterFile);

    final contents = <ReaderContentsEntry>[];
    for (final entry in book.contents) {
      final index = chapterIndexByFile[entry.file];
      if (index == null) continue;
      contents.add(
        ReaderContentsEntry(title: entry.title, chapterIndex: index, depth: entry.depth),
      );
    }

    final chapterTitles = List<String?>.filled(book.chapters.length, null);
    for (final entry in contents) {
      if (entry.chapterIndex >= 0 && entry.chapterIndex < chapterTitles.length) {
        chapterTitles[entry.chapterIndex] ??= entry.title;
      }
    }
    final chapters = <ReaderChapter>[];
    for (var i = 0; i < book.chapters.length; i++) {
      final chapter = book.chapters[i];
      var title = chapterTitles[i];
      if (title == null || title.trim().isEmpty) {
        final heading = RegExp(
          r'^#+\s+(.+)$',
          multiLine: true,
        ).firstMatch(chapter.markdown);
        title = heading?.group(1)?.trim();
      }
      title = (title == null || title.isEmpty) ? 'Chapter ${i + 1}' : title;
      chapters.add(
        ReaderChapter(
          title: title,
          markdown: chapter.markdown,
          anchors: chapter.anchors,
        ),
      );
    }

    final linkChapters = <ReaderLinkTarget?>[];
    for (final target in book.links) {
      final chapterIndex = chapterIndexByFile[target.file];
      int? line;
      if (chapterIndex != null && target.fragment.isNotEmpty) {
        line = epubAnchorLine(book.chapters[chapterIndex].anchors, target.fragment);
      }
      linkChapters.add(
        chapterIndex == null ? null : ReaderLinkTarget(chapterIndex: chapterIndex, line: line),
      );
    }

    final infoTitle = book.info.title?.trim();
    return ReaderBook(
      workId: workId,
      format: 'epub',
      title: infoTitle != null && infoTitle.isNotEmpty
          ? infoTitle
          : p.basenameWithoutExtension(path),
      authors: book.info.authors,
      language: book.info.language,
      introMarkdown: '',
      chapters: chapters,
      contents: contents,
      pictures: pictures,
      linkChapters: linkChapters,
      progress: null,
    );
  } finally {
    input.closeSync();
  }
}

Map<String, String> _extractPictures(EpubBook book, String dir) {
  final out = <String, String>{};
  if (book.pictures.isEmpty) return out;
  Directory(dir).createSync(recursive: true);
  markEpubFolderUsed(dir);
  dropStaleTemps(dir);
  for (var index = 0; index < book.pictures.length; index++) {
    final target = File(
      p.join(dir, '$index${p.extension(book.pictures[index]).toLowerCase()}'),
    );
    if (!target.existsSync()) {
      final bytes = book.pictureBytes(index);
      if (bytes == null) continue;
      writePictureWhole(target, bytes);
    }
    out['$epubPictureScheme:$index'] = target.path;
  }
  return out;
}
