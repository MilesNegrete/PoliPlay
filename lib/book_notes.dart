import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

typedef Anchor = Map<String, dynamic>;

class BookNote {
  BookNote(this.anchor, this.quote, [this.comment = '']);
  final Anchor anchor;
  final String quote, comment;
  String get id => sha256.convert(utf8.encode(jsonEncode(anchor))).toString();

  String block(String value, {String? linkedPassage}) {
    final lines = const LineSplitter()
        .convert(quote)
        .map((s) => '> $s')
        .join('\n');
    return '<!-- poliplay ${jsonEncode(anchor)} -->\n${linkedPassage ?? lines}\n\n<!-- comment -->\n$value\n<!-- /poliplay -->';
  }
}

class NotesConflict implements Exception {
  @override
  String toString() =>
      'Notes changed outside the reader. Nothing was overwritten. Reload and try again.';
}

class BookNotes {
  BookNotes(this.directory, this.edition, this.title);
  final Directory directory;
  final String edition, title;
  File get file => File('${directory.path}/$edition.md');
  String? _snapshot;
  String get markdown => _snapshot ?? '# $title\n\n';
  final _blocks = <String, RegExpMatch>{};
  final notes = <BookNote>[];
  String? warning;
  bool _invalid = false;

  static Future<Directory> notesDirectory() async {
    final root = await getApplicationDocumentsDirectory();
    return Directory('${root.path}/PoliPlay/Notes').create(recursive: true);
  }

  static Future<BookNotes> open(
    String identity,
    String title, {
    String prefix = '',
  }) async {
    final hash = sha256.convert(utf8.encode(identity)).toString();
    final store = BookNotes(
      await notesDirectory(),
      prefix.isEmpty ? hash : '$prefix$hash',
      title,
    );
    await store.reload();
    return store;
  }

  static final _pattern = RegExp(
    r'^(<!-- poliplay (.+?) -->\r?\n((?:> [^\r\n]*\r?\n)+)(?:>\r?\n> \[[^\r\n]*\]\(poliplay://quote/[^\r\n]*\)\r?\n)?\r?\n<!-- comment -->\r?\n)([\s\S]*?)\r?\n<!-- /poliplay -->(?=\r?$)',
    multiLine: true,
  );

  Future<String?> _read() async {
    try {
      return await file.readAsString();
    } on PathNotFoundException {
      return null;
    }
  }

  Future<void> reload() async {
    _parse(await _read());
  }

  void _parse(String? contents) {
    _snapshot = contents;
    final source = _snapshot ?? '';
    notes.clear();
    _blocks.clear();
    warning = null;
    for (final m in _pattern.allMatches(source)) {
      try {
        final anchor = jsonDecode(m[2]!) as Anchor;
        final quote = const LineSplitter()
            .convert(m[3]!)
            .map((s) => s.substring(2))
            .join('\n');
        final note = BookNote(anchor, quote, m[4]!);
        if (_blocks.containsKey(note.id)) continue;
        notes.add(note);
        _blocks[note.id] = m;
      } catch (_) {
        /* Keep unrecognized Markdown intact. */
      }
    }
    _invalid =
        '<!-- poliplay '.allMatches(source).length != notes.length ||
        '<!-- /poliplay -->'.allMatches(source).length != notes.length;
    if (_invalid) {
      warning = 'Invalid or duplicate note markers. Repair the Markdown file before editing.';
      return;
    }
    try {
      _index();
    } catch (_) {
      warning = 'SQLite index unavailable. Reading directly from Markdown.';
    }
  }

  void _index() {
    final db = sqlite3.open('${directory.path}/notes.sqlite');
    try {
      db.execute(
        'CREATE TABLE IF NOT EXISTS notes (edition TEXT, id TEXT, anchor TEXT, quote TEXT, comment TEXT, PRIMARY KEY(edition,id))',
      );
      db.execute('BEGIN IMMEDIATE');
      db.execute('DELETE FROM notes WHERE edition=?', [edition]);
      for (final n in notes) {
        db.execute('INSERT INTO notes VALUES (?,?,?,?,?)', [
          edition,
          n.id,
          jsonEncode(n.anchor),
          n.quote,
          n.comment,
        ]);
      }
      db.execute('COMMIT');
    } finally {
      db.close();
    }
  }

  Future<void> save(
    BookNote note,
    String? comment, {
    String? linkedPassage,
  }) async {
    if (_invalid) throw FormatException(warning!);
    if (comment?.contains('<!-- /poliplay -->') == true ||
        comment?.contains('<!-- poliplay ') == true) {
      throw const FormatException(
        'Reserved note markers cannot be used in comments.',
      );
    }
    final original = _snapshot;
    final block = _blocks[note.id];
    var source = original ?? '# $title\n';
    if (block == null) {
      if (comment == null) return;
      source =
          '$source\n\n${note.block(comment, linkedPassage: linkedPassage)}\n';
    } else if (comment == null) {
      source = source.replaceRange(block.start, block.end, '');
    } else {
      final offset = block.start + block[1]!.length;
      source = source.replaceRange(offset, offset + block[4]!.length, comment);
    }
    await saveMarkdown(source);
  }

  Future<void> saveMarkdown(String source) async {
    final original = _snapshot;
    final tmp = await directory.createTemp('.save-');
    try {
      final draft = await File('${tmp.path}/notes.md')
          .writeAsString(source, flush: true);
      if (await _read() != original) throw NotesConflict();
      await draft.rename(file.path);
    } finally {
      await tmp.delete(recursive: true);
    }
    _parse(source);
  }
}
