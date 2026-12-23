import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/book_notes.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Directory dir;
  late BookNotes book;
  final passage = BookNote({
    'start': {'node': 1, 'offset': 3},
    'end': {'node': 1, 'offset': 20},
  }, 'A passage\nwith two lines.');
  setUp(() async {
    dir = await Directory.systemTemp.createTemp();
    book = BookNotes(dir, 'edition', 'Title');
    await book.reload();
    await book.save(passage, 'first');
  });
  tearDown(() => dir.delete(recursive: true));

  test('external edits survive rebuilding and editing a comment', () async {
    final index = File('${dir.path}/notes.sqlite');
    await index.delete();
    final source = (await book.file.readAsString()).replaceFirst(
      'first',
      'external',
    );
    await book.file.writeAsString('$source\n## My appendix\n');
    final reopened = BookNotes(dir, 'edition', 'Title');
    await reopened.reload();
    expect(reopened.notes.single.quote, passage.quote);
    expect(reopened.notes.single.comment, 'external');
    final db = sqlite3.open(index.path);
    expect(
      db.select('SELECT comment FROM notes').single['comment'],
      'external',
    );
    db.close();
    await reopened.save(passage, 'edited\nagain');
    expect(
      await book.file.readAsString(),
      '${source.replaceFirst("external", "edited\nagain")}\n## My appendix\n',
    );
    await reopened.save(passage, '');
    expect(reopened.notes.single.comment, '');
    await reopened.save(passage, null);
    expect(reopened.notes, isEmpty);
    expect(await book.file.readAsString(), contains('## My appendix'));
  });
  test('refuses stale edits and external deletion', () async {
    await book.file.writeAsString('external');
    await expectLater(
      book.save(passage, 'mine'),
      throwsA(isA<NotesConflict>()),
    );
    expect(await book.file.readAsString(), 'external');
    await book.file.delete();
    await expectLater(book.save(passage, null), throwsA(isA<NotesConflict>()));
    expect(await book.file.exists(), isFalse);
  });
  test('editions stay separate and identical text at different positions is distinct', () async {
    final other = BookNotes(dir, 'other', 'Title');
    await other.reload();
    expect(other.notes, isEmpty);
    await book.save(BookNote({'start': 2}, passage.quote), 'second');
    expect(book.notes.length, 2);
    await book.save(passage, 'updated');
    expect(book.notes.last.comment, 'second');
  });

  test('preserves Windows line endings and refuses damaged markers', () async {
    final windows = (await book.file.readAsString()).replaceAll('\n', '\r\n');
    await book.file.writeAsString(windows);
    await book.reload();
    await book.save(passage, 'changed');
    expect(
      await book.file.readAsString(),
      windows.replaceFirst('first', 'changed'),
    );
    final broken = windows.replaceFirst('<!-- comment -->', '');
    await book.file.writeAsString(broken);
    await book.reload();
    await expectLater(book.save(passage, 'new'), throwsFormatException);
    expect(await book.file.readAsString(), broken);
  });

  test('Markdown edits and highlight edits share one file and index', () async {
    final draft =
        '${book.markdown.replaceFirst("first", "revised")}\n## Questions\nWhy?\n';
    await book.saveMarkdown(draft);
    expect(book.notes.single.comment, 'revised');
    final db = sqlite3.open('${dir.path}/notes.sqlite');
    expect(db.select('SELECT comment FROM notes').single['comment'], 'revised');
    db.close();
    await book.save(passage, 'from reader');
    expect(book.markdown, draft.replaceFirst('revised', 'from reader'));
    await book.file.writeAsString('external');
    await expectLater(
      book.saveMarkdown('stale draft'),
      throwsA(isA<NotesConflict>()),
    );
    expect(await book.file.readAsString(), 'external');
  });
}
