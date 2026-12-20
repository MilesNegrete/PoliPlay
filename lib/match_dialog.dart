import 'package:material_ui/material_ui.dart';

import 'audiobooks.dart';
import 'book_match.dart';
import 'epub_scanner.dart';

class MatchDialog extends StatefulWidget {
  const MatchDialog(this.shelf, this.book, this.editions, {super.key});
  final AudioShelf shelf;
  final AudioBook book;
  final List<EpubBook> editions;
  @override
  State<MatchDialog> createState() => _MatchDialogState();
}

class _MatchDialogState extends State<MatchDialog> {
  bool manual = false;
  BookLinks get links => widget.shelf.links;
  String get id => widget.book.id;
  late final audio = Map<String, String>.of(
    links.details[id] ??
        {
          'title':
              widget.book.files.first.album ??
              widget.book.title.replaceFirst(
                RegExp(r'\.[a-zA-Z0-9]{2,4}$'),
                '',
              ),
          'author': widget.book.files.first.artist ?? '',
        },
  );
  Future<void> choose(BookMatch match) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Link this edition?'),
        content: SingleChildScrollView(
          child: Text(
            [
              widget.book.title,
              '↔ ${match.book.title}',
              match.book.path,
              ...match.warnings,
              'Reading and listening positions stay separate.',
            ].join('\n'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Link'),
          ),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    links.link(id, editionKey(match.book));
    widget.shelf.save();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final current = links.linked[id];
    final matches = links.rank(id, widget.editions, audio, manual: manual);
    final linked = widget.editions
        .where((b) => editionKey(b) == current)
        .firstOrNull;
    return AlertDialog(
      title: const Text('Match ebook'),
      content: SizedBox(
        width: 500,
        height: 480,
        child: ListView(
          children: [
            Text(widget.book.title),
            if (current != null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Linked · ${linked?.title ?? "Unavailable"}'),
                subtitle: Text(linked?.path ?? current),
                trailing: TextButton(
                  onPressed: () => setState(() {
                    links.linked.remove(id);
                    widget.shelf.save();
                  }),
                  child: const Text('Unlink'),
                ),
              ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Recording details'),
              children: [
                for (final key in [
                  'title',
                  'author',
                  'identifier',
                  'language',
                  'series',
                  'edition',
                ])
                  TextFormField(
                    initialValue: audio[key],
                    decoration: InputDecoration(
                      labelText: key == 'identifier'
                          ? 'ISBN or identifier'
                          : key[0].toUpperCase() + key.substring(1),
                    ),
                    onChanged: (v) => setState(() {
                      audio[key] = v;
                      links.details[id] = audio;
                      widget.shelf.save();
                    }),
                  ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show all for manual linking'),
              value: manual,
              onChanged: (v) => setState(() => manual = v),
            ),
            if (matches.isEmpty)
              Text(
                widget.editions.isEmpty
                    ? 'Scan a folder with EPUB, PDF or MOBI files.'
                    : 'No suggestions. Show all to choose an edition.',
              ),
            for (final m in matches)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(m.book.title),
                subtitle: Text(
                  [
                    [
                      m.book.format.toUpperCase(),
                      ?m.book.author,
                      ?m.book.fields['language'],
                      ?m.book.fields['series'],
                      ?m.book.fields['edition'],
                    ].join(' · '),
                    m.book.path,
                    ...m.warnings,
                  ].join('\n'),
                ),
                onTap: () => choose(m),
                trailing: manual || editionKey(m.book) == current
                    ? null
                    : IconButton(
                        tooltip: 'Reject match',
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() {
                          (links.rejected[id] ??= {}).add(editionKey(m.book));
                          widget.shelf.save();
                        }),
                      ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Later'),
        ),
      ],
    );
  }
}
