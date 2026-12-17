import 'package:flutter/material.dart';

import '../placeholders/feature_placeholder.dart';

final class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const FeaturePlaceholder(
      title: 'Library',
      icon: Icons.library_books,
      description: 'Your downloaded works will appear here, including cached offline data.',
      planned: [
        'Library filters and facets with pagination',
        'Work details, files, updates, deletions, EPUB conversion',
        'Offline file cache and native HTML/EPUB/PDF readers',
      ],
    );
  }
}
