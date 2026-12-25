/// The AO3 search filter set, matching the Python backend JSON contract.
library;

const List<String> scalarFilterKeys = [
  'query',
  'title',
  'creators',
  'revised_at',
  'complete',
  'crossover',
  'word_count',
  'words_from',
  'words_to',
  'date_from',
  'date_to',
  'language_id',
  'rating_id',
  'hits',
  'kudos_count',
  'comments_count',
  'bookmarks_count',
  'sort_column',
  'sort_direction',
  'format',
  'reading_status',
];

const List<String> listFilterKeys = [
  'fandom_names',
  'character_names',
  'relationship_names',
  'freeform_names',
  'other_tag_names',
  'excluded_tag_names',
  'exclude_fandom_names',
  'exclude_character_names',
  'exclude_relationship_names',
  'exclude_freeform_names',
  'archive_warning_ids',
  'exclude_archive_warning_ids',
  'category_ids',
  'exclude_category_ids',
  'exclude_rating_ids',
  'fandom_ids',
  'character_ids',
  'relationship_ids',
  'freeform_ids',
  'exclude_fandom_ids',
  'exclude_character_ids',
  'exclude_relationship_ids',
  'exclude_freeform_ids',
];

final class SearchFilters {
  const SearchFilters._(this._data);

  factory SearchFilters.empty() => SearchFilters._(_defaults());

  factory SearchFilters.ffnEmpty() {
    final data = _defaults();
    data['_source'] = 'ffn';
    return SearchFilters._(data);
  }

  factory SearchFilters.wattpadEmpty() {
    final data = _defaults();
    data['_source'] = 'wattpad';
    return SearchFilters._(data);
  }

  factory SearchFilters.fromJson(Map<String, dynamic>? raw) {
    final data = _defaults();
    if (raw == null) return SearchFilters._(data);
    final source = '${raw['source'] ?? ''}'.trim().toLowerCase();
    data['_source'] = source;

    for (final key in scalarFilterKeys) {
      final value = raw[key];
      if (value != null && value != '') {
        data[key] = '$value'.trim();
      }
    }
    data['single_chapter'] = _asBool(raw['single_chapter']);
    final rawPage = int.tryParse('${raw['page'] ?? ''}');
    data['page'] = rawPage == null || rawPage < 1 ? 1 : rawPage;

    if ((data['rating_id'] as String).isEmpty) {
      final rating = raw['rating_ids'];
      final value = rating is List ? (rating.isEmpty ? null : rating.first) : rating;
      if (value != null && '$value'.trim().isNotEmpty) {
        data['rating_id'] = '$value'.trim();
      }
    }

    for (final key in listFilterKeys) {
      data[key] = _asList(raw[key]);
    }
    data['_genre_names'] = _asList(raw['genre_names']);
    data['_exclude_genre_names'] = _asList(raw['exclude_genre_names']);
    if (source == 'wattpad') {
      final query = '${raw['query'] ?? raw['keywords'] ?? ''}'.trim();
      final category = raw['category_id'] ?? raw['category'] ?? raw['categoryid'] ?? '';
      data['_source'] = 'wattpad';
      data['_wattpad_query'] = query;
      data['_wattpad_category_id'] = '$category'.trim();
      return SearchFilters._(data);
    }
    final isFfn = source == 'ffn' ||
        (source != 'wattpad' &&
            (raw.containsKey('category_id') ||
                raw.containsKey('category_path') ||
                raw.containsKey('format_filter')));
    if (isFfn) {
      String text(String key, [String fallback = '']) {
        final value = raw[key];
        if (value == null) return fallback;
        final result = '$value'.trim();
        return result;
      }

      data['_source'] = 'ffn';
      data['_ffn_query'] = text('query');
      data['_ffn_category_id'] = text('category_id');
      data['_ffn_category_path'] = text('category_path');
      data['_ffn_match'] = text('match', 'any');
      if (!const ['any', 'title', 'summary'].contains(data['_ffn_match'])) {
        data['_ffn_match'] = 'any';
      }
      data['_ffn_language_id'] = text('language_id');
      data['_ffn_rating'] = text('rating');
      data['_ffn_status'] = text('status');
      data['_ffn_words'] = text('words');
      data['_ffn_sort'] = text('sort');
      data['_ffn_format_filter'] = text('format_filter', 'any');
      if (!const ['any', 'crossovers', 'no_crossovers'].contains(data['_ffn_format_filter'])) {
        data['_ffn_format_filter'] = 'any';
      }
      data['_ffn_genres'] = _asList(raw['genres']);
      data['_ffn_exclude_genres'] = _asList(raw['exclude_genres']);
      data['_ffn_character_ids'] = _asList(raw['character_ids']);
      data['_ffn_fandom_names'] = _asList(raw['fandom_names']);
    }
    return SearchFilters._(data);
  }

  final Map<String, dynamic> _data;

  static Map<String, dynamic> _defaults() {
    return {
      for (final key in scalarFilterKeys) key: '',
      'single_chapter': false,
      'page': 1,
      '_source': '',
      '_ffn_query': '',
      '_ffn_category_id': '',
      '_ffn_category_path': '',
      '_ffn_match': 'any',
      '_ffn_language_id': '',
      '_ffn_rating': '',
      '_ffn_status': '',
      '_ffn_words': '',
      '_ffn_sort': '',
      '_ffn_format_filter': 'any',
      '_ffn_genres': <String>[],
      '_ffn_exclude_genres': <String>[],
      '_ffn_character_ids': <String>[],
      '_ffn_fandom_names': <String>[],
      '_wattpad_query': '',
      '_wattpad_category_id': '',
      '_genre_names': <String>[],
      '_exclude_genre_names': <String>[],
      for (final key in listFilterKeys) key: <String>[],
    };
  }

  static bool _asBool(Object? value) {
    if (value is bool) return value;
    return const {'1', 'true', 'yes', 'on', 't'}.contains('$value'.trim().toLowerCase());
  }

  static List<String> _asList(Object? value) {
    final result = <String>[];
    Iterable<Object?> items;
    if (value == null) {
      items = const [];
    } else if (value is String) {
      items = value.split(',');
    } else if (value is Iterable) {
      items = value;
    } else {
      items = [value];
    }
    for (final item in items) {
      final text = '${item ?? ''}'.trim();
      if (text.isNotEmpty && !result.contains(text)) result.add(text);
    }
    return result;
  }

  String scalar(String key) => '${_data[key] ?? ''}';
  List<String> list(String key) => List.unmodifiable((_data[key] as List?)?.cast<String>() ?? const []);
  bool get singleChapter => _data['single_chapter'] == true;
  int get page => _data['page'] is int ? _data['page'] as int : 1;
  String get query => scalar('query');
  String get complete => scalar('complete');
  String get crossover => scalar('crossover');
  String get ratingId => scalar('rating_id');
  String get sortColumn => scalar('sort_column');
  String get sortDirection => scalar('sort_direction');
  String get readingStatus => scalar('reading_status');
  String get source => scalar('_source');
  bool get isFfn => source == 'ffn';
  bool get isWattpad => source == 'wattpad';

  List<String> get genreNames => List.unmodifiable(
    (_data['_genre_names'] as List?)?.cast<String>() ?? const [],
  );
  List<String> get excludeGenreNames => List.unmodifiable(
    (_data['_exclude_genre_names'] as List?)?.cast<String>() ?? const [],
  );

  String ffnScalar(String key) => '${_data[key] ?? ''}';
  List<String> ffnList(String key) =>
      List.unmodifiable((_data[key] as List?)?.cast<String>() ?? const []);
  String get ffnQuery => ffnScalar('_ffn_query');
  String get ffnCategoryId => ffnScalar('_ffn_category_id');
  String get ffnCategoryPath => ffnScalar('_ffn_category_path');
  String get ffnMatch => ffnScalar('_ffn_match').isEmpty ? 'any' : ffnScalar('_ffn_match');
  String get ffnLanguageId => ffnScalar('_ffn_language_id');
  String get ffnRating => ffnScalar('_ffn_rating');
  String get ffnStatus => ffnScalar('_ffn_status');
  String get ffnWords => ffnScalar('_ffn_words');
  String get ffnSort => ffnScalar('_ffn_sort');
  String get ffnFormatFilter =>
      ffnScalar('_ffn_format_filter').isEmpty ? 'any' : ffnScalar('_ffn_format_filter');
  List<String> get ffnGenres => ffnList('_ffn_genres');
  List<String> get ffnCharacterIds => ffnList('_ffn_character_ids');
  String get wattpadQuery => ffnScalar('_wattpad_query');
  String get wattpadCategoryId => ffnScalar('_wattpad_category_id');

  SearchFilters withPage(int page) {
    return SearchFilters._({..._data, 'page': page < 1 ? 1 : page});
  }

  SearchFilters withSource(String source) {
    final normalized = source.trim().toLowerCase();
    final data = {..._data, '_source': normalized};
    if (normalized == 'ffn') {
      data['_ffn_match'] = (data['_ffn_match'] as String?)?.isNotEmpty == true
          ? data['_ffn_match']
          : 'any';
      data['_ffn_format_filter'] = (data['_ffn_format_filter'] as String?)?.isNotEmpty == true
          ? data['_ffn_format_filter']
          : 'any';
    }
    return SearchFilters._(data);
  }

  int get ffnActiveFilterCount {
    var count = 0;
    for (final key in const [
      '_ffn_query',
      '_ffn_category_id',
      '_ffn_category_path',
      '_ffn_language_id',
      '_ffn_rating',
      '_ffn_status',
      '_ffn_words',
      '_ffn_sort',
    ]) {
      if (ffnScalar(key).isNotEmpty) count += 1;
    }
    if (ffnMatch != 'any') count += 1;
    if (ffnFormatFilter != 'any') count += 1;
    for (final key in const [
      '_ffn_fandom_names',
      '_ffn_genres',
      '_ffn_exclude_genres',
      '_ffn_character_ids',
    ]) {
      if (ffnList(key).isNotEmpty) count += 1;
    }
    return count;
  }

  int get wattpadActiveFilterCount {
    var count = 0;
    if (wattpadQuery.isNotEmpty) count += 1;
    if (wattpadCategoryId.isNotEmpty) count += 1;
    return count;
  }

  int get activeFilterCount {
    if (isFfn) return ffnActiveFilterCount;
    if (isWattpad) return wattpadActiveFilterCount;
    return _commonFilterCount(const {
      'sort_column',
      'sort_direction',
      'format',
      'reading_status',
    });
  }

  /// The library uses the common filters for every source, plus its own two.
  int get libraryFilterCount => _commonFilterCount(const {'sort_column', 'sort_direction'});

  int _commonFilterCount(Set<String> excluded) {
    var count = 0;
    for (final key in scalarFilterKeys) {
      if (!excluded.contains(key) && scalar(key).isNotEmpty) count += 1;
    }
    if (singleChapter) count += 1;
    for (final key in listFilterKeys) {
      if (list(key).isNotEmpty) count += 1;
    }
    if (genreNames.isNotEmpty) count += 1;
    if (excludeGenreNames.isNotEmpty) count += 1;
    return count;
  }

  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{
      for (final key in scalarFilterKeys) key: scalar(key),
      'single_chapter': singleChapter,
      'page': page,
      for (final key in listFilterKeys) key: [...list(key)],
    };
    if (source.isNotEmpty) json['source'] = source;
    if (genreNames.isNotEmpty) json['genre_names'] = [...genreNames];
    if (excludeGenreNames.isNotEmpty) json['exclude_genre_names'] = [...excludeGenreNames];
    return json;
  }

  Map<String, dynamic> toWattpadJson() {
    return {
      'source': 'wattpad',
      'query': wattpadQuery,
      'category_id': wattpadCategoryId,
      'page': page,
    };
  }

  Map<String, dynamic> toFfnJson() {
    return {
      'source': 'ffn',
      'query': ffnQuery,
      'category_id': ffnCategoryId,
      'category_path': ffnCategoryPath,
      'fandom_names': [...ffnList('_ffn_fandom_names')],
      'match': ffnMatch,
      'genres': [...ffnGenres],
      'exclude_genres': [...ffnList('_ffn_exclude_genres')],
      'language_id': ffnLanguageId,
      'rating': ffnRating,
      'status': ffnStatus,
      'words': ffnWords,
      'sort': ffnSort,
      'character_ids': [...ffnCharacterIds],
      'format_filter': ffnFormatFilter,
      'page': page,
    };
  }
}
