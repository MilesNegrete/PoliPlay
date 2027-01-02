import 'eink.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class BookSearchMatch {
  const BookSearchMatch({
    required this.location,
    required this.excerpt,
    required this.matchStart,
    required this.matchEnd,
  });

  final String location;
  final String excerpt;
  final int matchStart;
  final int matchEnd;
}

BookSearchMatch pdfSearchMatch({
  required int pageNumber,
  required String contextText,
  required int contextStart,
  required int matchStart,
  required int matchEnd,
  required int pageTextLength,
}) {
  final clean = contextText.replaceAll(RegExp(r'[\r\n\t]'), ' ');
  final prefix = contextStart > 0 ? '…' : '';
  final suffix = contextStart + clean.length < pageTextLength ? '…' : '';
  final start = (matchStart - contextStart).clamp(0, clean.length);
  final end = (matchEnd - contextStart).clamp(start, clean.length);
  return BookSearchMatch(
    location: 'Page $pageNumber',
    excerpt: '$prefix$clean$suffix',
    matchStart: start + prefix.length,
    matchEnd: end + prefix.length,
  );
}

class BookSearchBar extends StatefulWidget {
  const BookSearchBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.matches,
    required this.currentIndex,
    required this.searching,
    required this.truncated,
    required this.onQueryChanged,
    required this.onSubmitted,
    required this.onPrevious,
    required this.onNext,
    required this.onSelect,
    required this.onClose,
    this.background,
    this.foreground,
    this.muted,
    this.border,
    this.highlight,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final List<BookSearchMatch> matches;
  final int? currentIndex;
  final bool searching;
  final bool truncated;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final ValueChanged<int> onSelect;
  final VoidCallback onClose;
  final Color? background;
  final Color? foreground;
  final Color? muted;
  final Color? border;
  final Color? highlight;

  @override
  State<BookSearchBar> createState() => _BookSearchBarState();
}

class _BookSearchBarState extends State<BookSearchBar> {
  bool _showList = false;

  @override
  void didUpdateWidget(BookSearchBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.matches.isEmpty && _showList) {
      _showList = false;
    }
  }

  String _statusLabel() {
    final query = widget.controller.text.trim();
    if (query.isEmpty) return '';
    final count = widget.matches.length;
    if (widget.searching) {
      return count == 0 ? '…' : '$count…';
    }
    if (count == 0) return 'No matches';
    final current = (widget.currentIndex ?? 0) + 1;
    final total = widget.truncated ? '$count+' : '$count';
    return '$current / $total';
  }

  void _handleSubmit(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return;
    widget.onSubmitted(trimmed);
  }

  Widget _excerptText(
    BookSearchMatch match,
    Color foreground,
    Color highlightColor,
  ) {
    final text = match.excerpt;
    final start = match.matchStart.clamp(0, text.length);
    final end = match.matchEnd.clamp(start, text.length);
    final base = TextStyle(color: foreground, fontSize: 13, height: 1.35);
    return Text.rich(
      TextSpan(
        style: base,
        children: [
          if (start > 0) TextSpan(text: text.substring(0, start)),
          if (end > start)
            TextSpan(
              text: text.substring(start, end),
              style: base.copyWith(
                fontWeight: FontWeight.w700,
                backgroundColor: highlightColor,
              ),
            ),
          if (end < text.length) TextSpan(text: text.substring(end)),
        ],
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = display.palette;
    final bg = widget.background ?? palette.card;
    final fg = widget.foreground ?? palette.ink;
    final muted = widget.muted ?? palette.muted;
    final border = widget.border ?? palette.line;
    final highlight =
        widget.highlight ??
        (display.contrast
            ? const Color(0x30000000)
            : palette.brightness == Brightness.dark
            ? palette.wash
            : palette.accent.withAlpha(110));
    final hasMatches = widget.matches.isNotEmpty;
    final status = _statusLabel();

    return Focus(
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent) {
          if (event.logicalKey == LogicalKeyboardKey.escape) {
            widget.onClose();
            return KeyEventResult.handled;
          }
          if ((event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.numpadEnter) &&
              HardwareKeyboard.instance.isShiftPressed &&
              hasMatches) {
            widget.onPrevious();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: Material(
        color: bg,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: widget.controller,
                      focusNode: widget.focusNode,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      style: TextStyle(color: fg, fontSize: 14),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: 'Find in book',
                        hintStyle: TextStyle(color: muted, fontSize: 14),
                        prefixIcon: Icon(Icons.search, size: 18, color: muted),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        suffixIcon: widget.controller.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Clear search',
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 28,
                                  minHeight: 28,
                                ),
                                icon: Icon(Icons.clear, size: 16, color: muted),
                                onPressed: () {
                                  widget.controller.clear();
                                  setState(() => _showList = false);
                                  widget.onQueryChanged('');
                                  widget.focusNode.requestFocus();
                                },
                              ),
                        suffixIconConstraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                      ),
                      onChanged: (value) {
                        setState(() {});
                        widget.onQueryChanged(value);
                      },
                      onSubmitted: _handleSubmit,
                    ),
                  ),
                  if (status.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        status,
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ),
                  IconButton(
                    tooltip: 'Previous match',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                    color: fg,
                    disabledColor: muted.withAlpha(110),
                    onPressed: hasMatches ? widget.onPrevious : null,
                    icon: const Icon(Icons.keyboard_arrow_up, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Next match',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                    color: fg,
                    disabledColor: muted.withAlpha(110),
                    onPressed: hasMatches ? widget.onNext : null,
                    icon: const Icon(Icons.keyboard_arrow_down, size: 20),
                  ),
                  IconButton(
                    tooltip: _showList ? 'Hide matches' : 'Show matches',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                    color: fg,
                    disabledColor: muted.withAlpha(110),
                    onPressed: hasMatches
                        ? () => setState(() => _showList = !_showList)
                        : null,
                    icon: Icon(
                      _showList ? Icons.unfold_less : Icons.list,
                      size: 20,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close find',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                    color: fg,
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
            ),
            if (_showList && hasMatches)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: (MediaQuery.sizeOf(context).height * 0.35).clamp(
                    120.0,
                    260.0,
                  ),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: border)),
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: widget.matches.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: border),
                    itemBuilder: (_, index) {
                      final match = widget.matches[index];
                      final selected = index == widget.currentIndex;
                      return InkWell(
                        onTap: () {
                          setState(() => _showList = false);
                          widget.onSelect(index);
                        },
                        child: Container(
                          color: selected ? highlight : null,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                match.location,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: muted,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 3),
                              _excerptText(match, fg, highlight),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
