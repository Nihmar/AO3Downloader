/// Settings: server, appearance, local cache, and about.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api_exception.dart';
import '../../data/cache/cache_store.dart';
import '../library/library_providers.dart';
import 'change_server_dialog.dart';

final class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

final class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late Future<CacheSummary> _cacheSummary;
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    _cacheSummary = ref.read(cacheStoreProvider).summary();
  }

  void _reloadCacheSummary() {
    setState(() {
      _cacheSummary = ref.read(cacheStoreProvider).summary();
    });
  }

  Future<void> _testConnection() async {
    final url = ref.read(serverUrlProvider);
    if (url == null || _testing) return;
    setState(() => _testing = true);
    try {
      final meta = await ref.read(serverProbeProvider)(url);
      await ref.read(cacheStoreProvider).putResponse(metaCacheKey(url), meta.raw);
      ref.invalidate(metaProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Connected to AO3 Downloader ${meta.version.isEmpty ? '' : 'v${meta.version}'}')),
        );
      }
    } on ApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Connection failed: $error')));
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _clearCache() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear local cache?'),
        content: const Text(
          'Remove cached server responses, work metadata, pending reading progress, '
          'and downloaded offline files stored on this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Clear cache'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(cacheStoreProvider).clear();
    await ref.read(fileCacheProvider).clear();
    if (mounted) {
      _reloadCacheSummary();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Local cache cleared.')),
      );
    }
  }

  Future<void> _forgetServer() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Forget server?'),
        content: const Text(
          'You will return to the setup screen. Cached data stays on this device until cleared.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Forget'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(serverUrlProvider.notifier).clear();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final serverUrl = ref.watch(serverUrlProvider) ?? '';
    final meta = ref.watch(metaProvider);
    final themeMode = ref.watch(themeModeProvider);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
      children: [
        Text('Settings', style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(
          'Server connection, appearance, local cache, and app details.',
          style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        _SectionCard(
          icon: Icons.dns_outlined,
          title: 'Server',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(
                serverUrl,
                style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              switch (meta) {
                AsyncLoading() => const LinearProgressIndicator(),
                AsyncError(:final error) => Text(
                  error is ApiException ? error.message : 'Could not reach the server.',
                  style: TextStyle(color: scheme.error),
                ),
                AsyncData(:final value) => Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Chip(
                      avatar: Icon(
                        Icons.cloud_done_outlined,
                        size: 18,
                        color: scheme.primary,
                      ),
                      label: Text(
                        value.version.isEmpty ? 'Connected' : 'AO3 Downloader v${value.version}',
                      ),
                    ),
                    if (value.fromCache) const Chip(label: Text('Cached metadata')),
                    Text(
                      '${value.host}:${value.port}',
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              },
              if (meta case AsyncData(:final value)) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final format in value.formats)
                      _TinyChip(label: format.toUpperCase()),
                    _TinyChip(label: '${value.jobWorkers} workers'),
                    _TinyChip(label: 'concurrency ${value.concurrency}'),
                    _TinyChip(label: 'bulk ${value.bulkLimit} / ${value.bulkMax}'),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _testing ? null : _testConnection,
                    icon: _testing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.wifi_tethering),
                    label: const Text('Test connection'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => showChangeServerDialog(context, ref),
                    icon: const Icon(Icons.swap_horiz),
                    label: const Text('Change server'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _forgetServer,
                  icon: Icon(Icons.logout, color: scheme.error),
                  label: Text('Forget server', style: TextStyle(color: scheme.error)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _SectionCard(
          icon: Icons.palette_outlined,
          title: 'Appearance',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final option in const [
                (ThemeMode.system, 'System', Icons.brightness_auto_outlined),
                (ThemeMode.light, 'Light', Icons.light_mode_outlined),
                (ThemeMode.dark, 'Dark', Icons.dark_mode_outlined),
              ])
                ChoiceChip(
                  avatar: Icon(option.$3, size: 18),
                  label: Text(option.$2),
                  selected: themeMode == option.$1,
                  onSelected: (_) => ref.read(themeModeProvider.notifier).setMode(option.$1),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _SectionCard(
          icon: Icons.storage_outlined,
          title: 'Local cache',
          child: FutureBuilder<CacheSummary>(
            future: _cacheSummary,
            builder: (context, snapshot) {
              final summary = snapshot.data;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (snapshot.connectionState == ConnectionState.waiting && summary == null)
                    const LinearProgressIndicator()
                  else if (snapshot.hasError)
                    Text('Could not read cache: ${snapshot.error}', style: TextStyle(color: scheme.error))
                  else if (summary != null) ...[
                    _InfoRow(label: 'Cached responses', value: '${summary.responseEntries}'),
                    _InfoRow(label: 'Cached works', value: '${summary.cachedWorks}'),
                    _InfoRow(label: 'Offline files', value: '${summary.offlineFiles}'),
                    _InfoRow(label: 'Pending progress', value: '${summary.pendingProgress}'),
                  ],
                  const SizedBox(height: 10),
                  Text(
                    'Offline file caching and cached reader documents will build on this database.',
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _reloadCacheSummary,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Refresh'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _clearCache,
                        icon: Icon(Icons.delete_outline, color: scheme.error),
                        label: Text('Clear cache', style: TextStyle(color: scheme.error)),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 14),
        _SectionCard(
          icon: Icons.info_outline,
          title: 'About',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              _InfoRow(label: 'Android client', value: '0.1.0'),
              SizedBox(height: 8),
              Text(
                'Local-first Android client for the AO3 Downloader Python server. '
                'All AO3 requests, downloads, and account sessions stay on the server.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

final class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.icon, required this.title, required this.child});

  final IconData icon;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: theme.colorScheme.primary),
                const SizedBox(width: 10),
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 14),
            child,
          ],
        ),
      ),
    );
  }
}

final class _TinyChip extends StatelessWidget {
  const _TinyChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(label, style: Theme.of(context).textTheme.labelSmall),
    );
  }
}

final class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
          Text(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
