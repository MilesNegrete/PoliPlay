import 'package:material_ui/material_ui.dart';

import 'book_notes.dart';
import 'markdown_pane.dart';
import 'linked_quote.dart';

enum _Action { save, remove, quote }

mixin NoteControls<T extends StatefulWidget> on State<T> {
  BookNotes? notebook;
  final _pane = GlobalKey<MarkdownPaneState>();

  Widget withMarkdown(Widget reader) => MarkdownPane(
    key: _pane,
    book: notebook,
    reader: reader,
    onQuote: followQuote,
    onMarksChanged: () => applyHighlights(notebook!.notes),
  );

  Widget markdownButton() => IconButton(
    tooltip: 'Toggle Markdown editor',
    icon: const Icon(Icons.edit_note),
    onPressed: notebook == null ? null : () => _pane.currentState?.toggle(),
  );

  Future<bool> _flushMarkdown() async {
    final saved = await _pane.currentState?.flush() ?? true;
    if (!saved) noteMessage('Resolve unsaved Markdown edits first.');
    return mounted && saved;
  }

  void applyHighlights(List<BookNote> notes);
  String get quoteSource;
  String quoteLabel(BookNote note);
  Future<void> locateQuote(LinkedQuote quote);
  LinkedQuote? get initialQuote;
  bool get readyForQuote => true;
  bool _followed = false;

  void followInitialQuote() {
    final quote = initialQuote;
    if (quote == null || notebook == null || !readyForQuote || _followed) {
      return;
    }
    _followed = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) followQuote(quote);
    });
  }

  Future<void> followQuote(LinkedQuote quote) async {
    if (quote.edition != notebook?.edition) {
      noteMessage(missingEdition);
      return;
    }
    try {
      if (!quote.validAnchor) {
        throw const FormatException();
      }
      await locateQuote(quote);
    } catch (_) {
      noteMessage(missingPassage);
    }
  }

  Future<void> loadNotes(Future<String> identity, String title) async {
    try {
      final loaded = await BookNotes.open(await identity, title);
      if (!mounted) return;
      notebook = loaded;
      refreshNotes();
      followInitialQuote();
    } catch (e) {
      noteMessage('Could not open notes. $e');
    }
  }

  void noteMessage(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  void refreshNotes() {
    final book = notebook!;
    _pane.currentState?.sync();
    setState(() => applyHighlights(book.notes));
    if (book.warning != null) noteMessage(book.warning!);
  }

  Widget notesButton({VoidCallback? highlight}) => IconButton(
    tooltip: highlight == null ? 'Book notes' : 'Highlight selection',
    icon: Icon(
      highlight == null ? Icons.sticky_note_2_outlined : Icons.highlight,
    ),
    onPressed: notebook == null ? null : highlight ?? showNotes,
  );

  Future<void> showNotes() async {
    if (!await _flushMarkdown() || !mounted) return;
    final book = notebook!;
    try {
      await book.reload();
    } catch (e) {
      noteMessage('$e');
      return;
    }
    if (!mounted) return;
    refreshNotes();
    final selected = await showDialog<BookNote>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Book notes'),
        content: SizedBox(
          width: 440,
          child: ListView(
            shrinkWrap: true,
            children: [
              if (book.notes.isEmpty)
                const Text(
                  'Drag with the mouse or touch and hold a word, then choose Highlight selection in the toolbar.',
                ),
              for (final note in book.notes)
                ListTile(
                  title: Text(
                    note.quote,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: note.comment.isEmpty
                      ? null
                      : Text(
                          note.comment,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                  onTap: () => Navigator.pop(ctx, note),
                ),
              const Divider(),
              SelectableText(
                book.file.path,
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (mounted && selected != null) await editNote(selected);
  }

  Future<void> _insertQuote(BookNote passage) async {
    final link = LinkedQuote.fromNote(
      notebook!,
      quoteSource,
      quoteLabel(passage),
      passage,
    );
    await _pane.currentState?.insertQuote(link);
  }

  Future<void> editNote(BookNote passage) async {
    if (!await _flushMarkdown() || !mounted) return;
    final book = notebook!;
    final old = book.notes.where((n) => n.id == passage.id).firstOrNull;
    var comment = old?.comment ?? '';
    final action = await showDialog<_Action>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(old == null ? 'Highlight passage' : 'Edit highlight'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              old?.quote ?? passage.quote,
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 16),
            TextFormField(
              initialValue: comment,
              minLines: 2,
              maxLines: 8,
              onChanged: (v) => comment = v,
              decoration: const InputDecoration(
                labelText: 'Comment (optional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.pop(ctx, _Action.quote),
            icon: const Icon(Icons.format_quote),
            label: const Text('Insert linked quote'),
          ),
          if (old != null)
            TextButton(
              onPressed: () => Navigator.pop(ctx, _Action.remove),
              child: const Text('Remove highlight'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, _Action.save),
            child: Text(old == null ? 'Highlight' : 'Save'),
          ),
        ],
      ),
    );
    if (action == null || !mounted) return;
    final save = action != _Action.remove;
    final quote = action == _Action.quote;
    if (quote && comment == (old?.comment ?? '')) {
      await _insertQuote(passage);
      return;
    }
    try {
      await book.save(
        passage,
        save ? comment : null,
        linkedPassage: save && old == null
            ? LinkedQuote.fromNote(
                book,
                quoteSource,
                quoteLabel(passage),
                passage,
              ).markdown
            : null,
      );
      if (mounted) refreshNotes();
      if (mounted && quote) await _insertQuote(passage);
    } on NotesConflict catch (e) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Notes changed'),
          scrollable: true,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(e.toString()),
              if (save && comment.isNotEmpty) ...[
                const SizedBox(height: 16),
                const Text('Copy your draft before reloading'),
                SelectableText(comment),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Reload notes'),
            ),
          ],
        ),
      );
      if (mounted) await showNotes();
    } catch (e) {
      noteMessage('Could not save highlight. $e');
    }
  }
}
