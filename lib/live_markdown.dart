import 'eink.dart';
import 'markdown_controller.dart';

import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:material_ui/material_ui.dart';

MarkdownStyleSheet markdownStyleSheet(BuildContext context) {
  final palette = display.palette;
  final theme = Theme.of(context);
  final dark = palette.brightness == Brightness.dark;
  final ink = display.contrast ? Colors.black : palette.ink;
  final linkColor = display.contrast
      ? Colors.black
      : dark
      ? const Color(0xFF8FCBEF)
      : const Color(0xFF256791);
  final codeBackground = display.contrast
      ? const Color(0xFFEEEEEE)
      : palette.wash;
  final body = (theme.textTheme.bodyMedium ?? const TextStyle(fontSize: 14))
      .copyWith(color: ink);
  final bodySize = body.fontSize ?? 14;
  TextStyle sized(TextStyle? base, double fallback) =>
      (base ?? TextStyle(fontSize: fallback)).copyWith(color: ink);

  return MarkdownStyleSheet(
    a: TextStyle(
      color: linkColor,
      decoration: display.contrast ? TextDecoration.underline : null,
    ),
    p: body,
    code: body.copyWith(
      color: ink,
      backgroundColor: codeBackground,
      fontFamily: 'monospace',
      fontSize: bodySize * 0.85,
    ),
    h1: sized(theme.textTheme.headlineSmall, 24),
    h2: sized(theme.textTheme.titleLarge, 22),
    h3: sized(theme.textTheme.titleMedium, 16),
    h4: sized(theme.textTheme.bodyLarge, 16),
    h5: sized(theme.textTheme.bodyLarge, 16),
    h6: sized(theme.textTheme.bodyLarge, 16),
    em: const TextStyle(fontStyle: FontStyle.italic),
    strong: const TextStyle(fontWeight: FontWeight.bold),
    del: const TextStyle(decoration: TextDecoration.lineThrough),
    blockquote: body,
    img: body,
    checkbox: body.copyWith(
      color: display.contrast ? Colors.black : palette.accentInk,
    ),
    listBullet: body,
    tableHead: body.copyWith(fontWeight: FontWeight.w600),
    tableBody: body,
    tableBorder: TableBorder.all(color: palette.line),
    blockquotePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    blockquoteDecoration: display.contrast
        ? const BoxDecoration(border: Border(left: BorderSide(width: 3)))
        : BoxDecoration(
            color: palette.wash,
            border: Border(
              left: BorderSide(color: palette.accentInk, width: 3),
            ),
          ),
    codeblockDecoration: display.contrast
        ? BoxDecoration(border: Border.all(color: palette.line))
        : BoxDecoration(
            color: palette.wash,
            borderRadius: BorderRadius.circular(4),
          ),
    horizontalRuleDecoration: BoxDecoration(
      border: Border(top: BorderSide(width: 1.5, color: palette.line)),
    ),
    blockSpacing: 14,
  );
}

typedef _Block = ({int start, int end, bool locked});

/// Keep source offsets so editing one block never reformats its neighbors.
List<_Block> _blocks(String source) {
  final result = <_Block>[];
  final lines = RegExp(r'[^\n]*(?:\n|$)').allMatches(source);
  int? start;
  var end = 0;
  var locked = false;
  var comment = false;
  RegExp? closing;
  void finish() {
    if (start != null) result.add((start: start!, end: end, locked: locked));
    start = null;
  }

  for (final match in lines) {
    if (match.start == source.length) break;
    final line = match[0]!.replaceFirst(RegExp(r'\r?\n$'), '');
    if (line.startsWith('<!-- poliplay ') ||
        line == '<!-- comment -->' ||
        line == '<!-- /poliplay -->') {
      finish();
      closing = null;
      locked = line.startsWith('<!-- poliplay ');
      comment = line == '<!-- comment -->';
      continue;
    } else if (closing != null) {
      if (closing.hasMatch(line)) closing = null;
    } else {
      final fence = RegExp(r'^ {0,3}(`{3,}|~{3,})').firstMatch(line)?[1];
      if (fence != null) {
        closing = RegExp(
          '^ {0,3}${fence[0]}{${fence.length},}'
          r'\s*$',
        );
      } else if (line.trim().isEmpty) {
        finish();
        if (comment) {
          result.add((start: match.start, end: match.start, locked: false));
        }
        comment = false;
        continue;
      }
    }
    comment = false;
    start ??= match.start;
    end = match.start + line.length;
  }
  finish();
  return result;
}

class LiveMarkdown extends StatefulWidget {
  const LiveMarkdown({
    super.key,
    required this.source,
    required this.onEdit,
    required this.onLink,
  });
  final String source;
  final ValueChanged<TextEditingValue> onEdit;
  final ValueChanged<String?> onLink;
  @override
  State<LiveMarkdown> createState() => _LiveMarkdownState();
}

class _LiveMarkdownState extends State<LiveMarkdown> {
  late String base = widget.source;
  late List<_Block> blocks = _blocks(base);
  final input = MarkdownController();
  final focus = FocusNode();
  int? active;
  String? draft;

  @override
  void didUpdateWidget(LiveMarkdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.source != oldWidget.source && widget.source != draft) {
      _reset(widget.source);
    }
  }

  void _reset(String source) {
    base = source;
    blocks = _blocks(base);
    active = null;
    draft = null;
  }

  @override
  void dispose() {
    input.dispose();
    focus.dispose();
    super.dispose();
  }

  void _edit(int index) {
    final old = active;
    final adding = index == blocks.length;
    final target = adding
        ? (start: base.length, end: base.length, locked: false)
        : blocks[index];
    final source = draft ?? base;
    final offset =
        target.start +
        (old != null && index > old ? source.length - base.length : 0);
    setState(() {
      _reset(source);
      if (adding) {
        blocks.add((start: offset, end: offset, locked: false));
      }
      active = blocks.indexWhere((b) => b.start == offset);
      if (active == -1) {
        active = null;
        return;
      }
      final block = blocks[active!];
      final text = base.substring(block.start, block.end);
      input.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && active != null) focus.requestFocus();
    });
  }

  void _change(String text) {
    final block = blocks[active!];
    final newline = base.contains('\r\n') ? '\r\n' : '\n';
    final prefix =
        block.start == base.length && base.trim().isNotEmpty && text.isNotEmpty
        ? base.endsWith('\n\n') || base.endsWith('\r\n\r\n')
              ? ''
              : base.endsWith('\n')
              ? newline
              : '$newline$newline'
        : '';
    final replacement = prefix + text;
    final source = base.replaceRange(block.start, block.end, replacement);
    draft = source;
    widget.onEdit(
      TextEditingValue(
        text: source,
        selection: TextSelection.collapsed(
          offset:
              block.start +
              prefix.length +
              input.selection.end.clamp(0, text.length),
        ),
      ),
    );
  }

  Widget _row(int index) {
    final adding = index == blocks.length;
    final block = adding
        ? (start: base.length, end: base.length, locked: false)
        : blocks[index];
    if (index == active) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextField(
              controller: input,
              focusNode: focus,
              maxLines: null,
              smartQuotesType: SmartQuotesType.disabled,
              smartDashesType: SmartDashesType.disabled,
              style: TextStyle(color: display.palette.ink),
              decoration: InputDecoration(
                hintText: 'Write Markdown…',
                hintStyle: TextStyle(color: display.palette.muted),
                border: InputBorder.none,
              ),
              onChanged: _change,
            ),
          ),
          IconButton(
            tooltip: 'Finish editing',
            icon: const Icon(Icons.check),
            onPressed: () => setState(() => _reset(draft ?? base)),
          ),
        ],
      );
    }
    final text = base.substring(block.start, block.end);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: block.locked ? null : () => _edit(index),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: text.isEmpty
            ? Text(
                adding ? '＋ Add paragraph' : 'Add comment…',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: display.palette.muted),
              )
            : MarkdownBody(
                data: text,
                fitContent: false,
                onTapLink: (_, href, _) => widget.onLink(href),
                imageBuilder: (_, title, alt) => Text(
                  alt ?? title ?? 'Image',
                  style: TextStyle(color: display.palette.ink),
                ),
                styleSheet: markdownStyleSheet(context),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: display,
    builder: (context, _) => ListView.builder(
      key: const PageStorageKey('note-preview'),
      padding: const EdgeInsets.all(16),
      itemCount: active != null && blocks[active!].start == base.length
          ? blocks.length
          : blocks.length + 1,
      itemBuilder: (_, index) => _row(index),
    ),
  );
}
