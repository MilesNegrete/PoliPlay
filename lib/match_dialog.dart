import 'package:material_ui/material_ui.dart';

import 'audiobooks.dart';
import 'book_match.dart';
import 'epub_scanner.dart';

class MatchDialog extends StatefulWidget {
  const MatchDialog(
    this.shelf,
    this.book,
    this.editions, {
    super.key,
    this.onRead,
  });
  final ValueChanged<EpubBook>? onRead;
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
  late final audio = recordingDetails(widget.shelf, widget.book);
  Future<void> choose(BookMatch match) async {
    if (!await confirmLink(context, widget.shelf, widget.book, match) ||
        !mounted) {
      return;
    }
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
            if (linked != null && widget.onRead != null)
              TextButton(
                onPressed: () {
                  Navigator.pop(context);
                  widget.onRead!(linked);
                },
                child: const Text('Read linked book'),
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

Future<AudioBook?> chooseAudiobook(
  BuildContext context,
  AudioShelf shelf,
  EpubBook edition,
  List<AudioBook> recordings,
) {
  final key = editionKey(edition);
  final links = shelf.links;
  bool linked(AudioBook book) => links.linked[book.id] == key;
  final matches = {
    for (final book in recordings)
      book: BookMatch(edition, recordingDetails(shelf, book)),
  };
  recordings.sort((a, b) {
    if (linked(a) != linked(b)) return linked(a) ? -1 : 1;
    return matches[b]!.score.compareTo(matches[a]!.score);
  });
  var query = '';
  return showDialog<AudioBook>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (context, update) {
        final results = recordings
            .where(
              (book) => [
                book.title,
                book.files.first.path,
                ...recordingDetails(shelf, book).values,
              ].any((v) => v.toLowerCase().contains(query)),
            )
            .toList();
        return AlertDialog(
          title: Text('Audiobooks for ${edition.title}'),
          content: SizedBox(
            width: 480,
            height: 400,
            child: Column(
              children: [
                TextField(
                  decoration: const InputDecoration(
                    labelText: 'Find audiobook',
                  ),
                  onChanged: (v) =>
                      update(() => query = v.trim().toLowerCase()),
                ),
                if (results.isEmpty) const Text('No audiobooks found'),
                Expanded(
                  child: ListView.builder(
                    itemCount: results.length,
                    itemBuilder: (_, i) {
                      final book = results[i];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(book.title),
                        subtitle: Text(
                          [
                            if (linked(book)) 'Linked',
                            book.files.first.path,
                          ].join('\n'),
                        ),
                        onTap: linked(book)
                            ? () => Navigator.pop(dialog, book)
                            : () async {
                                if (await confirmLink(
                                      context,
                                      shelf,
                                      book,
                                      matches[book]!,
                                    ) &&
                                    context.mounted) {
                                  update(() {});
                                }
                              },
                        trailing: linked(book)
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'Listen',
                                    icon: const Icon(Icons.play_arrow),
                                    onPressed: () =>
                                        Navigator.pop(dialog, book),
                                  ),
                                  IconButton(
                                    tooltip: 'Unlink',
                                    icon: const Icon(Icons.link_off),
                                    onPressed: () => update(() {
                                      links.linked.remove(book.id);
                                      shelf.save();
                                    }),
                                  ),
                                ],
                              )
                            : const Icon(Icons.add_link),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Done'),
            ),
          ],
        );
      },
    ),
  );
}

Map<String, String> recordingDetails(AudioShelf shelf, AudioBook book) =>
    Map<String, String>.of(
      shelf.links.details[book.id] ??
          {
            'title':
                book.files.first.album ??
                book.title.replaceFirst(RegExp(r'\.[a-zA-Z0-9]{2,4}$'), ''),
            'author': book.files.first.artist ?? '',
          },
    );
Future<bool> confirmLink(
  BuildContext context,
  AudioShelf shelf,
  AudioBook book,
  BookMatch match,
) async {
  final links = shelf.links;
  final id = book.id;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Link this edition?'),
      content: SingleChildScrollView(
        child: Text(
          [
            book.title,
            if (links.linked[id] != null &&
                links.linked[id] != editionKey(match.book))
              'This replaces the existing ebook link.',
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
  if (!context.mounted || ok != true) return false;
  links.link(id, editionKey(match.book));
  shelf.save();
  return true;
}
