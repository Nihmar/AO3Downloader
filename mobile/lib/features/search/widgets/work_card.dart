/// Search result card for one AO3 work.
library;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/models/ao3_work.dart';

String _fmtInt(int? value) {
  if (value == null) return '—';
  final text = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    if (i > 0 && (text.length - i) % 3 == 0) buffer.write(',');
    buffer.write(text[i]);
  }
  return buffer.toString();
}

final class WorkCard extends StatefulWidget {
  const WorkCard({
    required this.work,
    required this.selected,
    required this.onSelectionChanged,
    required this.onDownload,
    this.onRead,
    this.onTag,
    super.key,
  });

  final Ao3Work work;
  final bool selected;
  final ValueChanged<bool> onSelectionChanged;
  final VoidCallback onDownload;

  /// Opens the downloaded copy; null when there is nothing readable.
  final VoidCallback? onRead;

  /// Searches for a tag, given its filter key and text.
  final void Function(String key, String tag)? onTag;

  @override
  State<WorkCard> createState() => _WorkCardState();
}

final class _WorkCardState extends State<WorkCard> {
  bool _expandedSummary = false;
  bool _expandedTags = false;

  Future<void> _openAo3() async {
    final uri = Uri.tryParse(widget.work.sourceHref);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the source link.')),
      );
    }
  }

  List<({String text, String? key, bool warning})> _tags() {
    final work = widget.work;
    return [
      for (final tag in work.fandoms) (text: tag, key: 'fandom_names', warning: false),
      for (final tag in work.genres) (text: tag, key: null, warning: false),
      for (final tag in work.archiveWarnings) (text: tag, key: null, warning: true),
      for (final tag in work.relationships)
        (text: tag, key: 'relationship_names', warning: false),
      for (final tag in work.characters) (text: tag, key: 'character_names', warning: false),
      for (final tag in work.additionalTags) (text: tag, key: 'freeform_names', warning: false),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final work = widget.work;
    final tags = _tags();
    const collapsedTagCount = 7;
    final visibleTags = _expandedTags ? tags : tags.take(collapsedTagCount).toList();
    final hiddenTagCount = tags.length - visibleTags.length;
    final authors = work.authors.isEmpty ? 'Anonymous' : work.authors.join(', ');
    final summary = work.summary;
    final longSummary = summary != null && summary.length > 240;

    final stats = <String>[
      if (work.wordCount != null) '${_fmtInt(work.wordCount)} words',
      if (work.chaptersCurrent != null)
        '${work.chaptersCurrent}${work.chaptersTotal == null ? '' : '/${work.chaptersTotal}'} chapters',
      if (work.sourceMeta['favorites'] is num)
        '${_fmtInt((work.sourceMeta['favorites'] as num).toInt())} favs',
      if (work.sourceMeta['follows'] is num)
        '${_fmtInt((work.sourceMeta['follows'] as num).toInt())} follows',
      if (work.sourceMeta['reviews'] is num)
        '${_fmtInt((work.sourceMeta['reviews'] as num).toInt())} reviews',
      if (work.kudos != null) '${_fmtInt(work.kudos)} kudos',
      if (work.hits != null) '${_fmtInt(work.hits)} hits',
      if (work.comments != null) '${_fmtInt(work.comments)} comments',
      if (work.bookmarks != null) '${_fmtInt(work.bookmarks)} bookmarks',
      if (work.updatedAt != null) 'Updated ${work.updatedAt}',
      if (work.language != null) work.language!,
    ];

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: widget.selected
              ? scheme.primary
              : scheme.outlineVariant.withValues(alpha: 0.7),
          width: widget.selected ? 1.6 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 14, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(
              value: widget.selected,
              onChanged: (value) => widget.onSelectionChanged(value ?? false),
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
                        work.title,
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Chip(
                        label: Text(work.source == 'ffn'
                            ? 'FFN'
                            : work.source == 'wattpad' ? 'Wattpad' : 'AO3'),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: EdgeInsets.zero,
                        labelStyle: theme.textTheme.labelSmall,
                      ),
                      if (work.restricted)
                        Chip(
                          label: const Text('Restricted'),
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: EdgeInsets.zero,
                          labelStyle: theme.textTheme.labelSmall,
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'by $authors',
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (work.libraryFormats.isNotEmpty)
                        _Pill(
                          text: 'In library',
                          color: scheme.primary,
                          textColor: scheme.onPrimary,
                        ),
                      if (work.rating != null) _Pill(text: work.rating!, color: scheme.tertiaryContainer, textColor: scheme.onTertiaryContainer),
                      if (work.complete == true)
                        _Pill(text: 'Complete', color: scheme.primaryContainer, textColor: scheme.onPrimaryContainer)
                      else if (work.complete == false)
                        _Pill(text: 'WIP', color: scheme.secondaryContainer, textColor: scheme.onSecondaryContainer),
                      for (final category in work.categories)
                        _Pill(text: category, color: scheme.surfaceContainerHighest, textColor: scheme.onSurfaceVariant),
                    ],
                  ),
                  if (visibleTags.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 5,
                      runSpacing: 5,
                      children: [
                        for (final tag in visibleTags)
                          InkWell(
                            onTap: widget.onTag == null || tag.key == null
                                ? null
                                : () => widget.onTag!(tag.key!, tag.text),
                            borderRadius: BorderRadius.circular(6),
                            child: _TagChip(text: tag.text, warning: tag.warning),
                          ),
                      ],
                    ),
                    if (tags.length > collapsedTagCount)
                      TextButton(
                        onPressed: () => setState(() => _expandedTags = !_expandedTags),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          minimumSize: const Size(0, 32),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          _expandedTags ? 'Show fewer tags' : '+$hiddenTagCount more tags',
                        ),
                      ),
                  ],
                  if (summary != null && summary.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      summary,
                      maxLines: _expandedSummary ? null : 3,
                      overflow: _expandedSummary ? TextOverflow.visible : TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    if (longSummary)
                      TextButton(
                        onPressed: () => setState(() => _expandedSummary = !_expandedSummary),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          minimumSize: const Size(0, 32),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(_expandedSummary ? 'Less' : 'More'),
                      ),
                  ],
                  if (stats.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      stats.join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (widget.onRead != null)
                        FilledButton.icon(
                          onPressed: widget.onRead,
                          icon: const Icon(Icons.menu_book, size: 17),
                          label: const Text('Read'),
                        ),
                      FilledButton.tonalIcon(
                        onPressed: widget.onDownload,
                        icon: const Icon(Icons.download_rounded, size: 18),
                        label: const Text('Download'),
                      ),
                      TextButton.icon(
                        onPressed: _openAo3,
                        icon: const Icon(Icons.open_in_new, size: 17),
                        label: Text(work.source == 'ffn'
                            ? 'FanFiction.Net'
                            : work.source == 'wattpad' ? 'Wattpad' : 'AO3'),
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
  const _Pill({required this.text, required this.color, required this.textColor});

  final String text;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(999)),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: textColor,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

final class _TagChip extends StatelessWidget {
  const _TagChip({required this.text, required this.warning});

  final String text;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: warning ? scheme.errorContainer : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: warning ? scheme.onErrorContainer : scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
