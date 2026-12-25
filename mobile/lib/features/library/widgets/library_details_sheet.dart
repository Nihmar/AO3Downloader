/// Detail sheet for a library work with files, offline caching, and actions.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/providers.dart';
import '../../../core/api_exception.dart';
import '../../../core/device_storage.dart';
import '../../../data/cache/cache_store.dart';
import '../../../data/models/ao3_work.dart';
import '../../../data/models/library_work.dart';
import '../../../data/models/server_meta.dart';
import '../../search/search_providers.dart';
import '../../reader/reader_providers.dart';
import '../library_providers.dart';

Future<void> showLibraryWorkDetails(
  BuildContext context, {
  required LibraryWork work,
  required ServerMeta meta,
  required ValueChanged<LibraryWork> onUpdated,
  required ValueChanged<LibraryWork> onDeleted,
  void Function(String key, String value)? onFilter,
  bool offline = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => FractionallySizedBox(
      heightFactor: 0.94,
      child: _LibraryDetailsSheet(
        work: work,
        meta: meta,
        onUpdated: onUpdated,
        onDeleted: onDeleted,
        onFilter: onFilter,
        offline: offline,
      ),
    ),
  );
}

final class _LibraryDetailsSheet extends ConsumerStatefulWidget {
  const _LibraryDetailsSheet({
    required this.work,
    required this.meta,
    required this.onUpdated,
    required this.onDeleted,
    this.onFilter,
    this.offline = false,
  });

  final LibraryWork work;
  final ServerMeta meta;
  final ValueChanged<LibraryWork> onUpdated;
  final ValueChanged<LibraryWork> onDeleted;
  final void Function(String key, String value)? onFilter;
  final bool offline;

  @override
  ConsumerState<_LibraryDetailsSheet> createState() => _LibraryDetailsSheetState();
}

final class _LibraryDetailsSheetState extends ConsumerState<_LibraryDetailsSheet> {
  late LibraryWork _work;
  final Map<String, OfflineFileRecord> _offline = {};
  final Map<String, double?> _downloading = {};
  final Map<String, double?> _exporting = {};
  final Set<String> _busy = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _work = widget.work;
    _loadOffline();
  }

  Future<void> _loadOffline() async {
    try {
      final records = await ref
          .read(fileCacheProvider)
          .listForWork(_work.id, source: _work.source);
      if (!mounted) return;
      setState(() {
        _offline
          ..clear()
          ..addEntries(records.map((record) => MapEntry(record.format, record)));
      });
    } on Object {
      // Offline listing is best-effort.
    }
  }

  void _showMessage(String message, {SnackBarAction? action}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message), action: action));
  }

  void _setWork(LibraryWork work) {
    setState(() => _work = work);
    widget.onUpdated(work);
  }

  Future<void> _downloadOffline(LibraryFile file) async {
    if (_downloading.containsKey(file.format) || widget.offline) return;
    setState(() {
      _downloading[file.format] = null;
      _error = null;
    });
    try {
      if (file.format == 'html') {
        await ref
            .read(readerRepositoryProvider)
            .prefetchHtmlBook(_work.id, source: _work.source);
      }
      final record = await ref
          .read(fileCacheProvider)
          .download(
            _work.id,
            file.format,
            source: _work.source,
            version: '${file.size}:${file.downloadedAt}',
            onProgress: (received, total) {
              if (!mounted) return;
              setState(() {
                _downloading[file.format] = total > 0 ? received / total : null;
              });
            },
          );
      if (!mounted) return;
      setState(() {
        _offline[file.format] = record;
        _downloading.remove(file.format);
      });
      _showMessage('${file.format.toUpperCase()} saved offline.');
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _downloading.remove(file.format);
        _error = error.message;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _downloading.remove(file.format);
        _error = 'Could not save file offline: $error';
      });
    }
  }

  Future<void> _exportFile(LibraryFile file) async {
    if (_exporting.containsKey(file.format) || _downloading.containsKey(file.format)) return;
    setState(() {
      _exporting[file.format] = null;
      _error = null;
    });
    try {
      var folder = ref.read(downloadFolderProvider);
      if (folder == null) {
        folder = await ref.read(downloadFolderProvider.notifier).pickFolder();
        if (folder == null) {
          if (mounted) setState(() => _exporting.remove(file.format));
          return;
        }
      }
      final exported = await ref.read(fileExporterProvider).export(
        work: _work,
        file: file,
        folder: folder,
        onProgress: (progress) {
          if (!mounted) return;
          setState(() => _exporting[file.format] = progress);
        },
      );
      if (!mounted) return;
      setState(() => _exporting.remove(file.format));
      _showMessage(
        '${file.format.toUpperCase()} saved to "${exported.folderName}": ${exported.fileName}',
      );
    } on DeviceStorageException catch (error) {
      if (error.permissionDenied) {
        try {
          await ref.read(downloadFolderProvider.notifier).clear();
        } on Object {
          // The selected folder is already unusable; clearing local state is enough.
        }
      }
      if (!mounted) return;
      setState(() {
        _exporting.remove(file.format);
        _error = error.message;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _exporting.remove(file.format);
        _error = error.message;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _exporting.remove(file.format);
        _error = 'Could not save file to the folder: $error';
      });
    }
  }

  Future<void> _deleteFile(LibraryFile file) async {
    if (_busy.contains('file:${file.format}') || widget.offline) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete file?'),
        content: Text(
          'Delete the ${file.format.toUpperCase()} file for "${_work.title}" from the server? '
          'The work stays in your library if other formats remain.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Delete file')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy.add('file:${file.format}');
      _error = null;
    });
    try {
      await ref
          .read(libraryRepositoryProvider)
          .deleteFile(_work.id, file.format, source: _work.source);
      await ref
          .read(fileCacheProvider)
          .delete(_work.id, file.format, source: _work.source);
      if (!mounted) return;
      _showMessage('Deleted ${file.format.toUpperCase()} file.');
      if (_work.files.length <= 1) {
        widget.onDeleted(_work);
        if (mounted) Navigator.of(context).pop();
        return;
      }
      final refreshed = await ref
          .read(libraryRepositoryProvider)
          .getWork(_work.id, source: _work.source);
      if (!mounted) return;
      setState(() {
        _offline.remove(file.format);
        _work = refreshed;
      });
      widget.onUpdated(refreshed);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Object catch (error) {
      if (mounted) setState(() => _error = 'Could not delete file: $error');
    } finally {
      if (mounted) setState(() => _busy.remove('file:${file.format}'));
    }
  }

  Future<void> _convertEpub() async {
    if (_busy.contains('convert') || widget.offline) return;
    setState(() {
      _busy.add('convert');
      _error = null;
    });
    try {
      final updated = await ref
          .read(libraryRepositoryProvider)
          .convertSingle(_work.id, source: _work.source);
      if (!mounted) return;
      _setWork(updated);
      _showMessage('EPUB created.');
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Object catch (error) {
      if (mounted) setState(() => _error = 'Could not convert to EPUB: $error');
    } finally {
      if (mounted) setState(() => _busy.remove('convert'));
    }
  }

  Future<void> _addFormat() async {
    if (widget.offline) return;
    final job = await showModalBottomSheet<SubmittedJob>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => FractionallySizedBox(
        heightFactor: 0.8,
        child: _MoreFormatsSheet(work: _work, meta: widget.meta),
      ),
    );
    if (job == null || !mounted) return;
    _showMessage('Formats queued for "${_work.title}" (job #${job.id}).');
  }

  Future<void> _updateWork() async {
    if (_busy.contains('update') || widget.offline) return;
    setState(() {
      _busy.add('update');
      _error = null;
    });
    try {
      final job = await ref.read(libraryRepositoryProvider).updateItems([
        {'source': _work.source, 'id': _work.id},
      ]);
      if (!mounted) return;
      _showMessage('Update queued for "${_work.title}" (job #${job.id}).');
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Object catch (error) {
      if (mounted) setState(() => _error = 'Could not queue update: $error');
    } finally {
      if (mounted) setState(() => _busy.remove('update'));
    }
  }

  Future<void> _setFinished(bool finished) async {
    if (_busy.contains('mark') || widget.offline) return;
    setState(() {
      _busy.add('mark');
      _error = null;
    });
    try {
      final updated = await ref
          .read(libraryRepositoryProvider)
          .setFinished(_work, finished: finished);
      if (mounted) _setWork(updated);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Object catch (error) {
      if (mounted) setState(() => _error = 'Could not change the reading status: $error');
    } finally {
      if (mounted) setState(() => _busy.remove('mark'));
    }
  }

  Future<void> _deleteWork() async {
    if (_busy.contains('delete') || widget.offline) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete work from library?'),
        content: Text(
          'Delete "${_work.title}" and all of its downloaded files from the server? This cannot be undone.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Delete work')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy.add('delete');
      _error = null;
    });
    try {
      await ref
          .read(libraryRepositoryProvider)
          .deleteWork(_work.id, source: _work.source);
      widget.onDeleted(_work);
      if (mounted) Navigator.of(context).pop();
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Object catch (error) {
      if (mounted) setState(() => _error = 'Could not delete work: $error');
    } finally {
      if (mounted) setState(() => _busy.remove('delete'));
    }
  }

  Future<void> _openAo3() async {
    final uri = Uri.tryParse(_work.work.sourceHref);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final work = _work.work;
    final epubFile = _work.file('epub');
    final canConvertHtml = _work.hasHtml && (!_work.hasEpub || epubFile?.origin == 'converted');
    final busy = _busy.isNotEmpty;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _work.title,
                      style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${work.source == 'ffn' ? 'FanFiction.Net' : work.source == 'wattpad' ? 'Wattpad' : 'AO3'} · '
                      '${work.authors.isEmpty ? 'Anonymous' : work.authors.join(', ')}',
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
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
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(_error!, style: TextStyle(color: scheme.onErrorContainer)),
            ),
          ),
        if (widget.offline)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'Offline cache: reading works, but changes and downloads require the server.',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ),
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (work.rating != null) _Chip(work.rating!),
                  if (work.complete == true)
                    _Chip('Complete', color: scheme.primaryContainer)
                  else if (work.complete == false)
                    _Chip('WIP', color: scheme.tertiaryContainer),
                  if (work.restricted) _Chip('Restricted'),
                  for (final fandom in work.fandoms) _Chip(fandom),
                ],
              ),
              if (work.summary != null && work.summary!.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text('Summary', style: theme.textTheme.labelLarge),
                const SizedBox(height: 4),
                Text(work.summary!, style: theme.textTheme.bodyMedium),
              ],
              const SizedBox(height: 14),
              Text('Reading', style: theme.textTheme.labelLarge),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(switch (_work.readingStatus) {
                    'finished' => 'Finished',
                    'reading' => 'Reading · ${_work.overallPercent.round()}%',
                    _ => 'Unread',
                  }),
                  if (!_work.isFinished)
                    OutlinedButton.icon(
                      onPressed: busy || widget.offline ? null : () => _setFinished(true),
                      icon: const Icon(Icons.done_all, size: 17),
                      label: const Text('Mark as finished'),
                    ),
                  if (_work.progress != null)
                    OutlinedButton.icon(
                      onPressed: busy || widget.offline ? null : () => _setFinished(false),
                      icon: const Icon(Icons.undo, size: 17),
                      label: const Text('Mark as unread'),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text('Files', style: theme.textTheme.labelLarge),
              const SizedBox(height: 6),
              if (_work.files.isEmpty)
                const Text('No files available.')
              else
                for (final file in _work.files) _buildFileRow(theme, file),
              const SizedBox(height: 14),
              Text('Metadata', style: theme.textTheme.labelLarge),
              const SizedBox(height: 6),
              if (work.fandoms.isNotEmpty) _tagBlock(theme, 'Fandoms', work.fandoms, filterKey: 'fandom_names'),
              if (work.genres.isNotEmpty) _tagBlock(theme, 'Genres', work.genres, filterKey: 'genre_names'),
              if (work.archiveWarnings.isNotEmpty)
                _tagBlock(theme, 'Archive warnings', work.archiveWarnings, warning: true),
              if (work.categories.isNotEmpty) _tagBlock(theme, 'Categories', work.categories),
              if (work.relationships.isNotEmpty)
                _tagBlock(theme, 'Relationships', work.relationships, filterKey: 'relationship_names'),
              if (work.characters.isNotEmpty) _tagBlock(theme, 'Characters', work.characters, filterKey: 'character_names'),
              if (work.additionalTags.isNotEmpty)
                _tagBlock(theme, 'Additional tags', work.additionalTags, filterKey: 'freeform_names'),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _Stat(label: 'Words', value: work.wordCount?.toString() ?? '—'),
                  _Stat(
                    label: 'Chapters',
                    value: work.chaptersCurrent == null
                        ? '—'
                        : '${work.chaptersCurrent}${work.chaptersTotal == null ? '' : '/${work.chaptersTotal}'}',
                  ),
                  if (work.isFfn) ...[
                    _Stat(label: 'Favorites', value: '${work.sourceMeta['favorites'] ?? '—'}'),
                    _Stat(label: 'Follows', value: '${work.sourceMeta['follows'] ?? '—'}'),
                    _Stat(label: 'Reviews', value: '${work.sourceMeta['reviews'] ?? '—'}'),
                  ] else if (work.isWattpad) ...[
                    _Stat(label: 'Reads', value: '${work.sourceMeta['reads'] ?? work.hits ?? '—'}'),
                    _Stat(label: 'Votes', value: '${work.sourceMeta['votes'] ?? work.kudos ?? '—'}'),
                    _Stat(label: 'Comments', value: '${work.sourceMeta['comments'] ?? work.comments ?? '—'}'),
                  ] else ...[
                    _Stat(label: 'Kudos', value: work.kudos?.toString() ?? '—'),
                    _Stat(label: 'Hits', value: work.hits?.toString() ?? '—'),
                    _Stat(label: 'Bookmarks', value: work.bookmarks?.toString() ?? '—'),
                    _Stat(label: 'Comments', value: work.comments?.toString() ?? '—'),
                  ],
                  _Stat(label: 'Published', value: work.publishedAt ?? '—'),
                  _Stat(label: 'Updated', value: work.updatedAt ?? '—'),
                ],
              ),
              if (_work.folder != null) ...[
                const SizedBox(height: 14),
                Text('Folder', style: theme.textTheme.labelLarge),
                const SizedBox(height: 4),
                Text(_work.folder!, style: theme.textTheme.bodySmall),
              ],
            ],
          ),
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: scheme.outlineVariant)),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: [
              TextButton.icon(
                onPressed: _openAo3,
                icon: const Icon(Icons.open_in_new, size: 17),
                label: Text(
                  work.isFfn
                      ? 'FanFiction.Net'
                      : work.isWattpad ? 'Wattpad' : 'AO3',
                ),
              ),
              OutlinedButton.icon(
                onPressed: busy || widget.offline ? null : _addFormat,
                icon: const Icon(Icons.add, size: 17),
                label: const Text('Add format'),
              ),
              OutlinedButton.icon(
                onPressed: busy || widget.offline ? null : _updateWork,
                icon: const Icon(Icons.refresh, size: 17),
                label: const Text('Update'),
              ),
              if (canConvertHtml)
                OutlinedButton.icon(
                  onPressed: busy || widget.offline ? null : _convertEpub,
                  icon: const Icon(Icons.menu_book_outlined, size: 17),
                  label: Text(epubFile?.origin == 'converted' ? 'Rebuild EPUB' : 'Convert EPUB'),
                ),
              OutlinedButton.icon(
                onPressed: busy || widget.offline ? null : _deleteWork,
                style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
                icon: const Icon(Icons.delete_outline, size: 17),
                label: const Text('Delete work'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _fileDate(String iso) {
    final date = DateTime.tryParse(iso);
    if (date == null) return iso;
    return MaterialLocalizations.of(context).formatShortDate(date.toLocal());
  }

  Widget _buildFileRow(ThemeData theme, LibraryFile file) {
    final scheme = theme.colorScheme;
    final offline = _offline[file.format];
    final isDownloading = _downloading.containsKey(file.format);
    final isExporting = _exporting.containsKey(file.format);
    final progress = _downloading[file.format];
    final exportProgress = _exporting[file.format];
    final fileBusy = isDownloading || isExporting;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                file.format.toUpperCase(),
                style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(width: 8),
              if (file.origin == 'converted') const _Chip('converted'),
              if (offline != null) _Chip('offline', color: scheme.secondaryContainer),
              const Spacer(),
              Text(
                '${_fmtBytes(file.size)} · ${_fileDate(file.downloadedAt)}',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (const {'html', 'epub', 'pdf'}.contains(file.format))
                FilledButton.tonalIcon(
                  onPressed: () {
                    final router = GoRouter.of(context);
                    Navigator.of(context).pop();
                    router.push(
                      '/read/${_work.id}?format=${file.format}'
                      '${_work.isFfn ? '&source=ffn' : _work.isWattpad ? '&source=wattpad' : ''}',
                    );
                  },
                  icon: const Icon(Icons.menu_book, size: 17),
                  label: const Text('Read'),
                ),
              if (offline == null)
                OutlinedButton.icon(
                  onPressed: fileBusy || widget.offline ? null : () => _downloadOffline(file),
                  icon: isDownloading
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.cloud_download_outlined, size: 17),
                  label: Text(isDownloading ? 'Saving…' : 'Save offline'),
                ),
              OutlinedButton.icon(
                onPressed: fileBusy || (widget.offline && offline == null)
                    ? null
                    : () => _exportFile(file),
                icon: isExporting
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.folder_outlined, size: 17),
                label: Text(isExporting ? 'Saving…' : 'Save to folder'),
              ),
              OutlinedButton.icon(
                onPressed: _busy.contains('file:${file.format}') || widget.offline ? null : () => _deleteFile(file),
                style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
                icon: const Icon(Icons.delete_outline, size: 17),
                label: const Text('Delete'),
              ),
            ],
          ),
          if (isDownloading && progress != null) ...[
            const SizedBox(height: 6),
            LinearProgressIndicator(value: progress),
          ],
          if (isExporting && exportProgress != null) ...[
            const SizedBox(height: 6),
            LinearProgressIndicator(value: exportProgress),
          ],
        ],
      ),
    );
  }

  Widget _tagBlock(
    ThemeData theme,
    String label,
    List<String> tags, {
    bool warning = false,
    String? filterKey,
  }) {
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 4),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final tag in tags)
                InkWell(
                  onTap: filterKey == null || widget.onFilter == null
                      ? null
                      : () {
                          Navigator.of(context).pop();
                          widget.onFilter!(filterKey, tag);
                        },
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                    decoration: BoxDecoration(
                      color: warning ? scheme.errorContainer : scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      tag,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: warning ? scheme.onErrorContainer : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

final class _MoreFormatsSheet extends ConsumerStatefulWidget {
  const _MoreFormatsSheet({required this.work, required this.meta});

  final LibraryWork work;
  final ServerMeta meta;

  @override
  ConsumerState<_MoreFormatsSheet> createState() => _MoreFormatsSheetState();
}

final class _MoreFormatsSheetState extends ConsumerState<_MoreFormatsSheet> {
  bool _loading = true;
  bool _submitting = false;
  String? _error;
  int? _errorStatus;
  List<String> _formats = const [];
  Set<String> _selected = {};
  Set<String> _existing = const {};
  Map<String, String> _descriptions = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _errorStatus = null;
    });
    try {
      final source = widget.work.source;
      final details = await ref
          .read(searchRepositoryProvider)
          .fetchWork(widget.work.id, source: source);
      if (!mounted) return;
      final available = details.formats;
      final sourceMeta = widget.meta.sourceById(source);
      final base = sourceMeta != null && sourceMeta.formats.isNotEmpty
          ? sourceMeta.formats
          : (source == 'ffn' || source == 'wattpad'
              ? const ['html']
              : (widget.meta.formats.isNotEmpty
                  ? widget.meta.formats
                  : const ['html', 'epub', 'pdf', 'mobi', 'azw3']));
      final formats = base.where((format) => format == 'html' || available.contains(format)).toList();
      final existing = widget.work.files.map((file) => file.format).toSet();
      final missing = formats.where((format) => !existing.contains(format)).toList();
      setState(() {
        _formats = formats;
        _existing = existing;
        _selected = missing.toSet();
        _loading = false;
        _descriptions = {
          if (formats.contains('html'))
            'html': source == 'ffn'
                ? 'Assembled chapter-by-chapter HTML from FanFiction.Net'
                : source == 'wattpad'
                    ? 'Assembled chapter-by-chapter HTML from Wattpad (includes cover and inline images)'
                    : (available.contains('html')
                        ? 'Official AO3 HTML download'
                        : 'HTML saved from the full work page (official HTML not listed)'),
        };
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
        _error = 'Could not check formats: $error';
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
    final formats = _formats.where(_selected.contains).toList();
    try {
      final job = await ref.read(searchRepositoryProvider).submitDownload(
        workIds: [widget.work.id],
        formats: formats,
        source: widget.work.source,
        titles: {'${widget.work.id}': widget.work.title},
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
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Add or re-download formats',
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
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
            children: [
              if (_loading)
                const Padding(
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
              else if (_formats.isEmpty) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${_error ?? 'Could not load formats.'}'
                    '${_errorStatus == 401 && widget.work.source == 'ao3' ? '\n\nLog in to AO3 in Settings to access restricted works.' : ''}',
                    style: TextStyle(color: scheme.onErrorContainer),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  FilledButton(onPressed: _load, child: const Text('Retry')),
                ],
              ] else ...[
                const Text(
                  'Formats already in your library are marked. Select the formats you want to add or refresh.',
                ),
                const SizedBox(height: 8),
                for (final format in _formats)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _selected.contains(format),
                    title: Row(
                      children: [
                        Text(format.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w700)),
                        if (_existing.contains(format)) ...[
                          const SizedBox(width: 8),
                          const _Chip('In library', color: Colors.transparent),
                        ],
                      ],
                    ),
                    subtitle: Text(
                      _descriptions[format] ??
                          ({
                            'epub': 'EPUB e-book',
                            'pdf': 'PDF document',
                            'mobi': 'Kindle (legacy MOBI)',
                            'azw3': 'Kindle (AZW3)',
                          }[format] ??
                              ''),
                    ),
                    onChanged: (checked) {
                      final next = {..._selected};
                      if (checked == true) {
                        next.add(format);
                      } else {
                        next.remove(format);
                      }
                      setState(() => _selected = next);
                    },
                  ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!, style: TextStyle(color: scheme.error)),
                ],
              ],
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
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: _submitting ? null : () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _loading || _formats.isEmpty || _submitting ? null : _submit,
                icon: _submitting
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.download_rounded, size: 18),
                label: const Text('Download selected'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

final class _Chip extends StatelessWidget {
  const _Chip(this.text, {this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color ?? scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(text, style: Theme.of(context).textTheme.labelSmall),
    );
  }
}

final class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      width: 120,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(), style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 2),
          Text(value, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

String _fmtBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}
