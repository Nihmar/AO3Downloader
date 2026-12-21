/// Download dialogs for single works, selected works, and bulk search ranges.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api_exception.dart';
import '../../../data/models/ao3_work.dart';
import '../../../data/models/search_filters.dart';
import '../../../data/models/server_meta.dart';
import '../search_providers.dart';

const Map<String, String> _formatDescriptions = {
  'html': 'Web page (official AO3 HTML or full-work fallback)',
  'epub': 'EPUB e-book',
  'pdf': 'PDF document',
  'mobi': 'Kindle (legacy MOBI)',
  'azw3': 'Kindle (AZW3)',
};

String _fmtNum(int value) {
  final text = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    if (i > 0 && (text.length - i) % 3 == 0) buffer.write(',');
    buffer.write(text[i]);
  }
  return buffer.toString();
}

final class FormatSelector extends StatelessWidget {
  const FormatSelector({
    required this.formats,
    required this.selected,
    required this.onChanged,
    this.descriptions = const {},
    super.key,
  });

  final List<String> formats;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;
  final Map<String, String> descriptions;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final format in formats)
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: selected.contains(format),
            title: Text(
              format.toUpperCase(),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(descriptions[format] ?? _formatDescriptions[format] ?? ''),
            onChanged: (checked) {
              final next = {...selected};
              if (checked == true) {
                next.add(format);
              } else {
                next.remove(format);
              }
              onChanged(next);
            },
          ),
      ],
    );
  }
}

Future<SubmittedJob?> showSingleDownloadDialog(
  BuildContext context, {
  required int workId,
  String? title,
  required ServerMeta meta,
  String source = 'ao3',
}) {
  return showDialog<SubmittedJob>(
    context: context,
    builder: (context) => _SingleDownloadDialog(
      workId: workId,
      title: title,
      meta: meta,
      source: source,
    ),
  );
}

final class _SingleDownloadDialog extends ConsumerStatefulWidget {
  const _SingleDownloadDialog({
    required this.workId,
    this.title,
    required this.meta,
    this.source = 'ao3',
  });

  final int workId;
  final String? title;
  final ServerMeta meta;
  final String source;

  @override
  ConsumerState<_SingleDownloadDialog> createState() => _SingleDownloadDialogState();
}

final class _SingleDownloadDialogState extends ConsumerState<_SingleDownloadDialog> {
  Ao3WorkDetails? _details;
  String? _error;
  int? _errorStatus;
  bool _loading = true;
  bool _submitting = false;
  List<String> _formats = const [];
  Set<String> _selected = {'html'};
  Map<String, String> _descriptions = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  String get _source {
    final normalized = widget.source.trim().toLowerCase();
    return normalized.isEmpty ? 'ao3' : normalized;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _errorStatus = null;
    });
    try {
      final details = await ref
          .read(searchRepositoryProvider)
          .fetchWork(widget.workId, source: _source);
      if (!mounted) return;
      final available = details.formats;
      final sourceMeta = widget.meta.sourceById(_source);
      final base = sourceMeta != null && sourceMeta.formats.isNotEmpty
          ? sourceMeta.formats
          : (_source == 'ffn' || _source == 'wattpad'
              ? const ['html']
              : (widget.meta.formats.isNotEmpty ? widget.meta.formats : const ['html', 'epub', 'pdf', 'mobi', 'azw3']));
      var formats = base.where((format) => format == 'html' || available.contains(format)).toList();
      if (formats.isEmpty) {
        formats = available.isNotEmpty ? available : const ['html'];
      }
      final selected = formats.contains('html') ? {'html'} : {formats.first};
      final descriptions = <String, String>{
        if (formats.contains('html'))
          'html': _source == 'ffn'
              ? 'Assembled chapter-by-chapter HTML from FanFiction.Net'
              : _source == 'wattpad'
                  ? 'Assembled chapter-by-chapter HTML from Wattpad (includes cover and inline images)'
                  : (available.contains('html')
                      ? 'Official AO3 HTML download'
                      : 'HTML saved from the full work page (official HTML not listed)'),
      };
      setState(() {
        _details = details;
        _formats = formats;
        _selected = selected;
        _descriptions = descriptions;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _errorStatus = error.statusCode;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load work details: $error';
        _loading = false;
      });
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (_selected.isEmpty) {
      setState(() => _error = 'Select at least one format.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    final work = _details?.work;
    final orderedFormats = _formats.where(_selected.contains).toList();
    try {
      final job = await ref.read(searchRepositoryProvider).submitDownload(
        workIds: [widget.workId],
        formats: orderedFormats,
        source: _source,
        titles: {
          '${widget.workId}': work?.title ?? widget.title ?? 'Work ${widget.workId}',
        },
      );
      if (mounted) Navigator.of(context).pop(job);
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _submitting = false;
        });
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _error = 'Could not queue download: $error';
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final work = _details?.work;
    return AlertDialog(
      title: Text(work?.title ?? widget.title ?? 'Work ${widget.workId}'),
      content: SizedBox(
        width: 430,
        child: SingleChildScrollView(
          child: _loading
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                      SizedBox(width: 12),
                      Text('Checking available formats…'),
                    ],
                  ),
                )
              : _details == null
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: scheme.errorContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${_error ?? 'Could not load this work.'}'
                        '${_errorStatus == 401 && _source == 'ao3' ? '\n\nLog in to AO3 in Settings to access restricted works.' : ''}',
                        style: TextStyle(color: scheme.onErrorContainer),
                      ),
                    ),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'by ${work!.authors.isEmpty ? 'Anonymous' : work.authors.join(', ')}'
                      '${work.fandoms.isEmpty ? '' : ' · ${work.fandoms.join(', ')}'}',
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'HTML is selected by default. Pick one or more formats to download them in one job.',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    FormatSelector(
                      formats: _formats,
                      selected: _selected,
                      descriptions: _descriptions,
                      onChanged: (value) => setState(() => _selected = value),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(_error!, style: TextStyle(color: scheme.error)),
                    ],
                  ],
                ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
        if (_details == null && !_loading)
          FilledButton(onPressed: _load, child: const Text('Retry')),
        if (_details != null)
          FilledButton.icon(
            onPressed: _submitting ? null : _submit,
            icon: _submitting
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.download_rounded, size: 18),
            label: const Text('Download'),
          ),
      ],
    );
  }
}

Future<SubmittedJob?> showBatchDownloadDialog(
  BuildContext context, {
  required List<int> workIds,
  required Map<String, String> titles,
  required ServerMeta meta,
  String source = 'ao3',
}) {
  return showDialog<SubmittedJob>(
    context: context,
    builder: (context) => _BatchDownloadDialog(
      workIds: workIds,
      titles: titles,
      meta: meta,
      source: source,
    ),
  );
}

final class _BatchDownloadDialog extends ConsumerStatefulWidget {
  const _BatchDownloadDialog({
    required this.workIds,
    required this.titles,
    required this.meta,
    this.source = 'ao3',
  });

  final List<int> workIds;
  final Map<String, String> titles;
  final ServerMeta meta;
  final String source;

  @override
  ConsumerState<_BatchDownloadDialog> createState() => _BatchDownloadDialogState();
}

final class _BatchDownloadDialogState extends ConsumerState<_BatchDownloadDialog> {
  Set<String> _selected = {'html'};
  bool _submitting = false;
  String? _error;

  Future<void> _submit() async {
    if (_submitting) return;
    if (_selected.isEmpty) {
      setState(() => _error = 'Select at least one format.');
      return;
    }
    final source = widget.source.trim().toLowerCase().isEmpty ? 'ao3' : widget.source.trim().toLowerCase();
    final sourceMeta = widget.meta.sourceById(source);
    final baseFormats = sourceMeta != null && sourceMeta.formats.isNotEmpty
        ? sourceMeta.formats
        : (source == 'ffn' || source == 'wattpad' ? const ['html'] : widget.meta.formats);
    final formats = baseFormats.where(_selected.contains).toList();
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final job = await ref.read(searchRepositoryProvider).submitDownload(
        workIds: widget.workIds,
        formats: formats.isEmpty ? _selected.toList() : formats,
        source: source,
        titles: widget.titles,
      );
      if (mounted) Navigator.of(context).pop(job);
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _submitting = false;
        });
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _error = 'Could not queue downloads: $error';
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final count = widget.workIds.length;
    final source = widget.source.trim().toLowerCase().isEmpty ? 'ao3' : widget.source.trim().toLowerCase();
    final sourceMeta = widget.meta.sourceById(source);
    final baseFormats = sourceMeta != null && sourceMeta.formats.isNotEmpty
        ? sourceMeta.formats
        : (source == 'ffn' || source == 'wattpad' ? const ['html'] : widget.meta.formats);
    return AlertDialog(
      title: Text('Download $count selected ${source == 'ffn' ? 'FanFiction.Net ' : source == 'wattpad' ? 'Wattpad ' : ''}work${count == 1 ? '' : 's'}'),
      content: SizedBox(
        width: 430,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                source == 'ffn'
                    ? 'FanFiction.Net stories are downloaded as assembled HTML chapter by chapter with polite spacing.'
                    : 'For each work AO3 will provide whichever selected formats it offers; HTML falls back to the full work page when needed.',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              FormatSelector(
                formats: baseFormats,
                selected: _selected,
                onChanged: (value) => setState(() => _selected = value),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(color: scheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _submitting ? null : _submit,
          icon: _submitting
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.download_rounded, size: 18),
          label: Text('Download $count'),
        ),
      ],
    );
  }
}

Future<SubmittedJob?> showBulkDownloadDialog(
  BuildContext context, {
  required SearchFilters filters,
  required int total,
  required ServerMeta meta,
  String source = 'ao3',
}) {
  return showDialog<SubmittedJob>(
    context: context,
    builder: (context) => _BulkDownloadDialog(
      filters: filters,
      total: total,
      meta: meta,
      source: source,
    ),
  );
}

final class _BulkDownloadDialog extends ConsumerStatefulWidget {
  const _BulkDownloadDialog({
    required this.filters,
    required this.total,
    required this.meta,
    this.source = 'ao3',
  });

  final SearchFilters filters;
  final int total;
  final ServerMeta meta;
  final String source;

  @override
  ConsumerState<_BulkDownloadDialog> createState() => _BulkDownloadDialogState();
}

final class _BulkDownloadDialogState extends ConsumerState<_BulkDownloadDialog> {
  late final TextEditingController _offsetController;
  late final TextEditingController _limitController;
  Set<String> _selected = {'html'};
  bool _skipExisting = true;
  bool _submitting = false;
  String? _error;

  int get _chunkSize => widget.meta.bulkMax > 0 ? widget.meta.bulkMax : 200;
  int get _collectMax {
    final configured = widget.meta.bulkCollectMax > 0 ? widget.meta.bulkCollectMax : 10000;
    return configured < _chunkSize ? _chunkSize : configured;
  }

  int get _bulkLimit => widget.meta.bulkLimit > 0 ? widget.meta.bulkLimit : 50;

  String get _source {
    final normalized = widget.source.trim().toLowerCase();
    return normalized.isEmpty ? 'ao3' : normalized;
  }

  String get _sourceLabel => _source == 'ffn'
      ? 'FanFiction.Net'
      : _source == 'wattpad' ? 'Wattpad' : 'AO3';

  List<String> get _baseFormats {
    final sourceMeta = widget.meta.sourceById(_source);
    if (sourceMeta != null && sourceMeta.formats.isNotEmpty) return sourceMeta.formats;
    if (_source == 'ffn' || _source == 'wattpad') return const ['html'];
    return widget.meta.formats;
  }

  @override
  void initState() {
    super.initState();
    _offsetController = TextEditingController(text: '1');
    final defaultCount = widget.total > 0
        ? widget.total.clamp(1, _collectMax).clamp(1, _bulkLimit)
        : _bulkLimit.clamp(1, _collectMax);
    _limitController = TextEditingController(text: '$defaultCount');
    _offsetController.addListener(_changed);
    _limitController.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _offsetController.dispose();
    _limitController.dispose();
    super.dispose();
  }

  int get _start {
    final value = int.tryParse(_offsetController.text.trim());
    return value == null || value < 1 ? 1 : value;
  }

  int get _count {
    final value = int.tryParse(_limitController.text.trim());
    return value == null || value < 1 ? 1 : value;
  }

  String _summary() {
    final start = _start;
    var count = _count;
    if (widget.total > 0) {
      final remaining = widget.total - start + 1;
      count = remaining < 1 ? 0 : (count > remaining ? remaining : count);
    }
    if (count <= 0) return 'No results in that range.';
    final jobs = (count / _chunkSize).ceil();
    final over = count > _collectMax ? ' · over the ${_fmtNum(_collectMax)} limit' : '';
    final skipNote = _skipExisting ? ' · works already in library skipped' : '';
    return 'Results ${_fmtNum(start)}–${_fmtNum(start + count - 1)} · '
        '${_fmtNum(count)} work${count == 1 ? '' : 's'} · '
        '$jobs download job${jobs == 1 ? '' : 's'} after IDs are collected$over$skipNote';
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (_selected.isEmpty) {
      setState(() => _error = 'Select at least one format.');
      return;
    }
    final start = int.tryParse(_offsetController.text.trim());
    final requestedCount = int.tryParse(_limitController.text.trim());
    if (start == null || start < 1) {
      setState(() => _error = 'Start must be at least 1.');
      return;
    }
    if (requestedCount == null || requestedCount < 1) {
      setState(() => _error = 'Enter at least 1 result to download.');
      return;
    }
    if (widget.total > 0 && start > widget.total) {
      setState(() {
        _error = 'Start must be between 1 and ${_fmtNum(widget.total)} '
            '(the search has ${_fmtNum(widget.total)} results).';
      });
      return;
    }
    if (requestedCount > _collectMax) {
      setState(() => _error = 'Up to ${_fmtNum(_collectMax)} results can be collected per bulk request.');
      return;
    }
    final count = widget.total > 0
        ? requestedCount.clamp(1, widget.total - start + 1)
        : requestedCount;
    final formats = _baseFormats.where(_selected.contains).toList();
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final job = await ref.read(searchRepositoryProvider).submitBulk(
        filters: widget.filters.withPage(1),
        source: _source,
        formats: formats.isEmpty ? _selected.toList() : formats,
        limit: count,
        offset: start - 1,
        skipExisting: _skipExisting,
      );
      if (mounted) Navigator.of(context).pop(job);
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _submitting = false;
        });
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _error = 'Could not start bulk collection: $error';
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final activeFilters = widget.filters.activeFilterCount;
    final count = widget.total > 0 ? _fmtNum(widget.total) : '';
    return AlertDialog(
      title: const Text('Download results from search'),
      content: SizedBox(
        width: 470,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: activeFilters > 0 ? scheme.primaryContainer : scheme.tertiaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  activeFilters > 0
                      ? 'Using the current search filters ($activeFilters active). Results are fetched from $_sourceLabel in their current sort order.'
                      : 'No search filters are applied. This will pull works from across all of $_sourceLabel — consider adding a filter first.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Collect work IDs once in chunks of up to ${_fmtNum(_chunkSize)} works, then queue download jobs as IDs arrive. '
                'Up to ${_fmtNum(_collectMax)} results per bulk request.'
                '${_source == 'ffn' ? ' FanFiction.Net stories download chapter by chapter.' : _source == 'wattpad' ? ' Wattpad stories download chapter by chapter.' : ''}',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              if (count.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  'The current search has $count result${widget.total == 1 ? '' : 's'}.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _offsetController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Start at result #', isDense: true),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _limitController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'How many results', isDense: true),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (widget.total > 0)
                    TextButton(
                      onPressed: () {
                        _offsetController.text = '1';
                        final all = widget.total > _collectMax ? _collectMax : widget.total;
                        _limitController.text = '$all';
                      },
                      child: Text(
                        widget.total > _collectMax
                            ? 'Use first ${_fmtNum(_collectMax)} results'
                            : 'Use all ${_fmtNum(widget.total)} results',
                      ),
                    ),
                ],
              ),
              Text(_summary(), style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
              const SizedBox(height: 10),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _skipExisting,
                onChanged: _submitting
                    ? null
                    : (value) => setState(() => _skipExisting = value ?? false),
                title: const Text('Skip works already in library'),
                subtitle: Text(
                  'Skips works that already have all selected formats, without fetching their $_sourceLabel work page.',
                ),
              ),
              const SizedBox(height: 8),
              Text('Formats', style: theme.textTheme.labelLarge),
              FormatSelector(
                formats: _baseFormats,
                selected: _selected,
                onChanged: (value) => setState(() => _selected = value),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(color: scheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _submitting ? null : _submit,
          icon: _submitting
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.download_rounded, size: 18),
          label: const Text('Collect IDs & queue downloads'),
        ),
      ],
    );
  }
}
