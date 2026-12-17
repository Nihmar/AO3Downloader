import 'dart:convert';
import 'dart:io';

import 'package:ao3downloader_mobile/src/reader/epub_reader.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses an EPUB into chapters, contents, and extracted pictures', () async {
    final temp = Directory.systemTemp.createTempSync('ao3-epub-test-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final epubPath = '${temp.path}/book.epub';
    final cacheDir = '${temp.path}/cache';
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Wl2nWQAAAAASUVORK5CYII=',
    );
    final archive = Archive()
      ..addFile(ArchiveFile('mimetype', 20, utf8.encode('application/epub+zip')))
      ..addFile(
        ArchiveFile(
          'META-INF/container.xml',
          200,
          utf8.encode(
            '<?xml version="1.0"?>'
            '<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">'
            '<rootfiles><rootfile full-path="OEBPS/content.opf" '
            'media-type="application/oebps-package+xml"/></rootfiles></container>',
          ),
        ),
      )
      ..addFile(
        ArchiveFile(
          'OEBPS/content.opf',
          1000,
          utf8.encode(
            '<package xmlns="http://www.idpf.org/2007/opf" version="3.0">'
            '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">'
            '<dc:title>Test Book</dc:title><dc:creator>Author One</dc:creator>'
            '<dc:language>en</dc:language></metadata>'
            '<manifest>'
            '<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>'
            '<item id="c1" href="ch1.xhtml" media-type="application/xhtml+xml"/>'
            '<item id="c2" href="ch2.xhtml" media-type="application/xhtml+xml"/>'
            '<item id="img" href="pic.png" media-type="image/png"/>'
            '</manifest>'
            '<spine><itemref idref="c1"/><itemref idref="c2"/></spine>'
            '</package>',
          ),
        ),
      )
      ..addFile(
        ArchiveFile(
          'OEBPS/nav.xhtml',
          500,
          utf8.encode(
            '<html xmlns:epub="http://www.idpf.org/2007/ops"><body>'
            '<nav epub:type="toc"><ol>'
            '<li><a href="ch1.xhtml">Chapter One</a></li>'
            '<li><a href="ch2.xhtml">Chapter Two</a></li>'
            '</ol></nav></body></html>',
          ),
        ),
      )
      ..addFile(
        ArchiveFile(
          'OEBPS/ch1.xhtml',
          500,
          utf8.encode(
            '<html><body><h1>Chapter One</h1><p>First chapter text.</p>'
            '<p><img src="pic.png" alt="Pic"/></p></body></html>',
          ),
        ),
      )
      ..addFile(
        ArchiveFile(
          'OEBPS/ch2.xhtml',
          500,
          utf8.encode(
            '<html><body><h1>Chapter Two</h1><p id="note">Second chapter text.</p></body></html>',
          ),
        ),
      )
      ..addFile(ArchiveFile('OEBPS/pic.png', png.length, png));
    await File(epubPath).writeAsBytes(ZipEncoder().encode(archive));

    final book = await openEpubBook(workId: 7, path: epubPath, cacheDir: cacheDir);
    expect(book.format, 'epub');
    expect(book.title, 'Test Book');
    expect(book.authors, ['Author One']);
    expect(book.language, 'en');
    expect(book.chapters, hasLength(2));
    expect(book.chapters[0].title, 'Chapter One');
    expect(book.chapters[0].markdown, contains('First chapter text.'));
    expect(book.chapters[0].markdown, contains('epub-picture:0'));
    expect(book.chapters[1].markdown, contains('Second chapter text.'));
    expect(book.contents.map((entry) => entry.title), ['Chapter One', 'Chapter Two']);
    expect(book.pictures['epub-picture:0'], isNotNull);
    expect(File(book.pictures['epub-picture:0']!).existsSync(), isTrue);
  });
}
