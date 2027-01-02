import 'library_actions.dart';
import 'auto_sync.dart';
import 'pair_store.dart';
import 'progress_sync.dart';
import 'sync_users.dart';
import 'wifi_page.dart';
import 'match_dialog.dart';
import 'media_serial.dart';
import 'media_details.dart';
import 'eink.dart';
import 'about_poliplay.dart';
import 'device.dart';
import 'device_setup.dart';

import 'package:flutter/services.dart' show LogicalKeyboardKey;

import 'book_organizer.dart';
import 'diagnostics.dart';
import 'folder_setup.dart';
import 'catalog.dart';
import 'artwork.dart';
import 'book_cover.dart';
import 'organization.dart';

import 'dart:async';

import 'package:flutter/services.dart' show MethodChannel, PlatformException;

import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'android_library.dart';
import 'audiobooks.dart';
import 'audiobook_view.dart';
import 'epub_scanner.dart';
import 'epub_reader_page.dart';
import 'pdf_reader_page.dart';
import 'cbz_reader_page.dart';
import 'photo_scanner.dart';
import 'media_scanner.dart';
import 'library_scanner.dart';
import 'library_store.dart';
import 'work_pool.dart';
import 'music_player_page.dart';
import 'music_queue.dart';
import 'music_library.dart';
import 'reader_state_store.dart';
import 'notes_library.dart';
import 'linked_quote.dart';
import 'book_notes.dart';
import 'media_link.dart';
import 'media_note_controls.dart';
import 'media_notes.dart';
import 'video_history.dart';
import 'video_page.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await display.initialize();
  runApp(PoliPlayApp(initialFile: Platform.isLinux ? args.firstOrNull : null));
}

Color get _ink => display.palette.ink;
Color get _muted => display.palette.muted;
Color get _paper => display.palette.paper;
Color get _card => display.palette.card;
Color get _line => display.palette.line;
Color get _accentInk => display.palette.accentInk;
Color get _wash => display.palette.wash;

class PoliPlayApp extends StatelessWidget {
  const PoliPlayApp({super.key, this.initialFile});
  final String? initialFile;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: display,
      builder: (context, _) => MaterialApp(
        themeAnimationDuration: display.reduced
            ? Duration.zero
            : kThemeAnimationDuration,
        builder: (context, child) {
          final media = MediaQuery.of(context);
          final d = display.device;
          final theme = Theme.of(context);
          return MediaQuery(
            data: media.copyWith(
              disableAnimations: display.reduced || media.disableAnimations,
              textScaler: d.has(DeviceOption.largeText)
                  ? media.textScaler.clamp(minScaleFactor: 1.2)
                  : media.textScaler,
            ),
            child: DisplayScope(
              notifier: display,
              child: Theme(
                data: theme.copyWith(
                  visualDensity: d.has(DeviceOption.largeControls)
                      ? const VisualDensity(horizontal: 2, vertical: 2)
                      : theme.visualDensity,
                  materialTapTargetSize: d.has(DeviceOption.largeControls)
                      ? MaterialTapTargetSize.padded
                      : theme.materialTapTargetSize,
                  splashFactory: display.reduced
                      ? NoSplash.splashFactory
                      : theme.splashFactory,
                  pageTransitionsTheme: display.reduced
                      ? instantTransitions
                      : theme.pageTransitionsTheme,
                ),
                child: child!,
              ),
            ),
          );
        },
        title: 'PoliPlay',
        localizationsDelegates: const [videoLocalizations],
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        home:
            Platform.isLinux ||
                Platform.isWindows ||
                Platform.isAndroid ||
                Platform.isIOS ||
                Platform.isMacOS
            ? MusicShell(
                builder: (queue) =>
                    HomePage(queue: queue, initialFile: initialFile),
              )
            : const HomePage(),
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    this.initialFile,
    this.queue,
    this.libraryStore,
    this.readerStateStore,
    this.notesStore = const NotesStore(),
  });

  final String? initialFile;
  final LibraryStore? libraryStore;
  final ReaderStateStore? readerStateStore;
  final NotesStore notesStore;

  final MusicQueue? queue;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _search = TextEditingController();
  _Section _section = _Section.home;
  String? _detailPath;
  bool _sidebarCollapsed = false;
  late final org = Organization(
    _libraryStore.organizationFile,
    () {
      if (!mounted) return;
      setState(() {});
      widget.queue?.setLibrary(_songs);
    },
    (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save organization: $error')),
        );
      }
    },
  );
  List<EpubBook> get editions => _books.map(org.book).toList();
  Set<String>? selection;
  List<_Section> get sections => _Section.values
      .where((v) => v == _Section.home || !org.hiddenSections.contains(v.name))
      .toList();
  Future<void> manageSections() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('Library sections'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final item in _Section.values.skip(1))
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(item.label),
                    value: sections.contains(item),
                    onChanged: (show) {
                      if (show == true) {
                        org.hiddenSections.remove(item.name);
                      } else {
                        org.hiddenSections.add(item.name);
                      }
                      if (!sections.contains(_section)) {
                        _selectNav(_Section.home);
                      }
                      org.save();
                      update(() {});
                    },
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }

  bool get audioSection =>
      _section == _Section.music || _section == _Section.podcasts;
  String get mediaKey => audioSection ? 'music' : _section.name;
  bool podcast(LibraryMediaFile f) =>
      mediaPrefix(f, org.data['music:${f.path}']) == 'P';

  List<LibraryMediaFile> get selectable =>
      (audioSection
              ? _songs.where(
                  (f) => podcast(f) == (_section == _Section.podcasts),
                )
              : _mediaFiles.where((f) => f.kind == MediaKind.video))
          .where((f) => org.visible(mediaKey, f.path))
          .toList();
  bool get _showShelfBar {
    if (_section == _Section.home || _section == _Section.audiobooks) {
      return false;
    }
    if (selection != null || org.filters.containsKey(mediaKey)) return true;
    return switch (_section) {
      _Section.books => _books.isNotEmpty,
      _Section.notes => true,
      _Section.pictures => _photos.isNotEmpty,
      _Section.video => _mediaFiles.any((f) => f.kind == MediaKind.video),
      _Section.music || _Section.podcasts => selectable.isNotEmpty,
      _ => false,
    };
  }

  bool get _scrollsInternally =>
      selection != null ||
      !_isLoadingLibrary &&
          switch (_section) {
            _Section.books => _books.isNotEmpty,
            _Section.pictures => _photos.isNotEmpty,
            _Section.video =>
              _mediaFiles.any((f) => f.kind == MediaKind.video) ||
                  org.filters.containsKey('video'),
            _Section.music ||
            _Section.podcasts => widget.queue != null && _songs.isNotEmpty,
            _ => false,
          };
  void toggleBook(String path) => setState(() {
    final paths = selection ??= {};
    if (!paths.add(path)) paths.remove(path);
  });
  void toggleBooks(Iterable<String> paths) => setState(() {
    final selected = selection ??= {};
    final group = paths.toList();
    if (group.every(selected.contains)) {
      selected.removeAll(group);
    } else {
      selected.addAll(group);
    }
  });
  String? get _organizeRoot {
    final books = [
      for (final book in _books)
        if (selection == null || selection!.contains(book.path)) book,
    ];
    if (books.isEmpty) return null;
    for (final folder in _folderPaths) {
      final prefix = folder.endsWith(Platform.pathSeparator)
          ? folder
          : '$folder${Platform.pathSeparator}';
      if (books.every(
        (book) => book.path == folder || book.path.startsWith(prefix),
      )) {
        return folder;
      }
    }
    return null;
  }

  bool get canOrganize =>
      (Platform.isMacOS || Platform.isLinux || Platform.isWindows) &&
      _organizeRoot != null &&
      _books.isNotEmpty &&
      !_isScanning &&
      !transferring &&
      !_isLoadingLibrary;

  Future<void> organizeBooks([Set<String>? selected]) async {
    if (!canOrganize) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BookOrganizer(
        root: _organizeRoot!,
        books: editions
            .where((b) => selected == null || selected.contains(b.path))
            .toList(),
        record: _recordMoves,
      ),
    );
  }

  Future<void> _recordMoves(Map<String, String> paths) async {
    final last = _lastSelected;
    final next = _libraryIndex.relocatingBooks(paths);
    setState(() {
      _libraryIndex = next;
      _showLibrary(next.library);
      selection = null;
      Artwork.clearCache();
      if (last != null && last.kind == 'book' && paths.containsKey(last.path)) {
        _lastSelected = _ContinueItem.fromJson({
          ...last.toJson(),
          'path': paths[last.path],
        });
      }
    });
    org.moveBooks(paths);
    final links = _shelf.links;
    links.linked.updateAll((id, path) => paths[path] ?? path);
    links.rejected.updateAll(
      (id, set) => set.map((path) => paths[path] ?? path).toSet(),
    );
    _shelf.save();
    await Future.wait([
      org.saved,
      _shelf.saved,
      _readerStateStore.moveBooks(paths),
      _libraryStore.saveIndex(next),
      moveBookCovers(paths),
    ]);
  }

  Widget shelfBar() {
    final selected = selection;
    if (selected != null && _section != _Section.books) {
      final files = selectable;
      return Row(
        children: [
          IconButton(
            tooltip: 'Cancel selection',
            onPressed: () => setState(() => selection = null),
            icon: const Icon(Icons.close),
          ),
          Expanded(
            child: Text(
              '${selected.length} selected',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: () =>
                setState(() => selected.addAll(files.map((f) => f.path))),
            child: const Text('Select all'),
          ),
          PopupMenuButton<String>(
            enabled: selected.isNotEmpty,
            tooltip: 'Selected media',
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'edit', child: Text('Edit Metadata')),
              const PopupMenuItem(value: 'shelf', child: Text('Add to Shelf')),
              if (_section == _Section.video)
                const PopupMenuItem(
                  value: 'series',
                  child: Text('Add to Series'),
                ),
              if (audioSection) ...[
                PopupMenuItem(
                  value: 'move',
                  child: Text(
                    _section == _Section.music
                        ? 'Move to Podcasts'
                        : 'Move to Music',
                  ),
                ),
                if (widget.queue != null)
                  const PopupMenuItem(
                    value: 'playlist',
                    child: Text('Add to playlist'),
                  ),
                if (widget.queue != null)
                  const PopupMenuItem(
                    value: 'play',
                    child: Text('Play selected'),
                  ),
              ],
              ..._fileOptions(selected),
            ],
            onSelected: (action) async {
              if (action == 'removeItems') return _removeItems(selected);
              if (action == 'reveal') {
                return LibraryActions.reveal(context, selected.single);
              }
              if (action == 'edit') {
                final saved = selected.length == 1
                    ? await () {
                        final file = files.firstWhere(
                          (f) => f.path == selected.single,
                        );
                        final fields = _section == _Section.video
                            ? {
                                'Title': org.title(
                                  'video',
                                  file.path,
                                  file.displayName,
                                ),
                              }
                            : mediaFields(file);
                        return org.edit(
                          context,
                          mediaKey,
                          file.path,
                          fields,
                          media: audioSection ? _songs : const [],
                        );
                      }()
                    : await org.editBatch(
                        context,
                        mediaKey,
                        selected,
                        media: audioSection ? _songs : const [],
                      );
                if (!saved) return;
              } else if (action == 'shelf' || action == 'series') {
                if (!await org.batch(
                  context,
                  [],
                  selected,
                  action == 'series' ? 'Series' : 'Shelf',
                  kind: mediaKey,
                )) {
                  return;
                }
              } else if (action == 'move') {
                for (final path in selected) {
                  (org.data['music:$path'] ??= {})['Podcast'] =
                      (_section == _Section.music).toString();
                }
                org.save();
              } else {
                final tracks = files
                    .where((f) => selected.contains(f.path))
                    .toList();
                if (action == 'playlist') {
                  if (!await addTracksToPlaylist(
                    context,
                    widget.queue!,
                    tracks,
                  )) {
                    return;
                  }
                } else {
                  await _openMediaFile(tracks.first, from: tracks);
                }
              }
              if (mounted) setState(() => selection = null);
            },
          ),
        ],
      );
    }
    if (selected != null) {
      return Row(
        children: [
          IconButton(
            tooltip: 'Cancel selection',
            onPressed: () => setState(() => selection = null),
            icon: const Icon(Icons.close),
          ),
          Expanded(
            child: Text(
              '${selected.length} selected',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: () => setState(
              () => selected.addAll(
                (editions.where((b) => org.visible('books', b.path)).toList()
                      ..sort(org.compareBooks))
                    .map((b) => b.path),
              ),
            ),
            child: const Text('Select all'),
          ),
          PopupMenuButton<String>(
            enabled: selected.isNotEmpty,
            tooltip: 'Add selected books',
            icon: const Icon(Icons.playlist_add),
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'edit',
                child: Text('Edit Metadata'),
              ),
              if (selected.length == 1)
                const PopupMenuItem(
                  value: 'audio',
                  child: Text('Linked audiobooks'),
                ),
              if (canOrganize)
                const PopupMenuItem(
                  value: 'organize',
                  child: Text('Organize files'),
                ),
              for (final field in ['Series', 'Shelf'])
                PopupMenuItem(value: field, child: Text('Add to $field')),
              ..._fileOptions(selected),
            ],
            onSelected: (field) async {
              if (field == 'removeItems') return _removeItems(selected);
              if (field == 'reveal') {
                return LibraryActions.reveal(context, selected.single);
              }
              if (field == 'audio') {
                final book = editions.firstWhere(
                  (b) => b.path == selected.single,
                );
                setState(() => selection = null);
                await _linkedAudio(book);
                return;
              }
              if (field == 'organize') {
                await organizeBooks(selected);
                return;
              }
              if (field == 'edit') {
                final books = editions;
                final saved = selected.length == 1
                    ? await () {
                        final book = books.firstWhere(
                          (b) => b.path == selected.single,
                        );
                        return org.edit(context, 'books', book.path, {
                          'Title': book.title,
                          'Author': book.author ?? '',
                          'Series': book.fields['series'] ?? '',
                        }, books: books);
                      }()
                    : await org.editBatch(
                        context,
                        'books',
                        selected,
                        books: books,
                      );
                if (saved && mounted) setState(() => selection = null);
                return;
              }
              if (await org.batch(context, editions, selected, field) &&
                  mounted) {
                setState(() => selection = null);
              }
            },
          ),
        ],
      );
    }

    final kind = mediaKey;
    final grid = org.artworkViews.contains(kind);
    final sortMenu = switch (_section) {
      _Section.books => (
        tooltip: 'Sort books',
        current: org.sort,
        options: Organization.sorts,
        apply: (String v) => org.sort = v,
      ),
      _Section.video => (
        tooltip: 'Sort videos',
        current: org.videoSort,
        options: Organization.videoSorts,
        apply: (String v) => org.videoSort = v,
      ),
      _Section.music => (
        tooltip: 'Sort music',
        current: org.musicSort,
        options: Organization.musicSorts,
        apply: (String v) => org.musicSort = v,
      ),
      _Section.podcasts => (
        tooltip: 'Sort podcasts',
        current: org.musicSort,
        options: Organization.musicSorts,
        apply: (String v) => org.musicSort = v,
      ),
      _Section.pictures => (
        tooltip: 'Sort pictures',
        current: org.pictureSort,
        options: Organization.pictureSorts,
        apply: (String v) => org.pictureSort = v,
      ),
      _ => null,
    };
    final names = org.choices(kind, 'Shelf');
    final filter = org.filters[kind];
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
      child: Row(
        children: [
          const Icon(Icons.shelves, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButton<String>(
              isExpanded: true,
              underline: const SizedBox(),
              value: filter ?? '',
              items: [
                const DropdownMenuItem(value: '', child: Text('All shelves')),
                for (final name in {...names, ?filter})
                  DropdownMenuItem(
                    value: name,
                    child: Text(name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) => setState(() {
                if (v == null || v.isEmpty) {
                  org.filters.remove(kind);
                } else {
                  org.filters[kind] = v;
                }
              }),
            ),
          ),
          if (_section == _Section.books && canOrganize)
            IconButton(
              tooltip: 'Organize book files',
              icon: const Icon(Icons.drive_file_move_outline),
              onPressed: () => organizeBooks(),
            ),
          if (sortMenu != null)
            PopupMenuButton<String>(
              tooltip: sortMenu.tooltip,
              initialValue: sortMenu.current,
              onSelected: (v) {
                sortMenu.apply(v);
                org.save();
              },
              itemBuilder: (_) => [
                for (final sort in sortMenu.options)
                  PopupMenuItem(value: sort, child: Text('Sort by $sort')),
              ],
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    const Icon(Icons.sort),
                    if (MediaQuery.sizeOf(context).width >= 430) ...[
                      const SizedBox(width: 6),
                      Text(sortMenu.current),
                    ],
                  ],
                ),
              ),
            ),
          if (const {
            _Section.books,
            _Section.music,
            _Section.video,
          }.contains(_section))
            IconButton(
              tooltip: grid ? 'Show list' : 'Show artwork only',
              icon: Icon(
                grid ? Icons.view_list_outlined : Icons.grid_view_rounded,
              ),
              onPressed: () => org.toggleArtwork(kind),
            ),
        ],
      ),
    );
  }

  final _history = VideoHistory();
  late final Future<void> _historyReady = _loadHistory();
  Future<void> _loadHistory() async {
    try {
      await _history.load(await _libraryStore.videoFile());
      if (mounted) setState(() {});
    } catch (error) {
      debugPrint('Could not load video history: $error');
    }
  }

  final _shelf = AudioShelf();
  late final _player = BookPlayer(_shelf, widget.queue);
  List<LibraryMediaFile> get _songs => [
    for (final file in _mediaFiles)
      if (file.kind != MediaKind.video && !_shelf.contains(file))
        file.kind == MediaKind.music
            ? file
            : LibraryMediaFile(
                path: file.path,
                name: file.name,
                kind: MediaKind.music,
              ),
  ].map(org.song).toList();

  void _classify(LibraryMediaFile file, bool book) {
    _player.close();
    final queue = widget.queue;
    if (book && queue?.current?.path == file.path) {
      if (!Platform.isLinux) {
        unawaited(playbackChannel.invokeMethod<void>('stop'));
      }
      queue!.stop();
    }
    setState(() => _shelf.classify(file, book));
    queue?.setLibrary(_songs);
    if (queue?.suspended == true) queue!.resumeMusic();
  }

  final _epubScanner = EpubScanner();
  late final _libraryScanner = LibraryScanner(books: _epubScanner);
  late final _libraryStore = widget.libraryStore ?? LibraryStore();
  AndroidLibraryIndex _libraryIndex = const AndroidLibraryIndex();
  late final _readerStateStore = widget.readerStateStore ?? ReaderStateStore();
  List<EpubBook> _books = const [];
  List<LibraryPhoto> _photos = const [];
  List<LibraryMediaFile> _mediaFiles = const [];
  Map<String, dynamic> _wordsByDay = const {};
  Map<String, double> _startedBooks = {};
  _ContinueItem? _lastSelected;
  String _statsPeriod = 'week';
  String? _scannedFolderPath;
  Set<String> _unavailable = {};
  int _accessCheck = 0;
  AppLifecycleListener? _folderLife;
  List<String> get _folderPaths =>
      _libraryIndex.folders.map((f) => f.folderPath).nonNulls.toList();
  bool _isPickingFolder = false;
  bool _isScanning = false;
  int _scanFound = 0;
  bool _isLoadingLibrary = true;

  @override
  void initState() {
    super.initState();
    _folderLife = AppLifecycleListener(
      onResume: () {
        unawaited(_sync?.tick());
        if (!_isLoadingLibrary && !_isScanning && !_isPickingFolder) {
          unawaited(_refreshFolderAccess());
        }
      },
    );
    widget.queue?.addListener(_trackChanged);
    widget.queue?.openQuote = _openQuote;
    widget.queue?.openMediaLink = _openMediaLink;
    unawaited(_historyReady);
    _restoreLibrary().then((_) async {
      if (!mounted) return;
      unawaited(_initializeSync());
      final d = display.device;
      if (Platform.isAndroid && !d.complete) {
        await _setup();
      }
      if (!mounted) return;
      _selectNav(
        sections.where((v) => v.name == d.start).firstOrNull ?? _Section.home,
      );
      if (mounted && widget.initialFile != null) {
        await _openLocalFile(File(widget.initialFile!).absolute);
        return;
      }
      if (!mounted || !(Platform.isAndroid || Platform.isIOS)) return;
      _incoming.setMethodCallHandler((_) => _receive());
      _receive();
    });
  }

  @override
  void dispose() {
    if (Platform.isAndroid || Platform.isIOS) {
      _incoming.setMethodCallHandler(null);
    }
    _search.dispose();
    _sync?.dispose();
    _folderLife?.dispose();
    widget.queue?.removeListener(_trackChanged);
    _player.dispose();
    super.dispose();
  }

  bool _restoringQueue = false;
  String? _lastPlayedTrack;
  int _lastPlayRequest = 0;

  void _trackChanged() {
    if (widget.queue?.suspended == false && _player.book != null) {
      _player.close();
    }
    final queue = widget.queue;
    final track = queue?.current;
    if (!_restoringQueue &&
        track != null &&
        queue != null &&
        !queue.suspended &&
        track.kind == MediaKind.music &&
        (track.path != _lastPlayedTrack ||
            queue.playRequest != _lastPlayRequest)) {
      _lastPlayedTrack = track.path;
      _lastPlayRequest = queue.playRequest;
      org.recordOpened('music', track.path);
    }
    // Background playback should not replace a book or photo on Home.
    if (track != null &&
        _lastSelected?.kind == 'music' &&
        _lastSelected?.path != track.path) {
      unawaited(
        _rememberSelection(
          _ContinueItem(kind: 'music', path: track.path, title: track.name),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    context.dependOnInheritedWidgetOfExactType<DisplayScope>();
    final width =
        MediaQuery.sizeOf(context).width -
        MediaQuery.paddingOf(context).horizontal;
    final layout = display.device.resolve(width);
    final hinge = dividingHinge(context);
    final vertical =
        hinge != null &&
        hinge.height > hinge.width &&
        hinge.left >= 228 &&
        width - hinge.right >= 300;
    final compact =
        !vertical && (layout == InterfaceLayout.mobile || width < 720);
    final rail = vertical
        ? hinge.left - MediaQuery.paddingOf(context).left
        : layout == InterfaceLayout.tablet
        ? 200.0
        : 228.0;
    final sidebar = vertical || (!compact && !_sidebarCollapsed);
    return CallbackShortcuts(
      bindings: {
        for (final (i, item) in sections.indexed)
          SingleActivator(
            LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i),
            control: true,
          ): () =>
              _selectNav(item),
        const SingleActivator(LogicalKeyboardKey.comma, control: true): () =>
            _setup(settings: true),
        const SingleActivator(LogicalKeyboardKey.space, control: true): () {
          if (_player.book != null) {
            _player.command(_player.playing ? 'pause' : 'play');
          } else {
            MusicPlayerPage.togglePlayback();
          }
        },
      },
      child: Focus(
        autofocus: true,
        child: PopScope(
          canPop: selection == null && _section == _Section.home,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop &&
                ModalRoute.of(context)?.willHandlePopInternally == true) {
              Navigator.pop(context);
              return;
            }
            if (!didPop) {
              setState(() {
                if (selection != null) {
                  selection = null;
                } else {
                  _search.clear();
                  _section = _Section.home;
                }
              });
            }
          },
          child: Padding(
            padding: hinge != null && !vertical && hinge.width > hinge.height
                ? EdgeInsets.only(
                    bottom: MediaQuery.sizeOf(context).height - hinge.top,
                  )
                : EdgeInsets.zero,
            child: Scaffold(
              drawer: compact && Platform.isAndroid
                  ? Drawer(
                      child: SafeArea(
                        child: Builder(
                          builder: (ctx) => _SideNavigation(
                            sections: sections,
                            selected: _section,
                            onSelect: (v) {
                              Navigator.pop(ctx);
                              _selectNav(v);
                            },
                          ),
                        ),
                      ),
                    )
                  : null,
              body: SafeArea(
                child: Row(
                  children: [
                    if (sidebar)
                      SizedBox(
                        width: rail,
                        child: _SideNavigation(
                          sections: sections,
                          selected: _section,
                          onSelect: _selectNav,
                        ),
                      ),
                    if (vertical) SizedBox(width: hinge.width),
                    Expanded(
                      key: const ValueKey('library-content'),
                      child: Column(
                        children: [
                          _TopBar(
                            wifi: _wifiSync,
                            sidebar: sidebar,
                            toggleSidebar: () => setState(
                              () => _sidebarCollapsed = !_sidebarCollapsed,
                            ),
                            settings: () => _setup(settings: true),
                            folders: _manageFolders,
                            diagnostics: _showDiagnostics,
                            compact: compact,
                            title: _section.label,
                            transfer: transfer,
                            manage: manageSections,
                            selectBooks:
                                (_section == _Section.books &&
                                        _books.isNotEmpty ||
                                    (audioSection ||
                                            _section == _Section.video) &&
                                        selectable.isNotEmpty)
                                ? () => setState(() => selection = {})
                                : null,
                            onScanFolder: _scanFolder,
                          ),
                          if (_showShelfBar) shelfBar(),
                          if (_isScanning &&
                              !_isLoadingLibrary &&
                              (_section == _Section.home
                                  ? _books.isNotEmpty ||
                                        _photos.isNotEmpty ||
                                        _mediaFiles.isNotEmpty
                                  : _sectionHasItems))
                            Padding(
                              padding: EdgeInsets.fromLTRB(
                                compact ? 20 : 38,
                                8,
                                compact ? 20 : 38,
                                0,
                              ),
                              child: Text(
                                _scanFound == 0
                                    ? 'Scanning for media…'
                                    : 'Scanning for media… $_scanFound found',
                                style: TextStyle(color: _muted, fontSize: 13),
                              ),
                            ),
                          if (_sectionHasItems &&
                              selection == null &&
                              (_section == _Section.books ||
                                  _section == _Section.video ||
                                  _section == _Section.pictures ||
                                  (audioSection && widget.queue == null)))
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                              ),
                              child: TextField(
                                controller: _search,
                                onChanged: (_) => setState(() {}),
                                decoration: InputDecoration(
                                  prefixIcon: const Icon(Icons.search),
                                  hintText:
                                      'Search ${_section.label.toLowerCase()}',
                                  suffixIcon: _search.text.isEmpty
                                      ? null
                                      : IconButton(
                                          tooltip: 'Clear search',
                                          icon: const Icon(Icons.clear),
                                          onPressed: () =>
                                              setState(_search.clear),
                                        ),
                                ),
                              ),
                            ),
                          Expanded(
                            child: _scrollsInternally
                                ? Center(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 1440,
                                      ),
                                      child: _sectionBody(),
                                    ),
                                  )
                                : SingleChildScrollView(
                                    key: PageStorageKey(_section),
                                    padding: EdgeInsets.fromLTRB(
                                      compact ? 20 : 38,
                                      22,
                                      compact ? 20 : 38,
                                      38,
                                    ),
                                    child: Center(
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 1440,
                                        ),
                                        child: _sectionBody(),
                                      ),
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              bottomNavigationBar:
                  compact && !Platform.isAndroid && sections.length > 1
                  ? NavigationBar(
                      labelBehavior: width < 480
                          ? NavigationDestinationLabelBehavior.onlyShowSelected
                          : NavigationDestinationLabelBehavior.alwaysShow,
                      selectedIndex: sections.indexOf(_section),
                      onDestinationSelected: (index) =>
                          _selectNav(sections[index]),
                      backgroundColor: _paper,
                      destinations: [
                        for (final section in sections)
                          NavigationDestination(
                            icon: Icon(section.icon),
                            label: section.label,
                          ),
                      ],
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }

  void _selectNav(_Section section) => setState(() {
    selection = null;
    _search.clear();
    _section = sections.contains(section) ? section : _Section.home;
  });

  bool get _sectionHasItems => switch (_section) {
    _Section.books => _books.isNotEmpty,
    _Section.pictures => _photos.isNotEmpty,
    _Section.music || _Section.podcasts => _songs.isNotEmpty,
    _Section.video => _mediaFiles.any((file) => file.kind == MediaKind.video),
    _Section.audiobooks => _mediaFiles.any(_shelf.contains),
    _ => false,
  };

  Widget _sectionBody() =>
      LibraryActions(remove: _removeItems, child: _sectionContent());

  Widget _sectionContent() {
    final query = selection == null ? _search.text.trim().toLowerCase() : '';
    const noMatches = Center(child: Text('No matches.'));
    if (selection != null && _section != _Section.books) {
      final files = selectable;
      return ListView.builder(
        itemCount: files.length,
        itemBuilder: (_, i) {
          final f = files[i];
          return CheckboxListTile(
            value: selection!.contains(f.path),
            onChanged: (_) => toggleBook(f.path),
            title: Text(org.title(mediaKey, f.path, f.displayName)),
            subtitle: Text(
              f.folder ?? f.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          );
        },
      );
    }
    if (_section == _Section.notes) {
      return NotesLibrary(
        org: org,
        store: widget.notesStore,
        onQuote: _openQuote,
        onMediaLink: _openMediaLink,
      );
    }
    if (_section == _Section.home) {
      if (_isScanning &&
          _books.isEmpty &&
          _photos.isEmpty &&
          _mediaFiles.isEmpty) {
        return _ScanningLibrary(found: _scanFound);
      }
      if (Platform.isAndroid &&
          !_isLoadingLibrary &&
          _folderPaths.isEmpty &&
          !org.setupDismissed) {
        return FolderWelcome(choose: _scanFolder, skip: _dismissSetup);
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_unavailable.isNotEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Folder access needed',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'Check your storage or reconnect ${folderLabel(_unavailable.first)}. Your library entries are saved.',
                    ),
                    TextButton(
                      onPressed: _manageFolders,
                      child: const Text('Review folders'),
                    ),
                  ],
                ),
              ),
            ),
          _HomeDashboard(
            wordsRead: _wordsReadForPeriod,
            period: _statsPeriod,
            onPeriodChanged: _changeStatsPeriod,
            photoCount: _photos.length,
            bookCount: _books.length,
            lastSelected: _lastSelected,
            onContinue: _continueLastSelected,
            onScanFolder: _scanFolder,
            onOpenSection: (label) {
              final match = sections.where((s) => s.label == label);
              if (match.isNotEmpty) _selectNav(match.first);
            },
            browse: [
              for (final section in sections)
                if (section != _Section.home) (section.label, section.icon),
            ],
            isLoading: _isLoadingLibrary,
          ),
        ],
      );
    }
    if (_isLoadingLibrary) return const _ScanningLibrary();
    if (_isScanning && !_sectionHasItems) {
      return _ScanningLibrary(found: _scanFound);
    }
    if (_section == _Section.books && _books.isNotEmpty) {
      final books = editions
          .where(
            (book) =>
                query.isEmpty ||
                [
                  book.title,
                  ?book.author,
                  book.path,
                  ?book.fields['series'],
                ].any((text) => text.toLowerCase().contains(query)),
          )
          .toList();
      if (query.isNotEmpty && !books.any((b) => org.visible('books', b.path))) {
        return noMatches;
      }
      return LayoutBuilder(
        builder: (context, limits) {
          final canPreview =
              limits.maxWidth >= 780 &&
              selection == null &&
              display.device.resolve(MediaQuery.sizeOf(context).width) !=
                  InterfaceLayout.mobile;
          final detail = canPreview
              ? books
                    .where(
                      (book) =>
                          book.path == _detailPath &&
                          org.visible('books', book.path),
                    )
                    .firstOrNull
              : null;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _BookList(
                  selection: selection,
                  toggle: toggleBook,
                  toggleGroup: toggleBooks,
                  org: org,
                  books: books,
                  progress: _bookProgress,
                  onOpen: _openBook,
                  viewSeries: _viewSeries,
                  preview: canPreview
                      ? (book) => setState(() => _detailPath = book.path)
                      : null,
                ),
              ),
              if (detail != null)
                SizedBox(
                  width: 300,
                  child: ListView(
                    padding: const EdgeInsets.all(18),
                    children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: IconButton(
                          tooltip: 'Close details',
                          onPressed: () => setState(() => _detailPath = null),
                          icon: const Icon(Icons.close),
                        ),
                      ),
                      Center(
                        child: Artwork(
                          detail.path,
                          detail.format,
                          size: 150,
                          placeholder: detail.title,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        detail.title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      if (detail.author != null) Text(detail.author!),
                      const SizedBox(height: 12),
                      SerialLabel(
                        detail.path,
                        bookPrefix(detail.fields['identifier']),
                      ),
                      TextButton(
                        onPressed: () => _linkedAudio(detail),
                        child: const Text('Linked audiobooks'),
                      ),
                      const Text('File location'),
                      SelectableText(detail.path),
                      const SizedBox(height: 12),
                      Text(
                        [
                          detail.format.toUpperCase(),
                          if (detail.wordCount > 0) '${detail.wordCount} words',
                        ].join(' · '),
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () => _openBook(detail),
                        child: const Text('Read book'),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      );
    }
    if (_section == _Section.pictures && _photos.isNotEmpty) {
      final photos =
          [
                for (final f in _photos)
                  if (org.visible('pictures', f.path))
                    LibraryPhoto(
                      path: f.path,
                      name: org.title('pictures', f.path, f.name),
                    ),
              ]
              .where(
                (photo) =>
                    photo.name.toLowerCase().contains(query) ||
                    photo.path.toLowerCase().contains(query),
              )
              .toList()
            ..sort(org.comparePictures);
      if (photos.isEmpty && query.isNotEmpty) return noMatches;
      return _PhotoGrid(org: org, photos: photos, onOpen: _openPhoto);
    }
    if (_section == _Section.audiobooks) {
      return AudiobookView(
        org: org,
        onRead: _openBook,
        editions: editions,
        player: _player,
        files: [
          for (final f in _mediaFiles)
            _shelf.contains(f) ? org.song(f, kind: 'audiobooks') : f,
        ],
        classify: _classify,
        onStart: _startBook,
      );
    }
    if (_section == _Section.video) {
      final videos = {
        for (final file in _mediaFiles)
          if (file.kind == MediaKind.video && org.visible('video', file.path))
            file.path: LibraryMediaFile(
              path: file.path,
              kind: file.kind,
              name: file.name,
              title: org.title('video', file.path, file.name),
              folder: file.folder,
            ),
      };
      if (query.isNotEmpty) {
        videos.removeWhere(
          (_, file) =>
              !file.matches(query) &&
              !org
                  .videoSeries(file)
                  .toLowerCase()
                  .contains(query.trim().toLowerCase()),
        );
        if (videos.isEmpty) return noMatches;
      }
      final recent = [
        for (final path in _history.recent)
          if (videos[path] case final file?) file,
      ];
      if (videos.isNotEmpty || org.filters.containsKey('video')) {
        return CustomScrollView(
          key: PageStorageKey(
            'videos-${org.videoSort}-${org.artworkViews.contains('video')}',
          ),
          slivers: [
            if (recent.isNotEmpty && !org.artworkViews.contains('video'))
              _MediaFileList(
                org: org,
                title: 'Continue Watching',
                files: recent,
                kind: MediaKind.video,
                onOpen: _openMediaFile,
                history: _history,
              ),
            for (final group
                in org
                    .videoGroups(videos.values, recent: _history.recent)
                    .entries) ...[
              if (org.videoSort == 'Series' &&
                  org.artworkViews.contains('video'))
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                    child: Text(
                      group.key.isEmpty ? 'Standalone videos' : group.key,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              _MediaFileList(
                org: org,
                title: org.videoSort != 'Series'
                    ? 'All videos'
                    : group.key.isEmpty
                    ? 'Standalone videos'
                    : group.key,
                files: group.value,
                kind: MediaKind.video,
                onOpen: _openMediaFile,
              ),
            ],
          ],
        );
      }
    }
    if (audioSection) {
      final songs = selectable;
      if (songs.isEmpty && _section == _Section.podcasts) {
        return _EmptyLibrary(
          section: _section,
          onScanFolder: _scanFolder,
          detail: 'Scan a Podcasts folder or choose Select in Music to move episodes here.',
        );
      }
      if (_songs.isNotEmpty) {
        final queue = widget.queue;
        if (queue == null) {
          final matches = songs.where((song) => song.matches(query)).toList()
            ..sort(org.compareMusic);
          if (matches.isEmpty && query.isNotEmpty) return noMatches;
          return _MediaFileList(
            org: org,
            title: _section.label,
            files: matches,
            kind: MediaKind.music,
            onOpen: _openMediaFile,
          );
        }
        return MusicLibrary(
          org: org,
          files: songs,
          queue: queue,
          onPlay: (song, songs) => _openMediaFile(song, from: songs),
        );
      }
    }
    return _EmptyLibrary(section: _section, onScanFolder: _scanFolder);
  }

  Future<void> _restoreLibrary() async {
    try {
      await org.load();
    } catch (error) {
      debugPrint('Could not load organization: $error');
    }
    if (!mounted) return;
    setState(() {});
    try {
      _libraryIndex = await _libraryStore.loadIndex();
      final snapshot = _libraryIndex.folders.isEmpty
          ? null
          : _libraryIndex.library;
      unawaited(_checkFolders());
      if (widget.queue != null) {
        await _shelf.restore(await _libraryStore.audiobookFile());
      }
      final readerState = await _readerStateStore.load();
      if (!mounted) return;
      _wordsByDay = readerState.wordsByDay;
      _startedBooks = {...readerState.started};
      _statsPeriod =
          const {'week', 'month', 'year'}.contains(readerState.statsPeriod)
          ? readerState.statsPeriod
          : 'week';
      final selected = readerState.lastSelected;
      if (selected != null) {
        try {
          _lastSelected = _ContinueItem.fromJson(selected);
        } catch (_) {
          _lastSelected = null;
        }
      }
      final restored = snapshot;
      if (restored != null) {
        setState(() => _showLibrary(restored));
      }
      if (widget.queue != null) {
        final file = await _libraryStore.musicFile();
        if (!mounted) return;
        _restoringQueue = true;
        try {
          await widget.queue!.restore(file);
        } finally {
          _restoringQueue = false;
          _lastPlayedTrack = widget.queue?.current?.path;
          _lastPlayRequest = widget.queue?.playRequest ?? 0;
        }
        if (mounted && restored != null && Platform.isWindows) {
          unawaited(_indexMusic(restored));
        }
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not restore the saved library. Reconnect the folder or scan it again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoadingLibrary = false);
    }
  }

  Future<void> _indexMusic(LibrarySnapshot snapshot) async {
    if (!snapshot.mediaFiles.any(
      (file) => file.kind == MediaKind.music && !file.indexed,
    )) {
      return;
    }
    if (!mounted || _mediaFiles != snapshot.mediaFiles || _isScanning) return;
    final tagged = await mapLimit(
      snapshot.mediaFiles,
      4,
      (file) => file.readTags(),
    );
    if (!mounted || _mediaFiles != snapshot.mediaFiles || _isScanning) return;
    final next = _libraryIndex.replacingMedia(tagged);
    setState(() {
      _libraryIndex = next;
      _showLibrary(next.library);
    });
    try {
      await _libraryStore.saveIndex(next);
    } on FileSystemException catch (error) {
      debugPrint('Could not cache music tags: $error');
    }
  }

  void _showLibrary(LibrarySnapshot snapshot) {
    _books = snapshot.books;
    _photos = snapshot.photos;
    _mediaFiles = snapshot.mediaFiles;
    widget.queue?.setLibrary(_songs);
    _scannedFolderPath = snapshot.folderPath;
  }

  int get _wordsReadForPeriod {
    final now = DateTime.now();
    final start = switch (_statsPeriod) {
      'month' => DateTime(now.year, now.month),
      'year' => DateTime(now.year),
      _ => DateTime(now.year, now.month, now.day - (now.weekday - 1)),
    };
    var total = 0;
    for (final entry in _wordsByDay.entries) {
      final day = DateTime.tryParse(entry.key);
      final value = entry.value;
      if (day != null && !day.isBefore(start) && value is num) {
        total += value.toInt();
      }
    }
    return total;
  }

  Future<void> _changeStatsPeriod(String period) async {
    setState(() => _statsPeriod = period);
    try {
      await _readerStateStore.saveStatsPeriod(period);
    } catch (_) {}
  }

  Map<String, double> get _bookProgress {
    final progress = {..._startedBooks};
    final selected = _lastSelected;
    if (selected?.kind == 'book') {
      progress.putIfAbsent(selected!.path, () => 0.0001);
    }
    return progress;
  }

  Future<void> _refreshReaderStats() async {
    final state = await _readerStateStore.load();
    if (mounted) {
      setState(() {
        _wordsByDay = state.wordsByDay;
        _startedBooks = {...state.started};
      });
    }
  }

  Future<void> _rememberSelection(_ContinueItem item) async {
    setState(() => _lastSelected = item);
    try {
      await _readerStateStore.saveLastSelected(item.toJson());
    } catch (_) {}
  }

  Future<void> _openQuote(LinkedQuote quote) async {
    final movedPath = org.quotePaths.entries
        .where((e) => LinkedQuote.sourceKey(e.key) == quote.source)
        .firstOrNull
        ?.value;
    final book = _books
        .where(
          (b) =>
              b.path == movedPath ||
              LinkedQuote.sourceKey(AndroidLibrary.documentKey(b.path)) ==
                  quote.source,
        )
        .firstOrNull;
    if (book == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text(missingEdition)));
      return;
    }
    await _openBook(book, quote: quote);
  }

  LibraryMediaFile? _mediaBySource(String source) {
    for (final file in _mediaFiles) {
      if (mediaSourceKey(file.path) == source) return file;
    }
    return null;
  }

  LibraryPhoto? _photoBySource(String source) {
    for (final photo in _photos) {
      if (mediaSourceKey(photo.path) == source) return photo;
    }
    return null;
  }

  AudioBook? _audiobookBySource(String source) {
    for (final book in _shelf.books(_mediaFiles)) {
      if (LinkedQuote.sourceKey(book.id) == source) return book;
    }
    return null;
  }

  Future<void> _openMediaLink(MediaLink link) async {
    if (!link.valid) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text(missingMedia)));
      return;
    }
    if (link.isPhoto) {
      final photo = _photoBySource(link.source);
      if (photo == null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text(missingMedia)));
        return;
      }
      await _openPhoto(photo);
      return;
    }
    if (link.kind == 'audiobook') {
      final book = _audiobookBySource(link.source);
      final index =
          book?.files.indexWhere(
            (file) => mediaSourceKey(file.path) == link.file,
          ) ??
          -1;
      if (book == null || index < 0) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text(missingMedia)));
        return;
      }
      await _startBook(book, followLink: true);
      if (!mounted) return;
      for (var i = 0; i < 50 && _player.busy; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      if (!mounted || _player.book?.id != book.id) return;
      await _player.seek(index, link.milliseconds!);
      final queue = widget.queue;
      if (queue != null && !queue.fullScreen) queue.toggleFullScreen();
      return;
    }
    final file = _mediaBySource(link.source);
    if (file == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text(missingMedia)));
      return;
    }
    final start = Duration(milliseconds: link.milliseconds ?? 0);
    if (link.kind == 'video' ||
        file.kind == MediaKind.video ||
        Platform.isIOS) {
      await _openMediaFile(file, confirmed: true, startAt: start);
      return;
    }
    final queue = widget.queue;
    if (queue != null) {
      queue.select(file, from: _songs, offset: start.inMilliseconds);
      if (!queue.fullScreen) queue.toggleFullScreen();
      return;
    }
    await _openMediaFile(file, startAt: start);
  }

  Future<void> _countBookWords(EpubBook book, String localPath) async {
    try {
      final words = await _epubScanner.countWords(localPath);
      if (words <= 0 || !mounted) return;
      final counted = book.copyWith(wordCount: words);
      setState(() {
        _books = [
          for (final current in _books)
            current.path == book.path ? counted : current,
        ];
      });
      if (!_isScanning) {
        _libraryIndex = _libraryIndex.replacingBook(counted);
        unawaited(_libraryStore.saveIndex(_libraryIndex).catchError((_) {}));
      }
    } catch (_) {}
  }

  void _viewSeries(String series) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => StatefulBuilder(
          builder: (page, refresh) {
            final members =
                editions.where((b) => b.fields['series'] == series).toList()
                  ..sort(org.compare);
            final progress = _bookProgress;
            final front = members.isEmpty
                ? null
                : org.frontBook(members, progress);
            final pinned = org.seriesCovers[series];
            void choose(String? path) {
              org.setSeriesCover(series, path);
              refresh(() {});
            }

            return Scaffold(
              backgroundColor: _paper,
              appBar: AppBar(title: Text(series)),
              body: SafeArea(
                child: GridView.builder(
                  padding: const EdgeInsets.all(16),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 420,
                    mainAxisExtent: 316,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 16,
                  ),
                  itemCount: members.length,
                  itemBuilder: (_, i) {
                    final book = members[i];
                    final top = book.path == front?.path;
                    final fixed = pinned == book.path;
                    final started = (progress[book.path] ?? 0) > 0;
                    Future<void> read() async {
                      await _openBook(book);
                      if (page.mounted) refresh(() {});
                    }

                    return Material(
                      key: ValueKey(book.path),
                      color: _card,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: top ? _ink : _line,
                          width: top ? 2 : 1,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                PopupMenuButton<int>(
                                  tooltip: 'Change series position',
                                  initialValue: i,
                                  onSelected: (to) {
                                    org.move(members, i, to);
                                    refresh(() {});
                                  },
                                  itemBuilder: (_) => [
                                    for (var n = 0; n < members.length; n++)
                                      PopupMenuItem(
                                        value: n,
                                        child: Text('#${n + 1}'),
                                      ),
                                  ],
                                  child: Row(
                                    children: [
                                      Text('#${i + 1}'),
                                      const Icon(Icons.arrow_drop_down),
                                    ],
                                  ),
                                ),
                                const Spacer(),
                                if (top)
                                  const Flexible(
                                    child: Text(
                                      'On top',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                IconButton(
                                  tooltip: fixed
                                      ? 'Use automatic cover'
                                      : 'Set as top cover',
                                  icon: Icon(
                                    fixed
                                        ? Icons.push_pin
                                        : Icons.push_pin_outlined,
                                  ),
                                  onPressed: () =>
                                      choose(fixed ? null : book.path),
                                ),
                              ],
                            ),
                            Expanded(
                              child: InkWell(
                                onTap: read,
                                child: Column(
                                  children: [
                                    Expanded(
                                      child: Center(
                                        child: Artwork(
                                          book.path,
                                          book.format,
                                          size: 140,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      book.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: _ink,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    if (book.author != null)
                                      Text(
                                        book.author!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(color: _muted),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            FilledButton.tonal(
                              onPressed: read,
                              child: Text(started ? 'Continue' : 'Read'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _openBook(EpubBook book, {LinkedQuote? quote}) async {
    final String localPath;
    try {
      localPath = await AndroidLibrary.localFile(book.path);
      if ((book.format == 'pdf' || book.format == 'cbz') &&
          quote == null &&
          !await File(localPath).exists()) {
        throw FileSystemException(
          book.format == 'cbz'
              ? 'Comic unavailable. Reconnect the drive or rescan the library if you moved the file.'
              : 'PDF unavailable. Reconnect the drive or rescan the library if you moved the file.',
        );
      }
      if (quote != null && !await File(localPath).exists()) {
        throw const FileSystemException(missingEdition);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              quote == null
                  ? 'Could not open this book: $error'
                  : missingEdition,
            ),
          ),
        );
      }
      return;
    }
    if (!mounted) return;
    var selectedBook = book;
    if (book.format == 'epub' && book.wordCount == 0) {
      unawaited(_countBookWords(book, localPath));
    }
    selectedBook = org.book(selectedBook);
    _startedBooks[selectedBook.path] =
        _startedBooks[selectedBook.path] ?? 0.0001;
    org.recordOpened('books', selectedBook.path);
    unawaited(_readerStateStore.markStarted(selectedBook.path));
    await _rememberSelection(
      _ContinueItem(
        kind: 'book',
        path: selectedBook.path,
        title: selectedBook.title,
        author: selectedBook.author,
        wordCount: selectedBook.wordCount,
        format: selectedBook.format,
      ),
    );
    if (!mounted) return;
    var next = nextSeriesBook(selectedBook, editions, org);
    bool? advance;
    widget.queue?.setReading(true);
    try {
      advance = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => StatefulBuilder(
            builder: (context, refresh) {
              void saveMetadata(Map<String, String> changes) {
                org.updateBook(selectedBook, editions, changes);
                refresh(() {
                  selectedBook = org.book(selectedBook);
                  next = nextSeriesBook(selectedBook, editions, org);
                });
              }

              if (selectedBook.format == "pdf") {
                return PdfReaderPage(
                  onMetadata: saveMetadata,
                  nextTitle: next?.title,
                  quote: quote,
                  path: localPath,
                  title: selectedBook.title,
                  source: AndroidLibrary.documentKey(selectedBook.path),
                  libraryPath: selectedBook.path,
                );
              }
              if (selectedBook.format == "cbz") {
                return CbzReaderPage(
                  nextTitle: next?.title,
                  quote: quote,
                  path: localPath,
                  title: selectedBook.title,
                  source: AndroidLibrary.documentKey(selectedBook.path),
                  libraryPath: selectedBook.path,
                );
              }
              return EpubReaderPage(
                onMetadata: saveMetadata,
                nextTitle: selectedBook.format == 'epub' ? next?.title : null,
                source: AndroidLibrary.documentKey(selectedBook.path),
                quote: quote,
                isMobi: selectedBook.format == "mobi",
                path: localPath,
                title: selectedBook.title,
                author: selectedBook.author,
                wordCount: selectedBook.wordCount,
                libraryPath: selectedBook.path,
              );
            },
          ),
        ),
      );
    } finally {
      if (mounted) widget.queue?.setReading(false);
    }
    if (mounted) org.recordOpened('books', selectedBook.path);
    await _refreshReaderStats();
    unawaited(_sync?.tick());
    if (mounted && advance == true && next != null) await _openBook(next!);
  }

  Future<void> _openPhoto(LibraryPhoto photo) async {
    org.recordOpened('pictures', photo.path);
    await _rememberSelection(
      _ContinueItem(kind: 'photo', path: photo.path, title: photo.name),
    );
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PhotoViewer(
          photo: photo,
          onQuote: _openQuote,
          onMediaLink: _openMediaLink,
        ),
      ),
    );
  }

  bool _settingUp = false;
  Future<void> _setup({bool settings = false}) async {
    if (_settingUp || !mounted) return;
    _settingUp = true;
    final d = display.device;
    if (dividingHinge(context) != null) {
      d.detected.add(DeviceOption.folding);
      if (!d.customized) d.options.add(DeviceOption.folding);
    }
    try {
      final result = await Navigator.of(context, rootNavigator: true)
          .push<SetupResult>(
            MaterialPageRoute(
              builder: (_) => DeviceSetup(
                settings: settings,
                sections: {
                  for (final item in _Section.values) item.name: item.label,
                },
                hidden: org.hiddenSections,
                saveSections: () {
                  if (!sections.contains(_section)) _selectNav(_Section.home);
                  org.save();
                },
              ),
            ),
          );
      if (!mounted) return;
      if (!sections.contains(_section)) _selectNav(_Section.home);
      if (result != null) {
        if (Platform.isAndroid) _dismissSetup();
        if (result == SetupResult.add) await _scanFolder();
        if (result == SetupResult.manage) await _manageFolders();
      }
    } finally {
      _settingUp = false;
      if (settings && mounted && (Platform.isAndroid || Platform.isIOS)) {
        unawaited(_receive());
      }
    }
  }

  static const _incoming = MethodChannel('poliplay/open');
  Future<void> _receive() async {
    if (_settingUp) return;
    if (Platform.isAndroid &&
        !_isScanning &&
        !_isPickingFolder &&
        !transferring) {
      final path = await _incoming.invokeMethod<String>('imports');
      if (!mounted) return;
      if (path != null) await _scanFolder(rescan: path);
      if (!mounted) return;
    }
    final item = await _incoming.invokeMapMethod<String, String>('take');
    if (!mounted || item == null) return;
    Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
    Navigator.of(context).popUntil((r) => r.isFirst);
    final file = LibraryMediaFile(
      path: item['path']!,
      name: item['name']!,
      kind: item['type'] == 'video' ? MediaKind.video : MediaKind.music,
    );
    await _openMediaFile(file, from: [file]);
  }

  Future<void> _linkedAudio(EpubBook book) async {
    final audio = await chooseAudiobook(
      context,
      _shelf,
      book,
      _shelf.books(
        _mediaFiles.map((f) => org.song(f, kind: 'audiobooks')).toList(),
      ),
    );
    if (!mounted || audio == null) return;
    _selectNav(_Section.audiobooks);
    await _startBook(audio);
  }

  Future<void> _startBook(AudioBook book, {bool followLink = false}) async {
    if (_player.book?.id == book.id && _player.error == null) {
      org.recordOpened('audiobooks', book.id);
      final queue = widget.queue;
      if (queue != null && !queue.fullScreen) queue.toggleFullScreen();
      return;
    }
    final mark = _shelf.resume(book);
    if (!followLink &&
        Platform.isAndroid &&
        (mark.index > 0 || mark.offset > 0)) {
      final resume = await chooseResume(
        context,
        book.title,
        'part ${mark.index + 1} at ${Duration(milliseconds: mark.offset).toString().split(".").first}',
      );
      if (!mounted || resume == null) return;
      if (!resume) _shelf.finish(book);
    }
    org.recordOpened('audiobooks', book.id);
    _rememberSelection(
      _ContinueItem(kind: 'audiobook', path: book.id, title: book.title),
    );
    await _player.start(book);
  }

  Future<void> _openLocalFile(File file) async {
    final path = file.path;
    final name = file.uri.pathSegments.last;
    try {
      final exists = await file.exists();
      if (!mounted) return;
      if (exists) {
        if (EpubScanner.formatOf(name) != null) {
          final book =
              _books.where((b) => b.path == path).firstOrNull ??
              await _epubScanner.readBook(path);
          if (mounted) await _openBook(book);
          return;
        }
        if (PhotoScanner.supports(name)) {
          await _openPhoto(LibraryPhoto(path: path, name: name));
          return;
        }
        final kind = MediaScanner.kindFor(name);
        if (kind != null) {
          // Standalone M4B files use the Linux audio player.
          final track = LibraryMediaFile(
            path: path,
            name: name,
            kind: kind == MediaKind.audiobook ? MediaKind.music : kind,
          );
          await _openMediaFile(track, from: [track], confirmed: true);
          return;
        }
      }
    } catch (error) {
      debugPrint('File launch failed: $error');
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not open $name')));
    }
  }

  Future<void> _openMediaFile(
    LibraryMediaFile file, {
    List<LibraryMediaFile>? from,
    bool confirmed = false,
    Duration? startAt,
  }) async {
    if (file.kind == MediaKind.video || Platform.isIOS) {
      final choice = !confirmed && file.kind == MediaKind.video
          ? await chooseVideo(context)
          : VideoChoice.video;
      if (!mounted || choice == null) return;
      await _historyReady;
      if (!mounted ||
          (startAt == null && ModalRoute.of(context)?.isCurrent != true)) {
        return;
      }
      final queue = widget.queue;
      if (choice == VideoChoice.audio && Platform.isAndroid && queue != null) {
        if (queue.current?.path == file.path && !queue.suspended) {
          await MusicPlayerPage.pauseForVideo();
          if (!mounted) return;
        }
        org.recordOpened('video', file.path);
        queue.videoHistory = _history;
        queue.showVideo = () => _openMediaFile(file, confirmed: true);
        queue.select(
          file,
          from: [file],
          offset: (startAt ?? _history.resume(file.path)).inMilliseconds,
        );
        return;
      }
      if (_player.book != null) {
        await _player.command('pause');
      } else {
        await MusicPlayerPage.pauseForVideo();
      }
      if (!mounted ||
          (startAt == null && ModalRoute.of(context)?.isCurrent != true)) {
        return;
      }
      org.recordOpened('video', file.path);
      final route = MaterialPageRoute<void>(
        builder: (_) => VideoPage(
          file: file,
          history: _history,
          audioOnly: choice == VideoChoice.audio,
          startAt: startAt,
          onQuote: _openQuote,
          onMediaLink: _openMediaLink,
        ),
      );
      await Navigator.of(context, rootNavigator: true).push(route);
      await route.completed;
      if (mounted) org.recordOpened('video', file.path);
      unawaited(_sync?.tick());
      if (mounted) setState(() {});
      return;
    }
    final playInBanner = widget.queue != null && file.kind == MediaKind.music;
    int? offset = startAt?.inMilliseconds;
    if (startAt == null && Platform.isAndroid && playInBanner) {
      try {
        final mark =
            await playbackChannel.invokeMethod<int>('bookmark', {
              'path': file.path,
            }) ??
            0;
        if (!mounted) return;
        if (mark >= 1000) {
          final resume = await chooseResume(
            context,
            file.displayName,
            Duration(milliseconds: mark).toString().split('.').first,
          );
          if (!mounted || resume == null) return;
          offset = resume ? mark : 0;
        }
      } on PlatformException catch (e) {
        debugPrint('Audio bookmark unavailable: $e');
      }
    }
    final saved = _rememberSelection(
      _ContinueItem(kind: file.kind.name, path: file.path, title: file.name),
    );
    if (playInBanner) {
      widget.queue!.select(
        file,
        from: from ?? (audioSection ? selectable : [file]),
        offset: offset,
      );
    } else if (file.kind == MediaKind.music) {
      org.recordOpened('music', file.path);
    }
    await saved;
    if (!mounted || playInBanner) return;
    if (Platform.isAndroid && file.kind == MediaKind.music) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => MusicPlayerPage(track: file)),
      );
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(
          file.kind == MediaKind.video
              ? Icons.movie_outlined
              : Icons.music_note_outlined,
        ),
        title: Text(file.name),
        content: SelectableText(
          '${file.path}\n\nPlayback is not available yet.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _continueLastSelected() async {
    final selected = _lastSelected;
    if (selected == null) return;
    switch (selected.kind) {
      case 'book':
        final matches = _books.where((item) => item.path == selected.path);
        final book = matches.isEmpty
            ? EpubBook(
                path: selected.path,
                title: selected.title,
                author: selected.author,
                wordCount: selected.wordCount,
                format:
                    selected.format ??
                    EpubScanner.formatOf(selected.path) ??
                    'epub',
              )
            : matches.first;
        await _openBook(book);
        break;
      case 'photo':
        await _openPhoto(
          LibraryPhoto(path: selected.path, name: selected.title),
        );
        break;
      case 'audiobook':
        _selectNav(_Section.audiobooks);
        final book = _shelf
            .books(_mediaFiles)
            .where((b) => b.id == selected.path)
            .firstOrNull;
        if (book != null) {
          await _startBook(book);
        }
        break;
      case 'video':
      case 'music':
        if (selected.kind == 'music' &&
            !_songs.any((f) => f.path == selected.path)) {
          _selectNav(_Section.audiobooks);
          return;
        }
        await _openMediaFile(
          LibraryMediaFile(
            path: selected.path,
            name: selected.title,
            kind: selected.kind == 'video' ? MediaKind.video : MediaKind.music,
          ),
        );
        break;
      default:
        break;
    }
  }

  AutoSync? _sync;
  Future<void>? _syncStarting;
  Future<void> _initializeSync() => _syncStarting ??= _restoreSync();

  Future<void> _restoreSync() async {
    try {
      await _historyReady;
      final users = SyncUsers(await _libraryStore.syncUsersFile());
      await users.load();
      final store = PairStore(await _libraryStore.pairFile());
      await store.load();
      if (!mounted) return;
      final cache = ProgressCache();
      final service = AutoSync(
        users,
        store,
        () => ProgressSync(
          editions,
          _mediaFiles.where((f) => f.kind == MediaKind.video).toList(),
          _readerStateStore,
          _history,
          (f) => mediaPrefix(f, org.data['video:${f.path}']),
          cache: cache,
        ),
        () {
          if (!mounted) return;
          EpubReaderPage.clearRecent();
          unawaited(_refreshReaderStats());
        },
      );
      _sync = service;
      unawaited(service.start());
    } catch (_) {
      _syncStarting = null;
    }
  }

  Future<void> _wifiSync() async {
    if (_isScanning || _isLoadingLibrary || transferring) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Wait for the library to finish updating.'),
        ),
      );
      return;
    }
    await _initializeSync();
    if (!mounted) return;
    final sync = _sync;
    if (sync == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to load local sync settings.')),
      );
      return;
    }
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => WifiPage(sync)));
  }

  bool transferring = false;
  Future<void> transfer(bool importing) async {
    if (transferring || _isScanning || _isLoadingLibrary) return;
    transferring = true;
    Directory? temp;
    try {
      final notes = await widget.notesStore.load();
      final catalog = Catalog(
        org,
        _books,
        _mediaFiles,
        _photos,
        notes,
        _shelf.contains,
        shelf: _shelf,
      );
      String message;
      if (importing) {
        final picked = await FilePicker.pickFile();
        final path = picked?.path;
        if (path == null || !mounted) return;
        await catalog.prepareSerials();
        if (!mounted) return;
        final changes = catalog.edits(path);
        if (changes.isEmpty) {
          message = 'No changes for matching library items.';
        } else {
          final approved = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Import SQLite metadata?'),
              content: Text(
                'Update ${changes.length} matching items? Media files and note text will stay unchanged.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Import'),
                ),
              ],
            ),
          );
          if (approved != true || !mounted) return;
          await org.importChanges(changes);
          message = 'Updated ${changes.length} items.';
        }
      } else {
        temp = await Directory.systemTemp.createTemp('poliplay-');
        final file = File('${temp.path}/catalog.sqlite');
        await catalog.prepareSerials();
        catalog.exportTo(file.path);
        final path = await FilePicker.saveFile(
          fileName: 'PoliPlay.sqlite',
          bytes: await file.readAsBytes(),
        );
        if (path == null) return;
        message = 'Exported ${catalog.items.length} library items.';
      }
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('SQLite transfer failed: $error')),
        );
      }
    } finally {
      transferring = false;
      await temp?.delete(recursive: true);
    }
  }

  void _showDiagnostics() {
    final songs = _songs;
    final episodes = songs.where(podcast).length;
    final counts = {
      'Books': _books.length,
      'Audiobooks': _shelf.books(_mediaFiles).length,
      'Pictures': _photos.length,
      'Music': songs.length - episodes,
      'Podcasts': episodes,
      'Videos': _mediaFiles.where((f) => f.kind == MediaKind.video).length,
    };
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(builder: (_) => DiagnosticsPage(counts: counts)),
    );
  }

  void _dismissSetup() {
    if (org.setupDismissed) return;
    org.setupDismissed = true;
    org.save();
  }

  Future<void> _refreshFolderAccess() async {
    if (Platform.isMacOS) {
      await _libraryStore.restoreMacOSAccess(_libraryIndex);
    }
    await _checkFolders();
  }

  Future<void> _checkFolders() async {
    final id = ++_accessCheck;
    final paths = _folderPaths;
    try {
      final missing = paths.isEmpty
          ? <String>{}
          : Platform.isAndroid
          ? {
              ...await AndroidLibrary.unavailableFolders(
                paths.where(AndroidLibrary.isContentUri).toList(),
              ),
              for (final path in paths)
                if (!AndroidLibrary.isContentUri(path) &&
                    !await Directory(path).exists())
                  path,
            }
          : {
              for (final path in paths)
                if (!await Directory(path).exists()) path,
            };
      if (mounted && id == _accessCheck) setState(() => _unavailable = missing);
    } on PlatformException {
      if (mounted && id == _accessCheck) {
        setState(() => _unavailable = paths.toSet());
      }
    }
  }

  Future<void> _manageFolders() async {
    if (_isLoadingLibrary || _isPickingFolder || _isScanning || transferring) {
      return;
    }
    final choice = await showDialog<FolderChoice>(
      context: context,
      builder: (_) =>
          FolderManager(folders: _folderPaths, unavailable: _unavailable),
    );
    if (choice == null || !mounted) return;
    switch (choice.action) {
      case FolderAction.add:
        await _scanFolder();
      case FolderAction.rescan:
        await _scanFolder(rescan: choice.path);
      case FolderAction.reconnect:
        await _scanFolder(reconnect: choice.path);
      case FolderAction.remove:
        await _removeFolder(choice.path!);
    }
  }

  void _applyRemoval(AndroidLibraryIndex next, bool Function(String?) removed) {
    final queue = widget.queue;
    if (_player.book?.files.any((f) => removed(f.path)) == true) {
      _player.close();
      queue?.resumeMusic();
    }
    if (removed(queue?.current?.path)) {
      if (!Platform.isLinux && queue?.suspended == false) {
        unawaited(
          playbackChannel.invokeMethod<void>('stop').catchError((_) {}),
        );
      }
      queue?.stop();
    }
    Artwork.clearCache();
    setState(() {
      selection = null;
      if (removed(_detailPath)) _detailPath = null;
      _libraryIndex = next;
      _showLibrary(next.library);
      if (removed(_lastSelected?.path)) _lastSelected = null;
    });
  }

  Future<void> _removeItems(Set<String> paths) async {
    final targets = paths.toSet();
    final count = targets.length;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          count == 1
              ? 'Remove from library?'
              : 'Remove $count files from library?',
        ),
        content: Text(
          [
            if (count == 1) targets.single,
            'Your files and notes will stay in place. Rescanning the folder will add the files back.',
          ].join('\n\n'),
        ),
        scrollable: true,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (!mounted || confirm != true) return;
    if (_isScanning || transferring || _isLoadingLibrary || _isPickingFolder) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Wait for the library update to finish, then try again.',
          ),
        ),
      );
      return;
    }
    final next = _libraryIndex.withoutItems(targets);
    setState(() => _isScanning = true);
    try {
      await _libraryStore.saveIndex(next);
      if (!mounted) return;
      _applyRemoval(next, targets.contains);
      await _readerStateStore.clearItemSelection(targets);
    } catch (_) {
      if (mounted) {
        _folderError('Could not finish removing the selected items.');
      }
    } finally {
      if (mounted) setState(() => _isScanning = false);
    }
  }

  List<PopupMenuEntry<String>> _fileOptions(Set<String> selected) => [
    if (selected.length == 1 && LibraryActions.revealLabel != null)
      PopupMenuItem(value: 'reveal', child: Text(LibraryActions.revealLabel!)),
    const PopupMenuItem(
      value: 'removeItems',
      child: Text('Remove from Library'),
    ),
  ];

  Future<void> _removeFolder(String path) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove folder?'),
        content: Text(
          'Remove ${folderLabel(path)} from this library and release its read access? Original files and notes will stay in place.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (!mounted || confirm != true) return;
    final next = _libraryIndex.withoutFolder(path);
    setState(() {
      selection = null;
      _isScanning = true;
    });
    try {
      if (AndroidLibrary.isContentUri(path)) {
        await AndroidLibrary.releaseFolder(path);
      } else {
        await _libraryStore.releaseMacOSAccess(path);
      }
      await _libraryStore.saveIndex(next);
      if (!mounted) return;
      final remaining = {
        for (final book in next.library.books) book.path,
        for (final photo in next.library.photos) photo.path,
        for (final file in next.library.mediaFiles) file.path,
      };
      bool removed(String? uri) {
        if (uri == null || remaining.contains(uri)) return false;
        if (Platform.isAndroid) return uri.startsWith('$path/document/');
        final prefix = path.endsWith(Platform.pathSeparator)
            ? path
            : '$path${Platform.pathSeparator}';
        return uri == path || uri.startsWith(prefix);
      }

      _applyRemoval(next, removed);
      _dismissSetup();
      await _readerStateStore.clearFolderSelection(path);
    } catch (_) {
      if (mounted) {
        _folderError(
          'Could not finish removing the folder. Review its access and try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isScanning = false);
        unawaited(_checkFolders());
      }
    }
  }

  void _folderError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        action: SnackBarAction(label: 'Folders', onPressed: _manageFolders),
      ),
    );
  }

  Future<void> _scanFolder({String? rescan, String? reconnect}) async {
    if (transferring || _isPickingFolder || _isScanning || _isLoadingLibrary) {
      return;
    }

    String? folderPath;
    _isPickingFolder = true;
    try {
      folderPath = Platform.isAndroid
          ? rescan ??
                await AndroidLibrary.pickFolder(
                  reconnect ?? _scannedFolderPath,
                  reconnect: reconnect != null,
                )
          : rescan ??
                (await FilePicker.pickDirectory(
                  dialogTitle: 'Choose a folder to scan for books, audiobooks, photos, videos, and music',
                  initialDirectory: reconnect ?? _scannedFolderPath,
                ))?.toFilePath();
    } catch (error) {
      diagnosticLog.record(DiagnosticEvent.folderPickerFailed);
      if (!mounted) return;
      if (Platform.isAndroid) {
        _folderError(switch (error) {
          PlatformException(code: 'wrong_folder') => 'Choose the original folder to reconnect it. Use Add folder for a different location.',
          PlatformException(code: 'permission_denied') => 'Android could not keep access. Choose a local folder and tap Allow.',
          _ => 'Could not open the Android folder picker. Check that Files is enabled.',
        });
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open the folder picker: $error')),
      );
      return;
    } finally {
      _isPickingFolder = false;
    }
    if (folderPath == null || !mounted) return;

    setState(() {
      selection = null;
      _scanFound = 0;
      _isScanning = true;
    });

    final elapsed = Stopwatch()..start();
    var outcome = DiagnosticEvent.scanCompleted;
    final baseline = _libraryIndex;
    try {
      final previous = baseline.folders
          .where((folder) => folder.folderPath == folderPath)
          .firstOrNull;
      void progress(int found) {
        if (!mounted) return;
        setState(() => _scanFound = found);
      }

      void loadBatch(LibrarySnapshot partial) {
        if (!mounted) return;
        final next = baseline.mergingFolder(partial);
        setState(() {
          _libraryIndex = next;
          _showLibrary(next.library);
        });
      }

      final folder = AndroidLibrary.isContentUri(folderPath)
          ? await _scanAndroidFolder(
              folderPath,
              previous: previous,
              onProgress: progress,
              onBatch: loadBatch,
            )
          : await _libraryScanner.scanFolder(
              folderPath,
              previous: previous,
              onProgress: progress,
              onBatch: loadBatch,
            );
      var next = baseline;
      if (reconnect != null && reconnect != folderPath) {
        next = next.withoutFolder(reconnect);
        if (!Platform.isAndroid) {
          await _libraryStore.releaseMacOSAccess(reconnect);
        }
      }
      next = next.replacingFolder(folder);
      if (!mounted) return;
      setState(() {
        _libraryIndex = next;
        _showLibrary(next.library);
        _isScanning = false;
      });
      _dismissSetup();
      unawaited(_checkFolders());
      if (Platform.isWindows) unawaited(_indexMusic(next.library));
      unawaited(_countLibraryWords(next));
      try {
        await _libraryStore.saveIndex(next);
      } catch (error) {
        outcome = DiagnosticEvent.scanSaveFailed;
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Library scanned, but could not save it: $error'),
          ),
        );
        return;
      }
      if (!mounted) return;
      final count =
          folder.books.length + folder.photos.length + folder.mediaFiles.length;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            count == 0
                ? 'No supported files found. Add a different folder or rescan after adding files.'
                : 'Found $count ${count == 1 ? 'item' : 'items'} in ${folderLabel(folderPath)}.',
          ),
          action: SnackBarAction(label: 'Folders', onPressed: _manageFolders),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      outcome = DiagnosticEvent.scanFailed;
      setState(() {
        _libraryIndex = baseline;
        _showLibrary(baseline.library);
        _isScanning = false;
      });
      if (!_folderPaths.contains(folderPath)) {
        try {
          if (AndroidLibrary.isContentUri(folderPath)) {
            await AndroidLibrary.releaseFolder(folderPath);
          } else {
            await _libraryStore.releaseMacOSAccess(folderPath);
          }
        } on PlatformException catch (_) {}
      }
      if (!mounted) return;
      unawaited(_checkFolders());
      _folderError(
        'Could not scan this folder. Check storage and access, then try again. Your saved library is unchanged.',
      );
    } finally {
      diagnosticLog.record(outcome, duration: elapsed.elapsed);
    }
  }

  Future<void> _countLibraryWords(AndroidLibraryIndex index) async {
    final pending = [
      for (final book in index.library.books)
        if (book.format == 'epub' && book.wordCount == 0) book,
    ];
    if (pending.isEmpty) return;
    final counted = await _libraryScanner.countWords(pending);
    if (!mounted || _isScanning) return;
    var next = _libraryIndex;
    for (final book in counted) {
      if (book.wordCount > 0) next = next.replacingBook(book);
    }
    setState(() {
      _libraryIndex = next;
      _showLibrary(next.library);
    });
    try {
      await _libraryStore.saveIndex(next);
    } on FileSystemException catch (error) {
      debugPrint('Could not cache word counts: $error');
    }
  }

  Future<LibrarySnapshot> _scanAndroidFolder(
    String folderUri, {
    LibrarySnapshot? previous,
    void Function(int found)? onProgress,
    void Function(LibrarySnapshot snapshot)? onBatch,
  }) async {
    final previousBooks = {
      for (final book in previous?.books ?? const <EpubBook>[]) book.path: book,
    };
    final pending = <_AndroidScanFile>[];
    for (final file in await AndroidLibrary.listFiles(folderUri)) {
      if (isIgnoredLibrarySidecar(file.name) ||
          isIgnoredLibrarySidecar(file.uri)) {
        continue;
      }
      final format = EpubScanner.formatOf(file.name, file.mimeType);
      if (format != null) {
        final title = format == 'epub'
            ? EpubScanner.titleFromName(file.name)
            : file.name.replaceFirst(RegExp(r'\.[^.]+$'), '');
        pending.add(
          _AndroidScanFile.book(
            uri: file.uri,
            title: title,
            format: format,
            size: file.size,
            modified: file.modified,
          ),
        );
      } else if (PhotoScanner.supports(file.name)) {
        pending.add(
          _AndroidScanFile.photo(
            LibraryPhoto(
              path: file.uri,
              name: file.name,
              size: file.size,
              modified: file.modified,
            ),
          ),
        );
      } else {
        final kind = MediaScanner.kindFor(file.name, file.mimeType);
        if (kind != null) {
          pending.add(
            _AndroidScanFile.media(
              LibraryMediaFile(
                path: file.uri,
                name: file.name,
                kind: kind,
                folder: file.folder,
                size: file.size,
                modified: file.modified,
              ),
            ),
          );
        }
      }
      onProgress?.call(pending.length);
    }

    final books = <EpubBook>[];
    final photos = <LibraryPhoto>[];
    final media = <LibraryMediaFile>[];
    LibrarySnapshot snapshot() => LibrarySnapshot(
      folderPath: folderUri,
      books: books,
      photos: photos,
      mediaFiles: media,
    );

    await forEachScanBatch(pending, (batch) async {
      final scanned = await mapLimit(
        [
          for (final file in batch)
            if (file.isBook) file,
        ],
        libraryScanBatchSize,
        (file) async {
          final cached = previousBooks[file.uri];
          if (cached != null && cached.sameFile(file.size, file.modified)) {
            return cached;
          }
          try {
            return await _epubScanner.readBook(
              file.uri,
              source: file.uri,
              format: file.format,
              title: file.title,
              size: file.size,
              modified: file.modified,
            );
          } catch (_) {
            return EpubBook(
              path: file.uri,
              title: file.title,
              format: file.format,
              size: file.size,
              modified: file.modified,
            );
          }
        },
      );
      var bookIndex = 0;
      for (final file in batch) {
        if (file.isBook) {
          books.add(scanned[bookIndex++]);
        } else if (file.photo != null) {
          photos.add(file.photo!);
        } else if (file.media != null) {
          media.add(file.media!);
        }
      }
      onBatch?.call(snapshot());
    });
    return snapshot();
  }
}

class _AndroidScanFile {
  const _AndroidScanFile.book({
    required this.uri,
    required this.title,
    required this.format,
    required this.size,
    required this.modified,
  }) : photo = null,
       media = null;

  const _AndroidScanFile.photo(this.photo)
    : uri = '',
      title = '',
      format = '',
      size = 0,
      modified = 0,
      media = null;

  const _AndroidScanFile.media(this.media)
    : uri = '',
      title = '',
      format = '',
      size = 0,
      modified = 0,
      photo = null;

  final String uri;
  final String title;
  final String format;
  final int size;
  final int modified;
  final LibraryPhoto? photo;
  final LibraryMediaFile? media;

  bool get isBook => photo == null && media == null;
}

enum _Section {
  home('Home', Icons.home_rounded),
  books('Books', Icons.menu_book_rounded),
  notes('Notes', Icons.edit_note_rounded),
  audiobooks('Audiobooks', Icons.headphones_rounded),
  pictures('Pictures', Icons.photo_library_outlined),
  music('Music', Icons.music_note_rounded),
  podcasts('Podcasts', Icons.podcasts),
  video('Video', Icons.movie_outlined);

  const _Section(this.label, this.icon);
  final String label;
  final IconData icon;
}

class _ContinueItem {
  const _ContinueItem({
    required this.kind,
    required this.path,
    required this.title,
    this.author,
    this.wordCount = 0,
    this.format,
  });

  final String kind;
  final String path;
  final String title;
  final String? author;
  final int wordCount;
  final String? format;

  factory _ContinueItem.fromJson(Map<String, dynamic> json) => _ContinueItem(
    kind: json['kind'] as String,
    path: json['path'] as String,
    title: json['title'] as String,
    author: json['author'] as String?,
    format: json['format'] as String?,
    wordCount: (json['wordCount'] as num?)?.toInt() ?? 0,
  );

  Map<String, Object?> toJson() => {
    'kind': kind,
    'path': path,
    'title': title,
    'author': author,
    'wordCount': wordCount,
    'format': format,
  };
}

class _HomeDashboard extends StatelessWidget {
  const _HomeDashboard({
    required this.wordsRead,
    required this.period,
    required this.onPeriodChanged,
    required this.photoCount,
    required this.bookCount,
    required this.lastSelected,
    required this.onContinue,
    required this.onScanFolder,
    required this.onOpenSection,
    required this.browse,
    required this.isLoading,
  });

  final int wordsRead;
  final String period;
  final ValueChanged<String> onPeriodChanged;
  final int photoCount;
  final int bookCount;
  final _ContinueItem? lastSelected;
  final VoidCallback onContinue;
  final VoidCallback onScanFolder;
  final ValueChanged<String> onOpenSection;
  final List<(String, IconData)> browse;
  final bool isLoading;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        _greeting(),
        style: TextStyle(
          color: _muted,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 7),
      Text(
        'Your home',
        style: TextStyle(
          fontSize: 29,
          height: 1.1,
          letterSpacing: -1.2,
          fontWeight: FontWeight.w800,
          color: _ink,
        ),
      ),
      const SizedBox(height: 28),
      LayoutBuilder(
        builder: (context, constraints) {
          final periodToggle = SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'week', label: Text('Week')),
              ButtonSegment(value: 'month', label: Text('Month')),
              ButtonSegment(value: 'year', label: Text('Year')),
            ],
            selected: {period},
            onSelectionChanged: (selection) => onPeriodChanged(selection.first),
          );
          final heading = Text(
            'Your activity',
            style: TextStyle(
              color: _ink,
              fontSize: 19,
              fontWeight: FontWeight.w700,
            ),
          );
          if (constraints.maxWidth < 520) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [heading, const SizedBox(height: 12), periodToggle],
            );
          }
          return Row(children: [heading, const Spacer(), periodToggle]);
        },
      ),
      const SizedBox(height: 14),
      LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth >= 660 ? 3 : 1;
          final cardWidth =
              (constraints.maxWidth - (columns - 1) * 12) / columns;
          return Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: cardWidth,
                child: _StatCard(
                  icon: Icons.menu_book_outlined,
                  title:
                      'Words read · ${period == 'week' ? 'this week' : 'this $period'}',
                  value: isLoading ? '…' : _formatCount(wordsRead),
                  caption: 'Estimated from reading progress',
                ),
              ),
              SizedBox(
                width: cardWidth,
                child: _StatCard(
                  icon: Icons.auto_stories_outlined,
                  title: 'Books',
                  value: isLoading ? '…' : _formatCount(bookCount),
                  caption: 'In your scanned library',
                ),
              ),
              SizedBox(
                width: cardWidth,
                child: _StatCard(
                  icon: Icons.photo_library_outlined,
                  title: 'Pictures',
                  value: isLoading ? '…' : _formatCount(photoCount),
                  caption: 'Across your scanned folders',
                ),
              ),
            ],
          );
        },
      ),
      const SizedBox(height: 32),
      Text(
        'Continue',
        style: TextStyle(
          color: _ink,
          fontSize: 19,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 14),
      _ContinueCard(
        item: lastSelected,
        onContinue: onContinue,
        onScanFolder: onScanFolder,
      ),
      const SizedBox(height: 32),
      Text(
        'Browse',
        style: TextStyle(
          color: _ink,
          fontSize: 19,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 14),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final section in browse)
            ActionChip(
              avatar: Icon(section.$2, size: 18, color: _accentInk),
              label: Text(section.$1),
              onPressed: () => onOpenSection(section.$1),
              backgroundColor: _card,
              side: BorderSide(color: _line),
            ),
        ],
      ),
    ],
  );
}

String _formatCount(int value) {
  final digits = value.toString();
  final output = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) output.write(',');
    output.write(digits[i]);
  }
  return output.toString();
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.title,
    required this.value,
    required this.caption,
  });

  final IconData icon;
  final String title;
  final String value;
  final String caption;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 145),
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: _card,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: _line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 18, color: _accentInk),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: _muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 15),
        Text(
          value,
          style: TextStyle(
            color: _ink,
            fontSize: 27,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.7,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          caption,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: _muted, fontSize: 11, height: 1.35),
        ),
      ],
    ),
  );
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({
    required this.item,
    required this.onContinue,
    required this.onScanFolder,
  });

  final _ContinueItem? item;
  final VoidCallback onContinue;
  final VoidCallback onScanFolder;

  @override
  Widget build(BuildContext context) {
    final media = item;
    final icon = switch (media?.kind) {
      'book' => Icons.menu_book_outlined,
      'photo' => Icons.photo_outlined,
      'video' => Icons.movie_outlined,
      'audiobook' => Icons.headphones_rounded,
      'music' => Icons.music_note_outlined,
      _ => Icons.play_circle_outline_rounded,
    };
    final artworkKind = switch (media?.kind) {
      'book' => media?.format ?? 'epub',
      'video' => 'video',
      'music' => 'music',
      _ => null,
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _line),
      ),
      child: LayoutBuilder(
        builder: (context, limits) {
          final stacked =
              limits.maxWidth < 420 ||
              MediaQuery.textScalerOf(context).scale(14) > 20;
          final action = FilledButton.icon(
            onPressed: media == null ? onScanFolder : onContinue,
            icon: Icon(
              media == null
                  ? Icons.folder_open_outlined
                  : Icons.play_arrow_rounded,
            ),
            label: Text(media == null ? 'Scan folder' : 'Continue'),
            style: FilledButton.styleFrom(
              backgroundColor: _ink,
              foregroundColor: _paper,
            ),
          );
          final details = Row(
            children: [
              if (media != null && artworkKind != null)
                Artwork(media.path, artworkKind, size: 54)
              else
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: _wash,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Icon(icon, color: _accentInk, size: 27),
                ),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      media?.title ?? 'Choose something to enjoy',
                      maxLines: stacked ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      media == null
                          ? 'Your last selected media will appear here.'
                          : switch (media.kind) {
                              'book' => 'Continue reading',
                              'photo' => 'Open again',
                              'video' => 'Continue watching',
                              'audiobook' || 'music' => 'Continue listening',
                              _ => 'Continue',
                            },
                      maxLines: stacked ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: _muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              if (!stacked) ...[const SizedBox(width: 14), action],
            ],
          );
          if (!stacked) return details;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [details, const SizedBox(height: 16), action],
          );
        },
      ),
    );
  }
}

class _SideNavigation extends StatelessWidget {
  const _SideNavigation({
    required this.sections,
    required this.selected,
    required this.onSelect,
  });
  final List<_Section> sections;
  final _Section selected;
  final ValueChanged<_Section> onSelect;

  @override
  Widget build(BuildContext context) => Container(
    width: 228,
    padding: const EdgeInsets.fromLTRB(18, 25, 14, 20),
    decoration: BoxDecoration(
      color: display.palette.sidebar,
      border: Border(right: BorderSide(color: _line)),
    ),
    child: ListView(
      primary: false,
      children: [
        const Padding(
          padding: EdgeInsets.only(left: 10, bottom: 42),
          child: Row(
            children: [
              _BrandMark(size: 35),
              SizedBox(width: 10),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'PoliPlay',
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 12, bottom: 12),
          child: Text(
            'YOUR SPACE',
            style: TextStyle(
              color: _muted,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.3,
            ),
          ),
        ),
        for (final section in sections)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: _NavButton(
              item: section,
              selected: selected == section,
              onTap: () => onSelect(section),
            ),
          ),
      ],
    ),
  );
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.item,
    required this.selected,
    required this.onTap,
  });
  final _Section item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: selected
        ? (display.contrast ? const Color(0xffcccccc) : _wash)
        : Colors.transparent,
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        child: Row(
          children: [
            Icon(item.icon, size: 19, color: selected ? _accentInk : _muted),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                item.label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? _ink : display.palette.soft,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.wifi,
    required this.transfer,
    required this.sidebar,
    required this.toggleSidebar,
    this.folders,
    required this.settings,
    required this.diagnostics,
    required this.manage,
    this.selectBooks,
    required this.compact,
    required this.title,
    required this.onScanFolder,
  });
  final ValueChanged<bool> transfer;
  final bool sidebar;
  final VoidCallback? folders;
  final VoidCallback settings;
  final VoidCallback toggleSidebar, diagnostics, wifi;
  final VoidCallback manage;
  final VoidCallback? selectBooks;
  final bool compact;
  final String title;
  final VoidCallback onScanFolder;

  Future<void> _showSettings(BuildContext context) async {
    final actions = <String, VoidCallback>{
      if (folders != null) 'Library Folders': folders!,
      'Library Sections': manage,
      'Device and Appearance': settings,
      'Wi-Fi progress sync': wifi,
      'Diagnostics': diagnostics,
      'Export SQLite Database': () => transfer(false),
      'Import SQLite Database': () => transfer(true),
    };
    final action = await showDialog<VoidCallback>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Settings'),
        children: [
          for (final entry in actions.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, entry.value),
              child: Text(entry.key),
            ),
        ],
      ),
    );
    if (context.mounted) action?.call();
  }

  @override
  Widget build(BuildContext context) => Container(
    height: 76,
    padding: EdgeInsets.symmetric(horizontal: compact ? 18 : 38),
    decoration: BoxDecoration(
      color: _paper,
      border: Border(bottom: BorderSide(color: display.palette.barLine)),
    ),
    child: Row(
      children: [
        if (compact) ...[
          if (Platform.isAndroid)
            IconButton(
              tooltip: "Libraries",
              onPressed: () => Scaffold.of(context).openDrawer(),
              icon: const Icon(Icons.menu),
            )
          else
            const _BrandMark(size: 31),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
        ] else ...[
          if (dividingHinge(context) == null)
            IconButton(
              tooltip: sidebar ? 'Hide sidebar' : 'Show sidebar',
              icon: Icon(sidebar ? Icons.menu_open : Icons.menu),
              onPressed: toggleSidebar,
            ),
          Flexible(
            child: Text(
              title,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: _muted, fontSize: 13),
            ),
          ),
          const Spacer(),
        ],
        IconButton(
          tooltip: 'Scan folder for all media',
          onPressed: onScanFolder,
          icon: const Icon(Icons.folder_open_outlined),
        ),
        PopupMenuButton<String>(
          tooltip: 'More options',
          onSelected: (value) {
            if (value == 'settings') _showSettings(context);
            if (value == 'about') {
              Navigator.of(context, rootNavigator: true).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      const AboutPoliPlay(mark: _BrandMark(size: 64)),
                ),
              );
            }
            if (value == 'select') selectBooks?.call();
          },
          itemBuilder: (context) => [
            PopupMenuItem(
              value: 'select',
              enabled: selectBooks != null,
              child: const Text('Select'),
            ),
            const PopupMenuItem(value: 'settings', child: Text('Settings')),
            const PopupMenuItem(value: 'about', child: Text('About PoliPlay')),
          ],
        ),
      ],
    ),
  );
}

String _greeting() {
  final hour = DateTime.now().hour;
  if (hour < 12) return 'GOOD MORNING';
  if (hour < 18) return 'GOOD AFTERNOON';
  return 'GOOD EVENING';
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary({
    required this.section,
    required this.onScanFolder,
    this.detail,
  });
  final _Section section;
  final VoidCallback onScanFolder;
  final String? detail;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 64),
    decoration: BoxDecoration(
      color: _card,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: _line),
    ),
    child: Column(
      children: [
        Icon(section.icon, size: 36, color: _muted),
        const SizedBox(height: 16),
        Text(
          'No ${section.label.toLowerCase()} found',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: _ink,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          detail ?? 'Scan a folder to find media in it and its subfolders.',
          textAlign: TextAlign.center,
          style: TextStyle(color: _muted, fontSize: 13),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: onScanFolder,
          icon: const Icon(Icons.folder_open_outlined),
          label: const Text('Scan folder'),
        ),
      ],
    ),
  );
}

class _ScanningLibrary extends StatelessWidget {
  const _ScanningLibrary({this.found = 0});
  final int found;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 64),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const DisplayLoading(),
          const SizedBox(height: 16),
          Text(
            found == 0
                ? 'Scanning for media…'
                : 'Scanning for media… $found found',
            style: TextStyle(color: _muted),
          ),
        ],
      ),
    ),
  );
}

class _BookList extends StatelessWidget {
  final Organization org;
  final Set<String>? selection;
  final ValueChanged<String> toggle;
  final ValueChanged<Iterable<String>> toggleGroup;
  final ValueChanged<EpubBook>? preview;
  final Map<String, double> progress;
  final ValueChanged<String> viewSeries;
  const _BookList({
    required this.viewSeries,
    required this.preview,
    required this.selection,
    required this.toggle,
    required this.toggleGroup,
    required this.org,
    required this.books,
    required this.progress,
    required this.onOpen,
  });
  final List<EpubBook> books;
  final ValueChanged<EpubBook> onOpen;

  bool _seriesTile(List<EpubBook> group) =>
      org.bySeries && (group.first.fields['series'] ?? '').isNotEmpty;

  List<(String, String, String)> _stackCovers(
    List<EpubBook> members,
    EpubBook current,
  ) => [
    for (final book in members)
      if (book.path != current.path) (book.path, book.format, book.title),
    (current.path, current.format, current.title),
  ];

  @override
  Widget build(BuildContext context) {
    final sorted = [...books]..sort(org.compare);
    final groups = <String, List<EpubBook>>{};
    for (final b in sorted) {
      final name = b.fields['series'];
      if (name != null) (groups[name] ??= []).add(b);
    }
    final visible = sorted.where((b) => org.visible('books', b.path)).toList();
    visible.sort(org.compareBooks);
    final tiles = seriesGroups(visible, org);
    void edit(EpubBook book) => org.edit(context, 'books', book.path, {
      'Title': book.title,
      'Author': book.author ?? '',
      'Series': book.fields['series'] ?? '',
    }, books: books);
    void editSeries(List<EpubBook> members) =>
        org.editSeries(context, books, members.first.fields['series']!);
    List<(String, VoidCallback)> seriesActions(List<EpubBook> members) {
      final book = org.frontBook(members, progress);
      return [
        ('Edit Series Metadata', () => editSeries(members)),
        ('View Series', () => viewSeries(book.fields['series']!)),
        ('Change Cover', () => chooseBookCover(context, book)),
        ('Select', () => toggleGroup(members.map((item) => item.path))),
      ];
    }

    List<(String, VoidCallback)>? bookMenu(EpubBook book) {
      if (selection != null) return null;
      return [
        if ((book.fields['series'] ?? '').isNotEmpty)
          ('View Series', () => viewSeries(book.fields['series']!)),
        ('Edit Metadata', () => edit(book)),
        ('Change Cover', () => chooseBookCover(context, book)),
      ];
    }

    List<(String, VoidCallback)>? longPressActions(List<EpubBook> members) {
      if (selection != null) return null;
      if (_seriesTile(members)) return seriesActions(members);
      final book = members.single;
      if ((book.fields['series'] ?? '').isEmpty) return null;
      return [...bookMenu(book)!, ('Select', () => toggle(book.path))];
    }

    bool groupSelected(List<EpubBook> members) =>
        members.every((book) => selection?.contains(book.path) ?? false);
    if (org.artworkViews.contains('books') && visible.isNotEmpty) {
      return GridView.builder(
        key: const PageStorageKey('book-art'),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 38),
        gridDelegate: artworkLayout('books'),
        itemCount: tiles.length,
        itemBuilder: (_, i) {
          final members = tiles[i];
          final series = _seriesTile(members);
          final book = series
              ? org.frontBook(members, progress)
              : members.single;
          final paths = members.map((item) => item.path);
          return MediaMenu(
            paths: paths.toSet(),
            select: () => series ? toggleGroup(paths) : toggle(book.path),
            edit: () => series ? editSeries(members) : edit(book),
            actions: longPressActions(members),
            menu: series
                ? (selection == null ? seriesActions(members) : null)
                : bookMenu(book),
            child: series
                ? StackedArtworkTile(
                    covers: _stackCovers(members, book),
                    label: '${members.first.fields['series']} · ${book.title}',
                    count: members.length,
                    selected: selection == null ? null : groupSelected(members),
                    onTap: () =>
                        selection == null ? onOpen(book) : toggleGroup(paths),
                  )
                : ArtworkTile(
                    book.path,
                    book.format,
                    book.title,
                    selected: selection?.contains(book.path),
                    onTap: () =>
                        selection == null ? onOpen(book) : toggle(book.path),
                  ),
          );
        },
      );
    }
    return ListView.builder(
      key: const PageStorageKey('books'),
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 38),
      itemCount: tiles.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(
              '${visible.length} ${visible.length == 1 ? 'book' : 'books'} found',
              style: TextStyle(color: _muted, fontSize: 13),
            ),
          );
        }
        final members = tiles[index - 1];
        final series = _seriesTile(members);
        final book = series ? org.frontBook(members, progress) : members.single;
        final paths = members.map((item) => item.path);
        return MediaMenu(
          paths: paths.toSet(),
          select: () => series ? toggleGroup(paths) : toggle(book.path),
          edit: () => selection == null
              ? (series ? editSeries(members) : edit(book))
              : (series ? toggleGroup(paths) : toggle(book.path)),
          actions: longPressActions(members),
          menu: series
              ? (selection == null ? seriesActions(members) : null)
              : bookMenu(book),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: _card,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => selection == null
                    ? onOpen(book)
                    : (series ? toggleGroup(paths) : toggle(book.path)),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: _line),
                  ),
                  child: Row(
                    children: [
                      series
                          ? SizedBox(
                              width: 62,
                              height: 74,
                              child: StackedArtworkTile(
                                covers: _stackCovers(members, book),
                                label:
                                    '${members.first.fields['series']} · ${book.title}',
                                count: members.length,
                                onTap: () => selection == null
                                    ? onOpen(book)
                                    : toggleGroup(paths),
                              ),
                            )
                          : Artwork(book.path, book.format, size: 52),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              series
                                  ? members.first.fields['series']!
                                  : book.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: _ink,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (series)
                              Text(
                                '${book.title} · #${members.indexOf(book) + 1} of ${members.length}',
                                style: TextStyle(color: _muted, fontSize: 12),
                              )
                            else if (groups[book.fields['series']]
                                case final seriesMembers?)
                              Text(
                                "${book.fields['series']} · #${seriesMembers.indexOf(book) + 1}",
                                style: TextStyle(color: _muted, fontSize: 12),
                              ),
                            if (!series && book.format != 'epub')
                              Text(
                                book.format.toUpperCase(),
                                style: TextStyle(
                                  color: _muted,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            if (book.author != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                book.author!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: _muted, fontSize: 12),
                              ),
                            ],
                            if (!series && book.wordCount > 0) ...[
                              const SizedBox(height: 4),
                              Text(
                                '${_formatCount(book.wordCount)} words',
                                style: TextStyle(color: _muted, fontSize: 11),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (selection != null)
                        Checkbox(
                          value: series
                              ? groupSelected(members)
                              : selection!.contains(book.path),
                          onChanged: (_) =>
                              series ? toggleGroup(paths) : toggle(book.path),
                        )
                      else ...[
                        if (preview != null)
                          IconButton(
                            tooltip: 'Book details',
                            onPressed: () => preview!(book),
                            icon: const Icon(Icons.info_outline),
                          ),
                        IconButton(
                          tooltip: series
                              ? 'Edit Series Metadata'
                              : 'Edit Metadata',
                          onPressed: () =>
                              series ? editSeries(members) : edit(book),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                        if (!series)
                          if (groups[book.fields['series']]
                              case final seriesMembers?)
                            DropdownMenu<int>(
                              key: ValueKey(
                                '${book.path}-${seriesMembers.indexOf(book)}',
                              ),
                              width: 88,
                              initialSelection: seriesMembers.indexOf(book),
                              dropdownMenuEntries: [
                                for (var n = 0; n < seriesMembers.length; n++)
                                  DropdownMenuEntry(
                                    value: n,
                                    label: '#${n + 1}',
                                  ),
                              ],
                              onSelected: (to) {
                                final from = seriesMembers.indexOf(book);
                                if (to == null || to == from) return;
                                org.move(seriesMembers, from, to);
                              },
                            ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PhotoGrid extends StatelessWidget {
  final Organization org;
  const _PhotoGrid({
    required this.org,
    required this.photos,
    required this.onOpen,
  });
  final List<LibraryPhoto> photos;
  final ValueChanged<LibraryPhoto> onOpen;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = (constraints.maxWidth / 190).floor().clamp(2, 6).toInt();
      return CustomScrollView(
        key: const PageStorageKey('pictures'),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 14),
            sliver: SliverToBoxAdapter(
              child: Text(
                '${photos.length} ${photos.length == 1 ? 'picture' : 'pictures'}',
                style: TextStyle(color: _muted, fontSize: 13),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 38),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 1,
              ),
              delegate: SliverChildBuilderDelegate((context, index) {
                final photo = photos[index];
                return MediaMenu(
                  paths: {photo.path},
                  edit: () => org.edit(context, 'pictures', photo.path, {
                    'Title': photo.name,
                  }),
                  child: MediaDetails(
                    photo.path,
                    {'Title': photo.name},
                    prefix: 'O',
                    child: Material(
                      color: _card,
                      borderRadius: BorderRadius.circular(14),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => onOpen(photo),
                        child: Column(
                          children: [
                            Expanded(
                              child: SizedBox.expand(
                                child: _LibraryImage(
                                  path: photo.path,
                                  fit: BoxFit.cover,
                                  thumbnail: true,
                                  unavailable: ColoredBox(
                                    color: _line,
                                    child: Center(
                                      child: Icon(
                                        Icons.broken_image_outlined,
                                        color: _muted,
                                        size: 34,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 9,
                              ),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  photo.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: _ink,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }, childCount: photos.length),
            ),
          ),
        ],
      );
    },
  );
}

class PhotoViewer extends StatefulWidget {
  const PhotoViewer({
    super.key,
    required this.photo,
    this.notes,
    this.onQuote,
    this.onMediaLink,
  });
  final LibraryPhoto photo;
  final BookNotes? notes;
  final Future<void> Function(LinkedQuote)? onQuote;
  final Future<void> Function(MediaLink)? onMediaLink;

  @override
  State<PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<PhotoViewer>
    with MediaNoteControls<PhotoViewer> {
  @override
  String get mediaBackLabel => 'Back to photo';
  @override
  IconData get mediaBackIcon => Icons.photo_outlined;
  @override
  Future<void> Function(LinkedQuote)? get followBookQuote => widget.onQuote;

  @override
  void initState() {
    super.initState();
    notebook = widget.notes;
    if (notebook == null) {
      unawaited(
        loadMediaNotebook(
          () => openFileNotebook(
            kind: 'photo',
            path: widget.photo.path,
            title: widget.photo.name,
          ),
        ),
      );
    }
  }

  @override
  Future<void> followMediaLink(MediaLink link) async {
    if (link.isPhoto && link.source == mediaSourceKey(widget.photo.path)) {
      return;
    }
    if (widget.onMediaLink != null) {
      await widget.onMediaLink!(link);
      return;
    }
    mediaNoteMessage(missingMedia);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: display.playerColor,
    appBar: AppBar(
      backgroundColor: display.playerColor,
      foregroundColor: Colors.white,
      title: Text(
        widget.photo.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      actions: [
        insertLinkButton(
          tooltip: 'Insert photo link',
          color: Colors.white,
          link: () async =>
              MediaLink.photo(path: widget.photo.path, name: widget.photo.name),
        ),
        markdownButton(color: Colors.white),
      ],
    ),
    body: withMediaMarkdown(
      Center(
        child: InteractiveViewer(
          minScale: 0.5,
          maxScale: 5,
          child: _LibraryImage(
            path: widget.photo.path,
            fit: BoxFit.contain,
            unavailable: const Text(
              'Photo unavailable. Select the library folder again.',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ),
      ),
    ),
  );
}

class _LibraryImage extends StatefulWidget {
  const _LibraryImage({
    required this.path,
    required this.fit,
    required this.unavailable,
    this.thumbnail = false,
  });

  final String path;
  final BoxFit fit;
  final Widget unavailable;
  final bool thumbnail;

  @override
  State<_LibraryImage> createState() => _LibraryImageState();
}

class _LibraryImageState extends State<_LibraryImage> {
  late Future<String> _localPath = AndroidLibrary.localFile(widget.path);
  late Future<Uint8List?>? _thumbnail =
      widget.thumbnail && AndroidLibrary.isContentUri(widget.path)
      ? AndroidLibrary.thumbnail(widget.path)
      : null;

  @override
  void didUpdateWidget(covariant _LibraryImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _localPath = AndroidLibrary.localFile(widget.path);
      _thumbnail = widget.thumbnail && AndroidLibrary.isContentUri(widget.path)
          ? AndroidLibrary.thumbnail(widget.path)
          : null;
    }
  }

  Widget _image(String path) => Image.file(
    File(path),
    fit: widget.fit,
    cacheWidth: widget.thumbnail ? 480 : null,
    errorBuilder: (_, _, _) => widget.unavailable,
  );

  @override
  Widget build(BuildContext context) {
    if (_thumbnail != null) {
      return FutureBuilder<Uint8List?>(
        future: _thumbnail,
        builder: (context, snapshot) {
          if (snapshot.hasError) return widget.unavailable;
          final bytes = snapshot.data;
          if (snapshot.connectionState != ConnectionState.done) {
            return const SizedBox.shrink();
          }
          if (bytes == null || bytes.isEmpty) {
            return FutureBuilder<String>(
              future: _localPath,
              builder: (context, local) {
                if (local.hasError) return widget.unavailable;
                final path = local.data;
                return local.connectionState == ConnectionState.done &&
                        path != null
                    ? _image(path)
                    : const SizedBox.shrink();
              },
            );
          }
          return Image.memory(
            bytes,
            fit: widget.fit,
            cacheWidth: 480,
            errorBuilder: (_, _, _) => widget.unavailable,
          );
        },
      );
    }
    if (!AndroidLibrary.isContentUri(widget.path)) return _image(widget.path);
    return FutureBuilder<String>(
      future: _localPath,
      builder: (context, snapshot) {
        if (snapshot.hasError) return widget.unavailable;
        final path = snapshot.data;
        return snapshot.connectionState == ConnectionState.done && path != null
            ? _image(path)
            : const SizedBox.shrink();
      },
    );
  }
}

class _MediaFileList extends StatelessWidget {
  final Organization org;
  const _MediaFileList({
    required this.org,
    this.history,
    required this.title,
    required this.files,
    required this.kind,
    required this.onOpen,
  });

  final VideoHistory? history;
  final String title;
  final List<LibraryMediaFile> files;
  final MediaKind kind;
  final ValueChanged<LibraryMediaFile> onOpen;

  @override
  Widget build(BuildContext context) {
    if (org.artworkViews.contains(kind.name) && files.isNotEmpty) {
      Widget tile(BuildContext context, int index) {
        final file = files[index];
        return MediaMenu(
          paths: {file.path},
          edit: () => org.edit(
            context,
            kind.name,
            file.path,
            mediaFields(file),
            media: kind == MediaKind.music ? files : const [],
          ),
          child: MediaDetails.file(
            file,
            prefix: mediaPrefix(file, org.data['video:${file.path}']),
            child: ArtworkTile(
              file.path,
              kind.name,
              kind == MediaKind.video ? org.videoLabel(file) : file.displayName,
              onTap: () => onOpen(file),
            ),
          ),
        );
      }

      final layout = artworkLayout(kind.name);
      if (kind == MediaKind.video) {
        return SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 38),
          sliver: SliverGrid.builder(
            gridDelegate: layout,
            itemCount: files.length,
            itemBuilder: tile,
          ),
        );
      }
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: layout,
        itemCount: files.length,
        itemBuilder: tile,
      );
    }
    final rows = <Widget>[
      Text(
        '${files.length} ${files.length == 1 ? (kind == MediaKind.video ? 'video' : 'music file') : (kind == MediaKind.video ? 'videos' : 'music files')}',
        style: TextStyle(color: _muted, fontSize: 13),
      ),
      const SizedBox(height: 14),
      Text(
        title,
        style: TextStyle(
          color: _ink,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 12),
      for (final file in files)
        MediaMenu(
          paths: {file.path},
          edit: () => org.edit(
            context,
            kind.name,
            file.path,
            mediaFields(file),
            media: kind == MediaKind.music ? files : const [],
          ),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: Material(
              color: _card,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                onTap: () => onOpen(file),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _line),
                  ),
                  child: Row(
                    children: [
                      Artwork(file.path, kind.name),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              kind == MediaKind.video
                                  ? org.videoLabel(file)
                                  : file.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: _ink,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              history == null
                                  ? (file.folder ??
                                        (kind == MediaKind.video
                                            ? 'Video'
                                            : 'Music'))
                                  : 'Resume at ${history!.resume(file.path).toString().split('.').first}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: _muted, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                      MediaDetails.file(
                        file,
                        prefix: mediaPrefix(
                          file,
                          org.data['video:${file.path}'],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
    ];
    if (kind == MediaKind.video) {
      return SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 8),
        sliver: SliverList.list(children: rows),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows);
  }
}

class _BrandMark extends StatelessWidget {
  const _BrandMark({required this.size});
  final double size;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: display,
    builder: (_, _) => BrandMark(size: size, ink: display.monochrome),
  );
}
