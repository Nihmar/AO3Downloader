/// Settings: server, appearance, local cache, and about.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api_exception.dart';
import '../../core/device_storage.dart';
import '../../data/cache/cache_store.dart';
import '../../data/repositories/settings_repository.dart';
import '../library/library_providers.dart';
import '../update/update_providers.dart';
import '../update/update_widgets.dart';
import 'change_server_dialog.dart';

final class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

final class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late Future<CacheSummary> _cacheSummary;
  bool _testing = false;
  AuthStatus? _auth;
  bool _authBusy = false;
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _cookieController = TextEditingController();
  RuntimeSettings? _runtime;
  bool _runtimeBusy = false;
  String? _runtimeError;
  final Map<String, TextEditingController> _runtimeControllers = {};

  @override
  void initState() {
    super.initState();
    _cacheSummary = ref.read(cacheStoreProvider).summary();
    unawaited(_loadAuth());
    unawaited(_loadRuntime());
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _cookieController.dispose();
    for (final controller in _runtimeControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _loadAuth() async {
    try {
      final auth = await ref.read(settingsRepositoryProvider).authStatus();
      if (mounted) setState(() => _auth = auth);
    } on Object {
      if (mounted) setState(() => _auth = const AuthStatus(authenticated: false));
    }
  }

  /// Returns whether [action] succeeded.
  Future<bool> _runAuth(Future<AuthStatus> Function(SettingsRepository) action) async {
    if (_authBusy) return false;
    setState(() => _authBusy = true);
    try {
      final auth = await action(ref.read(settingsRepositoryProvider));
      if (mounted) setState(() => _auth = auth);
      return true;
    } on ApiException catch (error) {
      _showMessage(error.message);
    } on Object catch (error) {
      _showMessage('AO3 account action failed: $error');
    } finally {
      if (mounted) setState(() => _authBusy = false);
    }
    return false;
  }

  Future<void> _loadRuntime() async {
    try {
      final runtime = await ref.read(settingsRepositoryProvider).fetchRuntime();
      if (!mounted) return;
      _fillRuntimeControllers(runtime);
      setState(() {
        _runtime = runtime;
        _runtimeError = null;
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _runtimeError = error.message);
    } on Object catch (error) {
      if (mounted) setState(() => _runtimeError = 'Could not load runtime settings: $error');
    }
  }

  void _fillRuntimeControllers(RuntimeSettings runtime) {
    void set(String key, String value) {
      final existing = _runtimeControllers[key];
      if (existing != null) {
        existing.text = value;
      } else {
        _runtimeControllers[key] = TextEditingController(text: value);
      }
    }

    set('min_interval', '${runtime.minInterval}');
    set('timeout', '${runtime.timeout}');
    set('retries', '${runtime.retries}');
    set('concurrency', '${runtime.concurrency}');
    set('job_workers', '${runtime.jobWorkers}');
    set('bulk_limit', '${runtime.bulkLimit}');
    set('bulk_max', '${runtime.bulkMax}');
    set('bulk_collect_max', '${runtime.bulkCollectMax}');
    set('user_agent', runtime.userAgent);
    set('ffn_min_interval', '${runtime.ffnMinInterval}');
    set('ffn_timeout', '${runtime.ffnTimeout}');
    set('ffn_retries', '${runtime.ffnRetries}');
    set('ffn_concurrency', '${runtime.ffnConcurrency}');
    set('ffn_job_workers', '${runtime.ffnJobWorkers}');
    set('wattpad_min_interval', '${runtime.wattpadMinInterval}');
    set('wattpad_timeout', '${runtime.wattpadTimeout}');
    set('wattpad_retries', '${runtime.wattpadRetries}');
    set('wattpad_concurrency', '${runtime.wattpadConcurrency}');
    set('wattpad_job_workers', '${runtime.wattpadJobWorkers}');
  }

  Future<void> _saveRuntime() async {
    if (_runtimeBusy) return;
    final updates = <String, dynamic>{};
    for (final key in const [
      'min_interval',
      'timeout',
      'ffn_min_interval',
      'ffn_timeout',
      'wattpad_min_interval',
      'wattpad_timeout',
    ]) {
      final value = double.tryParse(_runtimeControllers[key]!.text.trim());
      if (value == null) {
        _showMessage('${key.replaceAll('_', ' ')} must be a number.');
        return;
      }
      updates[key] = value;
    }
    for (final key in const [
      'retries',
      'concurrency',
      'job_workers',
      'bulk_limit',
      'bulk_max',
      'bulk_collect_max',
      'ffn_retries',
      'ffn_concurrency',
      'ffn_job_workers',
      'wattpad_retries',
      'wattpad_concurrency',
      'wattpad_job_workers',
    ]) {
      final value = int.tryParse(_runtimeControllers[key]!.text.trim());
      if (value == null) {
        _showMessage('${key.replaceAll('_', ' ')} must be a whole number.');
        return;
      }
      updates[key] = value;
    }
    final userAgent = _runtimeControllers['user_agent']!.text.trim();
    if (userAgent.isEmpty) {
      _showMessage('User-Agent cannot be empty.');
      return;
    }
    updates['user_agent'] = userAgent;
    setState(() => _runtimeBusy = true);
    try {
      await ref.read(settingsRepositoryProvider).updateRuntime(updates);
      ref.invalidate(metaProvider);
      if (mounted) {
        _showMessage('Runtime settings saved.');
        await _loadRuntime();
      }
    } on ApiException catch (error) {
      _showMessage(error.message);
    } on Object catch (error) {
      _showMessage('Could not save settings: $error');
    } finally {
      if (mounted) setState(() => _runtimeBusy = false);
    }
  }

  Future<void> _resetRuntime() async {
    if (_runtimeBusy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset runtime settings?'),
        content: const Text(
          'All values changed here go back to the defaults configured on the server.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Reset settings'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _runtimeBusy = true);
    try {
      await ref.read(settingsRepositoryProvider).resetRuntime();
      ref.invalidate(metaProvider);
      if (mounted) {
        _showMessage('Runtime settings reset to environment defaults.');
        await _loadRuntime();
      }
    } on ApiException catch (error) {
      _showMessage(error.message);
    } on Object catch (error) {
      _showMessage('Could not reset settings: $error');
    } finally {
      if (mounted) setState(() => _runtimeBusy = false);
    }
  }

  Widget _runtimeField(String key, String label, {TextInputType? keyboardType}) {
    return Expanded(
      child: TextField(
        controller: _runtimeControllers[key],
        enabled: !_runtimeBusy,
        keyboardType: keyboardType,
        decoration: InputDecoration(labelText: label, isDense: true),
      ),
    );
  }

  Widget _accountCard() {
    final auth = _auth;
    final scheme = Theme.of(context).colorScheme;
    return _SectionCard(
      icon: Icons.person_outline,
      title: 'AO3 account',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (auth?.authenticated == true) ...[
            Row(
              children: [
                Icon(Icons.verified_user_outlined, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Logged in as ${auth?.username ?? 'AO3 user'}'
                    '${(auth?.cookieCount ?? 0) > 0 ? ' · ${auth!.cookieCount} cookie(s)' : ''}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _authBusy ? null : () => _runAuth((repo) => repo.verify()),
                  icon: const Icon(Icons.verified_outlined, size: 18),
                  label: const Text('Verify session'),
                ),
                OutlinedButton.icon(
                  onPressed: _authBusy
                      ? null
                      : () => _runAuth((repo) => repo.logout()),
                  icon: Icon(Icons.logout, size: 18, color: scheme.error),
                  label: Text('Log out', style: TextStyle(color: scheme.error)),
                ),
              ],
            ),
          ] else ...[
            Text(
              'Log in for restricted works and account downloads. Passwords are sent only to your local server and never stored.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _usernameController,
              enabled: !_authBusy,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'AO3 username or email', isDense: true),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _passwordController,
              enabled: !_authBusy,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password', isDense: true),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: _authBusy
                    ? null
                    : () {
                        final username = _usernameController.text.trim();
                        final password = _passwordController.text;
                        if (username.isEmpty || password.isEmpty) {
                          _showMessage('Enter your AO3 username/email and password.');
                          return;
                        }
                        _runAuth((repo) => repo.login(username, password)).then((ok) {
                          if (ok && mounted) _passwordController.clear();
                        });
                      },
                icon: const Icon(Icons.login, size: 18),
                label: const Text('Log in'),
              ),
            ),
            const SizedBox(height: 14),
            Text('Or paste a browser Cookie header from a logged-in AO3 session:',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 6),
            TextField(
              controller: _cookieController,
              enabled: !_authBusy,
              maxLines: 2,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Cookie header', hintText: '_otwarchive_session=…', isDense: true),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _authBusy
                    ? null
                    : () {
                        final cookie = _cookieController.text.trim();
                        if (cookie.isEmpty) {
                          _showMessage('Paste a Cookie header first.');
                          return;
                        }
                        _runAuth((repo) => repo.importCookie(cookie)).then((ok) {
                          if (ok && mounted) _cookieController.clear();
                        });
                      },
                icon: const Icon(Icons.cookie_outlined, size: 18),
                label: const Text('Import cookie'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _runtimeCard() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final runtime = _runtime;
    return _SectionCard(
      icon: Icons.tune_outlined,
      title: 'Download & source runtime',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (runtime == null && _runtimeError == null)
            const LinearProgressIndicator()
          else if (_runtimeError != null)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_runtimeError!, style: TextStyle(color: scheme.error)),
                const SizedBox(height: 8),
                OutlinedButton(onPressed: _loadRuntime, child: const Text('Retry')),
              ],
            )
          else ...[
            Row(
              children: [
                _runtimeField('min_interval', 'Spacing (s)', keyboardType: const TextInputType.numberWithOptions(decimal: true)),
                const SizedBox(width: 8),
                _runtimeField('timeout', 'Timeout (s)', keyboardType: const TextInputType.numberWithOptions(decimal: true)),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final preset in const [
                  ('5', '5s recommended'),
                  ('2', '2s balanced'),
                  ('1', '1s fast'),
                ])
                  ActionChip(
                    label: Text(preset.$2),
                    onPressed: _runtimeBusy
                        ? null
                        : () => setState(() => _runtimeControllers['min_interval']!.text = preset.$1),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Lower spacing speeds up ID collection and downloads proportionally, but increases the request rate to AO3. Keep 5s unless you have a reason to change it; use 2s/1s only if AO3 is not rate-limiting you (minimum 1s).',
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                _runtimeField('retries', 'Retries', keyboardType: TextInputType.number),
                const SizedBox(width: 8),
                _runtimeField('concurrency', 'Works per job', keyboardType: TextInputType.number),
                const SizedBox(width: 8),
                _runtimeField('job_workers', 'Job workers', keyboardType: TextInputType.number),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                _runtimeField('bulk_limit', 'Bulk default', keyboardType: TextInputType.number),
                const SizedBox(width: 8),
                _runtimeField('bulk_max', 'Chunk size', keyboardType: TextInputType.number),
                const SizedBox(width: 8),
                _runtimeField('bulk_collect_max', 'Collect max', keyboardType: TextInputType.number),
              ],
            ),
            const SizedBox(height: 14),
            Text('FanFiction.Net', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Row(
              children: [
                _runtimeField('ffn_min_interval', 'FFN spacing (s)', keyboardType: const TextInputType.numberWithOptions(decimal: true)),
                const SizedBox(width: 8),
                _runtimeField('ffn_timeout', 'FFN timeout (s)', keyboardType: const TextInputType.numberWithOptions(decimal: true)),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final preset in const [
                  ('5', 'FFN 5s recommended'),
                  ('2', 'FFN 2s balanced'),
                  ('1', 'FFN 1s fast'),
                ])
                  ActionChip(
                    label: Text(preset.$2),
                    onPressed: _runtimeBusy
                        ? null
                        : () => setState(() => _runtimeControllers['ffn_min_interval']!.text = preset.$1),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                _runtimeField('ffn_retries', 'FFN retries', keyboardType: TextInputType.number),
                const SizedBox(width: 8),
                _runtimeField('ffn_concurrency', 'FFN works/job', keyboardType: TextInputType.number),
                const SizedBox(width: 8),
                _runtimeField('ffn_job_workers', 'FFN workers', keyboardType: TextInputType.number),
              ],
            ),
            const SizedBox(height: 14),
            Text('Wattpad', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Row(
              children: [
                _runtimeField('wattpad_min_interval', 'Wattpad spacing (s)', keyboardType: const TextInputType.numberWithOptions(decimal: true)),
                const SizedBox(width: 8),
                _runtimeField('wattpad_timeout', 'Wattpad timeout (s)', keyboardType: const TextInputType.numberWithOptions(decimal: true)),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final preset in const [
                  ('5', 'Wattpad 5s recommended'),
                  ('2', 'Wattpad 2s balanced'),
                  ('1', 'Wattpad 1s fast'),
                ])
                  ActionChip(
                    label: Text(preset.$2),
                    onPressed: _runtimeBusy
                        ? null
                        : () => setState(() => _runtimeControllers['wattpad_min_interval']!.text = preset.$1),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                _runtimeField('wattpad_retries', 'Wattpad retries', keyboardType: TextInputType.number),
                const SizedBox(width: 8),
                _runtimeField('wattpad_concurrency', 'Wattpad works/job', keyboardType: TextInputType.number),
                const SizedBox(width: 8),
                _runtimeField('wattpad_job_workers', 'Wattpad workers', keyboardType: TextInputType.number),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _runtimeControllers['user_agent'],
              enabled: !_runtimeBusy,
              decoration: const InputDecoration(labelText: 'User-Agent (shared by all sources)', isDense: true),
            ),
            const SizedBox(height: 8),
            Text(
              'Applied immediately to server requests and jobs. Each source has its own limiter and worker pool. Listen address, port, data directory, and FFN_ENABLED/WATTPAD_ENABLED remain environment-only.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: _runtimeBusy ? null : _saveRuntime,
                  icon: _runtimeBusy
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.save_outlined, size: 18),
                  label: const Text('Save runtime settings'),
                ),
                OutlinedButton.icon(
                  onPressed: _runtimeBusy ? null : _resetRuntime,
                  icon: const Icon(Icons.restore, size: 18),
                  label: const Text('Reset to env defaults'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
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

  Future<void> _chooseDownloadFolder() async {
    try {
      final picked = await ref.read(downloadFolderProvider.notifier).pickFolder();
      if (picked != null && mounted) {
        _showMessage('Download folder set to "${picked.name}".');
      }
    } on DeviceStorageException catch (error) {
      _showMessage(error.message);
    } on Object catch (error) {
      _showMessage('Could not choose a folder: $error');
    }
  }

  Future<void> _clearDownloadFolder() async {
    try {
      await ref.read(downloadFolderProvider.notifier).clear();
      if (mounted) _showMessage('Download folder removed.');
    } on Object catch (error) {
      _showMessage('Could not remove the download folder: $error');
    }
  }

  Future<void> _clearCache() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear local cache?'),
        content: const Text(
          'Remove cached server responses, work metadata, and downloaded offline '
          'files stored on this device. Unsent reading progress is kept.',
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
    await ref.read(notificationServiceProvider).clearSnapshots();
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
    final downloadFolder = ref.watch(downloadFolderProvider);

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
                    _TinyChip(label: 'AO3 ${value.jobWorkers} workers · c${value.concurrency}'),
                    _TinyChip(label: 'bulk ${value.bulkLimit} / ${value.bulkMax}'),
                    if (value.sourceById('ffn') != null)
                      _TinyChip(
                        label: value.ffnEnabled
                            ? "FFN ${value.sourceById('ffn')!.jobWorkers} workers · c${value.sourceById('ffn')!.concurrency}"
                            : 'FFN disabled',
                      ),
                    if (value.sourceById('wattpad') != null)
                      _TinyChip(
                        label: value.wattpadEnabled
                            ? "Wattpad ${value.sourceById('wattpad')!.jobWorkers} workers · c${value.sourceById('wattpad')!.concurrency}"
                            : 'Wattpad disabled',
                      ),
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
                  OutlinedButton.icon(
                    onPressed: () async {
                      await ref.read(notificationServiceProvider).requestPermission();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Notification permission requested.')),
                        );
                      }
                    },
                    icon: const Icon(Icons.notifications_active_outlined),
                    label: const Text('Enable notifications'),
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
        _accountCard(),
        const SizedBox(height: 14),
        _runtimeCard(),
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
          icon: Icons.folder_outlined,
          title: 'Download folder',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (downloadFolder == null)
                Text(
                  'No folder selected. Choose a folder on this device (for example a folder inside Downloads) '
                  'to save library books where other apps and your file manager can find them.',
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                )
              else
                Row(
                  children: [
                    Icon(Icons.folder, color: scheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            downloadFolder.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            'Books saved with "Save to folder" go into this folder.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: _chooseDownloadFolder,
                    icon: const Icon(Icons.folder_open, size: 18),
                    label: Text(downloadFolder == null ? 'Choose folder' : 'Change folder'),
                  ),
                  if (downloadFolder != null)
                    OutlinedButton.icon(
                      onPressed: _clearDownloadFolder,
                      icon: const Icon(Icons.folder_off_outlined, size: 18),
                      label: const Text('Remove'),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Files exported to this folder are managed by Android outside the app cache; '
                'clearing the local cache or uninstalling the app does not delete them. '
                'Tap "Save to folder" on a file in the Library details sheet to download it there. '
                'The app keeps its own offline copy when you use "Save offline".',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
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
                    'Offline files, cached reader documents, and saved server responses stay in app storage. '
                    'Folder exports are not part of this cache.',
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
            children: [
              _InfoRow(
                label: 'Android client',
                value: ref.watch(appVersionProvider).value ?? 'Unknown',
              ),
              const UpdateSettings(),
              const SizedBox(height: 12),
              const Text(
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
