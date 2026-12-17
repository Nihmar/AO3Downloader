/// Search AO3: URL parsing, filters, results, selection, and download dialogs.
library;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../core/api_exception.dart';
import '../../data/models/ao3_work.dart';
import '../../data/models/search_filters.dart';
import '../../data/models/server_meta.dart';
import 'search_providers.dart';
import 'widgets/download_dialogs.dart';
import 'widgets/filter_sheet.dart';
import 'widgets/work_card.dart';

final class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

final class _SearchScreenState extends ConsumerState<SearchScreen>
    with AutomaticKeepAliveClientMixin {
  SearchFilters _filters = SearchFilters.empty();
  SearchResponse? _response;
  bool _loading = false;
  String? _error;
  bool _openingUrl = false;
  int _requestId = 0;
  CancelToken? _cancelToken;
  final Set<int> _selected = {};
  final Map<String, String> _selectedTitles = {};
  final TextEditingController _urlController = TextEditingController();

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _cancelToken?.cancel();
    _urlController.dispose();
    super.dispose();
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

  Future<void> _runSearch({
    int? page,
    bool clearSelection = false,
    SearchFilters? filters,
  }) async {
    final nextFilters = (filters ?? _filters).withPage(page ?? filters?.page ?? _filters.page);
    _cancelToken?.cancel();
    final token = CancelToken();
    final requestId = ++_requestId;
    setState(() {
      _filters = nextFilters;
      _loading = true;
      _error = null;
      _cancelToken = token;
      if (clearSelection) {
        _selected.clear();
        _selectedTitles.clear();
      }
    });
    try {
      final response = await ref
          .read(searchRepositoryProvider)
          .search(nextFilters, cancelToken: token);
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _response = response;
        _filters = response.filters;
        _loading = false;
        _error = null;
      });
    } on RequestCancelledException {
      return;
    } on ApiException catch (error) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _response = null;
        _loading = false;
        _error = error.message;
      });
    } on Object catch (error) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _response = null;
        _loading = false;
        _error = 'Could not search AO3: $error';
      });
    }
  }

  void _stopSearch() {
    _requestId += 1;
    _cancelToken?.cancel();
    _cancelToken = null;
    if (mounted) {
      setState(() {
        _loading = false;
        _error = null;
      });
    }
  }

  void _applyFilters(SearchFilters filters) {
    if (!mounted) return;
    _runSearch(filters: filters, page: filters.page, clearSelection: true);
  }

  Future<void> _openFilters(ServerMeta meta) async {
    await showFilterSheet(
      context,
      meta: meta,
      initial: _filters,
      onApply: _applyFilters,
    );
  }

  Future<void> _openSingleDownload(ServerMeta meta, int workId, String? title) async {
    final job = await showSingleDownloadDialog(
      context,
      workId: workId,
      title: title,
      meta: meta,
    );
    if (job == null || !mounted) return;
    _showMessage('Download queued (job #${job.id}).', action: _queueAction());
  }

  Future<void> _openBatchDownload(ServerMeta meta) async {
    if (_selected.isEmpty) return;
    final ids = _selected.toList(growable: false);
    final titles = <String, String>{
      for (final id in ids)
        '$id': _selectedTitles['$id'] ?? 'Work $id',
    };
    final job = await showBatchDownloadDialog(
      context,
      workIds: ids,
      titles: titles,
      meta: meta,
    );
    if (job == null || !mounted) return;
    _showMessage(
      'Queued ${ids.length} work${ids.length == 1 ? '' : 's'} for download (job #${job.id}).',
      action: _queueAction(),
    );
  }

  Future<void> _openBulkDownload(ServerMeta meta) async {
    final job = await showBulkDownloadDialog(
      context,
      filters: _filters,
      total: _response?.total ?? 0,
      meta: meta,
    );
    if (job == null || !mounted) return;
    _showMessage(
      'Bulk collection queued (job #${job.id}).',
      action: _queueAction(),
    );
  }

  Future<void> _handleUrl(ServerMeta meta) async {
    if (_openingUrl) return;
    final raw = _urlController.text.trim();
    if (raw.isEmpty) {
      _showMessage('Paste an AO3 URL or work ID first.');
      return;
    }
    if (RegExp(r'^\d+$').hasMatch(raw)) {
      _urlController.clear();
      final id = int.tryParse(raw);
      if (id != null) await _openSingleDownload(meta, id, 'Work $id');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _openingUrl = true);
    try {
      final parsed = await ref.read(searchRepositoryProvider).parseUrl(raw);
      if (!mounted) return;
      _urlController.clear();
      switch (parsed) {
        case ParsedWorkUrl(:final workId):
          await _openSingleDownload(meta, workId, 'Work $workId');
        case ParsedSearchUrl(:final filters):
          _showMessage('Loaded filters from URL.');
          _applyFilters(filters);
      }
    } on FormatException catch (error) {
      _showMessage(error.message);
    } on ApiException catch (error) {
      _showMessage(error.message);
    } on Object catch (error) {
      _showMessage('Could not parse that URL: $error');
    } finally {
      if (mounted) setState(() => _openingUrl = false);
    }
  }

  bool _isAllCurrentSelected(List<Ao3Work> works) {
    return works.isNotEmpty && works.every((work) => _selected.contains(work.id));
  }

  bool _isSomeCurrentSelected(List<Ao3Work> works) {
    return works.any((work) => _selected.contains(work.id));
  }

  void _toggleSelectPage(List<Ao3Work> works, bool checked) {
    setState(() {
      for (final work in works) {
        if (checked) {
          _selected.add(work.id);
          _selectedTitles['${work.id}'] = work.title;
        } else {
          _selected.remove(work.id);
          _selectedTitles.remove('${work.id}');
        }
      }
    });
  }

  void _toggleWork(Ao3Work work, bool checked) {
    setState(() {
      if (checked) {
        _selected.add(work.id);
        _selectedTitles['${work.id}'] = work.title;
      } else {
        _selected.remove(work.id);
        _selectedTitles.remove('${work.id}');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final metaAsync = ref.watch(metaProvider);
    return metaAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stack) => _MetaError(error: error),
      data: (meta) => _buildContent(context, meta),
    );
  }

  Widget _buildContent(BuildContext context, ServerMeta meta) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final activeFilters = _filters.activeFilterCount;
    final response = _response;
    final works = response?.works ?? const <Ao3Work>[];
    final slivers = <Widget>[
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Search AO3',
                style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                'Find works on Archive of Our Own, filter them like on AO3, and download in any available format.',
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: TextField(
                    controller: _urlController,
                    enabled: !_openingUrl,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.go,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: 'Paste AO3 link, search URL, or work ID',
                      prefixIcon: const Icon(Icons.link),
                      border: InputBorder.none,
                      suffixIcon: _openingUrl
                          ? const Padding(
                              padding: EdgeInsets.all(14),
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                            )
                          : IconButton(
                              tooltip: 'Open URL or work ID',
                              icon: const Icon(Icons.arrow_forward_rounded),
                              onPressed: () => _handleUrl(meta),
                            ),
                    ),
                    onSubmitted: (_) => _handleUrl(meta),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _openFilters(meta),
                    icon: const Icon(Icons.tune, size: 18),
                    label: Text(activeFilters == 0 ? 'Filters' : 'Filters ($activeFilters)'),
                  ),
                  FilledButton.icon(
                    onPressed: _loading
                        ? null
                        : () => _runSearch(page: 1, clearSelection: true),
                    icon: const Icon(Icons.search, size: 18),
                    label: const Text('Search'),
                  ),
                  if (_loading)
                    OutlinedButton.icon(
                      onPressed: _stopSearch,
                      icon: const Icon(Icons.stop_circle_outlined, size: 18),
                      label: const Text('Stop'),
                    ),
                ],
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    ];

    if (_error != null) {
      slivers.add(
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          sliver: SliverToBoxAdapter(
            child: _ErrorCard(
              message: _error!,
              onRetry: () => _runSearch(page: _filters.page),
            ),
          ),
        ),
      );
    } else if (_loading) {
      slivers.add(
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          sliver: SliverToBoxAdapter(
            child: Column(
              children: const [
                _SkeletonCard(),
                SizedBox(height: 12),
                _SkeletonCard(),
                SizedBox(height: 12),
                _SkeletonCard(),
              ],
            ),
          ),
        ),
      );
    } else if (response == null) {
      slivers.add(
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          sliver: SliverToBoxAdapter(
            child: _EmptySearchState(onOpenFilters: () => _openFilters(meta)),
          ),
        ),
      );
    } else {
      final pageInfo = response.pages > 0 ? 'Page ${response.page} of ${response.pages}' : '';
      final allSelected = _isAllCurrentSelected(works);
      final someSelected = _isSomeCurrentSelected(works);
      slivers.add(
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
                            onChanged: (_) => _toggleSelectPage(works, !allSelected),
                          ),
                          const Text('Select page'),
                        ],
                      ),
                    Text(
                      '${_fmtInt(response.total)} result${response.total == 1 ? '' : 's'}'
                      '${pageInfo.isEmpty ? '' : ' · $pageInfo'}',
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    if (response.fromCache)
                      Chip(
                        avatar: const Icon(Icons.cloud_off_outlined, size: 16),
                        label: const Text('Cached'),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: _selected.isEmpty ? null : () => _openBatchDownload(meta),
                      icon: const Icon(Icons.download_rounded, size: 18),
                      label: Text(
                        'Download selected${_selected.isEmpty ? '' : ' (${_selected.length})'}',
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: response.total <= 0 ? null : () => _openBulkDownload(meta),
                      icon: const Icon(Icons.library_add_outlined, size: 18),
                      label: const Text('Download all results'),
                    ),
                    IconButton(
                      tooltip: 'Refresh results',
                      onPressed: () => _runSearch(page: response.page),
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );

      if (works.isEmpty) {
        slivers.add(
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            sliver: SliverToBoxAdapter(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      Icon(Icons.search_off, size: 42, color: scheme.onSurfaceVariant),
                      const SizedBox(height: 10),
                      Text('No works found', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 6),
                      Text(
                        'No AO3 works match these filters. Try removing a tag, widening the word count or date range, or changing the rating.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: () => _openFilters(meta),
                        icon: const Icon(Icons.tune, size: 18),
                        label: const Text('Edit filters'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      } else {
        slivers.add(
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.builder(
              itemCount: works.length,
              itemBuilder: (context, index) {
                final work = works[index];
                return Padding(
                  padding: EdgeInsets.only(bottom: index == works.length - 1 ? 0 : 12),
                  child: WorkCard(
                    work: work,
                    selected: _selected.contains(work.id),
                    onSelectionChanged: (value) => _toggleWork(work, value),
                    onDownload: () => _openSingleDownload(meta, work.id, work.title),
                  ),
                );
              },
            ),
          ),
        );
      }

      if (response.pages > 1) {
        slivers.add(
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            sliver: SliverToBoxAdapter(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton(
                    onPressed: response.page <= 1
                        ? null
                        : () => _runSearch(page: response.page - 1),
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
                        : () => _runSearch(page: response.page + 1),
                    child: const Text('Next'),
                  ),
                ],
              ),
            ),
          ),
        );
      }
    }

    slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 28)));
    return CustomScrollView(slivers: slivers);
  }
}

String _fmtInt(int value) {
  final text = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    if (i > 0 && (text.length - i) % 3 == 0) buffer.write(',');
    buffer.write(text[i]);
  }
  return buffer.toString();
}

final class _MetaError extends ConsumerWidget {
  const _MetaError({required this.error});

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

final class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline, color: theme.colorScheme.onErrorContainer),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: TextStyle(color: theme.colorScheme.onErrorContainer),
              ),
            ),
            TextButton(
              onPressed: onRetry,
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

final class _EmptySearchState extends StatelessWidget {
  const _EmptySearchState({required this.onOpenFilters});

  final VoidCallback onOpenFilters;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(26),
        child: Column(
          children: [
            Icon(Icons.search, size: 48, color: scheme.primary),
            const SizedBox(height: 12),
            Text(
              'Find your next read',
              style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              'Pick a fandom or fill in any filters, then press Search. You can also paste an AO3 search URL or work link above.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onOpenFilters,
              icon: const Icon(Icons.tune, size: 18),
              label: const Text('Open filters'),
            ),
          ],
        ),
      ),
    );
  }
}

final class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard();

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget line(double widthFactor) => FractionallySizedBox(
      widthFactor: widthFactor,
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
            line(0.65),
            const SizedBox(height: 10),
            line(0.4),
            const SizedBox(height: 10),
            line(0.85),
            const SizedBox(height: 10),
            line(0.55),
          ],
        ),
      ),
    );
  }
}
