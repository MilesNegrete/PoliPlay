import 'organization.dart';
import 'media_serial.dart';
import 'eink.dart';

import 'package:material_ui/material_ui.dart';

import 'artwork.dart';
import 'audiobooks.dart';
import 'epub_scanner.dart';
import 'match_dialog.dart';
import 'media_scanner.dart';

class AudiobookView extends StatefulWidget {
  const AudiobookView({
    super.key,
    required this.player,
    required this.files,
    this.org,
    this.onRead,
    this.editions = const [],
    required this.classify,
    required this.onStart,
  });
  final Organization? org;
  final ValueChanged<EpubBook>? onRead;
  final List<EpubBook> editions;
  final BookPlayer player;
  final List<LibraryMediaFile> files;
  final void Function(LibraryMediaFile, bool) classify;
  final ValueChanged<AudioBook> onStart;
  @override
  State<AudiobookView> createState() => _AudiobookViewState();
}

class _AudiobookViewState extends State<AudiobookView> {
  BookPlayer get player => widget.player;
  AudioShelf get shelf => player.shelf;

  void _manage() {
    final audio = widget.files.where((f) => f.kind != MediaKind.video).toList();
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Classify as audiobook'),
        content: SizedBox(
          width: 480,
          height: 420,
          child: StatefulBuilder(
            builder: (_, update) => ListView.builder(
              itemCount: audio.length,
              itemBuilder: (_, i) {
                final file = audio[i];
                return CheckboxListTile(
                  title: Text(file.displayName),
                  subtitle: Text(
                    file.folder ?? file.path,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  value: shelf.contains(file),
                  onChanged: (v) {
                    widget.classify(file, v!);
                    update(() {});
                  },
                );
              },
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  void _order(AudioBook book) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('File order'),
        content: SizedBox(
          width: 480,
          height: 420,
          child: StatefulBuilder(
            builder: (_, update) => ListView.builder(
              itemCount: book.files.length,
              itemBuilder: (_, i) {
                void move(int to) {
                  if (player.book?.id == book.id) {
                    player.close();
                    player.queue?.resumeMusic();
                  }
                  update(() => shelf.move(book, i, to));
                  setState(() {});
                }

                return ListTile(
                  title: Text(book.files[i].displayName),
                  subtitle: SerialLabel(
                    book.files[i].path,
                    bookPrefix(shelf.links.details[book.id]?['identifier']),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Move up',
                        onPressed: i > 0 ? () => move(i - 1) : null,
                        icon: const Icon(Icons.arrow_upward),
                      ),
                      IconButton(
                        tooltip: 'Move down',
                        onPressed: i + 1 < book.files.length
                            ? () => move(i + 1)
                            : null,
                        icon: const Icon(Icons.arrow_downward),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final books = shelf.books(widget.files);
    final org = widget.org;
    if (org != null && org.audiobookSort == 'Last listened to') {
      final index = {for (var i = 0; i < books.length; i++) books[i].id: i};
      books.sort((a, b) {
        final recency = org
            .openedAt('audiobooks', b.id)
            .compareTo(org.openedAt('audiobooks', a.id));
        return recency != 0 ? recency : index[a.id]!.compareTo(index[b.id]!);
      });
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text(
              '${books.length} ${books.length == 1 ? 'audiobook' : 'audiobooks'}',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: display.palette.ink,
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (org != null)
                  PopupMenuButton<String>(
                    tooltip: 'Sort audiobooks',
                    initialValue: org.audiobookSort,
                    onSelected: (v) {
                      org.audiobookSort = v;
                      org.save();
                      setState(() {});
                    },
                    itemBuilder: (_) => [
                      for (final sort in Organization.audiobookSorts)
                        PopupMenuItem(value: sort, child: Text('Sort by $sort')),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          const Icon(Icons.sort),
                          if (MediaQuery.sizeOf(context).width >= 430) ...[
                            const SizedBox(width: 6),
                            Text(org.audiobookSort),
                          ],
                        ],
                      ),
                    ),
                  ),
                TextButton.icon(
                  onPressed: _manage,
                  icon: const Icon(Icons.tune),
                  label: const Text('Classify audio'),
                ),
              ],
            ),
          ],
        ),
        if (books.isEmpty)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 18),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
            decoration: BoxDecoration(
              color: display.palette.card,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: display.palette.line),
            ),
            child: Column(
              children: [
                Icon(
                  Icons.headphones_rounded,
                  size: 36,
                  color: display.palette.muted,
                ),
                const SizedBox(height: 16),
                Text(
                  'No audiobooks found',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: display.palette.ink,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Scan M4B files or a folder named Audiobooks. Keep each multi-file book in its own subfolder, or use Classify audio to move recordings from Music.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: display.palette.muted, fontSize: 13),
                ),
              ],
            ),
          ),
        for (final book in books)
          MediaMenu(
            paths: {for (final file in book.files) file.path},
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Material(
                color: display.palette.card,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => widget.onStart(book),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: display.palette.line),
                    ),
                    child: Row(
                      children: [
                        Artwork(
                          book.files.first.path,
                          'music',
                          size: 52,
                          placeholder: book.title,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                book.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${book.files.length} ${book.files.length == 1 ? 'file' : 'files'}',
                                style: TextStyle(
                                  color: display.palette.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Match ebook',
                          icon: Icon(
                            shelf.links.linked.containsKey(book.id)
                                ? Icons.link
                                : Icons.add_link,
                          ),
                          onPressed: () async {
                            await showDialog<void>(
                              context: context,
                              builder: (_) => MatchDialog(
                                shelf,
                                book,
                                widget.editions,
                                onRead: widget.onRead,
                              ),
                            );
                            if (mounted) setState(() {});
                          },
                        ),
                        IconButton(
                          tooltip: 'File order',
                          icon: const Icon(Icons.reorder),
                          onPressed: () => _order(book),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
