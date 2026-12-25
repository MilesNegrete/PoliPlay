import 'eink.dart';
import 'organization.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'book_notes.dart';
import 'markdown_pane.dart';
import 'note_location.dart';
import 'linked_quote.dart';

class NoteEntry {
  const NoteEntry(this.book, this.modified, this.preview);
  final BookNotes book;
  final DateTime modified;
  final String preview;
  bool get fromBook => !book.edition.startsWith('note-');
}

Future<List<NoteEntry>> listNotes(Directory directory) async {
  final entries = <NoteEntry>[];
  await for (final file in directory.list(followLinks: false)) {
    if (file is! File || !file.path.endsWith('.md')) continue;
    final name = file.uri.pathSegments.last;
    final id = name.substring(0, name.length - 3);
    try {
      final modified = await file.lastModified();
      final lines = file
          .openRead()
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      String? title;
      var preview = '';
      await for (final raw in lines) {
        final line = raw.trim();
        if (line.isEmpty || line.startsWith('<!--')) continue;
        if (title == null && line.startsWith('# ')) {
          title = line.substring(2).trim();
          continue;
        }
        preview = line.replaceFirst(RegExp(r'^>\s?'), '');
        break;
      }
      entries.add(
        NoteEntry(
          BookNotes(
            directory,
            id,
            title ?? (preview.isEmpty ? 'Untitled' : preview),
          ),
          modified,
          title == null ? '' : preview,
        ),
      );
    } on PathNotFoundException {
      continue;
    } on FormatException {
      entries.add(
        NoteEntry(
          BookNotes(directory, id, name),
          await file.lastModified(),
          'Unable to preview this file',
        ),
      );
    }
  }
  entries.sort((a, b) => b.modified.compareTo(a.modified));
  return entries;
}

Future<BookNotes> createNote(Directory directory, String title) async {
  final random = Random.secure();
  final id = base64Url.encode(List.generate(18, (_) => random.nextInt(256)));
  final note = BookNotes(directory, 'note-$id', title);
  await note.saveMarkdown(note.markdown);
  return note;
}

class NotesStore {
  const NotesStore();
  Future<List<NoteEntry>> load() async =>
      listNotes(await BookNotes.notesDirectory());
  Future<BookNotes> create(String title) async =>
      createNote(await BookNotes.notesDirectory(), title);
  Future<void> open(BookNotes book) async {
    await book.reload();
    if (!await book.file.exists()) {
      throw const FileSystemException('This note was moved or deleted.');
    }
  }
}

class NotesLibrary extends StatefulWidget {
  const NotesLibrary({
    super.key,
    this.org,
    this.store = const NotesStore(),
    this.onQuote,
  });
  final NotesStore store;
  final Future<void> Function(LinkedQuote)? onQuote;
  final Organization? org;
  @override
  State<NotesLibrary> createState() => _NotesLibraryState();
}

class _NotesLibraryState extends State<NotesLibrary> {
  late Future<List<NoteEntry>> _entries = widget.store.load();
  String _title(NoteEntry entry) =>
      widget.org?.title('notes', entry.book.edition, entry.book.title) ??
      entry.book.title;
  void _refresh() {
    final entries = widget.store.load();
    setState(() {
      _entries = entries;
    });
  }

  Future<void> _open([BookNotes? existing]) async {
    try {
      late final BookNotes book;
      if (existing == null) {
        var name = '';
        var template = NoteTemplate.blank;
        final title = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            scrollable: true,
            title: const Text('New note'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Title'),
                  onChanged: (value) => name = value,
                  onSubmitted: (v) => Navigator.pop(ctx, v),
                ),
                DropdownButtonFormField<NoteTemplate>(
                  decoration: const InputDecoration(labelText: 'Template'),
                  initialValue: template,
                  items: [
                    for (final t in NoteTemplate.values)
                      DropdownMenuItem(value: t, child: Text(t.label)),
                  ],
                  onChanged: (value) => template = value ?? NoteTemplate.blank,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, name),
                child: const Text('Create'),
              ),
            ],
          ),
        );
        if (title == null || !mounted) return;
        book = await widget.store.create(
          title.trim().isEmpty ? 'Untitled' : title.trim(),
        );
        if (template == NoteTemplate.cornell) {
          await book.saveMarkdown('${book.markdown}${template.markdown}');
        }
      } else {
        book = existing;
        await widget.store.open(book);
      }
      if (!mounted) return;
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(
              title: Text(book.title, overflow: TextOverflow.ellipsis),
            ),
            body: MarkdownPane.standalone(notes: book, onQuote: widget.onQuote),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not open note. $e')));
      }
    }
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Text(
            'Your notes',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -.7,
            ),
          ),
          if (NoteLocation.supported) const NoteLocation(),
          IconButton(
            tooltip: 'Refresh notes',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
          ),
          FilledButton.icon(
            onPressed: () => _open(),
            icon: const Icon(Icons.add),
            label: const Text('New note'),
          ),
        ],
      ),
      const SizedBox(height: 20),
      FutureBuilder<List<NoteEntry>>(
        future: _entries,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Text('Could not load notes. ${snapshot.error}');
          }
          if (!snapshot.hasData) {
            return const Center(child: DisplayLoading());
          }
          final entries = snapshot.requireData;
          if (entries.isEmpty) {
            return Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: (display.enabled
                      ? Colors.black
                      : const Color(0xFFECEDE8)),
                ),
              ),
              child: Column(
                children: [
                  Icon(
                    Icons.edit_note_rounded,
                    size: 36,
                    color: (display.enabled
                        ? Colors.black
                        : const Color(0xFF858B85)),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'No notes yet',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Create a note here or highlight a passage in a book. Both will appear here.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: (display.enabled
                          ? Colors.black
                          : const Color(0xFF858B85)),
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            );
          }
          return Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final entry in entries)
                  if (widget.org?.visible('notes', entry.book.edition) ??
                      true) ...[
                    if (entry != entries.first)
                      const Divider(height: 1, indent: 68),
                    MediaMenu(
                      edit: () => widget.org?.edit(
                        context,
                        'notes',
                        entry.book.edition,
                        {'Title': _title(entry)},
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 6,
                        ),
                        leading: CircleAvatar(
                          backgroundColor: const Color(0xffedf6df),
                          child: Icon(
                            entry.fromBook
                                ? Icons.menu_book_rounded
                                : Icons.description_outlined,
                            color: const Color(0xff47652c),
                          ),
                        ),
                        title: Text(
                          _title(entry),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          [
                            entry.fromBook ? 'Book notes' : 'Note',
                            if (entry.preview.isNotEmpty) entry.preview,
                          ].join('  ·  '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: NoteLocation.supported
                            ? NoteLocation(book: entry.book)
                            : const Icon(Icons.chevron_right),
                        onTap: () => _open(entry.book),
                      ),
                    ),
                  ],
              ],
            ),
          );
        },
      ),
    ],
  );
}
