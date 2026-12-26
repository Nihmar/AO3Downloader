/// Library list, filters, facets, selection actions, and detail sheets.
library;

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../core/api_exception.dart';
import '../../core/device_storage.dart';
import '../../data/models/library_work.dart';
import '../../data/models/search_filters.dart';
import '../../data/models/server_meta.dart';
import '../search/widgets/filter_sheet.dart';
import 'library_providers.dart';
import 'widgets/library_details_sheet.dart';
import 'widgets/library_work_card.dart';

const _readingStatuses = [
  ('', 'All'),
  ('unread', 'Unread'),
  ('reading', 'Reading'),
  ('finished', 'Finished'),
];

final class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

final class _LibraryScreenState extends ConsumerState<LibraryScreen>
    with AutomaticKeepAliveClientMixin {
  SearchFilters _filters = SearchFilters.empty();
  LibrarySearchResponse? _response;
  LibraryFacets? _facets;
  bool _loading = true;
  bool _errorVisible = false;
  bool _fromCache = false;
  String? _error;
  int _requestId = 0;
  CancelToken? _cancelToken;
  CancelToken? _selectAllCancelToken;
  final Set<String> _selected = {};
  final Map<String, LibraryWork> _selectedWorksByKey = {};
  bool _savingSelected = false;
  bool _cancellingSave = false;
  CancelToken? _saveSelectedCancelToken;
  bool _selectingAll = false;
  List<LibraryWork> _continueReading = const [];
  final TextEditingController _queryController = TextEditingController();
  Timer? _queryTimer;

  String _workKey(LibraryWork work) => '${work.source}:${work.id}';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    unawaited(_loadFacets());
    unawaited(_loadContinueReading());
    unawaited(_runSearch(initial: true));
  }

  @override
  void dispose() {
    _queryTimer?.cancel();
    _queryController.dispose();
    _cancelToken?.cancel();
    _selectAllCancelToken?.cancel();
    _saveSelectedCancelToken?.cancel();
    super.dispose();
  }

  void _clearSelection() {
    _selected.clear();
    _selectedWorksByKey.clear();
    _selectAllCancelToken?.cancel();
    _selectAllCancelToken = null;
    _selectingAll = false;
  }

  void _showMessage(String message, {SnackBarAction? action}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message), action: action));
  }

  SnackBarAction _queueAction() {
    return SnackBarAction(
      label: 'Queue',
      onPressed: () {
        if (mounted) context.go('/queue');
      },
    );
  }

  Future<void> _loadContinueReading() async {
    try {
      final response = await ref
          .read(libraryRepositoryProvider)
          .search(
            SearchFilters.fromJson({
              'source': _filters.source,
              'reading_status': 'reading',
              'sort_column': 'last_read',
            }),
            page: 1,
            perPage: 10,
          );
      if (!mounted) return;
      setState(() {
        // Older servers ignore the filter, so check the works too.
        _continueReading = response.works
            .where((work) => work.progress != null && _readableFormat(work) != null)
            .toList(growable: false);
      });
    } on Object {
      // The shelf is optional; the library list reports connection problems.
    }
  }

  void _onQueryChanged(String value) {
    _queryTimer?.cancel();
    _queryTimer = Timer(const Duration(milliseconds: 400), _applyQuery);
  }

  void _applyQuery() {
    _queryTimer?.cancel();
    final query = _queryController.text.trim();
    if (!mounted || query == _filters.query) return;
    unawaited(
      _runSearch(filters: _withFilter('query', query), page: 1, clearSelection: true, silent: true),
    );
  }

  SearchFilters _withFilter(String key, Object value) =>
      SearchFilters.fromJson({..._filters.toJson(), key: value});

  /// Shows every work with this tag or author, replacing the other filters.
  void _filterBy(String key, String value) {
    unawaited(
      _runSearch(
        filters: SearchFilters.fromJson({
          'source': _filters.source,
          key: key == 'creators' ? value : [value],
        }),
        page: 1,
        clearSelection: true,
      ),
    );
  }

  void _clearFilters() {
    unawaited(
      _runSearch(
        filters: SearchFilters.empty().withSource(_filters.source),
        page: 1,
        clearSelection: true,
      ),
    );
  }

  void _openReader(LibraryWork work) {
    context.push(
      '/read/${work.id}?format=${_readableFormat(work)}'
      '${work.source == 'ao3' ? '' : '&source=${work.source}'}',
    );
  }

  Future<void> _updateIncomplete() async {
    if (_fromCache) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Update works in progress?'),
        content: const Text(
          'Check every unfinished work for new chapters and download them again. '
          'Requests are spaced out, so a large library takes a while.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Update')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final job = await ref
          .read(libraryRepositoryProvider)
          .updateIncomplete(source: _filters.source);
      _showMessage('Update queued (job #${job.id}).', action: _queueAction());
    } on ApiException catch (error) {
      _showMessage(error.message);
    } on Object catch (error) {
      _showMessage('Could not queue update: $error');
    }
  }

  Future<void> _loadFacets() async {
    try {
      final source = _filters.source.trim();
      final facets = await ref
          .read(libraryRepositoryProvider)
          .facets(source: source.isEmpty ? null : source);
      if (!mounted) return;
      setState(() => _facets = facets);
    } on Object {
      // Facets are optional for browsing; search still works without them.
    }
  }

  Future<void> _runSearch({
    int? page,
    bool clearSelection = false,
    bool initial = false,
    bool silent = false,
    SearchFilters? filters,
  }) async {
    if (filters != null && filters.query != _queryController.text.trim()) {
      _queryTimer?.cancel();
      _queryController.text = filters.query;
    }
    final requestedPage = page ?? filters?.page ?? _filters.page;
    final nextFilters = (filters ?? _filters).withPage(requestedPage);
    _cancelToken?.cancel();
    final token = CancelToken();
    final requestId = ++_requestId;
    if (!silent || initial) {
      setState(() {
        _filters = nextFilters;
        _loading = true;
        _error = null;
        _errorVisible = false;
        _cancelToken = token;
        if (clearSelection) _clearSelection();
      });
    } else {
      setState(() {
        _filters = nextFilters;
        _cancelToken = token;
        if (clearSelection) _clearSelection();
      });
    }
    try {
      final response = await ref
          .read(libraryRepositoryProvider)
          .search(nextFilters, page: requestedPage, cancelToken: token);
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _response = response;
        _filters = response.filters;
        _loading = false;
        _error = null;
        _errorVisible = false;
        _fromCache = response.fromCache;
        if (clearSelection) _clearSelection();
      });
    } on RequestCancelledException {
      return;
    } on ApiException catch (error) {
      if (!mounted || requestId != _requestId) return;
      if (silent && _response != null) {
        _showMessage(error.message);
        setState(() => _loading = false);
      } else {
        setState(() {
          _response = null;
          _loading = false;
          _error = error.message;
          _errorVisible = true;
          _fromCache = false;
        });
      }
    } on Object catch (error) {
      if (!mounted || requestId != _requestId) return;
      if (silent && _response != null) {
        _showMessage('Could not refresh library: $error');
        setState(() => _loading = false);
      } else {
        setState(() {
          _response = null;
          _loading = false;
          _error = 'Could not load the library: $error';
          _errorVisible = true;
        });
      }
    }
  }

  Future<void> _refreshAll() async {
    await Future.wait([
      _loadFacets(),
      _loadContinueReading(),
      _runSearch(page: _filters.page, silent: true),
    ]);
  }

  Future<List<String>> _suggest(String kind, String query) async {
    var facets = _facets;
    if (facets == null) {
      try {
        final source = _filters.source.trim();
        facets = await ref
            .read(libraryRepositoryProvider)
            .facets(source: source.isEmpty ? null : source);
        if (mounted) setState(() => _facets = facets);
      } on Object {
        return const [];
      }
    }
    return facets.suggest(kind, query);
  }

  Future<void> _openFilters(ServerMeta meta) async {
    await showFilterSheet(
      context,
      meta: meta,
      initial: _filters,
      mode: 'library',
      sortColumns: librarySortColumns,
      includeFormatFilter: true,
      suggest: _suggest,
      onApply: (filters) {
        if (!mounted) return;
        _runSearch(filters: filters, page: 1, clearSelection: true);
      },
    );
  }

  void _replaceWork(LibraryWork updated) {
    final response = _response;
    if (response == null) return;
    final works = [
      for (final item in response.works)
        item.id == updated.id && item.source == updated.source ? updated : item,
    ];
    setState(() {
      final key = _workKey(updated);
      if (_selected.contains(key)) _selectedWorksByKey[key] = updated;
      _response = LibrarySearchResponse(
        works: works,
        total: response.total,
        page: response.page,
        pages: response.pages,
        perPage: response.perPage,
        filters: response.filters,
        fromCache: response.fromCache,
      );
    });
  }

  void _removeWork(LibraryWork removed) {
    final response = _response;
    if (response == null) return;
    final works = response.works
        .where((item) => !(item.id == removed.id && item.source == removed.source))
        .toList(growable: false);
    setState(() {
      final key = _workKey(removed);
      _selected.remove(key);
      _selectedWorksByKey.remove(key);
      _response = LibrarySearchResponse(
        works: works,
        total: response.total > 0 ? response.total - 1 : 0,
        page: response.page,
        pages: response.pages,
        perPage: response.perPage,
        filters: response.filters,
        fromCache: response.fromCache,
      );
    });
    if (works.isEmpty && response.total > 1 && response.page > 1) {
      unawaited(_runSearch(page: response.page - 1, silent: true));
    }
  }

  Future<void> _openDetails(LibraryWork work, ServerMeta meta) async {
    await showLibraryWorkDetails(
      context,
      work: work,
      meta: meta,
      onUpdated: _replaceWork,
      onDeleted: _removeWork,
      onFilter: _filterBy,
      offline: _fromCache,
    );
    // Reading status may have changed, or the work may be gone.
    if (mounted && !_fromCache) unawaited(_loadContinueReading());
  }

  Future<void> _convertSingle(LibraryWork work) async {
    if (_fromCache) return;
    try {
      final updated = await ref
          .read(libraryRepositoryProvider)
          .convertSingle(work.id, source: work.source);
      if (!mounted) return;
      _replaceWork(updated);
      _showMessage('EPUB created.');
    } on ApiException catch (error) {
      _showMessage(error.message);
    } on Object catch (error) {
      _showMessage('Could not convert to EPUB: $error');
    }
  }

  Future<void> _updateWorks(List<LibraryWork> works) async {
    if (works.isEmpty || _fromCache) return;
    if (!await _confirmLarge(
      'Update',
      works.length,
      'Each work is checked on its site. Requests stay politely spaced, so a large selection can take many hours.',
    )) {
      return;
    }
    try {
      final job = await ref.read(libraryRepositoryProvider).updateItems([
        for (final work in works) {'source': work.source, 'id': work.id},
      ]);
      if (!mounted) return;
      _showMessage(
        'Update queued for ${works.length} work${works.length == 1 ? '' : 's'} (job #${job.id}).',
        action: _queueAction(),
      );
    } on ApiException catch (error) {
      _showMessage(error.message);
    } on Object catch (error) {
      _showMessage('Could not queue update: $error');
    }
  }

  Future<void> _deleteWork(LibraryWork work) async {
    if (_fromCache) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete work from library?'),
        content: Text(
          'Delete "${work.title}" and all of its downloaded files from the server? This cannot be undone.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Delete work')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(libraryRepositoryProvider).deleteWork(work.id, source: work.source);
      if (!mounted) return;
      _removeWork(work);
      _showMessage('Deleted "${work.title}" from the library.');
    } on ApiException catch (error) {
      _showMessage(error.message);
    } on Object catch (error) {
      _showMessage('Could not delete work: $error');
    }
  }

  List<LibraryWork> _selectedWorks() {
    return _selected
        .map((key) => _selectedWorksByKey[key])
        .whereType<LibraryWork>()
        .toList(growable: false);
  }

  Future<void> _deleteSelected() async {
    if (_selected.isEmpty || _fromCache) return;
    final selected = _selectedWorks();
    if (selected.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${selected.length} work${selected.length == 1 ? '' : 's'}?'),
        content: const Text(
          'Delete the selected works and all their downloaded files from the server? This cannot be undone.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Delete selected')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    var deleted = 0;
    final failures = <String>[];
    for (final work in selected) {
      try {
        await ref
            .read(libraryRepositoryProvider)
            .deleteWork(work.id, source: work.source);
        deleted += 1;
        if (mounted) _removeWork(work);
      } on Object catch (error) {
        failures.add('#${work.id}: $error');
      }
    }
    if (!mounted) return;
    _showMessage(
      failures.isEmpty
          ? 'Deleted $deleted work${deleted == 1 ? '' : 's'}.'
          : 'Deleted $deleted; failed: ${failures.join('; ')}',
    );
  }

  /// "Select all" makes it easy to start hours of work with one tap.
  Future<bool> _confirmLarge(String action, int count, String message) async {
    if (count <= 100) return true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$action $count works?'),
        content: Text('$message You can follow or cancel it in the Queue.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(action)),
        ],
      ),
    );
    return confirmed == true && mounted;
  }

  Future<void> _convertSelected({bool force = false}) async {
    if (_selected.isEmpty || _fromCache) return;
    final selected = _selectedWorks();
    if (selected.isEmpty) return;
    if (!await _confirmLarge(
      force ? 'Reconvert' : 'Convert',
      selected.length,
      force
          ? 'Converted EPUBs are rebuilt from HTML and their images downloaded again. A large selection can take a while.'
          : 'Existing EPUBs are kept. A large selection can take a while.',
    )) {
      return;
    }
    try {
      final job = await ref.read(libraryRepositoryProvider).convertBulk(
        force: force,
        items: [
          for (final work in selected) {'source': work.source, 'id': work.id},
        ],
      );
      if (!mounted) return;
      setState(_clearSelection);
      final actionLabel = force ? 'force reconversion' : 'conversion';
      _showMessage(
        'Queued EPUB $actionLabel for ${selected.length} work${selected.length == 1 ? '' : 's'} (job #${job.id}).',
        action: _queueAction(),
      );
    } on ApiException catch (error) {
      _showMessage(error.message);
    } on Object catch (error) {
      _showMessage('Could not queue conversion: $error');
    }
  }

  Future<void> _convertAll({bool force = false}) async {
    if (_fromCache) return;
    final total = _response?.total ?? 0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(force ? 'Force reconvert all works to EPUB?' : 'Convert whole library to EPUB?'),
        content: Text(
          force
              ? 'Queue EPUB reconversion for every work in your library that has HTML'
                  '${total > 0 ? ' ($total works in library)' : ''}. Converted EPUBs will be rebuilt from HTML; official AO3 EPUBs are never overwritten.'
              : 'Queue EPUB conversion for every work in your library that has HTML but no EPUB yet'
                  '${total > 0 ? ' ($total works in library)' : ''}. Existing EPUBs are never overwritten.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(force ? 'Force reconvert' : 'Convert library'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final job = await ref.read(libraryRepositoryProvider).convertBulk(all: true, force: force);
      if (!mounted) return;
      _showMessage(
        'EPUB ${force ? 'force reconversion' : 'conversion'} queued (job #${job.id}).',
        action: _queueAction(),
      );
    } on ApiException catch (error) {
      _showMessage(error.message);
    } on Object catch (error) {
      _showMessage('Could not queue conversion: $error');
    }
  }

  void _cancelSaveSelected() {
    if (!_savingSelected || _cancellingSave) return;
    setState(() => _cancellingSave = true);
    _saveSelectedCancelToken?.cancel('Cancelled by user');
  }

  Future<void> _saveSelected() async {
    if (_selected.isEmpty || _fromCache || _savingSelected) return;
    final selected = _selectedWorks();
    if (selected.isEmpty) return;
    const order = ['html', 'epub', 'pdf', 'mobi', 'azw3'];
    final counts = <String, int>{};
    for (final work in selected) {
      final formats = work.files
          .map((file) => file.format.trim().toLowerCase())
          .where((format) => format.isNotEmpty)
          .toSet();
      for (final format in formats) {
        counts[format] = (counts[format] ?? 0) + 1;
      }
    }
    final formats = counts.keys.toList()
      ..sort((a, b) {
        final ia = order.indexOf(a);
        final ib = order.indexOf(b);
        if (ia != -1 || ib != -1) {
          return (ia == -1 ? 999 : ia) - (ib == -1 ? 999 : ib);
        }
        return a.compareTo(b);
      });
    if (formats.isEmpty) {
      _showMessage('The selected works have no saved files to export.');
      return;
    }
    final choice = await showDialog<({String format, bool flat})>(
      context: context,
      builder: (context) {
        var chosenFormat = formats.first;
        var flat = false;
        return StatefulBuilder(
          builder: (context, setLocalState) => AlertDialog(
            title: const Text('Save selected works'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Choose the format to save. Works without that format are skipped; the archive is saved into the selected folder.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: chosenFormat,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Format', isDense: true),
                  items: [
                    for (final item in formats)
                      DropdownMenuItem(
                        value: item,
                        child: Text(
                          '${item.toUpperCase()} — ${counts[item]} of ${selected.length} work${selected.length == 1 ? '' : 's'}',
                        ),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) setLocalState(() => chosenFormat = value);
                  },
                ),
                const SizedBox(height: 8),
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: flat,
                  onChanged: (value) => setLocalState(() => flat = value ?? false),
                  title: const Text('Flat files (no subfolders)'),
                  subtitle: const Text(
                    'Store all files at the root of the ZIP instead of recreating the library folder structure.',
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
              FilledButton(
                onPressed: () => Navigator.of(context).pop((format: chosenFormat, flat: flat)),
                child: const Text('Save ZIP'),
              ),
            ],
          ),
        );
      },
    );
    if (choice == null || !mounted) return;
    final format = choice.format;
    final flat = choice.flat;
    var folder = ref.read(downloadFolderProvider);
    if (folder == null) {
      folder = await ref.read(downloadFolderProvider.notifier).pickFolder();
      if (folder == null || !mounted) return;
    }
    final cancelToken = CancelToken();
    _saveSelectedCancelToken = cancelToken;
    setState(() {
      _savingSelected = true;
      _cancellingSave = false;
    });
    try {
      final archive = await ref.read(fileExporterProvider).exportArchive(
        items: [
          for (final work in selected) {'source': work.source, 'id': work.id},
        ],
        format: format,
        folder: folder,
        flat: flat,
        onProgress: null,
        cancelToken: cancelToken,
      );
      if (!mounted) return;
      final skipped = archive.skippedWorks;
      final notes = <String>[
        'Saved ${archive.exportedWorks} ${format.toUpperCase()} file${archive.exportedWorks == 1 ? '' : 's'} as ZIP to "${archive.folderName}": ${archive.fileName}',
        if (skipped > 0) '$skipped work${skipped == 1 ? '' : 's'} skipped (no ${format.toUpperCase()})',
      ];
      _showMessage('${notes.join(' · ')}.');
    } on RequestCancelledException {
      if (mounted) _showMessage('Save cancelled.');
    } on DeviceStorageException catch (error) {
      if (error.permissionDenied) {
        try {
          await ref.read(downloadFolderProvider.notifier).clear();
        } on Object {
          // Clearing the unusable folder is best-effort.
        }
      }
      if (mounted) _showMessage('Could not save selected works: ${error.message}');
    } on ApiException catch (error) {
      if (mounted) _showMessage('Could not save selected works: ${error.message}');
    } on Object catch (error) {
      if (mounted) _showMessage('Could not save selected works: $error');
    } finally {
      if (_saveSelectedCancelToken == cancelToken) _saveSelectedCancelToken = null;
      if (mounted) {
        setState(() {
          _savingSelected = false;
          _cancellingSave = false;
        });
      }
    }
  }

  String? _readableFormat(LibraryWork work) {
    for (final format in const ['html', 'epub', 'pdf']) {
      if (work.file(format) != null) return format;
    }
    return null;
  }

  void _setWorkSelected(LibraryWork work, bool checked) {
    final key = _workKey(work);
    if (checked) {
      _selected.add(key);
      _selectedWorksByKey[key] = work;
    } else {
      _selected.remove(key);
      _selectedWorksByKey.remove(key);
    }
  }

  Future<void> _toggleSelectAllFiltered() async {
    if (_fromCache || _loading || _selectingAll) return;
    final response = _response;
    if (response == null || response.total <= 0) return;
    if (_selected.length >= response.total) {
      setState(_clearSelection);
      return;
    }
    _selectAllCancelToken?.cancel();
    final token = CancelToken();
    _selectAllCancelToken = token;
    setState(() => _selectingAll = true);
    try {
      final works = await ref
          .read(libraryRepositoryProvider)
          .selectAll(_filters, cancelToken: token);
      final collected = {for (final work in works) _workKey(work): work};
      if (!mounted || token.isCancelled) return;
      setState(() {
        _selected
          ..clear()
          ..addAll(collected.keys);
        _selectedWorksByKey
          ..clear()
          ..addAll(collected);
        _selectAllCancelToken = null;
      });
    } on RequestCancelledException {
      return;
    } on ApiException catch (error) {
      if (mounted) _showMessage('Could not select all filtered works: ${error.message}');
    } on Object catch (error) {
      if (mounted) _showMessage('Could not select all filtered works: $error');
    } finally {
      if (mounted && _selectAllCancelToken == token) {
        setState(() {
          _selectingAll = false;
          _selectAllCancelToken = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen<int>(libraryRefreshTickProvider, (previous, next) {
      if (!mounted) return;
      unawaited(_loadContinueReading());
      unawaited(_runSearch(page: _filters.page, silent: true));
    });
    final metaAsync = ref.watch(metaProvider);
    return metaAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stack) => _LibraryMetaError(error: error),
      data: (meta) => _buildContent(context, meta),
    );
  }

  Widget _buildContent(BuildContext context, ServerMeta meta) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final response = _response;
    final works = response?.works ?? const <LibraryWork>[];
    final activeFilters = _filters.libraryFilterCount;
    final allSelected = response != null &&
        response.total > 0 &&
        _selected.length >= response.total;
    final someSelected = _selected.isNotEmpty;

    return RefreshIndicator(
      onRefresh: _refreshAll,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Library',
                          style: theme.textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Refresh library',
                        onPressed: _loading ? null : _refreshAll,
                        icon: const Icon(Icons.refresh),
                      ),
                      PopupMenuButton<VoidCallback>(
                        tooltip: 'Library actions',
                        enabled: !_fromCache,
                        onSelected: (action) => action(),
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            value: _updateIncomplete,
                            child: const Text('Update works in progress'),
                          ),
                          PopupMenuItem(
                            value: _convertAll,
                            child: const Text('Convert all to EPUB'),
                          ),
                          PopupMenuItem(
                            value: () => _convertAll(force: true),
                            child: const Text('Rebuild all EPUBs'),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Your downloaded works from AO3, FanFiction.Net, and Wattpad. Filter them, manage files, or update from the source.',
                    style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _queryController,
                    onChanged: _onQueryChanged,
                    onSubmitted: (_) => _applyQuery(),
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Title, author, summary, tags…',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: ValueListenableBuilder(
                        valueListenable: _queryController,
                        builder: (context, value, _) => value.text.isEmpty
                            ? const SizedBox.shrink()
                            : IconButton(
                                tooltip: 'Clear search',
                                onPressed: () {
                                  _queryController.clear();
                                  _applyQuery();
                                },
                                icon: const Icon(Icons.close),
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final (value, label) in _readingStatuses)
                        ChoiceChip(
                          label: Text(label),
                          showCheckmark: false,
                          visualDensity: VisualDensity.compact,
                          selected: _filters.readingStatus == value,
                          onSelected: (_) {
                            if (_filters.readingStatus == value) return;
                            unawaited(
                              _runSearch(
                                filters: _withFilter('reading_status', value),
                                page: 1,
                                clearSelection: true,
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _openFilters(meta),
                        icon: const Icon(Icons.tune, size: 18),
                        label: Text(activeFilters == 0 ? 'Filters' : 'Filters ($activeFilters)'),
                      ),
                      if (activeFilters > 0)
                        TextButton(onPressed: _clearFilters, child: const Text('Clear filters')),
                      SegmentedButton<String>(
                        showSelectedIcon: false,
                        style: ButtonStyle(
                          visualDensity: VisualDensity.compact,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        segments: [
                          const ButtonSegment(value: '', label: Text('All')),
                          for (final entry in meta.enabledSources)
                            ButtonSegment(
                              value: entry.id,
                              label: Text(
                                entry.id == 'ao3'
                                    ? 'AO3'
                                    : entry.id == 'ffn' ? 'FFN' : entry.name,
                              ),
                            ),
                        ],
                        selected: {_filters.source.isEmpty ? '' : _filters.source},
                        onSelectionChanged: _loading
                            ? null
                            : (selection) {
                                final next = selection.isEmpty ? '' : selection.first;
                                if (next == _filters.source) return;
                                final updated = next.isEmpty
                                    ? SearchFilters.fromJson({
                                        ..._filters.toJson(),
                                        'source': '',
                                      }).withPage(1)
                                    : _filters.withSource(next);
                                setState(_clearSelection);
                                _filters = updated;
                                unawaited(_loadFacets());
                                unawaited(_loadContinueReading());
                                _runSearch(filters: updated, page: 1, clearSelection: true);
                              },
                      ),
                    ],
                  ),
                  if (_continueReading.isNotEmpty && activeFilters == 0 && _filters.page == 1) ...[
                    const SizedBox(height: 14),
                    Text(
                      'Continue reading',
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final work in _continueReading)
                            _ContinueCard(work: work, onTap: () => _openReader(work)),
                        ],
                      ),
                    ),
                  ],
                  if (_fromCache) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.cloud_off_outlined, color: scheme.onSurfaceVariant),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Showing cached library data. Changes require a server connection.',
                              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
          if (_errorVisible && _error != null)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.cloud_off_rounded, size: 42, color: scheme.error),
                          const SizedBox(height: 10),
                          Text('Could not load the library', style: theme.textTheme.titleMedium),
                          const SizedBox(height: 6),
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: () => _runSearch(initial: true),
                            icon: const Icon(Icons.refresh, size: 18),
                            label: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            )
          else if (_loading)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              sliver: SliverToBoxAdapter(
                child: Column(
                  children: const [
                    _LibrarySkeletonCard(),
                    SizedBox(height: 12),
                    _LibrarySkeletonCard(),
                    SizedBox(height: 12),
                    _LibrarySkeletonCard(),
                  ],
                ),
              ),
            )
          else if (response == null)
            const SliverToBoxAdapter(child: SizedBox.shrink())
          else ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (works.isNotEmpty)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Checkbox(
                                value: allSelected ? true : (someSelected ? null : false),
                                tristate: true,
                                onChanged: _fromCache || _selectingAll || _loading
                                    ? null
                                    : (_) => _toggleSelectAllFiltered(),
                              ),
                              InkWell(
                                onTap: _fromCache || _selectingAll || _loading
                                    ? null
                                    : _toggleSelectAllFiltered,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                  child: Text(
                                    _selectingAll ? 'Selecting…' : 'Select all filtered',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        Text(
                          '${response.total} work${response.total == 1 ? '' : 's'}'
                          '${response.pages > 1 ? ' · Page ${response.page} of ${response.pages}' : ''}',
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        if (response.fromCache)
                          const Chip(
                            avatar: Icon(Icons.cloud_off_outlined, size: 16),
                            label: Text('Cached'),
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                      ],
                    ),
                    if (_selected.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: _fromCache ? null : _convertSelected,
                            icon: const Icon(Icons.menu_book_outlined, size: 18),
                            label: Text('Convert selected (${_selected.length})'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _fromCache ? null : () => _convertSelected(force: true),
                            icon: const Icon(Icons.replay_outlined, size: 18),
                            label: Text('Force reconvert (${_selected.length})'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _fromCache
                                ? null
                                : _savingSelected
                                    ? (_cancellingSave ? null : _cancelSaveSelected)
                                    : _saveSelected,
                            style: _savingSelected
                                ? OutlinedButton.styleFrom(
                                    foregroundColor: scheme.error,
                                  )
                                : null,
                            icon: _savingSelected
                                ? (_cancellingSave
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Icon(Icons.cancel_outlined, size: 18))
                                : const Icon(Icons.save_alt_outlined, size: 18),
                            label: Text(
                              _savingSelected
                                  ? (_cancellingSave ? 'Cancelling…' : 'Cancel save')
                                  : 'Save selected (${_selected.length})',
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: _fromCache ? null : () => _updateWorks(_selectedWorks()),
                            icon: const Icon(Icons.refresh, size: 18),
                            label: Text('Update selected (${_selected.length})'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _fromCache ? null : _deleteSelected,
                            style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
                            icon: const Icon(Icons.delete_outline, size: 18),
                            label: Text('Delete selected (${_selected.length})'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (works.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.library_books_outlined, size: 48, color: scheme.onSurfaceVariant),
                        const SizedBox(height: 10),
                        Text(
                          activeFilters > 0 ? 'No matching works' : 'Your library is empty',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          activeFilters > 0 || _filters.source.isNotEmpty
                              ? 'No downloaded works match these filters. Try loosening them or clearing the filters.'
                              : 'Search AO3, FanFiction.Net, or Wattpad for a work and download it — it will appear here with all of its formats and metadata.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 12),
                        if (activeFilters > 0 || _filters.source.isNotEmpty)
                          OutlinedButton.icon(
                            onPressed: () {
                              _runSearch(
                                filters: SearchFilters.empty(),
                                page: 1,
                                clearSelection: true,
                              );
                              unawaited(_loadFacets());
                              unawaited(_loadContinueReading());
                            },
                            icon: const Icon(Icons.tune, size: 18),
                            label: const Text('Clear filters'),
                          )
                        else
                          FilledButton.icon(
                            onPressed: () => context.go('/search'),
                            icon: const Icon(Icons.search, size: 18),
                            label: const Text('Search works'),
                          ),
                      ],
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverList.builder(
                  itemCount: works.length,
                  itemBuilder: (context, index) {
                    final work = works[index];
                    return Padding(
                      padding: EdgeInsets.only(bottom: index == works.length - 1 ? 0 : 12),
                      child: LibraryWorkCard(
                        work: work,
                        selected: _selected.contains(_workKey(work)),
                        onSelectionChanged: (checked) {
                          setState(() => _setWorkSelected(work, checked));
                        },
                        onOpenDetails: () => _openDetails(work, meta),
                        onRead: _readableFormat(work) == null
                            ? null
                            : () => _openReader(work),
                        onFilter: _filterBy,
                        onUpdate: () => _updateWorks([work]),
                        onDelete: () => _deleteWork(work),
                        onConvertEpub: () => _convertSingle(work),
                      ),
                    );
                  },
                ),
              ),
            if (response.pages > 1)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      OutlinedButton(
                        onPressed: response.page <= 1
                            ? null
                            : () => _runSearch(page: response.page - 1, silent: true),
                        child: const Text('Previous'),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          '${response.page} / ${response.pages}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                      OutlinedButton(
                        onPressed: response.page >= response.pages
                            ? null
                            : () => _runSearch(page: response.page + 1, silent: true),
                        child: const Text('Next'),
                      ),
                    ],
                  ),
                ),
              ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 28)),
        ],
      ),
    );
  }
}

final class _ContinueCard extends StatelessWidget {
  const _ContinueCard({required this.work, required this.onTap});

  final LibraryWork work;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final progress = work.progress;
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: SizedBox(
        width: 220,
        child: Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    work.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${work.overallPercent.round()}% · '
                    '${progress?.chapterTitle ?? 'Chapter ${(progress?.chapterIndex ?? 0) + 1}'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: work.overallPercent / 100, minHeight: 4),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class _LibraryMetaError extends ConsumerWidget {
  const _LibraryMetaError({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final message = switch (error) {
      ApiException(:final message) => message,
      _ => 'Could not load server metadata.',
    };
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.cloud_off_rounded, color: theme.colorScheme.error),
                    const SizedBox(width: 10),
                    Text('Server unavailable', style: theme.textTheme.titleMedium),
                  ],
                ),
                const SizedBox(height: 10),
                Text(message),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: () => ref.invalidate(metaProvider),
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('Retry'),
                    ),
                    OutlinedButton(
                      onPressed: () => context.go('/settings'),
                      child: const Text('Settings'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

final class _LibrarySkeletonCard extends StatelessWidget {
  const _LibrarySkeletonCard();

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget line(double factor) => FractionallySizedBox(
      widthFactor: factor,
      child: Container(
        height: 12,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)),
      ),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            line(0.6),
            const SizedBox(height: 10),
            line(0.35),
            const SizedBox(height: 10),
            line(0.85),
            const SizedBox(height: 10),
            line(0.5),
          ],
        ),
      ),
    );
  }
}
