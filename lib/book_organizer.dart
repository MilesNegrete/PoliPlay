import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'book_moves.dart';
import 'epub_scanner.dart';

class BookOrganizer extends StatefulWidget {
  const BookOrganizer({
    super.key,
    required this.root,
    required this.books,
    required this.record,
  });
  final String root;
  final List<EpubBook> books;
  final Future<void> Function(Map<String, String>) record;

  @override
  State<BookOrganizer> createState() => _BookOrganizerState();
}

class _BookOrganizerState extends State<BookOrganizer> {
  BookLayout layout = BookLayout.folder;
  final folder = TextEditingController();
  List<BookMove>? preview;
  bool busy = false, done = false;
  String? message;

  @override
  void dispose() {
    folder.dispose();
    super.dispose();
  }

  Future<void> run() async {
    setState(() {
      busy = true;
      message = null;
    });
    final moved = <String, String>{};
    try {
      final rows = preview;
      if (rows == null) {
        preview = await planBooks(
          widget.root,
          widget.books,
          layout,
          folder: folder.text,
        );
        return;
      }
      if (Platform.isMacOS) {
        final grant = await FilePicker.pickDirectory(
          dialogTitle: 'Select the library folder to allow moves',
          initialDirectory: widget.root,
        );
        if (grant == null) return;
        if (!p.equals(grant.toFilePath(), widget.root)) {
          message = 'Select the library folder shown above.';
          return;
        }
      }
      final results = <BookMove>[];
      for (final row in rows) {
        if (row.skip != null) {
          results.add(row);
          continue;
        }
        try {
          await moveBook(widget.root, row);
          moved[row.from] = row.to;
          results.add(row);
        } catch (error) {
          results.add((
            from: row.from,
            to: row.to,
            skip: 'Could not move · $error',
          ));
        }
      }
      preview = results;
      done = true;
      if (moved.isNotEmpty) await widget.record(moved);
    } catch (error) {
      message = moved.isEmpty
          ? '$error'
          : 'Files moved, but some library changes could not be saved. Rescan the folder. $error';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = preview;
    final count = rows?.where((r) => r.skip == null).length ?? 0;
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: Text(
          done
              ? 'Move results'
              : rows == null
              ? 'Organize book files'
              : 'Review moves',
        ),
        content: SizedBox(
          width: 540,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.root, maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 12),
              if (rows == null) ...[
                Text(
                  'Organize ${widget.books.length} book files inside this library. Filenames stay the same.',
                ),
                DropdownButton<BookLayout>(
                  isExpanded: true,
                  value: layout,
                  items: [
                    for (final l in BookLayout.values)
                      DropdownMenuItem(value: l, child: Text(l.label)),
                  ],
                  onChanged: busy
                      ? null
                      : (v) => setState(() {
                          layout = v!;
                          message = null;
                        }),
                ),
                if (layout == BookLayout.folder)
                  TextField(
                    controller: folder,
                    enabled: !busy,
                    decoration: const InputDecoration(
                      labelText: 'Destination folder',
                      hintText: 'Books/Comics',
                      helperText: 'Leave blank for the library root.',
                    ),
                  ),
              ] else ...[
                Text(
                  '$count ${done ? "moved" : "to move"} · ${rows.length - count} skipped',
                ),
                if (!done && count > 0)
                  Text(
                    Platform.isMacOS
                        ? 'This moves original files. Select the library folder again to allow changes.'
                        : 'This moves original files on disk.',
                  ),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: rows.length,
                    itemBuilder: (_, i) {
                      final row = rows[i];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          row.skip != null
                              ? Icons.info_outline
                              : done
                              ? Icons.check
                              : Icons.drive_file_move_outline,
                        ),
                        title: Text(p.relative(row.from, from: widget.root)),
                        subtitle: Text(
                          row.skip ??
                              '→ ${p.relative(row.to, from: widget.root)}',
                        ),
                      );
                    },
                  ),
                ),
              ],
              if (message != null) Text(message!),
              if (busy) const LinearProgressIndicator(),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: Text(done ? 'Done' : 'Cancel'),
          ),
          if (!done && rows != null)
            TextButton(
              onPressed: busy
                  ? null
                  : () => setState(() {
                      preview = null;
                      message = null;
                    }),
              child: const Text('Back'),
            ),
          if (!done)
            FilledButton(
              onPressed: busy || rows != null && count == 0 ? null : run,
              child: Text(rows == null ? 'Preview' : 'Move $count'),
            ),
        ],
      ),
    );
  }
}
