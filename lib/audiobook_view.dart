import 'media_serial.dart';
import 'eink.dart';

import 'package:material_ui/material_ui.dart';

import 'artwork.dart';
import 'audiobooks.dart';
import 'epub_scanner.dart';
import 'match_dialog.dart';
import 'media_scanner.dart';

String _time(int ms) {
  final d = Duration(milliseconds: ms);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.inHours > 0 ? '${d.inHours}:' : ''}${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
}

class AudiobookView extends StatefulWidget {
  const AudiobookView({
    super.key,
    required this.player,
    required this.files,
    this.onRead,
    this.editions = const [],
    required this.classify,
    required this.onStart,
  });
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListenableBuilder(
          listenable: player,
          builder: (_, _) => player.book == null
              ? const SizedBox.shrink()
              : _Controls(player: player),
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${books.length} ${books.length == 1 ? 'audiobook' : 'audiobooks'}',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: (display.enabled
                    ? Colors.black
                    : const Color(0xFF18201D)),
              ),
            ),
            TextButton.icon(
              onPressed: _manage,
              icon: const Icon(Icons.tune),
              label: const Text('Classify audio'),
            ),
          ],
        ),
        if (books.isEmpty)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 18),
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
                  Icons.headphones_rounded,
                  size: 36,
                  color: (display.enabled
                      ? Colors.black
                      : const Color(0xFF858B85)),
                ),
                const SizedBox(height: 16),
                Text(
                  'No audiobooks found',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: (display.enabled
                        ? Colors.black
                        : const Color(0xFF18201D)),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Scan M4B files or a folder named Audiobooks. Keep each multi-file book in its own subfolder, or use Classify audio to move recordings from Music.',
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
          ),
        for (final book in books)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () {
                  if (player.book?.id != book.id || player.error != null) {
                    widget.onStart(book);
                  }
                },
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: (display.enabled
                          ? Colors.black
                          : const Color(0xFFECEDE8)),
                    ),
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
                                color: (display.enabled
                                    ? Colors.black
                                    : const Color(0xFF858B85)),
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
      ],
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.player});
  final BookPlayer player;

  Widget _menu<T>(
    String label,
    List<T> options,
    String Function(T) text,
    ValueChanged<T> choose,
  ) => PopupMenuButton<T>(
    onSelected: choose,
    itemBuilder: (_) => [
      for (final value in options)
        PopupMenuItem(value: value, child: Text(text(value))),
    ],
    child: Chip(label: Text(label)),
  );

  @override
  Widget build(BuildContext context) {
    final p = player, s = p.shelf;
    final c = p.chapters[p.chapter];
    final span = p.chapterEnd - c.start;
    final left = p.deadline?.difference(DateTime.now()).inMilliseconds;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: (display.enabled ? Colors.black : const Color(0xFFECEDE8)),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      p.book!.title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close audiobook',
                    onPressed: () {
                      p.close();
                      p.queue?.resumeMusic();
                    },
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              if (p.error != null) ...[
                Text('Could not play this recording. ${p.error}'),
                TextButton(
                  onPressed: () => p.start(p.book!),
                  child: const Text('Retry'),
                ),
              ] else if (p.busy)
                const LinearProgressIndicator()
              else ...[
                if (p.total > 0) ...[
                  Text(
                    'Book  ${_time(p.elapsed)} / ${_time(p.total)}  ·  ${_time(p.remaining)} left',
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: (p.elapsed / p.total).clamp(0, 1),
                  ),
                ] else
                  Text('File ${p.index + 1} of ${p.markers.length}'),
                const SizedBox(height: 14),
                Text(c.title, style: Theme.of(context).textTheme.titleMedium),
                if (span > 0) ...[
                  Text(
                    'Chapter  ${_time(p.position - c.start)} / ${_time(span)}',
                  ),
                  Slider(
                    value: p.position.clamp(c.start, p.chapterEnd).toDouble(),
                    min: c.start.toDouble(),
                    max: p.chapterEnd.toDouble(),
                    onChanged: (v) => p.seek(p.index, v.round()),
                  ),
                ],
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Previous chapter',
                      onPressed: () => p.navigate(-1),
                      icon: const Icon(Icons.skip_previous),
                    ),
                    IconButton(
                      tooltip: 'Back ${s.back} seconds',
                      onPressed: () => p.skip(-1000 * s.back),
                      icon: const Icon(Icons.replay),
                    ),
                    FilledButton(
                      onPressed: () {
                        if (!p.playing &&
                            p.index == p.durations.length - 1 &&
                            p.position >= p.durations.last &&
                            p.position > 0) {
                          p.startFromBeginning();
                          return;
                        }
                        p.command(p.playing ? 'pause' : 'play');
                      },
                      child: Icon(p.playing ? Icons.pause : Icons.play_arrow),
                    ),
                    IconButton(
                      tooltip: 'Forward ${s.forward} seconds',
                      onPressed: () => p.skip(1000 * s.forward),
                      icon: const Icon(Icons.forward),
                    ),
                    IconButton(
                      tooltip: 'Next chapter',
                      onPressed:
                          p.chapter + 1 == p.chapters.length &&
                              p.index + 1 == p.markers.length
                          ? null
                          : () => p.navigate(1),
                      icon: const Icon(Icons.skip_next),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    _menu<double>(
                      '${s.speed}×',
                      [.5, .75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3],
                      (v) => '$v×',
                      (v) {
                        s.speed = v;
                        s.save();
                        p.command('speed', {'speed': v});
                      },
                    ),
                    for (final back in [true, false])
                      _menu<int>(
                        '${back ? '−' : '+'}${back ? s.back : s.forward}s',
                        [5, 10, 15, 20, 30, 45, 60],
                        (v) => '$v seconds',
                        (v) {
                          p.configureSkip(back, v);
                        },
                      ),
                    _menu<int>(
                      left == null
                          ? 'Sleep timer'
                          : display.enabled
                          ? 'Sleep ${(left.clamp(0, 86400000) / 60000).ceil()} min'
                          : 'Sleep ${_time(left.clamp(0, 86400000))}',
                      [0, 5, 10, 15, 30, 45, 60, 90],
                      (v) => v == 0 ? 'Off' : '$v minutes',
                      (v) => v == 0
                          ? p.cancelSleep()
                          : p.sleep(Duration(minutes: v)),
                    ),
                  ],
                ),
                ExpansionTile(
                  key: PageStorageKey('chapters:${p.book!.id}'),
                  title: const Text('Chapters'),
                  children: [
                    for (int i = 0; i < p.markers.length; i++)
                      for (final marker in p.markers[i])
                        ListTile(
                          selected: i == p.index && marker == c,
                          title: Text(marker.title),
                          trailing: Text(_time(marker.start)),
                          onTap: () => p.seek(i, marker.start),
                        ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
