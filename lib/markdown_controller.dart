import 'eink.dart';

import 'package:material_ui/material_ui.dart';

/// Paint the original source, including delimiters. Every UTF-16 offset still
/// refers to the same character for selection, IME input and passage links.
class MarkdownController extends TextEditingController {
  bool? _contrast;
  Palette? _palette;
  String? _source;
  double? _size;
  List<TextSpan> _runs = const [];

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final size = style?.fontSize ?? 15;
    final palette = display.palette;
    final contrast = display.contrast;
    if (_source != text ||
        _size != size ||
        _contrast != contrast ||
        _palette != palette) {
      _contrast = contrast;
      _palette = palette;
      _runs = _format(text, size);
      _source = text;
      _size = size;
    }
    final range = value.composing;
    if (!withComposing || !value.isComposingRangeValid || range.isCollapsed) {
      return TextSpan(style: style, children: _runs);
    }
    final result = <TextSpan>[];
    var offset = 0;
    for (final run in _runs) {
      final content = run.text!;
      final start = (range.start - offset).clamp(0, content.length);
      final end = (range.end - offset).clamp(0, content.length);
      offset += content.length;
      if (start == end) {
        result.add(run);
        continue;
      }
      if (start > 0) {
        result.add(
          TextSpan(text: content.substring(0, start), style: run.style),
        );
      }
      result.add(
        TextSpan(
          text: content.substring(start, end),
          style: run.style!.copyWith(
            decoration: TextDecoration.combine([
              ?run.style!.decoration,
              TextDecoration.underline,
            ]),
          ),
        ),
      );
      if (end < content.length) {
        result.add(TextSpan(text: content.substring(end), style: run.style));
      }
    }
    return TextSpan(style: style, children: result);
  }

  static final _lines = RegExp(r'[^\n]*\n|[^\n]+$');
  static final _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})');
  static final _heading = RegExp(r'^ {0,3}(#{1,6})(?:[ \t]+|$)');
  static final _quote = RegExp(r'^ {0,3}(?:> ?)+');
  static final _bullet = RegExp(r'^\s*(?:[-+*]|\d+[.)])\s+(?:\[[ xX]\]\s+)?');
  static final _inline = RegExp(
    r'\\.|(`+)(?:.+?)\1|!?\[[^\]\n]*\]\([^\n)]*\)|'
    r'\*\*\*(?=\S).+?(?<!\s)\*\*\*|'
    r'(\*\*|~~|(?<!\w)__)(?=\S).+?(?<!\s)\2|'
    r'(?<!\*)\*(?!\*)(?=\S)[^*]+?(?<!\s)\*|'
    r'(?<!\w)_(?=\S)[^_]+?(?<!\s)_(?!\w)',
  );
  static Color get _accent =>
      display.contrast ? Colors.black : display.palette.accentInk;
  static Color get _muted =>
      display.contrast ? Colors.black : display.palette.muted;
  static TextStyle get _code => TextStyle(
    fontFamily: 'monospace',
    backgroundColor: display.contrast
        ? const Color(0xffeeeeee)
        : display.palette.wash,
    color: display.contrast ? Colors.black : display.palette.ink,
  );

  static List<TextSpan> _format(String source, double size) {
    final runs = <TextSpan>[];
    void add(String text, TextStyle style) {
      if (display.contrast) {
        style = style.copyWith(
          color: Colors.black,
          backgroundColor: style.backgroundColor == null
              ? null
              : const Color(0xffeeeeee),
        );
      } else if (style.color == null) {
        style = style.copyWith(color: display.palette.ink);
      }
      if (text.isNotEmpty) runs.add(TextSpan(text: text, style: style));
    }

    RegExp? close;
    for (final match in _lines.allMatches(source)) {
      var line = match[0]!;
      if (close != null) {
        if (close.hasMatch(line)) close = null;
        add(line, _code);
        continue;
      }
      final fence = _fence.firstMatch(line)?[1];
      if (fence != null) {
        close = RegExp(
          '^ {0,3}${fence[0]}{${fence.length},}'
          r'\s*$',
        );
        add(line, _code);
        continue;
      }
      if (line.trimLeft().startsWith('<!--')) {
        add(line, TextStyle(color: _muted));
        continue;
      }
      var base = const TextStyle();
      final quote = _quote.firstMatch(line);
      if (quote != null) {
        base = TextStyle(color: _accent, fontStyle: FontStyle.italic);
        add(quote[0]!, base);
        line = line.substring(quote.end);
      }
      final heading = _heading.firstMatch(line);
      final prefix = heading ?? _bullet.firstMatch(line);
      if (heading != null) {
        base = base.copyWith(
          fontWeight: FontWeight.bold,
          fontSize:
              size *
              [1.65, 1.45, 1.28, 1.16, 1.08, 1.0][heading[1]!.length - 1],
        );
      }
      if (prefix != null) {
        add(
          prefix[0]!,
          base.copyWith(color: _accent, fontWeight: FontWeight.bold),
        );
        line = line.substring(prefix.end);
      }
      var cursor = 0;
      for (final token in _inline.allMatches(line)) {
        add(line.substring(cursor, token.start), base);
        final raw = token[0]!;
        final format = switch (raw[0]) {
          '\\' => base,
          '`' => base.merge(_code),
          '[' || '!' => base.copyWith(
            color: display.contrast
                ? Colors.black
                : display.palette.brightness == Brightness.dark
                ? const Color(0xFF8FCBEF)
                : const Color(0xff256791),
            decoration: TextDecoration.underline,
          ),
          '~' => base.copyWith(decoration: TextDecoration.lineThrough),
          _ when raw.startsWith('***') => base.copyWith(
            fontWeight: FontWeight.bold,
            fontStyle: FontStyle.italic,
          ),
          _ when raw.startsWith('**') || raw.startsWith('__') => base.copyWith(
            fontWeight: FontWeight.bold,
          ),
          _ => base.copyWith(fontStyle: FontStyle.italic),
        };
        add(raw, format);
        cursor = token.end;
      }
      add(line.substring(cursor), base);
    }
    return runs;
  }
}
