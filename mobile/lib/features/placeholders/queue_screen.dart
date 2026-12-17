import 'package:flutter/material.dart';

import 'feature_placeholder.dart';

final class QueueScreen extends StatelessWidget {
  const QueueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const FeaturePlaceholder(
      title: 'Queue',
      icon: Icons.download,
      description: 'Background jobs run on the server; this tab will control and follow them.',
      planned: [
        'Active jobs and history with adaptive polling',
        'Pause/resume all or single jobs, reorder, cancel',
        'Per-work details and local completion notifications',
      ],
    );
  }
}
