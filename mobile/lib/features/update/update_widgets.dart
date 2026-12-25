/// Update banner above the tabs and update controls for Settings.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/providers.dart';
import '../../core/app_update.dart';
import 'update_providers.dart';

String _downloadLabel(AppUpdateState state) {
  final progress = state.progress;
  return progress == null
      ? 'Downloading update…'
      : 'Downloading update… ${(progress * 100).floor()}%';
}

final class UpdateBanner extends ConsumerWidget {
  const UpdateBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appUpdateProvider);
    final update = state.available;
    if (update == null || state.postponed) return const SizedBox.shrink();
    final notifier = ref.read(appUpdateProvider.notifier);
    return MaterialBanner(
      leading: Icon(Icons.system_update, color: Theme.of(context).colorScheme.primary),
      content: state.downloading
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_downloadLabel(state)),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: state.progress),
              ],
            )
          : Text(state.message ?? 'Version ${update.version} of the app is available.'),
      actions: state.downloading
          ? [TextButton(onPressed: notifier.cancelDownload, child: const Text('Cancel'))]
          : [
              TextButton(onPressed: notifier.postpone, child: const Text('Later')),
              TextButton(
                onPressed: state.checking ? null : notifier.install,
                child: Text(state.message == null ? 'Update' : 'Try again'),
              ),
            ],
    );
  }
}

final class UpdateSettings extends ConsumerStatefulWidget {
  const UpdateSettings({super.key});

  @override
  ConsumerState<UpdateSettings> createState() => _UpdateSettingsState();
}

final class _UpdateSettingsState extends ConsumerState<UpdateSettings> {
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appUpdateProvider);
    final notifier = ref.read(appUpdateProvider.notifier);
    final preferences = ref.watch(preferencesProvider);
    final update = state.available;
    final status =
        state.message ?? (update == null ? null : 'Version ${update.version} is available.');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Check for updates automatically'),
          subtitle: const Text('Asks GitHub for new app versions. Nothing is installed without you.'),
          value: preferences.autoUpdateCheck,
          onChanged: (value) async {
            await preferences.setAutoUpdateCheck(value);
            if (mounted) setState(() {});
          },
        ),
        if (state.downloading) ...[
          Text(_downloadLabel(state)),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: state.progress),
        ] else if (status != null)
          Text(status),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (state.downloading)
              OutlinedButton(onPressed: notifier.cancelDownload, child: const Text('Cancel'))
            else ...[
              if (update != null)
                FilledButton.icon(
                  onPressed: state.checking ? null : notifier.install,
                  icon: const Icon(Icons.system_update),
                  label: Text('Update to ${update.version}'),
                ),
              OutlinedButton.icon(
                onPressed: state.checking ? null : notifier.check,
                icon: const Icon(Icons.refresh),
                label: Text(state.checking ? 'Checking…' : 'Check for updates'),
              ),
            ],
            TextButton(
              onPressed: () => launchUrl(appReleasesPage, mode: LaunchMode.externalApplication),
              child: const Text('Release page'),
            ),
          ],
        ),
      ],
    );
  }
}
