import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'book_notes.dart';

enum NoteTemplate {
  blank('Blank note', '## New note\n\n'),
  cornell(
    'Cornell Notes',
    '## Cornell Notes\n\n### Cues or questions\n\n- \n\n### Main notes\n\n\n\n### Summary\n\n',
  );

  const NoteTemplate(this.label, this.markdown);
  final String label, markdown;
}

class LinkedQuote {
  const LinkedQuote(
    this.edition,
    this.source,
    this.label,
    this.text,
    this.ranges,
  );
  final String edition, source, label, text;
  // EPUB: spine, start node/offset, end node/offset. PDF: page, start, end.
  final List<List<int>> ranges;

  static String sourceKey(String path) =>
      sha256.convert(utf8.encode(path)).toString().substring(0, 16);

  factory LinkedQuote.fromNote(
    BookNotes book,
    String path,
    String label,
    BookNote note,
  ) {
    final anchor = note.anchor;
    final start = anchor['start'], end = anchor['end'];
    final ranges = <List<int>>[
      if (anchor['pages'] is List)
        for (final page in anchor['pages'])
          [page['page'], page['start'], page['end']]
      else
        [
          start['spine'],
          start['node'],
          start['offset'],
          end['node'],
          end['offset'],
        ],
    ];
    return LinkedQuote(
      book.edition,
      sourceKey(path),
      label.replaceAll(RegExp(r'[\[\]\r\n]'), ' '),
      note.quote,
      ranges,
    );
  }

  String get href =>
      'poliplay://quote/$edition/$source/${ranges.map((r) => r.join('.')).join(',')}';

  String get markdown {
    final body = const LineSplitter()
        .convert(text)
        .map((line) => '> $line')
        .join('\n');
    return '$body\n>\n> [$label]($href)';
  }

  static final _link = RegExp(
    r'^> \[([^\]\r\n]+)\]\(poliplay://quote/([^/\r\n]+)/([^/\r\n]+)/([^\r\n)]*)\)\r?$',
    multiLine: true,
  );

  static List<LinkedQuote> parse(String markdown) {
    final result = <LinkedQuote>[];
    final lines = const LineSplitter().convert(markdown);
    for (var i = 2; i < lines.length; i++) {
      if (lines[i - 1] != '>') continue;
      final m = _link.firstMatch(lines[i]);
      if (m == null) continue;
      int start = i - 2;
      while (start >= 0 && lines[start].startsWith('> ')) {
        start--;
      }
      final text = lines
          .sublist(start + 1, i - 1)
          .map((line) => line.substring(2))
          .join('\n');
      final ranges = <List<int>>[];
      for (final part in m[4]!.split(',')) {
        final fields = part.split('.');
        if (fields.length != 3 && fields.length != 5) {
          ranges.clear();
          break;
        }
        ranges.add(fields.map((s) => int.tryParse(s) ?? -1).toList());
      }
      result.add(LinkedQuote(m[2]!, m[3]!, m[1]!, text, ranges));
    }
    return result;
  }

  bool get validAnchor {
    if (text.trim().isEmpty || ranges.isEmpty) return false;
    if (ranges.any((range) => range.any((n) => n < 0))) return false;
    final first = ranges.first;
    if (first.length == 5) {
      return ranges.length == 1 &&
          (first[1] < first[3] || first[1] == first[3] && first[2] < first[4]);
    }
    var page = 0;
    for (final r in ranges) {
      if (r.length != 3 || r[0] <= page || r[1] >= r[2]) return false;
      page = r[0];
    }
    return true;
  }

  bool matches(String passage) =>
      passage.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim() ==
          text.trim() &&
      text.trim().isNotEmpty;
}

const missingEdition =
    'This book edition is unavailable. The quote is still in your notes.';
const missingPassage =
    'The saved passage no longer matches this book. The quote is still in your notes.';
