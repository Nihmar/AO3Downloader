import 'package:ao3downloader_mobile/data/models/library_work.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses library work with files and progress', () {
    final work = LibraryWork.fromJson({
      'id': 1001,
      'title': 'The First Work',
      'authors': ['alice'],
      'fandoms': ['Example Fandom'],
      'rating': 'Explicit',
      'word_count': 12345,
      'chapters_current': 3,
      'chapters_total': 3,
      'complete': true,
      'summary': 'A summary.',
      'url': 'https://archiveofourown.org/works/1001',
      'folder': 'Example Fandom/alice/The First Work (1001)',
      'files': [
        {
          'format': 'html',
          'relative_path': 'Example Fandom/alice/The First Work (1001)/The First Work.html',
          'size': 1234,
          'downloaded_at': '2026-01-01T10:00:00+00:00',
          'origin': 'ao3',
          'open_url': '/api/library/works/1001/files/html',
          'download_url': '/api/library/works/1001/files/html?download=1',
        },
      ],
      'progress': {
        'chapter_index': 1,
        'scroll_percent': 42.5,
        'chapter_title': 'Chapter 2',
        'updated_at': '2026-01-02T10:00:00+00:00',
      },
    });
    expect(work.id, 1001);
    expect(work.title, 'The First Work');
    expect(work.hasHtml, isTrue);
    expect(work.hasEpub, isFalse);
    expect(work.files.single.format, 'html');
    expect(work.files.single.size, 1234);
    expect(work.progress!.chapterIndex, 1);
    expect(work.progress!.scrollPercent, 42.5);
    expect(work.folder, contains('The First Work'));
  });

  test('parses library search response and facets', () {
    final response = LibrarySearchResponse.fromJson({
      'works': [
        {'id': 1001, 'title': 'The First Work'},
      ],
      'total': 1,
      'page': 1,
      'pages': 1,
      'per_page': 20,
      'filters': {'query': 'first', 'page': 1},
    });
    expect(response.works.single.title, 'The First Work');
    expect(response.filters.query, 'first');
    expect(response.fromCache, isFalse);

    final facets = LibraryFacets.fromJson({
      'fandoms': [
        {'name': 'Example Fandom', 'count': 2},
      ],
      'authors': [
        {'name': 'alice', 'count': 1},
      ],
      'characters': [],
      'relationships': [],
      'freeform': [
        {'name': 'Fluff', 'count': 3},
      ],
      'warnings': [],
      'categories': [],
      'ratings': [],
      'languages': [
        {'name': 'English', 'code': 'en', 'count': 2},
      ],
      'formats': [
        {'name': 'html', 'count': 2},
      ],
      'total_works': 2,
    });
    expect(facets.totalWorks, 2);
    expect(facets.fandoms.single.name, 'Example Fandom');
    expect(facets.languages.single.code, 'en');

    expect(facets.suggest('fandom', 'exam'), completion(['Example Fandom']));
    expect(facets.suggest('freeform', 'flu'), completion(['Fluff']));
    expect(librarySortColumns.any((option) => option.value == 'downloaded_at'), isTrue);
  });
}
