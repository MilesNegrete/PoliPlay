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

  test(
    'media notebooks stay labeled apart from books and standalone notes',
    () async {
      final directory = await Directory.systemTemp.createTemp();
      addTearDown(() => directory.delete(recursive: true));
      await BookNotes(
        directory,
        'edition',
        'A novel',
      ).saveMarkdown('# A novel\n\n');
      await BookNotes(
        directory,
        'video-${'a' * 64}',
        'A film',
      ).saveMarkdown('# A film\n\n');
      await BookNotes(
        directory,
        'music-${'b' * 64}',
        'A song',
      ).saveMarkdown('# A song\n\n');
      await BookNotes(
        directory,
        'audiobook-${'c' * 64}',
        'A recording',
      ).saveMarkdown('# A recording\n\n');
      await BookNotes(
        directory,
        'photo-${'d' * 64}',
        'A photo',
      ).saveMarkdown('# A photo\n\n');
      await createNote(directory, 'Ideas');
      final entries = await listNotes(directory);
      expect(
        {for (final entry in entries) entry.kind},
        {
          NoteKind.book,
          NoteKind.video,
          NoteKind.music,
          NoteKind.audiobook,
          NoteKind.photo,
          NoteKind.standalone,
        },
      );
      expect(noteKindLabel(NoteKind.video), 'Video notes');
      expect(
        entries.singleWhere((entry) => entry.fromBook).book.title,
        'A novel',
      );
      expect(
        entries.singleWhere((entry) => entry.standalone).book.title,
        'Ideas',
      );
    },
  );
}
