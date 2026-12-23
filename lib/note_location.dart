import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'book_notes.dart';

class NoteLocation extends StatelessWidget {
  const NoteLocation({super.key, this.book, this.beforeReveal});
  final BookNotes? book;
  final Future<bool> Function()? beforeReveal;

  static const _channel = MethodChannel('poliplay/library');
  static bool get supported =>
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.windows;

  Future<void> _show(BuildContext context) async {
    try {
      if (beforeReveal != null && !await beforeReveal!()) return;
      final file = book?.file;
      if (file == null) {
        final folder = await BookNotes.notesDirectory();
        await _channel.invokeMethod<void>(
          'openNotesFolder',
          folder.absolute.uri.toFilePath(),
        );
      } else {
        if (!await file.exists()) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'No saved file found. Save a note or refresh the notes list.',
                ),
              ),
            );
          }
          return;
        }
        await _channel.invokeMethod<void>(
          'revealNote',
          file.absolute.uri.toFilePath(),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open note location. $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = defaultTargetPlatform == TargetPlatform.macOS
        ? 'Finder'
        : 'File Explorer';
    return IconButton(
      tooltip: book == null ? 'Open notes folder in $app' : 'Show in $app',
      icon: const Icon(Icons.folder_open_outlined),
      onPressed: () => _show(context),
    );
  }
}
