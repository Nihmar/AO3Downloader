/// Native reader for HTML, EPUB, and PDF library files.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/api_exception.dart';
import '../../core/preferences/app_preferences.dart';
import '../../data/models/library_work.dart';
import '../../data/models/reader_book.dart';
import '../../data/repositories/reader_repository.dart';
import '../library/library_providers.dart';
import 'reader_providers.dart';

final class ReaderScreen extends ConsumerStatefulWidget {
  const ReaderScreen({
    required this.workId,
    this.initialFormat = 'html',
    this.source = 'ao3',
    super.key,
  });

  final int workId;
  final String initialFormat;
  final String source;

  @override
  ConsumerState<ReaderScreen> createState() => _ReaderScreenState();
}

final class _ReaderScreenState extends ConsumerState<ReaderScreen> {
  final ScrollController _scroll = ScrollController();
  late String _format;
  bool _loading = true;
  String? _error;
  ReaderBook? _book;
  String? _pdfPath;
  double? _downloadProgress;
  int _chapterIndex = 0;
  bool _restoring = false;
  double _restoreTarget = 0;
  Future<void> _lastSave = Future.value();
  Timer? _saveTimer;
  Timer? _restoreTimer;
  late double _fontSize;
  late final ReaderRepository _repository;
  late final AppPreferences _preferences;
  late final LibraryRefreshNotifier _libraryRefresh;
  final Map<String, Future<String>> _imageFutures = {};
  int _pdfInitialPage = 1;

  String get _source {
    final normalized = widget.source.trim().toLowerCase();
    return normalized.isEmpty ? 'ao3' : normalized;
  }

  @override
  void initState() {
    super.initState();
    _format = const {'html', 'epub', 'pdf'}.contains(widget.initialFormat)
        ? widget.initialFormat
        : 'html';
    _preferences = ref.read(preferencesProvider);
    _fontSize = _preferences.readerFontSize;
    _repository = ref.read(readerRepositoryProvider);
    _libraryRefresh = ref.read(libraryRefreshTickProvider.notifier);
    _scroll.addListener(_onScroll);
    unawaited(_repository.flushPendingProgress());
    unawaited(_load());
  }

  @override
  void deactivate() {
    // The scroll position is already detached in dispose(), so save here.
    _saveProgressNow();
    super.deactivate();
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _restoreTimer?.cancel();
    unawaited(_lastSave.whenComplete(_libraryRefresh.bump));
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_loading || _restoring) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 700), _saveProgressNow);
  }

  double _currentPercent() {
    if (_restoring || !_scroll.hasClients) return _restoreTarget;
    final max = _scroll.position.maxScrollExtent;
    // A chapter that fits on one screen has been read completely.
    if (max <= 0) return 100;
    return ((_scroll.offset / max) * 100).clamp(0, 100);
  }

  void _saveProgressNow() {
    final book = _book;
    if (_loading || book == null || book.chapters.isEmpty) return;
    final index = _chapterIndex.clamp(0, book.chapters.length - 1);
    final title = book.chapters[index].title;
    final percent = _currentPercent();
    if (_format == 'html') {
      _lastSave = _repository.saveProgress(
        workId: widget.workId,
        chapterIndex: index,
        scrollPercent: percent,
        chapterTitle: title,
        source: _source,
      );
      unawaited(_lastSave);
    } else {
      unawaited(
        _preferences.setReaderProgress(
          widget.workId,
          _format,
          chapterIndex: index,
          scrollPercent: percent,
          chapterTitle: title,
          source: _source,
        ),
      );
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _downloadProgress = null;
    });
    try {
      if (_format == 'pdf') {
        _pdfInitialPage = (_preferences.getReaderProgress(widget.workId, 'pdf', source: _source)?.chapterIndex ?? 1)
            .clamp(1, 100000);
        final path = await _repository.ensurePdfFile(
              widget.workId,
              source: _source,
              onProgress: (progress) {
                if (mounted) setState(() => _downloadProgress = progress);
              },
            );
        if (!mounted) return;
        setState(() {
          _pdfPath = path;
          _loading = false;
        });
        return;
      }
      ReaderBook book;
      if (_format == 'epub') {
        book = await _repository.openEpubBook(
          widget.workId,
          source: _source,
          onProgress: (progress) {
            if (mounted) setState(() => _downloadProgress = progress);
          },
        );
        final local = _preferences.getReaderProgress(widget.workId, 'epub', source: _source);
        if (local != null) {
          book = book.withProgress(
            ReadingProgress(
              chapterIndex: local.chapterIndex,
              scrollPercent: local.scrollPercent,
              chapterTitle: local.chapterTitle,
              updatedAt: '',
            ),
          );
        }
      } else {
        book = await _repository.fetchHtmlBook(widget.workId, source: _source);
      }
      if (!mounted) return;
      if (book.chapters.isEmpty) {
        throw const FormatException('No readable chapters were found in this file.');
      }
      final requested = book.progress?.chapterIndex ?? 0;
      final index = requested.clamp(0, book.chapters.length - 1);
      final restore = (book.progress?.scrollPercent ?? 0).clamp(0, 100).toDouble();
      setState(() {
        _book = book;
        _chapterIndex = index;
        _loading = false;
      });
      _restoreScroll(restore);
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _loading = false;
        });
      }
    } on FormatException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _loading = false;
        });
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _error = 'Could not open this work: $error';
          _loading = false;
        });
      }
    }
  }

  void _restoreScroll(double percent, {bool saveAfter = false}) {
    _restoring = true;
    _restoreTarget = percent;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_scroll.hasClients) {
        final max = _scroll.position.maxScrollExtent;
        _scroll.jumpTo(max * (percent.clamp(0, 100) / 100));
      }
      _restoreTimer?.cancel();
      _restoreTimer = Timer(const Duration(milliseconds: 220), () {
        if (mounted) {
          _restoring = false;
          if (_scroll.hasClients) _scroll.jumpTo(_scroll.offset);
          if (saveAfter) _saveProgressNow();
        }
      });
    });
  }

  double _linePercent(int line, String markdown) {
    final total = '\n'.allMatches(markdown).length + 1;
    if (total <= 1) return 0;
    return ((line.clamp(0, total - 1) / total) * 100).clamp(0, 100).toDouble();
  }

  void _scrollToAnchorLine(int line, String markdown) {
    if (!_scroll.hasClients) return;
    final percent = _linePercent(line, markdown);
    final target = _scroll.position.maxScrollExtent * (percent / 100);
    _scroll.animateTo(
      target,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOut,
    );
  }

  void _goToChapter(int index, {int? anchorLine}) {
    final book = _book;
    if (book == null || book.chapters.isEmpty) return;
    final target = index.clamp(0, book.chapters.length - 1);
    if (target == _chapterIndex) {
      if (anchorLine != null) {
        _scrollToAnchorLine(anchorLine, book.chapters[target].markdown);
      } else if (_scroll.hasClients) {
        _scroll.animateTo(0, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
      }
      return;
    }
    _saveProgressNow();
    setState(() => _chapterIndex = target);
    final percent = anchorLine == null ? 0.0 : _linePercent(anchorLine, book.chapters[target].markdown);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _restoreScroll(percent, saveAfter: true);
  }

  /// Applies a display change without losing the reading position.
  void _changeDisplay(Future<void> Function() change) {
    final fits = _scroll.hasClients && _scroll.position.maxScrollExtent <= 0;
    final percent = fits ? 0.0 : _currentPercent();
    // Preferences update their in-memory value synchronously.
    setState(() => unawaited(change()));
    _restoreScroll(percent);
  }

  void _changeFontSize(double delta) {
    final next = (_fontSize + delta).clamp(14.0, 32.0);
    if (next == _fontSize) return;
    _changeDisplay(() {
      _fontSize = next;
      return _preferences.setReaderFontSize(next);
    });
  }

  Future<void> _openDisplay() async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          Widget choices<T>(
            String label,
            T current,
            List<(T, String)> options,
            Future<void> Function(T) save,
          ) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: Theme.of(context).textTheme.labelLarge),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final (value, name) in options)
                      ChoiceChip(
                        label: Text(name),
                        selected: current == value,
                        onSelected: (_) {
                          _changeDisplay(() => save(value));
                          setSheetState(() {});
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 14),
              ],
            );
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Text size · ${_fontSize.round()}',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Decrease text size',
                      onPressed: _fontSize <= 14
                          ? null
                          : () {
                              _changeFontSize(-2);
                              setSheetState(() {});
                            },
                      icon: const Icon(Icons.text_decrease),
                    ),
                    IconButton(
                      tooltip: 'Increase text size',
                      onPressed: _fontSize >= 32
                          ? null
                          : () {
                              _changeFontSize(2);
                              setSheetState(() {});
                            },
                      icon: const Icon(Icons.text_increase),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                choices('Page colour', _preferences.readerPalette, const [
                  ('app', 'App theme'),
                  ('sepia', 'Sepia'),
                  ('black', 'Black'),
                ], _preferences.setReaderPalette),
                choices('Font', _preferences.readerSerif, const [
                  (false, 'Sans serif'),
                  (true, 'Serif'),
                ], _preferences.setReaderSerif),
                choices('Line spacing', _preferences.readerLineHeight, const [
                  (1.4, 'Compact'),
                  (1.65, 'Normal'),
                  (1.9, 'Relaxed'),
                ], _preferences.setReaderLineHeight),
                choices('Margins', _preferences.readerMargin, const [
                  (16.0, 'Narrow'),
                  (28.0, 'Medium'),
                  (44.0, 'Wide'),
                ], _preferences.setReaderMargin),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openContents() async {
    final book = _book;
    if (book == null) return;
    final entries = book.contents.isNotEmpty
        ? book.contents
        : [
            for (var i = 0; i < book.chapters.length; i++)
              ReaderContentsEntry(title: book.chapters[i].title, chapterIndex: i, depth: 0),
          ];
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => FractionallySizedBox(
        heightFactor: 0.72,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Contents',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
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
              child: ListView.builder(
                padding: const EdgeInsets.only(bottom: 16),
                itemCount: entries.length,
                itemBuilder: (context, index) {
                  final entry = entries[index];
                  final selected = entry.chapterIndex == _chapterIndex;
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.only(left: 16.0 + entry.depth * 16, right: 16),
                    selected: selected,
                    title: Text(
                      entry.title,
                      style: TextStyle(fontWeight: selected ? FontWeight.w700 : FontWeight.w400),
                    ),
                    onTap: () {
                      Navigator.of(context).pop();
                      _goToChapter(entry.chapterIndex);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _onTapLink(String text, String? href, String title) async {
    if (href == null || href.isEmpty) return;
    if (href.startsWith('#')) {
      final target = Uri.decodeComponent(href.substring(1));
      final book = _book;
      if (book == null) return;
      for (var i = 0; i < book.chapters.length; i++) {
        final chapter = book.chapters[i];
        final line = chapter.anchors[target];
        if (line != null ||
            RegExp('id\\s*=\\s*["\']${RegExp.escape(target)}["\']').hasMatch(chapter.markdown)) {
          if (i != _chapterIndex) {
            _goToChapter(i, anchorLine: line);
          } else if (line != null) {
            _scrollToAnchorLine(line, chapter.markdown);
          }
          return;
        }
      }
      return;
    }
    if (href.startsWith('epub-link:')) {
      final index = int.tryParse(href.substring('epub-link:'.length));
      final book = _book;
      if (index == null || book == null || index < 0 || index >= book.linkChapters.length) return;
      final target = book.linkChapters[index];
      if (target != null) _goToChapter(target.chapterIndex, anchorLine: target.line);
      return;
    }
    final uri = Uri.tryParse(href);
    if (uri == null) return;
    if (uri.scheme == 'http' || uri.scheme == 'https' || uri.scheme == 'mailto') {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open this link.')),
        );
      }
    }
  }

  Future<String> _localImage(String src) {
    return _imageFutures.putIfAbsent(
      src,
      () => _repository.ensureReaderImage(widget.workId, src, source: _source),
    );
  }

  Widget _imageBuilder(BuildContext context, MarkdownImageConfig config) {
    final uri = config.uri;
    final key = uri.toString();
    final book = _book;
    final localPath = book?.pictures[key];
    if (localPath != null) {
      return Image.file(
        File(localPath),
        fit: BoxFit.contain,
        errorBuilder: _imageError,
      );
    }
    if (uri.path.endsWith('/reader/image')) {
      final src = uri.queryParameters['src'];
      if (src != null && src.isNotEmpty) {
        return FutureBuilder<String>(
          future: _localImage(src),
          builder: (context, snapshot) {
            if (snapshot.hasData) {
              return Image.file(
                File(snapshot.data!),
                fit: BoxFit.contain,
                errorBuilder: _imageError,
              );
            }
            if (snapshot.hasError) {
              return _imageError(context, snapshot.error!, snapshot.stackTrace);
            }
            return const Padding(
              padding: EdgeInsets.all(12),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            );
          },
        );
      }
    }
    if (key.startsWith('data:image/')) {
      try {
        final comma = key.indexOf(',');
        if (comma > 0) {
          final meta = key.substring(0, comma);
          final payload = key.substring(comma + 1);
          final bytes = meta.contains(';base64')
              ? base64Decode(payload)
              : utf8.encode(Uri.decodeComponent(payload));
          return Image.memory(bytes, fit: BoxFit.contain, errorBuilder: _imageError);
        }
      } on Object {
        // Fall through to a placeholder.
      }
    }
    if (uri.scheme == 'http' || uri.scheme == 'https') {
      return Image.network(
        key,
        fit: BoxFit.contain,
        errorBuilder: _imageError,
        loadingBuilder: (context, child, progress) {
          if (progress == null) return child;
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
          );
        },
      );
    }
    return _imageError(context, Object(), null);
  }

  Widget _imageError(BuildContext context, Object error, StackTrace? stackTrace) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        '[Image could not be displayed]',
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12),
      ),
    );
  }

  MarkdownStyleSheet _markdownStyle(ThemeData theme) {
    final base = MarkdownStyleSheet.fromTheme(theme).copyWith(
      p: theme.textTheme.bodyLarge?.copyWith(
        fontSize: _fontSize,
        height: _preferences.readerLineHeight,
      ),
      h1: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
      h2: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
      h3: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      h4: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      blockquote: theme.textTheme.bodyLarge?.copyWith(
        fontSize: _fontSize,
        height: _preferences.readerLineHeight,
        color: theme.colorScheme.onSurfaceVariant,
      ),
      blockquoteDecoration: BoxDecoration(
        border: Border(left: BorderSide(color: theme.colorScheme.outlineVariant, width: 3)),
      ),
      blockquotePadding: const EdgeInsets.only(left: 12, top: 4, bottom: 4),
      code: TextStyle(
        fontFamily: 'monospace',
        fontSize: _fontSize * 0.88,
        backgroundColor: theme.colorScheme.surfaceContainerHighest,
      ),
      a: TextStyle(
        color: theme.colorScheme.primary,
        decoration: TextDecoration.underline,
        decorationColor: theme.colorScheme.primary,
      ),
    );
    return base;
  }

  @override
  Widget build(BuildContext context) {
    var theme = buildReaderTheme(_preferences.readerPalette) ?? Theme.of(context);
    if (_preferences.readerSerif) {
      theme = theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: 'serif'));
    }
    final book = _book;
    final title = book?.title ?? 'Reader';
    final canPop = Navigator.of(context).canPop();
    return Theme(
      data: theme,
      child: Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (canPop) {
              Navigator.of(context).pop();
            } else {
              context.go('/library');
            }
          },
        ),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (book != null) ...[
            IconButton(
              tooltip: 'Text and display',
              onPressed: _openDisplay,
              icon: const Icon(Icons.text_format),
            ),
            IconButton(
              tooltip: 'Contents',
              onPressed: _openContents,
              icon: const Icon(Icons.list),
            ),
          ],
        ],
      ),
      body: _buildBody(theme, book),
      ),
    );
  }

  Widget _buildBody(ThemeData theme, ReaderBook? book) {
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text(
              _format == 'epub'
                  ? 'Preparing EPUB…'
                  : _format == 'pdf'
                  ? 'Preparing PDF…'
                  : 'Loading work…',
            ),
            if (_downloadProgress != null) ...[
              const SizedBox(height: 12),
              SizedBox(width: 220, child: LinearProgressIndicator(value: _downloadProgress)),
            ],
          ],
        ),
      );
    }
    if (_error != null) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Icon(Icons.menu_book_outlined, size: 42, color: theme.colorScheme.error),
                  const SizedBox(height: 10),
                  Text('Could not open this work', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _load,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('Retry'),
                      ),
                      OutlinedButton(
                        onPressed: () => context.go('/library'),
                        child: const Text('Back to library'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }
    if (_format == 'pdf') {
      final path = _pdfPath;
      if (path == null) return const SizedBox.shrink();
      return PdfViewer.file(
        path,
        initialPageNumber: _pdfInitialPage,
        params: PdfViewerParams(
          onPageChanged: (page) {
            if (page == null) return;
            unawaited(
              _preferences.setReaderProgress(
                widget.workId,
                'pdf',
                chapterIndex: page,
                scrollPercent: 0,
                chapterTitle: 'Page $page',
                source: _source,
              ),
            );
          },
        ),
      );
    }
    if (book == null || book.chapters.isEmpty) {
      return const Center(child: Text('No readable chapters.'));
    }
    final chapterIndex = _chapterIndex.clamp(0, book.chapters.length - 1);
    final chapter = book.chapters[chapterIndex];
    final showIntro = chapterIndex == 0 && book.introMarkdown.trim().isNotEmpty;
    final style = _markdownStyle(theme);
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            controller: _scroll,
            padding: EdgeInsets.fromLTRB(
              _preferences.readerMargin,
              14,
              _preferences.readerMargin,
              24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showIntro) ...[
                  Card(
                    child: ExpansionTile(
                      title: const Text('Summary & notes', style: TextStyle(fontWeight: FontWeight.w600)),
                      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        MarkdownBody(
                          data: book.introMarkdown,
                          styleSheet: style,
                          sizedImageBuilder: (config) => _imageBuilder(context, config),
                          onTapLink: _onTapLink,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                Text(
                  chapter.title,
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                MarkdownBody(
                  data: chapter.markdown,
                  selectable: true,
                  styleSheet: style,
                  sizedImageBuilder: (config) => _imageBuilder(context, config),
                  onTapLink: _onTapLink,
                ),
              ],
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              border: Border(top: BorderSide(color: theme.colorScheme.outlineVariant)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: chapterIndex <= 0 ? null : () => _goToChapter(chapterIndex - 1),
                    icon: const Icon(Icons.arrow_back, size: 18),
                    label: const Text('Previous'),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    '${chapterIndex + 1} / ${book.chapters.length}',
                    style: theme.textTheme.labelMedium,
                  ),
                ),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: chapterIndex >= book.chapters.length - 1
                        ? null
                        : () => _goToChapter(chapterIndex + 1),
                    icon: const Icon(Icons.arrow_forward, size: 18),
                    iconAlignment: IconAlignment.end,
                    label: const Text('Next'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
