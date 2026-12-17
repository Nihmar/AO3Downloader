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

  factory SearchFilters.fromJson(Map<String, dynamic>? raw) {
    final data = _defaults();
    if (raw == null) return SearchFilters._(data);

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
    return SearchFilters._(data);
  }

  final Map<String, dynamic> _data;

  static Map<String, dynamic> _defaults() {
    return {
      for (final key in scalarFilterKeys) key: '',
      'single_chapter': false,
      'page': 1,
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

  SearchFilters withPage(int page) {
    return SearchFilters._({..._data, 'page': page < 1 ? 1 : page});
  }

  int get activeFilterCount {
    var count = 0;
    const excluded = {'sort_column', 'sort_direction', 'page', 'format'};
    for (final key in scalarFilterKeys) {
      if (!excluded.contains(key) && scalar(key).isNotEmpty) count += 1;
    }
    if (singleChapter) count += 1;
    for (final key in listFilterKeys) {
      if (list(key).isNotEmpty) count += 1;
    }
    return count;
  }

  Map<String, dynamic> toJson() {
    return {
      for (final key in scalarFilterKeys) key: scalar(key),
      'single_chapter': singleChapter,
      'page': page,
      for (final key in listFilterKeys) key: [...list(key)],
    };
  }
}
