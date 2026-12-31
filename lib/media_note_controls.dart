import 'package:material_ui/material_ui.dart';

import 'book_notes.dart';
import 'linked_quote.dart';
import 'markdown_pane.dart';
import 'media_link.dart';

mixin MediaNoteControls<T extends StatefulWidget> on State<T> {
  BookNotes? notebook;
  Future<void>? _notebookLoad;
  final mediaPane = GlobalKey<MarkdownPaneState>();

  String get mediaBackLabel;
  IconData get mediaBackIcon;
  Future<void> Function(LinkedQuote)? get followBookQuote => null;
  Future<void> followMediaLink(MediaLink link);

  Widget withMediaMarkdown(Widget media) => MarkdownPane(
    key: mediaPane,
    book: notebook,
    reader: media,
    onQuote: followBookQuote,
    onMediaLink: followMediaLink,
    onMarksChanged: () {},
    backLabel: mediaBackLabel,
    backIcon: mediaBackIcon,
    linksLabel: 'Linked moments',
    emptyLinksMessage:
        'Insert a timestamp or photo link from the media toolbar.',
  );

  Widget markdownButton({Color? color}) => IconButton(
    tooltip: 'Toggle Markdown editor',
    color: color,
    disabledColor: color,
    icon: const Icon(Icons.edit_note),
    onPressed: () async {
      if (await ensureMediaNotebook() == null || !mounted) return;
      await mediaPane.currentState?.toggle();
    },
  );

  Widget insertLinkButton({
    required String tooltip,
    required Future<MediaLink?> Function() link,
    Color? color,
  }) => IconButton(
    tooltip: tooltip,
    color: color,
    disabledColor: color,
    icon: const Icon(Icons.more_time),
    onPressed: () async {
      if (await ensureMediaNotebook() == null || !mounted) return;
      final value = await link();
      if (value == null || !mounted) return;
      await mediaPane.currentState?.insertMediaLink(value);
    },
  );

  Future<void> loadMediaNotebook(Future<BookNotes> Function() open) {
    return _notebookLoad ??= () async {
      try {
        final loaded = await open();
        if (!mounted) return;
        setState(() => notebook = loaded);
      } catch (e) {
        _notebookLoad = null;
        if (!mounted) return;
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text('Could not open notes. $e')));
      }
    }();
  }

  Future<BookNotes?> ensureMediaNotebook() async {
    if (notebook != null) return notebook;
    final pending = _notebookLoad;
    if (pending != null) await pending;
    if (notebook != null) return notebook;
    mediaNoteMessage('Could not open notes.');
    return null;
  }

  void mediaNoteMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }
}
