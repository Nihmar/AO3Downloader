import 'package:ao3downloader_mobile/data/models/ao3_work.dart';
import 'package:ao3downloader_mobile/data/models/search_filters.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('library filter count works for every source', () {
    final filters = SearchFilters.fromJson({
      'source': 'wattpad',
      'reading_status': 'reading',
      'format': 'epub',
      'fandom_names': ['A'],
      'sort_column': 'last_read',
    });
    expect(filters.libraryFilterCount, 3);
    expect(filters.toJson()['reading_status'], 'reading');
    expect(SearchFilters.empty().withSource('ffn').libraryFilterCount, 0);
  });

  test('empty filters match backend defaults', () {
    final filters = SearchFilters.empty();
    expect(filters.page, 1);
    expect(filters.singleChapter, isFalse);
    expect(filters.query, isEmpty);
    expect(filters.list('fandom_names'), isEmpty);
    expect(filters.activeFilterCount, 0);
    final json = filters.toJson();
    expect(json.keys.toSet(), {...scalarFilterKeys, 'single_chapter', 'page', ...listFilterKeys});
  });

  test('fromJson normalizes aliases, lists, and booleans', () {
    final filters = SearchFilters.fromJson({
      'query': '  fluff  ',
      'rating_ids': ['11'],
      'single_chapter': 'T',
      'page': '3',
      'fandom_names': 'Alpha, Beta, Alpha',
      'character_names': ['Alice', ' Bob '],
    });
    expect(filters.query, 'fluff');
    expect(filters.ratingId, '11');
    expect(filters.singleChapter, isTrue);
    expect(filters.page, 3);
    expect(filters.list('fandom_names'), ['Alpha', 'Beta']);
    expect(filters.list('character_names'), ['Alice', 'Bob']);
    expect(filters.activeFilterCount, 5);
    expect(filters.withPage(2).page, 2);
  });

  test('parses works, search responses, presets, and parsed URLs', () {
    final work = Ao3Work.fromJson({
      'id': 1001,
      'title': 'The First Work',
      'authors': ['alice'],
      'fandoms': ['Example Fandom'],
      'rating': 'Explicit',
      'archive_warnings': ['No Archive Warnings Apply'],
      'categories': ['M/M'],
      'characters': ['Alice'],
      'relationships': ['A/B'],
      'additional_tags': ['Fluff'],
      'word_count': 12345,
      'chapters_current': 3,
      'chapters_total': 3,
      'complete': true,
      'summary': 'A summary.',
      'kudos': 200,
      'hits': 4000,
      'bookmarks': 30,
      'comments': 10,
      'restricted': false,
      'url': 'https://archiveofourown.org/works/1001',
    });
    expect(work.id, 1001);
    expect(work.complete, isTrue);
    expect(work.authors, ['alice']);
    expect(work.ao3Href, 'https://archiveofourown.org/works/1001');

    final response = SearchResponse.fromJson({
      'works': [
        {'id': 1001, 'title': 'The First Work'},
      ],
      'total': 1,
      'page': 1,
      'pages': 1,
      'per_page': 20,
      'search_url': 'https://archiveofourown.org/works/search?x=1',
      'filters': {'query': 'test'},
      'cached': false,
    });
    expect(response.works.single.title, 'The First Work');
    expect(response.filters.query, 'test');

    final preset = Preset.fromJson({
      'id': 5,
      'name': 'Comfort',
      'filters': {'query': 'fluff'},
      'created_at': '2026-01-01T00:00:00+00:00',
    });
    expect(preset.id, 5);
    expect(preset.filters.query, 'fluff');

    final parsedWork = ParsedAo3Url.fromJson({'kind': 'work', 'work_id': 555});
    expect(parsedWork, isA<ParsedWorkUrl>());
    expect((parsedWork as ParsedWorkUrl).workId, 555);
    final parsedSearch = ParsedAo3Url.fromJson({'kind': 'search', 'query': 'hello'});
    expect(parsedSearch, isA<ParsedSearchUrl>());
    expect((parsedSearch as ParsedSearchUrl).filters.query, 'hello');

    final details = Ao3WorkDetails.fromJson({
      'work': {'id': 1001, 'title': 'The First Work'},
      'formats': ['html', 'epub'],
      'ao3_url': 'https://archiveofourown.org/works/1001',
    });
    expect(details.formats, ['html', 'epub']);
    expect(details.work.id, 1001);
  });
}
