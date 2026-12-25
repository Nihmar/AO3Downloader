/// Library result card.
library;

import 'package:flutter/material.dart';

import '../../../data/models/library_work.dart';

final class LibraryWorkCard extends StatelessWidget {
  const LibraryWorkCard({
    required this.work,
    required this.selected,
    required this.onSelectionChanged,
    required this.onOpenDetails,
    required this.onRead,
    required this.onUpdate,
    required this.onDelete,
    required this.onConvertEpub,
    required this.onFilter,
    super.key,
  });

  final LibraryWork work;
  final bool selected;
  final ValueChanged<bool> onSelectionChanged;
  final VoidCallback onOpenDetails;
  final VoidCallback? onRead;
  final VoidCallback onUpdate;
  final VoidCallback onDelete;
  final VoidCallback onConvertEpub;

  /// Filters the library by a filter key and value (tag or author).
  final void Function(String key, String value) onFilter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final item = work.work;
    final epub = work.file('epub');
    final canConvert = work.hasHtml && (!work.hasEpub || epub?.origin == 'converted');
    final tags = [
      for (final tag in item.fandoms.take(3)) (tag, 'fandom_names'),
      for (final tag in item.genres.take(2)) (tag, 'genre_names'),
      for (final tag in item.archiveWarnings.take(2)) (tag, null),
      for (final tag in item.additionalTags.take(4)) (tag, 'freeform_names'),
    ];
    final progress = work.progress;

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? scheme.primary : scheme.outlineVariant.withValues(alpha: 0.7),
          width: selected ? 1.6 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 14, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(
              value: selected,
              onChanged: (value) => onSelectionChanged(value ?? false),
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
                      TextButton(
                        onPressed: onOpenDetails,
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(0, 32),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          alignment: Alignment.centerLeft,
                        ),
                        child: Text(
                          work.title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      _Pill(
                        text: item.isFfn
                            ? 'FFN'
                            : item.isWattpad ? 'Wattpad' : 'AO3',
                        background: scheme.surfaceContainerHighest,
                      ),
                      if (item.restricted)
                        _Pill(text: 'Restricted', background: scheme.surfaceContainerHighest),
                    ],
                  ),
                  if (item.authors.isEmpty)
                    Text(
                      'by Anonymous',
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    )
                  else
                    Wrap(
                      children: [
                        for (final (index, author) in item.authors.indexed)
                          InkWell(
                            onTap: () => onFilter('creators', author),
                            borderRadius: BorderRadius.circular(6),
                            child: Padding(
                              padding: const EdgeInsets.only(top: 2, bottom: 2, right: 4),
                              child: Text(
                                '${index == 0 ? 'by ' : ''}$author'
                                '${index < item.authors.length - 1 ? ',' : ''}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (work.isFinished)
                        _Pill(text: 'Finished reading', background: scheme.primaryContainer),
                      if (item.rating != null)
                        _Pill(text: item.rating!, background: scheme.tertiaryContainer),
                      if (item.complete == true)
                        _Pill(text: 'Complete', background: scheme.primaryContainer)
                      else if (item.complete == false)
                        _Pill(text: 'WIP', background: scheme.secondaryContainer),
                      for (final file in work.files)
                        _Pill(
                          text: file.format.toUpperCase(),
                          background: scheme.surfaceContainerHighest,
                        ),
                    ],
                  ),
                  if (tags.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 5,
                      runSpacing: 5,
                      children: [
                        for (final (tag, filterKey) in tags)
                          InkWell(
                            onTap: filterKey == null ? null : () => onFilter(filterKey, tag),
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(tag, style: theme.textTheme.labelSmall),
                            ),
                          ),
                      ],
                    ),
                  ],
                  if (item.summary != null && item.summary!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      item.summary!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                  if (progress != null && !work.isFinished) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            progress.chapterTitle ?? 'Chapter ${progress.chapterIndex + 1}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                        Text(
                          '${work.overallPercent.round()}%',
                          style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: work.overallPercent / 100,
                        minHeight: 5,
                        backgroundColor: scheme.surfaceContainerHighest,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (onRead != null)
                        FilledButton.icon(
                          onPressed: onRead,
                          icon: const Icon(Icons.menu_book, size: 17),
                          label: Text(
                            work.isFinished
                                ? 'Read again'
                                : progress != null
                                ? 'Continue reading'
                                : 'Read',
                          ),
                        ),
                      FilledButton.tonalIcon(
                        onPressed: onOpenDetails,
                        icon: const Icon(Icons.info_outline, size: 17),
                        label: const Text('Details'),
                      ),
                      if (canConvert)
                        OutlinedButton.icon(
                          onPressed: onConvertEpub,
                          icon: const Icon(Icons.menu_book_outlined, size: 17),
                          label: Text(epub?.origin == 'converted' ? 'Rebuild EPUB' : 'Convert EPUB'),
                        ),
                      OutlinedButton.icon(
                        onPressed: onUpdate,
                        icon: const Icon(Icons.refresh, size: 17),
                        label: const Text('Update'),
                      ),
                      IconButton(
                        tooltip: 'Delete work',
                        onPressed: onDelete,
                        icon: Icon(Icons.delete_outline, color: scheme.error),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.background});

  final String text;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(999)),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w600),
      ),
    );
  }
}
