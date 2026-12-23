import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/book_notes.dart';
import 'package:poliplay/notes_library.dart';

void main() {
  test(
    'book and standalone notes stay distinct and reopen the original files',
    () async {
      final directory = await Directory.systemTemp.createTemp();
      addTearDown(() => directory.delete(recursive: true));
      final book = BookNotes(directory, 'edition', 'A novel');
      await book.save(BookNote({'start': 1}, 'Quoted passage'), 'Comment');
      final first = await createNote(directory, 'A novel');
      final second = await createNote(directory, 'A novel');
      expect(first.file.path, isNot(second.file.path));
      await second.saveMarkdown('# Ideas\n\nRead again');
      await second.file.setLastModified(
        DateTime.now().add(const Duration(minutes: 1)),
      );
      final entries = await listNotes(directory);
      expect(entries, hasLength(3));
      expect(entries.first.book.title, 'Ideas');
      expect(entries.first.preview, 'Read again');
      final existing = entries.singleWhere((entry) => entry.fromBook);
      expect(existing.preview, 'Quoted passage');
      await existing.book.reload();
      await existing.book.saveMarkdown(
        '${existing.book.markdown}\nMore thoughts',
      );
      await book.reload();
      expect(book.notes.single.comment, 'Comment');
      expect(book.markdown, endsWith('More thoughts'));
      expect(await first.file.readAsString(), '# A novel\n\n');
    },
  );
}
