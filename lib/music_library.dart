import 'library_actions.dart';
import 'media_serial.dart';
import 'media_details.dart';
import 'eink.dart';
import 'artwork.dart';
import 'organization.dart';

import 'package:material_ui/material_ui.dart';

import 'media_scanner.dart';
import 'music_queue.dart';

enum _View { songs, albums, artists, playlists, queue }

class MusicLibrary extends StatefulWidget {
  const MusicLibrary({
    super.key,
    this.org,
    required this.files,
    required this.queue,
    required this.onPlay,
  });

  final List<LibraryMediaFile> files;
  final MusicQueue queue;
  final void Function(LibraryMediaFile, List<LibraryMediaFile>) onPlay;

  final Organization? org;
  @override
  State<MusicLibrary> createState() => _MusicLibraryState();
}

class _MusicLibraryState extends State<MusicLibrary> {
  final _search = TextEditingController();
  _View _view = _View.songs;
  String? _group;
  MusicQueue get queue => widget.queue;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _show(_View view, [String? group]) {
    setState(() {
      _view = view;
      _group = group;
      _search.clear();
    });
  }

  Future<void> _delete(String name) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete “$name”?'),
        content: const Text('The songs will stay in your library.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm == true && mounted) {
      queue.deletePlaylist(name);
      _show(_View.playlists);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: queue,
    builder: (context, _) {
      final query = _search.text.trim().toLowerCase();
      final groups = <String, List<LibraryMediaFile>>{};
      if (_view == _View.playlists) {
        for (final name in queue.playlists) {
          groups[name] = queue.playlist(name);
        }
      } else if (_view == _View.albums || _view == _View.artists) {
        for (final song in widget.files) {
          final name = _view == _View.albums ? song.albumName : song.artistName;
          (groups[name] ??= []).add(song);
        }
      }
      final grouped = _view != _View.songs && _view != _View.queue;
      final sort = widget.org?.musicSort ?? 'Title';
      final names =
          groups.keys
              .where(
                (name) =>
                    name.toLowerCase().contains(query) ||
                    groups[name]!.any((song) => song.matches(query)),
              )
              .toList();
      if (sort == 'Last listened to' && widget.org != null) {
        int latest(String name) => groups[name]!.fold<int>(0, (best, song) {
          final opened = widget.org!.openedAt('music', song.path);
          return opened > best ? opened : best;
        });
        names.sort((a, b) {
          final recency = latest(b).compareTo(latest(a));
          return recency != 0
              ? recency
              : a.toLowerCase().compareTo(b.toLowerCase());
        });
      } else {
        names.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      }
      final source = _view == _View.queue
          ? queue.order
          : grouped
          ? groups[_group] ?? <LibraryMediaFile>[]
          : widget.files;
      final songs = source
          .where(
            (song) =>
                (widget.org?.visible('music', song.path) ?? true) &&
                song.matches(query),
          )
          .toList();
      if (_view == _View.albums && sort != 'Last listened to') {
        songs.sort(
          (a, b) => a.number == b.number
              ? a.name.compareTo(b.name)
              : a.number.compareTo(b.number),
        );
      } else if (_view != _View.queue &&
          (_view != _View.playlists || sort == 'Last listened to') &&
          widget.org != null) {
        songs.sort(widget.org!.compareMusic);
      }
      final showGroups = grouped && _group == null;
      final count = showGroups ? names.length : songs.length;
      final inset = MediaQuery.sizeOf(context).width < 760 ? 20.0 : 38.0;
      final grid =
          !showGroups && widget.org?.artworkViews.contains('music') == true;
      Widget row(BuildContext context, int index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Search songs, albums and artists',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.clear),
                          onPressed: () => setState(_search.clear),
                        ),
                  filled: true,
                  fillColor: display.palette.card,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final view in _View.values)
                    ChoiceChip(
                      label: Text(switch (view) {
                        _View.songs => 'Songs',
                        _View.albums => 'Albums',
                        _View.artists => 'Artists',
                        _View.playlists => 'Playlists',
                        _View.queue => 'Queue',
                      }),
                      selected: _view == view,
                      showCheckmark: display.enabled,
                      selectedColor: display.palette.accent,
                      onSelected: (_) => _show(view),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (_group != null)
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Back to list',
                      onPressed: () => _show(_view),
                      icon: const Icon(Icons.arrow_back),
                    ),
                    Expanded(
                      child: Text(
                        _group!,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 17,
                        ),
                      ),
                    ),
                    if (_view == _View.playlists)
                      IconButton(
                        tooltip: 'Delete playlist',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _delete(_group!),
                      ),
                  ],
                ),
              if (grouped && _group == null) ...[
                if (names.isEmpty)
                  Text(
                    _view == _View.playlists && query.isEmpty
                        ? 'Choose Add to playlist from a song’s menu to create your first playlist.'
                        : 'No matches.',
                  ),
              ] else if (songs.isEmpty)
                Text(query.isNotEmpty ? 'No matches.' : 'No tracks available.'),
            ],
          );
        }
        if (showGroups) {
          final name = names[index - 1];
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: display.palette.card,
              borderRadius: BorderRadius.circular(14),
              child: ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: display.palette.line),
                ),
                leading: Icon(switch (_view) {
                  _View.artists => Icons.person_outline,
                  _View.albums => Icons.album_outlined,
                  _ => Icons.queue_music,
                }, color: display.palette.accentInk),
                title: Text(
                  name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text('${groups[name]!.length} tracks'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _show(_view, name),
              ),
            ),
          );
        }
        final song = songs[index - 1];
        void play() {
          if (_view == _View.queue) {
            queue.jump(source.indexOf(song));
          } else {
            widget.onPlay(song, songs);
          }
        }

        void edit() => widget.org?.edit(
          context,
          'music',
          song.path,
          mediaFields(song),
          media: widget.files,
        );
        final fileActions = LibraryActions.items(context, {song.path});
        void handle(String action) {
          for (final (label, callback) in fileActions) {
            if (label == action) return callback();
          }
          switch (action) {
            case 'edit':
              edit();
            case 'next':
              queue.playNext(song);
            case 'add':
              addTracksToPlaylist(context, queue, [song]);
            case 'remove':
              queue.removeFromPlaylist(_group!, song);
            case 'dequeue':
              queue.removeFromQueue(song);
          }
        }

        List<PopupMenuEntry<String>> options() => [
          if (queue.current?.path != song.path)
            const PopupMenuItem(value: 'next', child: Text('Play next')),
          const PopupMenuItem(value: 'add', child: Text('Add to playlist')),
          if (_view == _View.playlists)
            const PopupMenuItem(
              value: 'remove',
              child: Text('Remove from playlist'),
            ),
          if (_view == _View.queue && queue.current?.path != song.path)
            const PopupMenuItem(
              value: 'dequeue',
              child: Text('Remove from queue'),
            ),
          for (final (label, _) in fileActions)
            PopupMenuItem(value: label, child: Text(label)),
        ];
        if (grid) {
          Future<void> openMenu(Offset point) async {
            final overlay =
                Overlay.of(context).context.findRenderObject()! as RenderBox;
            final result = await showMenu<String>(
              context: context,
              position: RelativeRect.fromRect(
                overlay.globalToLocal(point) & Size.zero,
                Offset.zero & overlay.size,
              ),
              items: [
                const PopupMenuItem(
                  value: 'edit',
                  child: Text('Edit Metadata'),
                ),
                ...options(),
              ],
            );
            if (context.mounted && result != null) handle(result);
          }

          return GestureDetector(
            onLongPressStart: (d) => openMenu(d.globalPosition),
            onSecondaryTapUp: (d) => openMenu(d.globalPosition),
            child: MediaDetails.file(
              song,
              prefix: mediaPrefix(song, widget.org?.data['music:${song.path}']),
              child: ArtworkTile(
                song.path,
                'music',
                song.displayName,
                onTap: play,
              ),
            ),
          );
        }
        return MediaMenu(
          paths: {song.path},
          edit: edit,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: display.palette.card,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: play,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: display.palette.line),
                  ),
                  child: Row(
                    children: [
                      Stack(
                        children: [
                          Artwork(song.path, 'music', size: 48),
                          if (queue.current?.path == song.path)
                            Positioned(
                              bottom: 0,
                              right: 0,
                              child: ColoredBox(
                                color: display.palette.card,
                                child: Icon(
                                  Icons.equalizer,
                                  color: display.palette.accentInk,
                                  size: 16,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              song.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: display.palette.ink,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Tooltip(
                              message: song.path,
                              child: Text(
                                '${song.artistName} · ${song.albumName}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: display.palette.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      MediaDetails.file(
                        song,
                        prefix: mediaPrefix(
                          song,
                          widget.org?.data['music:${song.path}'],
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Song options',
                        onSelected: handle,
                        itemBuilder: (_) => options(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      }

      return CustomScrollView(
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(inset, 22, inset, 0),
            sliver: SliverToBoxAdapter(child: row(context, 0)),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(inset, 0, inset, 38),
            sliver: grid
                ? SliverGrid.builder(
                    gridDelegate: artworkLayout('music'),
                    itemCount: count,
                    itemBuilder: (ctx, i) => row(ctx, i + 1),
                  )
                : SliverList.builder(
                    itemCount: count,
                    itemBuilder: (ctx, i) => row(ctx, i + 1),
                  ),
          ),
        ],
      );
    },
  );
}

Future<bool> addTracksToPlaylist(
  BuildContext context,
  MusicQueue queue,
  List<LibraryMediaFile> tracks,
) async {
  String name = '';
  final selected = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Add to playlist'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final list in queue.playlists)
                ListTile(
                  leading: const Icon(Icons.queue_music),
                  title: Text(list),
                  onTap: () => Navigator.pop(context, list),
                ),
              TextField(
                autofocus: queue.playlists.isEmpty,
                decoration: const InputDecoration(
                  labelText: 'New playlist name',
                ),
                onChanged: (value) => name = value.trim(),
                onSubmitted: (_) {
                  if (name.isNotEmpty) Navigator.pop(context, name);
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (name.isNotEmpty) Navigator.pop(context, name);
          },
          child: const Text('Create and add'),
        ),
      ],
    ),
  );
  if (selected == null || !context.mounted) return false;
  queue.addTracks(selected, tracks);
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text('Saved to $selected')));
  return true;
}
