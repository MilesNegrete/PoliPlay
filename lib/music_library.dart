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

  Future<void> _add(LibraryMediaFile song) async {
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
    if (selected == null || !mounted) return;
    queue.addToPlaylist(selected, song);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Saved to $selected')));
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
      final names =
          groups.keys
              .where(
                (name) =>
                    name.toLowerCase().contains(query) ||
                    groups[name]!.any((song) => song.matches(query)),
              )
              .toList()
            ..sort();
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
      if (_view == _View.albums) {
        songs.sort(
          (a, b) => a.number == b.number
              ? a.name.compareTo(b.name)
              : a.number.compareTo(b.number),
        );
      }
      final showGroups = grouped && _group == null;
      final count = showGroups ? names.length : songs.length;
      final inset = MediaQuery.sizeOf(context).width < 760 ? 20.0 : 38.0;
      return ListView.builder(
        padding: EdgeInsets.fromLTRB(inset, 22, inset, 38),
        itemCount: count + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Music',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
                ),
                const SizedBox(height: 12),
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
                    fillColor: Colors.white,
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
                        showCheckmark: false,
                        selectedColor: const Color(0xFFB9EF6A),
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
                  Text(
                    query.isNotEmpty ? 'No matches.' : 'No tracks available.',
                  ),
              ],
            );
          }
          if (showGroups) {
            final name = names[index - 1];
            return ListTile(
              leading: Icon(switch (_view) {
                _View.artists => Icons.person_outline,
                _View.albums => Icons.album_outlined,
                _ => Icons.queue_music,
              }),
              title: Text(name),
              subtitle: Text('${groups[name]!.length} tracks'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _show(_view, name),
            );
          }
          final song = songs[index - 1];
          return MediaMenu(
            edit: () => widget.org?.edit(
              context,
              'music',
              song.path,
              mediaFields(song),
            ),
            child: Card(
              color: Colors.white,
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                leading: Icon(
                  queue.current?.path == song.path
                      ? Icons.equalizer
                      : Icons.music_note_outlined,
                  color: const Color(0xFF617E3E),
                ),
                title: Text(
                  song.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Tooltip(
                  message: song.path,
                  child: Text(
                    song.artist == null && song.album == null
                        ? song.path
                        : '${song.artistName} · ${song.albumName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                onTap: () {
                  if (_view == _View.queue) {
                    queue.jump(source.indexOf(song));
                  } else {
                    widget.onPlay(song, songs);
                  }
                },
                trailing: PopupMenuButton<String>(
                  tooltip: 'Song options',
                  onSelected: (action) {
                    switch (action) {
                      case 'add':
                        _add(song);
                      case 'next':
                        queue.playNext(song);
                      case 'remove':
                        queue.removeFromPlaylist(_group!, song);
                      case 'dequeue':
                        queue.removeFromQueue(song);
                    }
                  },
                  itemBuilder: (_) => [
                    if (queue.current?.path != song.path)
                      const PopupMenuItem(
                        value: 'next',
                        child: Text('Play next'),
                      ),
                    const PopupMenuItem(
                      value: 'add',
                      child: Text('Add to playlist'),
                    ),
                    if (_view == _View.playlists)
                      const PopupMenuItem(
                        value: 'remove',
                        child: Text('Remove from playlist'),
                      ),
                    if (_view == _View.queue &&
                        queue.current?.path != song.path)
                      const PopupMenuItem(
                        value: 'dequeue',
                        child: Text('Remove from queue'),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}
