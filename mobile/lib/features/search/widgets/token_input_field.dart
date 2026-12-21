/// Chips + debounced AO3 autocomplete field used by the search filters.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../search_providers.dart';

final class TokenInputField extends ConsumerStatefulWidget {
  const TokenInputField({
    required this.label,
    required this.kind,
    required this.values,
    required this.onChanged,
    this.hint,
    this.suggest,
    this.source = 'ao3',
    this.maxValues,
    super.key,
  });

  final String label;
  final String kind;
  final List<String> values;
  final ValueChanged<List<String>> onChanged;
  final String? hint;
  final Future<List<String>> Function(String kind, String query)? suggest;
  final String source;
  final int? maxValues;

  @override
  ConsumerState<TokenInputField> createState() => _TokenInputFieldState();
}

final class _TokenInputFieldState extends ConsumerState<TokenInputField> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  Timer? _debounce;
  List<String> _suggestions = const [];
  bool _loading = false;
  int _requestId = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    final term = value.trim();
    if (term.isEmpty) {
      _requestId += 1;
      setState(() {
        _suggestions = const [];
        _loading = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 260), () => _fetch(term));
  }

  Future<void> _fetch(String term) async {
    final requestId = ++_requestId;
    if (mounted) setState(() => _loading = true);
    try {
      final suggest = widget.suggest;
      final results = suggest != null
          ? await suggest(widget.kind, term)
          : await ref
                .read(searchRepositoryProvider)
                .autocomplete(widget.kind, term, source: widget.source);
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _suggestions = results;
        _loading = false;
      });
    } on Object {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _suggestions = const [];
        _loading = false;
      });
    }
  }

  bool _contains(String value) {
    final lower = value.toLowerCase();
    return widget.values.any((item) => item.toLowerCase() == lower);
  }

  void _add(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return;
    final maxValues = widget.maxValues;
    if (maxValues != null && maxValues > 0 && widget.values.length >= maxValues) {
      widget.onChanged([value]);
    } else if (!_contains(value)) {
      widget.onChanged([...widget.values, value]);
    }
    _controller.clear();
    _requestId += 1;
    setState(() {
      _suggestions = const [];
      _loading = false;
    });
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final suggestions = _suggestions.where((item) => !_contains(item)).take(10).toList(growable: false);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.values.isNotEmpty) ...[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final value in widget.values)
                InputChip(
                  label: Text(value, overflow: TextOverflow.ellipsis),
                  onDeleted: () => widget.onChanged(
                    widget.values.where((item) => item != value).toList(),
                  ),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
            ],
          ),
          const SizedBox(height: 6),
        ],
        TextField(
          controller: _controller,
          focusNode: _focus,
          textInputAction: TextInputAction.done,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: widget.label,
            hintText: widget.hint ?? 'Type to search…',
            isDense: true,
            suffixIcon: _loading
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : IconButton(
                    tooltip: 'Add',
                    icon: const Icon(Icons.add_circle_outline),
                    onPressed: () => _add(_controller.text),
                  ),
          ),
          onChanged: _onChanged,
          onSubmitted: _add,
        ),
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: 4),
          Card(
            margin: EdgeInsets.zero,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 190),
              child: ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: suggestions.length,
                separatorBuilder: (context, index) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final suggestion = suggestions[index];
                  return ListTile(
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    title: Text(suggestion, style: theme.textTheme.bodyMedium),
                    onTap: () => _add(suggestion),
                  );
                },
              ),
            ),
          ),
        ],
      ],
    );
  }
}
