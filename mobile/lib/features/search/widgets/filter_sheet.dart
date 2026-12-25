/// Full mobile filter editor for AO3 search.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api_exception.dart';
import '../../../data/models/ao3_work.dart';
import '../../../data/models/search_filters.dart';
import '../../../data/models/server_meta.dart';
import '../search_providers.dart';
import 'token_input_field.dart';

Future<void> showFilterSheet(
  BuildContext context, {
  required ServerMeta meta,
  required SearchFilters initial,
  required ValueChanged<SearchFilters> onApply,
  List<ValueLabelOption>? sortColumns,
  String mode = 'search',
  Future<List<String>> Function(String kind, String query)? suggest,
  bool includeFormatFilter = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => FractionallySizedBox(
      heightFactor: 0.94,
      child: FilterSheet(
        meta: meta,
        initial: initial,
        onApply: onApply,
        sortColumns: sortColumns,
        mode: mode,
        suggest: suggest,
        includeFormatFilter: includeFormatFilter,
      ),
    ),
  );
}

final class FilterSheet extends ConsumerStatefulWidget {
  const FilterSheet({
    required this.meta,
    required this.initial,
    required this.onApply,
    this.sortColumns,
    this.mode = 'search',
    this.suggest,
    this.includeFormatFilter = false,
    super.key,
  });

  final ServerMeta meta;
  final SearchFilters initial;
  final ValueChanged<SearchFilters> onApply;
  final List<ValueLabelOption>? sortColumns;
  final String mode;
  final Future<List<String>> Function(String kind, String query)? suggest;
  final bool includeFormatFilter;

  @override
  ConsumerState<FilterSheet> createState() => _FilterSheetState();
}

final class _FilterSheetState extends ConsumerState<FilterSheet> {
  late Map<String, dynamic> _draft;
  late int _version;
  int? _selectedPresetId;
  String? _error;
  bool _savingPreset = false;
  bool _deletingPreset = false;

  @override
  void initState() {
    super.initState();
    _draft = widget.initial.toJson();
    _draft['page'] = 1;
    _version = 0;
  }

  List<String> _list(String key) {
    final value = _draft[key];
    return value is List ? value.cast<String>().toList(growable: false) : const [];
  }

  String _value(String key) => '${_draft[key] ?? ''}';

  void _setValue(String key, Object value) {
    setState(() => _draft[key] = value);
  }

  void _setList(String key, List<String> values) {
    setState(() => _draft[key] = values);
  }

  void _toggleId(String key, String id, bool selected) {
    final next = [..._list(key)];
    if (selected) {
      if (!next.contains(id)) next.add(id);
    } else {
      next.remove(id);
    }
    _setList(key, next);
  }

  SearchFilters _currentFilters() {
    return SearchFilters.fromJson({..._draft, 'page': 1});
  }

  void _apply() {
    Navigator.of(context).pop();
    widget.onApply(_currentFilters());
  }

  void _reset() {
    Navigator.of(context).pop();
    // The library source is chosen outside this sheet, so a reset keeps it.
    widget.onApply(
      widget.mode == 'library'
          ? SearchFilters.empty().withSource(widget.initial.source)
          : SearchFilters.empty(),
    );
  }

  Future<void> _loadPreset(int presetId) async {
    final presets = ref.read(presetsProvider).value ?? const [];
    final preset = presets.where((item) => item.id == presetId).firstOrNull;
    if (preset == null) return;
    setState(() {
      _draft = preset.filters.toJson();
      if (widget.mode == 'library') _draft['source'] = widget.initial.source;
      _draft['page'] = 1;
      _selectedPresetId = preset.id;
      _version += 1;
      _error = null;
    });
  }

  Future<void> _savePreset() async {
    if (_savingPreset) return;
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save filter preset'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Preset name'),
          onSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Save preset'),
          ),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
    final trimmed = (name ?? '').trim();
    if (trimmed.isEmpty || !mounted) return;
    setState(() {
      _savingPreset = true;
      _error = null;
    });
    try {
      final preset = await ref
          .read(presetsProvider.notifier)
          .create(trimmed, _currentFilters());
      if (!mounted) return;
      setState(() => _selectedPresetId = preset.id);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Preset "${preset.name}" saved.')),
      );
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Object catch (error) {
      if (mounted) setState(() => _error = 'Could not save preset: $error');
    } finally {
      if (mounted) setState(() => _savingPreset = false);
    }
  }

  Future<void> _deletePreset() async {
    final id = _selectedPresetId;
    if (id == null || _deletingPreset) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete preset?'),
        content: const Text(
          'Delete the selected saved preset? This does not affect your library or downloads.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _deletingPreset = true;
      _error = null;
    });
    try {
      await ref.read(presetsProvider.notifier).delete(id);
      if (!mounted) return;
      setState(() => _selectedPresetId = null);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Object catch (error) {
      if (mounted) setState(() => _error = 'Could not delete preset: $error');
    } finally {
      if (mounted) setState(() => _deletingPreset = false);
    }
  }

  bool _hasAnyExclude() {
    const keys = [
      'excluded_tag_names',
      'exclude_fandom_names',
      'exclude_character_names',
      'exclude_relationship_names',
      'exclude_freeform_names',
      'exclude_genre_names',
      'exclude_rating_ids',
      'exclude_archive_warning_ids',
      'exclude_category_ids',
    ];
    return keys.any((key) => _list(key).isNotEmpty);
  }

  bool _hasAnyMore() {
    return _value('complete').isNotEmpty ||
        _value('crossover').isNotEmpty ||
        _draft['single_chapter'] == true ||
        _value('words_from').isNotEmpty ||
        _value('words_to').isNotEmpty ||
        _value('date_from').isNotEmpty ||
        _value('date_to').isNotEmpty ||
        _value('language_id').isNotEmpty ||
        (widget.includeFormatFilter && _value('format').isNotEmpty);
  }

  bool _hasAnyAdvanced() {
    return _value('title').isNotEmpty ||
        _value('creators').isNotEmpty ||
        _value('revised_at').isNotEmpty ||
        _value('word_count').isNotEmpty ||
        _value('hits').isNotEmpty ||
        _value('kudos_count').isNotEmpty ||
        _value('comments_count').isNotEmpty ||
        _value('bookmarks_count').isNotEmpty;
  }

  Widget _textField(
    String key,
    String label, {
    String? hint,
    TextInputType? keyboardType,
  }) {
    return TextFormField(
      initialValue: _value(key),
      keyboardType: keyboardType,
      decoration: InputDecoration(labelText: label, hintText: hint, isDense: true),
      onChanged: (value) => _draft[key] = value.trim(),
    );
  }

  Widget _dropdown({
    required String key,
    required String label,
    required String value,
    required List<DropdownMenuItem<String>> items,
  }) {
    return DropdownButtonFormField<String>(
      // Presets are shared by search and library, whose options differ.
      initialValue: items.any((item) => item.value == value) ? value : '',
      isExpanded: true,
      decoration: InputDecoration(labelText: label, isDense: true),
      items: items,
      onChanged: (next) {
        if (next != null) _setValue(key, next);
      },
    );
  }

  Widget _chips(String key, List<IdNameOption> options) {
    final selected = _list(key);
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final option in options)
          FilterChip(
            label: Text(option.name),
            selected: selected.contains(option.id),
            onSelected: (value) => _toggleId(key, option.id, value),
            visualDensity: VisualDensity.compact,
          ),
      ],
    );
  }

  Widget _section({
    required String title,
    required List<Widget> children,
    bool expandable = false,
    bool initiallyExpanded = true,
  }) {
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          children[i],
        ],
      ],
    );
    if (!expandable) {
      return Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              content,
            ],
          ),
        ),
      );
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        initiallyExpanded: initiallyExpanded,
        title: Text(
          title,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        tilePadding: const EdgeInsets.symmetric(horizontal: 14),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [content],
      ),
    );
  }

  Widget _presetsSection() {
    final presetsAsync = ref.watch(presetsProvider);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: switch (presetsAsync) {
          AsyncLoading() => const Row(
            children: [
              SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              SizedBox(width: 10),
              Text('Loading presets…'),
            ],
          ),
          AsyncError(:final error) => Row(
            children: [
              Expanded(child: Text('Could not load presets: $error')),
              TextButton(
                onPressed: () => ref.read(presetsProvider.notifier).reload(),
                child: const Text('Retry'),
              ),
            ],
          ),
          AsyncData(:final value) => Builder(
            builder: (context) {
              final presets = value.where((preset) => preset.source == 'ao3').toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<int?>(
                    key: ValueKey(_selectedPresetId),
                    initialValue: presets.any((preset) => preset.id == _selectedPresetId)
                        ? _selectedPresetId
                        : null,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Preset', isDense: true),
                    items: [
                      const DropdownMenuItem<int?>(value: null, child: Text('No preset')),
                      for (final preset in presets)
                        DropdownMenuItem<int?>(value: preset.id, child: Text(preset.name)),
                    ],
                    onChanged: (id) {
                      if (id == null) {
                        setState(() => _selectedPresetId = null);
                      } else {
                        _loadPreset(id);
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _savingPreset ? null : _savePreset,
                        icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                        label: const Text('Save current'),
                      ),
                      OutlinedButton.icon(
                        onPressed:
                            _selectedPresetId == null || _deletingPreset ? null : _deletePreset,
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('Delete selected'),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final meta = widget.meta;
    final sortColumns = widget.sortColumns ?? meta.sortColumns;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Filters',
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(_error!, style: TextStyle(color: scheme.onErrorContainer)),
            ),
          ),
        Expanded(
          child: ListView(
            key: ValueKey(_version),
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
            children: [
              _presetsSection(),
              _section(
                title: 'Sort',
                children: [
                  _dropdown(
                    key: 'sort_column',
                    label: 'Sort by',
                    value: _value('sort_column'),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('Default')),
                      for (final option in sortColumns)
                        DropdownMenuItem(value: option.value, child: Text(option.label)),
                    ],
                  ),
                  _dropdown(
                    key: 'sort_direction',
                    label: 'Direction',
                    value: _value('sort_direction'),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('Default')),
                      for (final option in meta.sortDirections)
                        DropdownMenuItem(value: option.value, child: Text(option.label)),
                    ],
                  ),
                ],
              ),
              _section(
                title: 'Include',
                children: [
                  _textField(
                    'query',
                    widget.mode == 'library' ? 'Search within library' : 'Search within results',
                    hint: widget.mode == 'library'
                        ? 'Title, author, summary, tags…'
                        : 'Words or tags…',
                  ),
                  TokenInputField(
                    label: 'Fandoms',
                    kind: 'fandom',
                    values: _list('fandom_names'),
                    hint: 'Type a fandom…',
                    suggest: widget.suggest,
                    onChanged: (values) => _setList('fandom_names', values),
                  ),
                  if (widget.mode == 'library')
                    TokenInputField(
                      label: 'Genres',
                      kind: 'genre',
                      values: _list('genre_names'),
                      hint: 'Type a genre…',
                      suggest: widget.suggest,
                      onChanged: (values) => _setList('genre_names', values),
                    ),
                  _dropdown(
                    key: 'rating_id',
                    label: 'Rating',
                    value: _value('rating_id'),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('Any rating')),
                      for (final option in meta.ratings)
                        DropdownMenuItem(value: option.id, child: Text(option.name)),
                    ],
                  ),
                  Text('Archive warnings', style: theme.textTheme.labelLarge),
                  _chips('archive_warning_ids', meta.warnings),
                  Text('Categories', style: theme.textTheme.labelLarge),
                  _chips('category_ids', meta.categories),
                  TokenInputField(
                    label: 'Characters',
                    kind: 'character',
                    values: _list('character_names'),
                    hint: 'Type a character…',
                    suggest: widget.suggest,
                    onChanged: (values) => _setList('character_names', values),
                  ),
                  TokenInputField(
                    label: 'Relationships',
                    kind: 'relationship',
                    values: _list('relationship_names'),
                    hint: 'Type a relationship…',
                    suggest: widget.suggest,
                    onChanged: (values) => _setList('relationship_names', values),
                  ),
                  TokenInputField(
                    label: 'Additional tags',
                    kind: 'freeform',
                    values: _list('freeform_names'),
                    hint: 'Type a tag…',
                    suggest: widget.suggest,
                    onChanged: (values) => _setList('freeform_names', values),
                  ),
                  TokenInputField(
                    label: 'Other tags to include',
                    kind: 'tag',
                    values: _list('other_tag_names'),
                    hint: 'Type a tag…',
                    suggest: widget.suggest,
                    onChanged: (values) => _setList('other_tag_names', values),
                  ),
                ],
              ),
              _section(
                title: 'Exclude filters',
                expandable: true,
                initiallyExpanded: _hasAnyExclude(),
                children: [
                  Text('Exclude ratings', style: theme.textTheme.labelLarge),
                  _chips('exclude_rating_ids', meta.ratings),
                  Text('Exclude archive warnings', style: theme.textTheme.labelLarge),
                  _chips('exclude_archive_warning_ids', meta.warnings),
                  Text('Exclude categories', style: theme.textTheme.labelLarge),
                  _chips('exclude_category_ids', meta.categories),
                  TokenInputField(
                    label: 'Tags to exclude',
                    kind: 'tag',
                    values: _list('excluded_tag_names'),
                    suggest: widget.suggest,
                    onChanged: (values) => _setList('excluded_tag_names', values),
                  ),
                  TokenInputField(
                    label: 'Fandoms to exclude',
                    kind: 'fandom',
                    values: _list('exclude_fandom_names'),
                    suggest: widget.suggest,
                    onChanged: (values) => _setList('exclude_fandom_names', values),
                  ),
                  TokenInputField(
                    label: 'Characters to exclude',
                    kind: 'character',
                    values: _list('exclude_character_names'),
                    suggest: widget.suggest,
                    onChanged: (values) => _setList('exclude_character_names', values),
                  ),
                  TokenInputField(
                    label: 'Relationships to exclude',
                    kind: 'relationship',
                    values: _list('exclude_relationship_names'),
                    suggest: widget.suggest,
                    onChanged: (values) => _setList('exclude_relationship_names', values),
                  ),
                  TokenInputField(
                    label: 'Additional tags to exclude',
                    kind: 'freeform',
                    values: _list('exclude_freeform_names'),
                    suggest: widget.suggest,
                    onChanged: (values) => _setList('exclude_freeform_names', values),
                  ),
                  if (widget.mode == 'library')
                    TokenInputField(
                      label: 'Genres to exclude',
                      kind: 'genre',
                      values: _list('exclude_genre_names'),
                      hint: 'Type a genre…',
                      suggest: widget.suggest,
                      onChanged: (values) => _setList('exclude_genre_names', values),
                    ),
                ],
              ),
              _section(
                title: 'More filters',
                expandable: true,
                initiallyExpanded: _hasAnyMore(),
                children: [
                  Text('Completion status', style: theme.textTheme.labelLarge),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final option in const [('', 'All works'), ('T', 'Complete'), ('F', 'WIP')])
                        ChoiceChip(
                          label: Text(option.$2),
                          selected: _value('complete') == option.$1,
                          onSelected: (_) => _setValue('complete', option.$1),
                        ),
                    ],
                  ),
                  Text('Crossovers', style: theme.textTheme.labelLarge),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final option in const [
                        ('', 'Include'),
                        ('F', 'Exclude'),
                        ('T', 'Only crossovers'),
                      ])
                        ChoiceChip(
                          label: Text(option.$2),
                          selected: _value('crossover') == option.$1,
                          onSelected: (_) => _setValue('crossover', option.$1),
                        ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Single chapter works only'),
                    value: _draft['single_chapter'] == true,
                    onChanged: (value) => _setValue('single_chapter', value),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: _textField(
                          'words_from',
                          'Words from',
                          keyboardType: TextInputType.number,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _textField(
                          'words_to',
                          'Words to',
                          keyboardType: TextInputType.number,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: _textField('date_from', 'Updated from', hint: 'YYYY-MM-DD'),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _textField('date_to', 'Updated to', hint: 'YYYY-MM-DD'),
                      ),
                    ],
                  ),
                  _dropdown(
                    key: 'language_id',
                    label: 'Language',
                    value: _value('language_id'),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('Any language')),
                      for (final language in meta.languages)
                        DropdownMenuItem(value: language.code, child: Text(language.name)),
                    ],
                  ),
                  if (widget.includeFormatFilter)
                    _dropdown(
                      key: 'format',
                      label: 'File format',
                      value: _value('format'),
                      items: [
                        const DropdownMenuItem(value: '', child: Text('Any format')),
                        for (final format in meta.formats)
                          DropdownMenuItem(
                            value: format,
                            child: Text(format.toUpperCase()),
                          ),
                      ],
                    ),
                ],
              ),
              _section(
                title: 'Advanced search fields',
                expandable: true,
                initiallyExpanded: _hasAnyAdvanced(),
                children: [
                  _textField('title', 'Title', hint: 'Title contains…'),
                  _textField(
                    'creators',
                    widget.mode == 'library' ? 'Author' : 'Creator / author',
                    hint: 'Author name…',
                  ),
                  _textField('word_count', 'Word count expression', hint: '>1000 or 1000-5000'),
                  _textField('revised_at', 'Date expression', hint: 'e.g. 2 weeks ago'),
                  _textField('hits', 'Hits', hint: '>100'),
                  _textField('kudos_count', 'Kudos', hint: '>50'),
                  _textField('comments_count', 'Comments', hint: '>10'),
                  _textField('bookmarks_count', 'Bookmarks', hint: '>20'),
                ],
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          decoration: BoxDecoration(
            color: scheme.surface,
            border: Border(top: BorderSide(color: scheme.outlineVariant)),
          ),
          child: Row(
            children: [
              Expanded(child: OutlinedButton(onPressed: _reset, child: const Text('Reset'))),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: _apply,
                  icon: const Icon(Icons.filter_alt_outlined),
                  label: const Text('Apply filters'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

Future<void> showFfnFilterSheet(
  BuildContext context, {
  required ServerMeta meta,
  required SearchFilters initial,
  required ValueChanged<SearchFilters> onApply,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => FractionallySizedBox(
      heightFactor: 0.94,
      child: FfnFilterSheet(meta: meta, initial: initial, onApply: onApply),
    ),
  );
}

final class FfnFilterSheet extends ConsumerStatefulWidget {
  const FfnFilterSheet({
    required this.meta,
    required this.initial,
    required this.onApply,
    super.key,
  });

  final ServerMeta meta;
  final SearchFilters initial;
  final ValueChanged<SearchFilters> onApply;

  @override
  ConsumerState<FfnFilterSheet> createState() => _FfnFilterSheetState();
}

final class _FfnFilterSheetState extends ConsumerState<FfnFilterSheet> {
  late Map<String, dynamic> _draft;
  late int _version;
  int? _selectedPresetId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _draft = widget.initial.toFfnJson();
    _draft['page'] = 1;
    _version = 0;
  }

  String _value(String key) => '${_draft[key] ?? ''}';
  List<String> _list(String key) {
    final value = _draft[key];
    return value is List ? value.cast<String>() : const [];
  }

  void _set(String key, Object value) => setState(() => _draft[key] = value);

  List<Map<String, dynamic>> _options(String key) {
    final raw = widget.meta.sourceById('ffn')?.filterOptions[key];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map) item.map((k, v) => MapEntry('$k', v)),
    ];
  }

  SearchFilters _current() {
    return SearchFilters.fromJson({..._draft, 'source': 'ffn', 'page': 1});
  }

  void _apply() {
    Navigator.of(context).pop();
    widget.onApply(_current());
  }

  void _reset() {
    Navigator.of(context).pop();
    widget.onApply(SearchFilters.ffnEmpty());
  }

  Future<void> _loadPreset(int presetId) async {
    final presets = ref.read(presetsProvider).value ?? const <Preset>[];
    final preset = presets.where((item) => item.id == presetId).firstOrNull;
    if (preset == null) return;
    setState(() {
      _draft = preset.filters.toFfnJson();
      _draft['page'] = 1;
      _selectedPresetId = preset.id;
      _version += 1;
    });
  }

  Future<void> _savePreset() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save FanFiction.Net filter preset'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Preset name'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Save preset'),
          ),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
    final trimmed = (name ?? '').trim();
    if (trimmed.isEmpty || !mounted) return;
    try {
      final preset = await ref
          .read(presetsProvider.notifier)
          .create(trimmed, _current(), source: 'ffn');
      if (!mounted) return;
      setState(() => _selectedPresetId = preset.id);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Preset "${preset.name}" saved.')),
      );
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Object catch (error) {
      if (mounted) setState(() => _error = 'Could not save preset: $error');
    }
  }

  Future<void> _deletePreset() async {
    final id = _selectedPresetId;
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete preset?'),
        content: const Text('Delete the selected saved preset? This does not affect your library or downloads.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(presetsProvider.notifier).delete(id);
      if (!mounted) return;
      setState(() => _selectedPresetId = null);
    } on Object catch (error) {
      if (mounted) setState(() => _error = 'Could not delete preset: $error');
    }
  }

  Widget _field(
    String key,
    String label, {
    String? hint,
    TextInputType? keyboardType,
  }) {
    return TextFormField(
      key: ValueKey('$key-$_version'),
      initialValue: _value(key),
      keyboardType: keyboardType,
      decoration: InputDecoration(labelText: label, hintText: hint, isDense: true),
      onChanged: (value) => _draft[key] = value.trim(),
    );
  }

  Widget _dropdown(
    String key,
    String label,
    List<Map<String, dynamic>> options, {
    String valueKey = 'value',
    String labelKey = 'label',
    String emptyLabel = '',
  }) {
    final current = _value(key);
    final seen = <String>{};
    final items = <DropdownMenuItem<String>>[];
    if (emptyLabel.isNotEmpty) {
      seen.add('');
      items.add(DropdownMenuItem(value: '', child: Text(emptyLabel)));
    }
    for (final option in options) {
      final value = '${option[valueKey] ?? ''}';
      if (!seen.add(value)) continue;
      items.add(
        DropdownMenuItem(
          value: value,
          child: Text('${option[labelKey] ?? option[valueKey] ?? ''}'),
        ),
      );
    }
    final values = items.map((item) => item.value).toSet();
    final selected = values.contains(current) ? current : '';
    if (!values.contains(selected) && emptyLabel.isEmpty) {
      // Ensure the dropdown always has a valid value when options are empty.
      items.insert(
        0,
        const DropdownMenuItem(value: '', child: Text('Any')),
      );
    }
    return DropdownButtonFormField<String>(
      key: ValueKey('$key-$_version-$selected'),
      initialValue: selected,
      isExpanded: true,
      decoration: InputDecoration(labelText: label, isDense: true),
      items: items,
      onChanged: (next) {
        if (next != null) _set(key, next);
      },
    );
  }

  Widget _card(String title, List<Widget> children) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              children[i],
            ],
          ],
        ),
      ),
    );
  }

  Widget _presetsSection() {
    final presetsAsync = ref.watch(presetsProvider);
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: switch (presetsAsync) {
          AsyncLoading() => const Text('Loading presets…'),
          AsyncError(:final error) => Text('Could not load presets: $error'),
          AsyncData(:final value) => () {
            final ffnPresets = value.where((preset) => preset.source == 'ffn').toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<int?>(
                  key: ValueKey(_selectedPresetId),
                  initialValue: ffnPresets.any((p) => p.id == _selectedPresetId)
                      ? _selectedPresetId
                      : null,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'FFN preset', isDense: true),
                  items: [
                    const DropdownMenuItem<int?>(value: null, child: Text('No preset')),
                    for (final preset in ffnPresets)
                      DropdownMenuItem<int?>(value: preset.id, child: Text(preset.name)),
                  ],
                  onChanged: (id) {
                    if (id == null) {
                      setState(() => _selectedPresetId = null);
                    } else {
                      _loadPreset(id);
                    }
                  },
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _savePreset,
                      icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                      label: const Text('Save current'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _selectedPresetId == null ? null : _deletePreset,
                      icon: Icon(Icons.delete_outline, size: 18, color: scheme.error),
                      label: const Text('Delete selected'),
                    ),
                  ],
                ),
              ],
            );
          }(),
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ratings = _options('ratings').isNotEmpty
        ? _options('ratings')
        : const [
            {'id': 'K', 'name': 'K'},
            {'id': 'K+', 'name': 'K+'},
            {'id': 'T', 'name': 'T'},
            {'id': 'M', 'name': 'M'},
          ];
    final statuses = _options('statuses').isNotEmpty
        ? _options('statuses')
        : const [
            {'id': 'in_progress', 'name': 'In-Progress'},
            {'id': 'complete', 'name': 'Complete'},
          ];
    final words = _options('word_filters');
    final languages = _options('languages');
    final sorts = _options('sort_columns').isNotEmpty
        ? _options('sort_columns')
        : const [
            {'value': '', 'label': 'Relevance'},
            {'value': 'dateupdate', 'label': 'Updated'},
            {'value': 'datesubmit', 'label': 'Published'},
          ];
    final matches = _options('match').isNotEmpty
        ? _options('match')
        : const [
            {'value': 'any', 'label': 'Any'},
            {'value': 'title', 'label': 'Title'},
            {'value': 'summary', 'label': 'Summary'},
          ];
    final genres = _options('genres');
    final selectedGenres = _list('genres');
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'FanFiction.Net filters',
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(_error!, style: TextStyle(color: scheme.onErrorContainer)),
            ),
          ),
        Expanded(
          child: ListView(
            key: ValueKey(_version),
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
            children: [
              _presetsSection(),
              _card('Search', [
                _field('query', 'Keywords', hint: 'Title, summary, or keywords…'),
                _dropdown('match', 'Match', matches, emptyLabel: ''),
                TokenInputField(
                  key: ValueKey('fandom_names-$_version'),
                  label: 'Fandom',
                  kind: 'fandom',
                  source: 'ffn',
                  values: _list('fandom_names'),
                  maxValues: 1,
                  hint: 'Search FanFiction.Net fandom…',
                  onChanged: (values) {
                    setState(() {
                      _draft['fandom_names'] = values;
                      _draft['category_id'] = '';
                      _draft['category_path'] = '';
                      _version += 1;
                    });
                  },
                ),
                _field('category_id', 'Category ID (optional)', hint: 'e.g. 224', keyboardType: TextInputType.number),
                _field('category_path', 'Category URL path (optional)', hint: '/book/Harry-Potter/'),
                const Text(
                  'FanFiction.Net needs keywords, a fandom, or a category URL path (you can also paste a category URL in the search bar).',
                  style: TextStyle(fontSize: 12),
                ),
              ]),
              _card('Include', [
                _dropdown('rating', 'Rating', ratings, valueKey: 'id', labelKey: 'name', emptyLabel: 'Any rating'),
                _dropdown('status', 'Status', statuses, valueKey: 'id', labelKey: 'name', emptyLabel: 'Any status'),
                _dropdown('language_id', 'Language', languages, valueKey: 'id', labelKey: 'name', emptyLabel: 'Any language'),
                _dropdown('words', 'Length', words, valueKey: 'id', labelKey: 'name', emptyLabel: 'Any length'),
                _dropdown('sort', 'Sort by', sorts),
                _dropdown(
                  'format_filter',
                  'Crossovers',
                  const [
                    {'value': 'any', 'label': 'Include crossovers'},
                    {'value': 'no_crossovers', 'label': 'Exclude crossovers'},
                    {'value': 'crossovers', 'label': 'Only crossovers'},
                  ],
                  emptyLabel: '',
                ),
                if (genres.isNotEmpty) ...[
                  Text('Genres (choose up to two)', style: theme.textTheme.labelLarge),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final genre in genres)
                        FilterChip(
                          label: Text('${genre['name'] ?? ''}'),
                          selected: selectedGenres.contains('${genre['name']}'),
                          onSelected: (selected) {
                            final next = [...selectedGenres];
                            final name = '${genre['name']}';
                            if (selected) {
                              if (next.length < 2 && !next.contains(name)) next.add(name);
                            } else {
                              next.remove(name);
                            }
                            _set('genres', next);
                          },
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                ],
                TextFormField(
                  key: ValueKey('character_ids-$_version'),
                  initialValue: _list('character_ids').join(', '),
                  decoration: const InputDecoration(
                    labelText: 'Character IDs (comma-separated, optional)',
                    hintText: 'e.g. 1, 3',
                    isDense: true,
                  ),
                  onChanged: (value) => _draft['character_ids'] = value
                      .split(',')
                      .map((item) => item.trim())
                      .where((item) => item.isNotEmpty)
                      .toList(),
                ),
              ]),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          decoration: BoxDecoration(
            color: scheme.surface,
            border: Border(top: BorderSide(color: scheme.outlineVariant)),
          ),
          child: Row(
            children: [
              TextButton(onPressed: _reset, child: const Text('Reset')),
              const Spacer(),
              FilledButton(onPressed: _apply, child: const Text('Apply filters')),
            ],
          ),
        ),
      ],
    );
  }
}

Future<void> showWattpadFilterSheet(
  BuildContext context, {
  required ServerMeta meta,
  required SearchFilters initial,
  required ValueChanged<SearchFilters> onApply,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => FractionallySizedBox(
      heightFactor: 0.72,
      child: WattpadFilterSheet(meta: meta, initial: initial, onApply: onApply),
    ),
  );
}

final class WattpadFilterSheet extends ConsumerStatefulWidget {
  const WattpadFilterSheet({
    required this.meta,
    required this.initial,
    required this.onApply,
    super.key,
  });

  final ServerMeta meta;
  final SearchFilters initial;
  final ValueChanged<SearchFilters> onApply;

  @override
  ConsumerState<WattpadFilterSheet> createState() => _WattpadFilterSheetState();
}

final class _WattpadFilterSheetState extends ConsumerState<WattpadFilterSheet> {
  late Map<String, dynamic> _draft;
  late int _version;
  int? _selectedPresetId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _draft = widget.initial.isWattpad ? widget.initial.toWattpadJson() : SearchFilters.wattpadEmpty().toWattpadJson();
    _draft['page'] = 1;
    _version = 0;
  }

  String _value(String key) => '${_draft[key] ?? ''}';

  void _set(String key, Object value) => setState(() => _draft[key] = value);

  SearchFilters _current() {
    return SearchFilters.fromJson({..._draft, 'source': 'wattpad', 'page': 1});
  }

  void _apply() {
    Navigator.of(context).pop();
    widget.onApply(_current());
  }

  void _reset() {
    Navigator.of(context).pop();
    widget.onApply(SearchFilters.wattpadEmpty());
  }

  List<Map<String, dynamic>> _categories() {
    final raw = widget.meta.sourceById('wattpad')?.filterOptions['categories'];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map) item.map((key, value) => MapEntry('$key', value)),
    ];
  }

  Future<void> _loadPreset(int presetId) async {
    final presets = ref.read(presetsProvider).value ?? const <Preset>[];
    final preset = presets.where((item) => item.id == presetId).firstOrNull;
    if (preset == null) return;
    setState(() {
      _draft = preset.filters.isWattpad
          ? preset.filters.toWattpadJson()
          : SearchFilters.wattpadEmpty().toWattpadJson();
      _draft['page'] = 1;
      _selectedPresetId = preset.id;
      _version += 1;
    });
  }

  Future<void> _savePreset() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save Wattpad filter preset'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Preset name'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(context).pop(controller.text), child: const Text('Save preset')),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
    final trimmed = (name ?? '').trim();
    if (trimmed.isEmpty || !mounted) return;
    try {
      final preset = await ref
          .read(presetsProvider.notifier)
          .create(trimmed, _current(), source: 'wattpad');
      if (!mounted) return;
      setState(() => _selectedPresetId = preset.id);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Preset "${preset.name}" saved.')),
      );
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Object catch (error) {
      if (mounted) setState(() => _error = 'Could not save preset: $error');
    }
  }

  Future<void> _deletePreset() async {
    final id = _selectedPresetId;
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete preset?'),
        content: const Text('Delete the selected saved filter preset? This does not affect your library or downloads.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(presetsProvider.notifier).delete(id);
      if (!mounted) return;
      setState(() => _selectedPresetId = null);
    } on Object catch (error) {
      if (mounted) setState(() => _error = 'Could not delete preset: $error');
    }
  }

  Widget _presetsSection() {
    final presetsAsync = ref.watch(presetsProvider);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: switch (presetsAsync) {
          AsyncLoading() => const Text('Loading presets…'),
          AsyncError(:final error) => Text('Could not load presets: $error'),
          AsyncData(:final value) => () {
            final presets = value.where((preset) => preset.source == 'wattpad').toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<int?>(
                  key: ValueKey(_selectedPresetId),
                  initialValue: presets.any((p) => p.id == _selectedPresetId) ? _selectedPresetId : null,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Wattpad preset', isDense: true),
                  items: [
                    const DropdownMenuItem<int?>(value: null, child: Text('No preset')),
                    for (final preset in presets)
                      DropdownMenuItem<int?>(value: preset.id, child: Text(preset.name)),
                  ],
                  onChanged: (id) {
                    if (id == null) {
                      setState(() => _selectedPresetId = null);
                    } else {
                      _loadPreset(id);
                    }
                  },
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _savePreset,
                      icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                      label: const Text('Save current'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _selectedPresetId == null ? null : _deletePreset,
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('Delete selected'),
                    ),
                  ],
                ),
              ],
            );
          }(),
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final categories = _categories();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Wattpad filters',
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close)),
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(_error!, style: TextStyle(color: scheme.error)),
          ),
        Expanded(
          child: ListView(
            key: ValueKey(_version),
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
            children: [
              _presetsSection(),
              Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Search', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 12),
                      TextFormField(
                        key: ValueKey('query-$_version'),
                        initialValue: _value('query'),
                        decoration: const InputDecoration(
                          labelText: 'Keywords',
                          hintText: 'Title, description, or tags…',
                          isDense: true,
                        ),
                        onChanged: (value) => _draft['query'] = value.trim(),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        key: ValueKey('category_id-$_version-${_value('category_id')}'),
                        initialValue: categories.any((c) => '${c['id']}' == _value('category_id'))
                            ? _value('category_id')
                            : '',
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Category', isDense: true),
                        items: [
                          const DropdownMenuItem(value: '', child: Text('All categories')),
                          for (final category in categories)
                            DropdownMenuItem(
                              value: '${category['id']}',
                              child: Text('${category['name'] ?? ''}'),
                            ),
                        ],
                        onChanged: (value) {
                          if (value != null) _set('category_id', value);
                        },
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Wattpad searches need keywords or a category. Downloaded stories include the cover and inline images for the reader and EPUB export.',
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          decoration: BoxDecoration(
            color: scheme.surface,
            border: Border(top: BorderSide(color: scheme.outlineVariant)),
          ),
          child: Row(
            children: [
              TextButton(onPressed: _reset, child: const Text('Reset')),
              const Spacer(),
              FilledButton(onPressed: _apply, child: const Text('Apply filters')),
            ],
          ),
        ),
      ],
    );
  }
}
