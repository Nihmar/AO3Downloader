/// Background job queue: adaptive polling, controls, and lazy work details.
library;

import 'dart:async';
import 'dart:math' show max;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api_exception.dart';
import '../../data/models/queue_job.dart';
import 'jobs_monitor.dart';
import 'queue_providers.dart';

const Map<String, String> _statusLabels = {
  'queued': 'Queued',
  'running': 'Running',
  'paused': 'Paused',
  'completed': 'Completed',
  'partial': 'Completed with errors',
  'failed': 'Failed',
  'cancelled': 'Cancelled',
  'done': 'Done',
  'skipped': 'Skipped',
};

const Map<String, String> _kindLabels = {
  'download': 'Download',
  'bulk': 'Bulk download',
  'update': 'Library update',
  'convert': 'EPUB conversion',
  'compress': 'Library compression',
};

const Set<String> _finishedStatuses = {'completed', 'partial', 'failed', 'cancelled'};

final class QueueScreen extends ConsumerStatefulWidget {
  const QueueScreen({super.key});

  @override
  ConsumerState<QueueScreen> createState() => _QueueScreenState();
}

final class _QueueScreenState extends ConsumerState<QueueScreen>
    with AutomaticKeepAliveClientMixin {
  final Map<int, QueueJob> _details = {};
  final Map<int, String> _detailErrors = {};
  final Set<int> _loadingDetails = {};
  final Set<int> _expanded = {};
  final Set<String> _busyActions = {};

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(jobsMonitorProvider.notifier).start();
    });
  }

  void _showMessage(String message, {SnackBarAction? action}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message), action: action));
  }

  Future<void> _refresh() => ref.read(jobsMonitorProvider.notifier).refreshNow();

  void _onMonitorChanged(JobsMonitorState? previous, JobsMonitorState next) {
    if (!mounted) return;
    if (previous != null) {
      final oldStatuses = {for (final job in previous.jobs) job.id: job.status};
      for (final job in next.jobs) {
        final old = oldStatuses[job.id];
        final wasPending = old == 'queued' || old == 'running' || old == 'paused';
        if (wasPending && _finishedStatuses.contains(job.status)) {
          _showMessage(_finishedMessage(job));
        }
      }
    }
    final ids = next.jobs.map((job) => job.id).toSet();
    final removedDetails = _details.keys.where((id) => !ids.contains(id)).toList();
    final removedExpanded = _expanded.where((id) => !ids.contains(id)).toList();
    if (removedDetails.isNotEmpty || removedExpanded.isNotEmpty) {
      setState(() {
        for (final id in removedDetails) {
          _details.remove(id);
          _detailErrors.remove(id);
          _loadingDetails.remove(id);
        }
        for (final id in removedExpanded) {
          _expanded.remove(id);
        }
      });
    }
    for (final id in _expanded.toList()) {
      final job = next.jobs.where((item) => item.id == id).firstOrNull;
      if (job == null || job.kind == 'bulk') continue;
      final detail = _details[id];
      final hasActiveItems =
          detail?.items?.any((item) => item.status == 'running' || item.status == 'queued') ?? false;
      final needsDetail =
          detail == null ||
          detail.status != job.status ||
          (!job.isPending && detail.completed != job.completed) ||
          detail.total != job.total ||
          (job.isPending && hasActiveItems);
      if (needsDetail) unawaited(_loadDetail(id, silent: true));
    }
  }

  static const int _detailPageSize = 100;

  Future<void> _loadDetail(
    int jobId, {
    bool silent = false,
    bool loadMore = false,
  }) async {
    if (_loadingDetails.contains(jobId)) return;
    final existing = _details[jobId];
    final offset = loadMore ? (existing?.items?.length ?? 0) : 0;
    setState(() {
      _loadingDetails.add(jobId);
      if (!silent && !loadMore) _detailErrors.remove(jobId);
    });
    try {
      final detail = await ref
          .read(jobsRepositoryProvider)
          .getJob(
            jobId,
            offset: offset,
            // A refresh keeps every page the user already loaded.
            limit: loadMore
                ? _detailPageSize
                : max(_detailPageSize, existing?.items?.length ?? 0),
          );
      if (!mounted) return;
      final nextItems = loadMore && existing?.items != null
          ? [...existing!.items!, ...(detail.items ?? const <JobItem>[])]
          : detail.items;
      setState(() {
        _details[jobId] = detail.copyWithItems(
          nextItems ?? const <JobItem>[],
          itemsTotal: detail.itemsTotal ?? existing?.itemsTotal,
        );
        _detailErrors.remove(jobId);
        _loadingDetails.remove(jobId);
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _detailErrors[jobId] = error.message;
        _loadingDetails.remove(jobId);
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _detailErrors[jobId] = 'Could not load work list: $error';
        _loadingDetails.remove(jobId);
      });
    }
  }

  void _toggleExpanded(QueueJob job) {
    if (_expanded.contains(job.id)) {
      setState(() => _expanded.remove(job.id));
      return;
    }
    setState(() => _expanded.add(job.id));
    if (!_details.containsKey(job.id) || (job.isPending && !_loadingDetails.contains(job.id))) {
      unawaited(_loadDetail(job.id));
    }
  }

  Future<void> _runAction(
    String key,
    Future<void> Function() action, {
    String? successMessage,
  }) async {
    if (_busyActions.contains(key)) return;
    setState(() => _busyActions.add(key));
    try {
      await action();
      if (!mounted) return;
      if (successMessage != null) _showMessage(successMessage);
      await _refresh();
    } on ApiException catch (error) {
      if (mounted) _showMessage(error.message);
    } on Object catch (error) {
      if (mounted) _showMessage('Action failed: $error');
    } finally {
      if (mounted) setState(() => _busyActions.remove(key));
    }
  }

  Future<void> _cancelAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel all pending jobs?'),
        content: const Text(
          'Queued and paused jobs are cancelled immediately. Running jobs stop after their current work and are marked cancelled. Downloaded files and the library are not affected.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep jobs')),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Cancel all jobs'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    if (_busyActions.contains('all:cancel')) return;
    setState(() => _busyActions.add('all:cancel'));
    try {
      final cancelled = await ref.read(jobsRepositoryProvider).cancelAll();
      if (!mounted) return;
      _showMessage(
        cancelled > 0
            ? 'Cancellation requested for $cancelled job${cancelled == 1 ? '' : 's'}.'
            : 'No pending jobs to cancel.',
      );
      await _refresh();
    } on ApiException catch (error) {
      if (mounted) _showMessage(error.message);
    } on Object catch (error) {
      if (mounted) _showMessage('Action failed: $error');
    } finally {
      if (mounted) setState(() => _busyActions.remove('all:cancel'));
    }
  }

  Future<void> _clearFinished() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear finished jobs?'),
        content: const Text(
          'Remove completed, failed, and cancelled jobs from the history? Downloaded files and the library are not affected.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Clear history')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _runAction(
      'all:clear',
      () async {
        await ref.read(jobsRepositoryProvider).clearFinished();
      },
      successMessage: 'Finished jobs cleared.',
    );
  }

  bool _isBusyForJob(int jobId) {
    return _busyActions.any((key) => key.startsWith('job:$jobId:'));
  }

  String _finishedMessage(QueueJob job) {
    final label = _kindLabels[job.kind] ?? 'Job';
    final failed = job.failed;
    return switch (job.status) {
      'completed' => failed > 0
          ? '$label finished with $failed failed item${failed == 1 ? '' : 's'}.'
          : '$label finished.',
      'partial' => '$label finished with $failed failed item${failed == 1 ? '' : 's'}.',
      'failed' => '$label failed${job.error == null ? '.' : ': ${job.error}'}',
      'cancelled' => '$label was cancelled.',
      _ => '$label finished.',
    };
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen<JobsMonitorState>(jobsMonitorProvider, _onMonitorChanged);
    final monitor = ref.watch(jobsMonitorProvider);
    final jobs = monitor.jobs;
    final queuePaused = monitor.paused;
    final initialLoading = monitor.loading;
    final refreshing = monitor.refreshing;
    final fromCache = monitor.fromCache;
    final error = monitor.error;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final pendingCount = jobs.where((job) => job.isPending).length;
    final hasFinished = jobs.any((job) => _finishedStatuses.contains(job.status));
    final pausable = jobs.where((job) => job.canPause).length;
    final resumable = jobs.where((job) => job.canResume).length;
    final cancellable = jobs.where((job) => job.canCancel).length;
    final pauseAllDisabled = fromCache ||
        _busyActions.contains('all:pause') ||
        (queuePaused && pausable == 0);
    final resumeAllDisabled = fromCache ||
        _busyActions.contains('all:resume') ||
        (!queuePaused && resumable == 0);
    final movableJobs = jobs.where((job) => job.canMove).toList(growable: false);

    return RefreshIndicator(
      onRefresh: () => _refresh(),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Queue',
                    style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Background downloads and library updates. Jobs keep running on the server while you use the app.',
                    style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 14),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              FilledButton.tonalIcon(
                                onPressed: pauseAllDisabled
                                    ? null
                                    : () => _runAction(
                                        'all:pause',
                                        () async {
                                          await ref.read(jobsRepositoryProvider).pauseAll();
                                        },
                                        successMessage: 'All jobs paused.',
                                      ),
                                icon: const Icon(Icons.pause_circle_outline, size: 18),
                                label: const Text('Pause all'),
                              ),
                              OutlinedButton.icon(
                                onPressed: resumeAllDisabled
                                    ? null
                                    : () => _runAction(
                                        'all:resume',
                                        () async {
                                          await ref.read(jobsRepositoryProvider).resumeAll();
                                        },
                                        successMessage: 'All jobs resumed.',
                                      ),
                                icon: const Icon(Icons.play_circle_outline, size: 18),
                                label: const Text('Resume all'),
                              ),
                              OutlinedButton.icon(
                                onPressed: fromCache ||
                                        cancellable == 0 ||
                                        _busyActions.contains('all:cancel')
                                    ? null
                                    : _cancelAll,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: scheme.error,
                                ),
                                icon: const Icon(Icons.cancel_outlined, size: 18),
                                label: const Text('Cancel all'),
                              ),
                              OutlinedButton.icon(
                                onPressed: fromCache ||
                                        !hasFinished ||
                                        _busyActions.contains('all:clear')
                                    ? null
                                    : _clearFinished,
                                icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                                label: const Text('Clear finished'),
                              ),
                              IconButton(
                                tooltip: 'Refresh queue',
                                onPressed: refreshing ? null : () => _refresh(),
                                icon: refreshing
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Icon(Icons.refresh),
                              ),
                            ],
                          ),
                          if (jobs.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              '$pendingCount unfinished job${pendingCount == 1 ? '' : 's'} · '
                              'auto-refreshes ${jobs.any((job) => job.isPending) ? 'every 4s' : 'when idle'}',
                              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (queuePaused) ...[
                    const SizedBox(height: 10),
                    _Banner(
                      icon: Icons.pause_circle_outline,
                      background: scheme.tertiaryContainer,
                      foreground: scheme.onTertiaryContainer,
                      text: 'Queue paused. Running jobs stop after their current work and new jobs wait until you resume.',
                    ),
                  ],
                  if (fromCache) ...[
                    const SizedBox(height: 10),
                    _Banner(
                      icon: Icons.cloud_off_outlined,
                      background: scheme.surfaceContainerHighest,
                      foreground: scheme.onSurfaceVariant,
                      text: 'Showing a cached queue snapshot. Controls are disabled until the server is reachable.',
                    ),
                  ],
                  if (error != null && jobs.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _Banner(
                      icon: Icons.error_outline,
                      background: scheme.errorContainer,
                      foreground: scheme.onErrorContainer,
                      text: error,
                    ),
                  ],
                  const SizedBox(height: 10),
                ],
              ),
            ),
          ),
          if (initialLoading)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (error != null && jobs.isEmpty)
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
                          Text('Could not load the queue', style: theme.textTheme.titleMedium),
                          const SizedBox(height: 6),
                          Text(
                            error,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: () => _refresh(),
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
          else if (jobs.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.download_outlined, size: 48, color: scheme.onSurfaceVariant),
                      const SizedBox(height: 10),
                      Text('No jobs yet', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 6),
                      Text(
                        'Downloads you start from Search or the Library will appear here with live progress and per-work status.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 12),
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
                itemCount: jobs.length,
                itemBuilder: (context, index) {
                  final job = jobs[index];
                  return Padding(
                    padding: EdgeInsets.only(bottom: index == jobs.length - 1 ? 0 : 12),
                    child: _buildJobCard(theme, job, movableJobs, fromCache),
                  );
                },
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 28)),
        ],
      ),
    );
  }

  Widget _buildJobCard(ThemeData theme, QueueJob job, List<QueueJob> movableJobs, bool fromCache) {
    final scheme = theme.colorScheme;
    final kindLabel = _kindLabels[job.kind] ?? job.kind;
    final progress = _jobProgress(job);
    final detail = _details[job.id];
    final items = detail?.items;
    final isExpanded = _expanded.contains(job.id);
    final busy = _isBusyForJob(job.id) || fromCache;
    final jobMovable = movableJobs
        .where((item) => item.source == job.source)
        .toList(growable: false);
    final movableIndex = jobMovable.indexWhere((item) => item.id == job.id);
    final canMoveUp = movableIndex > 0;
    final canMoveDown = movableIndex >= 0 && movableIndex < jobMovable.length - 1;
    final showItems = job.kind != 'bulk' && ((job.total > 0) || (items?.isNotEmpty ?? false));
    final barColor = switch (job.status) {
      'failed' => scheme.error,
      'partial' || 'paused' => scheme.tertiary,
      'completed' => scheme.primary,
      _ => scheme.primary,
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2, right: 8),
                  child: Icon(_kindIcon(job.kind), color: scheme.primary, size: 20),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '$kindLabel${_jobSuffix(job)}',
                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          _SourceLabel(source: job.source),
                          _StatusBadge(status: job.status),
                          if (job.status == 'running' && job.pauseRequested && !job.cancelRequested)
                            const _StatusBadge(status: 'pausing', label: 'Pausing…'),
                          if (job.cancelRequested && job.isPending)
                            const _StatusBadge(status: 'cancelling', label: 'Cancelling…'),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Job #${job.id} · created ${_formatTime(job.createdAt)} · updated ${_formatTime(job.updatedAt)}',
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              alignment: WrapAlignment.end,
              children: [
                if (job.canMove) ...[
                  IconButton(
                    tooltip: 'Move up',
                    onPressed: busy || !canMoveUp
                        ? null
                        : () => _runAction(
                            'job:${job.id}:up',
                            () async {
                              await ref.read(jobsRepositoryProvider).moveJob(job.id, 'up');
                            },
                          ),
                    icon: const Icon(Icons.arrow_upward, size: 18),
                    visualDensity: VisualDensity.compact,
                  ),
                  IconButton(
                    tooltip: 'Move down',
                    onPressed: busy || !canMoveDown
                        ? null
                        : () => _runAction(
                            'job:${job.id}:down',
                            () async {
                              await ref.read(jobsRepositoryProvider).moveJob(job.id, 'down');
                            },
                          ),
                    icon: const Icon(Icons.arrow_downward, size: 18),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
                if (job.canResume)
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () => _runAction(
                            'job:${job.id}:resume',
                            () async {
                              await ref.read(jobsRepositoryProvider).resumeJob(job.id);
                            },
                            successMessage: 'Job resumed.',
                          ),
                    icon: const Icon(Icons.play_arrow, size: 17),
                    label: const Text('Resume'),
                  )
                else if (job.canPause)
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () => _runAction(
                            'job:${job.id}:pause',
                            () async {
                              await ref.read(jobsRepositoryProvider).pauseJob(job.id);
                            },
                            successMessage: 'Pause requested.',
                          ),
                    icon: const Icon(Icons.pause, size: 17),
                    label: const Text('Pause'),
                  ),
                if (job.canRetry)
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () => _runAction(
                            'job:${job.id}:retry',
                            () async {
                              await ref.read(jobsRepositoryProvider).retryJob(job.id);
                            },
                            successMessage: 'Unfinished works queued again.',
                          ),
                    icon: const Icon(Icons.refresh, size: 17),
                    label: Text(
                      job.status == 'cancelled'
                          ? 'Resume cancelled'
                          : 'Retry failed${job.failed > 0 ? ' (${job.failed})' : ''}',
                    ),
                  ),
                if (job.canCancel)
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () => _runAction(
                            'job:${job.id}:cancel',
                            () async {
                              await ref.read(jobsRepositoryProvider).cancelJob(job.id);
                            },
                            successMessage: 'Cancellation requested.',
                          ),
                    style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
                    icon: const Icon(Icons.close, size: 17),
                    label: const Text('Cancel'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progress.percent / 100,
                minHeight: 7,
                color: barColor,
                backgroundColor: scheme.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _jobMessage(job, progress),
              style: theme.textTheme.bodySmall?.copyWith(
                color: job.error != null ? scheme.error : scheme.onSurfaceVariant,
              ),
            ),
            if (showItems) ...[
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => _toggleExpanded(job),
                  icon: Icon(isExpanded ? Icons.expand_less : Icons.expand_more, size: 18),
                  label: Text(
                    items != null
                        ? '${items.length}${(detail?.itemsTotal ?? job.total) > items.length ? ' of ${detail?.itemsTotal ?? job.total}' : ''} work${(detail?.itemsTotal ?? job.total) == 1 ? '' : 's'}'
                        : '${job.total} work${job.total == 1 ? '' : 's'}',
                  ),
                ),
              ),
              if (isExpanded) _buildItemsArea(theme, job, detail, items),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildItemsArea(
    ThemeData theme,
    QueueJob job,
    QueueJob? detail,
    List<JobItem>? items,
  ) {
    final scheme = theme.colorScheme;
    if (items == null) {
      final loading = _loadingDetails.contains(job.id);
      final error = _detailErrors[job.id];
      if (loading) {
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
              SizedBox(width: 10),
              Text('Loading work list…'),
            ],
          ),
        );
      }
      if (error != null) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Expanded(child: Text(error, style: TextStyle(color: scheme.error))),
              TextButton(
                onPressed: () => _loadDetail(job.id),
                child: const Text('Retry'),
              ),
            ],
          ),
        );
      }
      return const SizedBox.shrink();
    }
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          'No per-work items for this job.',
          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      );
    }
    final totalItems = detail?.itemsTotal ?? items.length;
    final hasMore = items.length < totalItems;
    final height = (items.length * 82.0).clamp(0.0, 420.0);
    final loading = _loadingDetails.contains(job.id);
    return Container(
      margin: const EdgeInsets.only(top: 4),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: height,
            child: ListView.separated(
              primary: false,
              itemCount: items.length,
              separatorBuilder: (context, index) => Divider(
                height: 1,
                color: scheme.outlineVariant.withValues(alpha: 0.6),
              ),
              itemBuilder: (context, index) => _JobItemRow(
                item: items[index],
                last: index == items.length - 1,
              ),
            ),
          ),
          if (hasMore || _detailErrors[job.id] != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_detailErrors[job.id] != null)
                    Text(
                      _detailErrors[job.id]!,
                      style: TextStyle(color: scheme.error),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: loading ? null : () => _loadDetail(job.id, loadMore: true),
                      icon: loading
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.expand_more, size: 18),
                      label: Text(
                        hasMore
                            ? 'Load more (${totalItems - items.length} remaining)'
                            : 'Retry',
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

final class _JobItemRow extends StatelessWidget {
  const _JobItemRow({required this.item, required this.last});

  final JobItem item;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final title = item.title ?? (item.workId != null ? 'Work ${item.workId}' : 'Work');
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6))),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 3,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '$title${item.workId == null ? '' : ' #${item.workId}'}',
                      style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    _SourceLabel(source: item.source),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  'Requested: ${item.formats.isEmpty ? '—' : item.formats.map((format) => format.toUpperCase()).join(', ')}',
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
                if (item.message != null && item.message!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    item.message!,
                    style: theme.textTheme.labelSmall?.copyWith(color: scheme.primary),
                  ),
                ],
                if (item.filesCreated.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    children: [
                      for (final format in item.filesCreated)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            format.toUpperCase(),
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                    ],
                  ),
                ],
                if (item.error != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    item.error!,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: item.status == 'failed' ? scheme.error : scheme.tertiary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          _StatusBadge(status: item.status),
        ],
      ),
    );
  }
}

final class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status, this.label});

  final String status;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (background, foreground) = switch (status) {
      'running' => (scheme.primaryContainer, scheme.onPrimaryContainer),
      'paused' || 'partial' || 'pausing' => (scheme.tertiaryContainer, scheme.onTertiaryContainer),
      'failed' => (scheme.errorContainer, scheme.onErrorContainer),
      'completed' || 'done' => (scheme.secondaryContainer, scheme.onSecondaryContainer),
      'skipped' => (scheme.primaryContainer, scheme.onPrimaryContainer),
      'cancelling' => (scheme.errorContainer, scheme.onErrorContainer),
      _ => (scheme.surfaceContainerHighest, scheme.onSurfaceVariant),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(999)),
      child: Text(
        label ?? _statusLabels[status] ?? status,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: foreground,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

final class _Banner extends StatelessWidget {
  const _Banner({
    required this.icon,
    required this.background,
    required this.foreground,
    required this.text,
  });

  final IconData icon;
  final Color background;
  final Color foreground;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: foreground, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: foreground),
            ),
          ),
        ],
      ),
    );
  }
}

({int finished, int total, int percent}) _jobProgress(QueueJob job) {
  final total = job.total > 0 ? job.total : (job.items?.length ?? 0);
  var finished = (job.completed + job.failed).clamp(0, total == 0 ? 0 : total);
  if (_finishedStatuses.contains(job.status) && total > 0) finished = total;
  final percent = total > 0
      ? ((finished / total) * 100).round().clamp(0, 100)
      : (job.status == 'running' ? 100 : 0);
  return (finished: finished, total: total, percent: percent);
}

String _jobMessage(QueueJob job, ({int finished, int total, int percent}) progress) {
  if (job.error != null && job.error!.isNotEmpty) return job.error!;
  if (job.message != null && job.message!.isNotEmpty) return job.message!;
  if (job.kind == 'bulk') return 'Collecting search result IDs…';
  final total = progress.total;
  final suffix = job.failed > 0 ? ' · ${job.failed} failed' : '';
  return '${progress.finished} of $total work${total == 1 ? '' : 's'} finished$suffix';
}

String _jobSuffix(QueueJob job) {
  if (job.kind == 'bulk') {
    final offset = job.bulkOffset ?? 0;
    final limit = job.bulkLimit ?? 0;
    if (limit > 0) return ' (results ${offset + 1}–${offset + limit})';
  }
  final start = job.resultsStart;
  final end = job.resultsEnd;
  if (start != null && end != null) return ' (results $start–$end)';
  return '';
}

IconData _kindIcon(String kind) {
  return switch (kind) {
    'bulk' => Icons.list_alt_rounded,
    'update' => Icons.sync_rounded,
    'convert' => Icons.menu_book_rounded,
    'compress' => Icons.folder_zip_outlined,
    _ => Icons.download_rounded,
  };
}

String _formatTime(String iso) {
  final date = DateTime.tryParse(iso)?.toLocal();
  if (date == null) return iso.isEmpty ? '—' : iso;
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final hour = date.hour.toString().padLeft(2, '0');
  final minute = date.minute.toString().padLeft(2, '0');
  return '${months[date.month - 1]} ${date.day}, $hour:$minute';
}


final class _SourceLabel extends StatelessWidget {
  const _SourceLabel({required this.source});

  final String source;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final normalized = source.trim().toLowerCase();
    final label = normalized == 'ffn'
        ? 'FFN'
        : normalized == 'wattpad'
            ? 'WP'
            : normalized == 'local'
                ? 'LOCAL'
                : 'AO3';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(label, style: Theme.of(context).textTheme.labelSmall),
    );
  }
}
