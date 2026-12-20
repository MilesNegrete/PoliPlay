import 'organization.dart';

import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'android_library.dart';
import 'audiobooks.dart';
import 'audiobook_view.dart';
import 'epub_scanner.dart';
import 'epub_reader_page.dart';
import 'pdf_reader_page.dart';
import 'photo_scanner.dart';
import 'media_scanner.dart';
import 'library_store.dart';
import 'music_player_page.dart';
import 'music_queue.dart';
import 'music_library.dart';
import 'reader_state_store.dart';
import 'notes_library.dart';
import 'linked_quote.dart';
import 'video_history.dart';
import 'video_page.dart';

void main() => runApp(const PoliPlayApp());

const _ink = Color(0xFF18201D);
const _muted = Color(0xFF858B85);
const _paper = Color(0xFFF7F7F3);
const _green = Color(0xFFB9EF6A);

class PoliPlayApp extends StatelessWidget {
  const PoliPlayApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PoliPlay',
      localizationsDelegates: const [videoLocalizations],
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: _paper,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _green,
          brightness: Brightness.light,
        ),
        fontFamily: 'Arial',
      ),
      home: Platform.isWindows || Platform.isAndroid || Platform.isMacOS
          ? MusicShell(builder: (queue) => HomePage(queue: queue))
          : const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    this.queue,
    this.libraryStore,
    this.readerStateStore,
    this.notesStore = const NotesStore(),
  });

  final LibraryStore? libraryStore;
  final ReaderStateStore? readerStateStore;
  final NotesStore notesStore;

  final MusicQueue? queue;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  _Section _section = _Section.home;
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
  Widget shelfBar() {
    final kind = _section.name;
    final names = org.choices(kind, 'Shelf');
    final filter = org.filters[kind];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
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
          if (_section == _Section.books)
            PopupMenuButton<bool>(
              tooltip: 'Sort books',
              initialValue: org.bySeries,
              onSelected: (v) {
                org.bySeries = v;
                org.save();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: false, child: Text('Sort by title')),
                PopupMenuItem(value: true, child: Text('Sort by series')),
              ],
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    const Icon(Icons.sort),
                    const SizedBox(width: 6),
                    Text(org.bySeries ? 'Series' : 'Title'),
                  ],
                ),
              ),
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
      unawaited(playbackChannel.invokeMethod<void>('stop'));
      queue!.stop();
    }
    setState(() => _shelf.classify(file, book));
    queue?.setLibrary(_songs);
    if (queue?.suspended == true) queue!.resumeMusic();
  }

  final _epubScanner = EpubScanner();
  final _photoScanner = PhotoScanner();
  final _mediaScanner = MediaScanner();
  late final _libraryStore = widget.libraryStore ?? LibraryStore();
  AndroidLibraryIndex _androidIndex = const AndroidLibraryIndex();
  late final _readerStateStore = widget.readerStateStore ?? ReaderStateStore();
  List<EpubBook> _books = const [];
  List<LibraryPhoto> _photos = const [];
  List<LibraryMediaFile> _mediaFiles = const [];
  Map<String, dynamic> _wordsByDay = const {};
  _ContinueItem? _lastSelected;
  String _statsPeriod = 'week';
  String? _scannedFolderPath;
  bool _isPickingFolder = false;
  bool _isScanning = false;
  bool _isLoadingLibrary = true;

  @override
  void initState() {
    super.initState();
    widget.queue?.addListener(_trackChanged);
    unawaited(_historyReady);
    _restoreLibrary();
  }

  @override
  void dispose() {
    widget.queue?.removeListener(_trackChanged);
    _player.dispose();
    super.dispose();
  }

  void _trackChanged() {
    if (widget.queue?.suspended == false && _player.book != null) {
      _player.close();
    }
    final track = widget.queue?.current;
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
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 760;
    return Scaffold(
      body: SafeArea(
        child: Row(
          children: [
            if (!compact)
              _SideNavigation(selected: _section, onSelect: _selectNav),
            Expanded(
              child: Column(
                children: [
                  _TopBar(
                    compact: compact,
                    title: _section.label,
                    addSeries: _section == _Section.books && _books.isNotEmpty
                        ? () => org.addSeries(context, editions)
                        : null,
                    onScanFolder: _scanFolder,
                  ),
                  if (_section != _Section.home &&
                      _section != _Section.audiobooks)
                    shelfBar(),
                  Expanded(
                    child:
                        _section == _Section.music &&
                            widget.queue != null &&
                            _songs.isNotEmpty
                        ? Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 1440),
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
      bottomNavigationBar: compact
          ? NavigationBar(
              labelBehavior: width < 480
                  ? NavigationDestinationLabelBehavior.onlyShowSelected
                  : NavigationDestinationLabelBehavior.alwaysShow,
              selectedIndex: _section.index,
              onDestinationSelected: (index) =>
                  _selectNav(_Section.values[index]),
              backgroundColor: _paper,
              destinations: [
                for (final section in _Section.values)
                  NavigationDestination(
                    icon: Icon(section.icon),
                    label: section.label,
                  ),
              ],
            )
          : null,
    );
  }

  void _selectNav(_Section section) => setState(() => _section = section);

  Widget _sectionBody() {
    if (_section == _Section.notes) {
      return NotesLibrary(
        org: org,
        store: widget.notesStore,
        onQuote: _openQuote,
      );
    }
    if (_section == _Section.home) {
      return _HomeDashboard(
        wordsRead: _wordsReadForPeriod,
        period: _statsPeriod,
        onPeriodChanged: _changeStatsPeriod,
        photoCount: _photos.length,
        lastSelected: _lastSelected?.kind == 'video' ? null : _lastSelected,
        onContinue: _continueLastSelected,
        onScanFolder: _scanFolder,
        isLoading: _isLoadingLibrary,
      );
    }
    if (_isScanning || _isLoadingLibrary) return const _ScanningLibrary();
    if (_section == _Section.books && _books.isNotEmpty) {
      return _BookList(org: org, books: editions, onOpen: _openBook);
    }
    if (_section == _Section.pictures && _photos.isNotEmpty) {
      return _PhotoGrid(
        org: org,
        photos: [
          for (final f in _photos)
            if (org.visible('pictures', f.path))
              LibraryPhoto(
                path: f.path,
                name: org.title('pictures', f.path, f.name),
              ),
        ],
        onOpen: _openPhoto,
      );
    }
    if (_section == _Section.audiobooks) {
      return AudiobookView(
        editions: editions,
        player: _player,
        files: _mediaFiles,
        classify: _classify,
        onStart: (book) {
          _rememberSelection(
            _ContinueItem(kind: 'audiobook', path: book.id, title: book.title),
          );
          _player.start(book);
        },
      );
    }
    if (_section == _Section.video) {
      final videos = {
        for (final file in _mediaFiles)
          if (file.kind == MediaKind.video && org.visible('video', file.path))
            file.path: LibraryMediaFile(
              path: file.path,
              kind: file.kind,
              name: org.title('video', file.path, file.name),
              folder: file.folder,
            ),
      };
      final recent = [
        for (final path in _history.recent)
          if (videos[path] case final file?) file,
      ];
      if (videos.isNotEmpty || org.filters.containsKey('video')) {
        return Column(
          children: [
            if (recent.isNotEmpty)
              _MediaFileList(
                org: org,
                title: 'Continue Watching',
                files: recent,
                kind: MediaKind.video,
                onOpen: _openMediaFile,
                history: _history,
              ),
            _MediaFileList(
              org: org,
              title: 'All videos',
              files: videos.values.toList(),
              kind: MediaKind.video,
              onOpen: _openMediaFile,
            ),
          ],
        );
      }
    }
    if (_section == _Section.music) {
      final songs = _songs.where((f) => org.visible('music', f.path)).toList();
      if (_songs.isNotEmpty) {
        final queue = widget.queue;
        if (queue == null) {
          return _MediaFileList(
            org: org,
            title: 'Music',
            files: songs,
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
      final LibrarySnapshot? snapshot;
      if (Platform.isAndroid) {
        _androidIndex = await _libraryStore.loadAndroid();
        snapshot = _androidIndex.library;
      } else {
        snapshot = await _libraryStore.load();
      }
      if (widget.queue != null) {
        await _shelf.restore(await _libraryStore.audiobookFile());
      }
      final readerState = await _readerStateStore.load();
      if (!mounted) return;
      _wordsByDay = readerState.wordsByDay;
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
        await widget.queue!.restore(file);
        if (mounted && restored != null && Platform.isWindows) {
          unawaited(_indexMusic(restored));
        }
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not restore the saved library: $error'),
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
    final tagged = <LibraryMediaFile>[];
    for (final file in snapshot.mediaFiles) {
      if (!mounted || _mediaFiles != snapshot.mediaFiles || _isScanning) return;
      tagged.add(await file.readTags());
    }
    if (!mounted || _mediaFiles != snapshot.mediaFiles || _isScanning) return;
    final updated = LibrarySnapshot(
      folderPath: snapshot.folderPath,
      books: _books,
      photos: _photos,
      mediaFiles: tagged,
    );
    setState(() => _showLibrary(updated));
    try {
      await _libraryStore.save(updated);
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

  Future<void> _refreshReaderStats() async {
    final state = await _readerStateStore.load();
    if (mounted) setState(() => _wordsByDay = state.wordsByDay);
  }

  Future<void> _rememberSelection(_ContinueItem item) async {
    setState(() => _lastSelected = item);
    try {
      await _readerStateStore.saveLastSelected(item.toJson());
    } catch (_) {}
  }

  Future<void> _openQuote(LinkedQuote quote) async {
    final book = _books
        .where(
          (b) =>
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

  Future<void> _openBook(EpubBook book, {LinkedQuote? quote}) async {
    final String localPath;
    try {
      localPath = await AndroidLibrary.localFile(book.path);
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
      try {
        selectedBook = await _epubScanner.readBook(
          localPath,
          source: book.path,
          title: book.title,
        );
        if (mounted) {
          setState(() {
            _books = [
              for (final current in _books)
                current.path == book.path ? selectedBook : current,
            ];
          });
          if (Platform.isAndroid && !_isScanning) {
            _androidIndex = _androidIndex.replacingBook(selectedBook);
            unawaited(
              _libraryStore.saveAndroid(_androidIndex).catchError((_) {}),
            );
          } else if (!Platform.isAndroid && _scannedFolderPath != null) {
            unawaited(
              _libraryStore
                  .save(
                    LibrarySnapshot(
                      folderPath: _scannedFolderPath,
                      books: _books,
                      photos: _photos,
                      mediaFiles: _mediaFiles,
                    ),
                  )
                  .catchError((_) {}),
            );
          }
        }
      } catch (_) {
        selectedBook = book;
      }
    }
    selectedBook = org.book(selectedBook);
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
    widget.queue?.setReading(true);
    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext _) {
            if (selectedBook.format == "pdf") {
              return PdfReaderPage(
                quote: quote,
                path: localPath,
                title: selectedBook.title,
                source: AndroidLibrary.documentKey(selectedBook.path),
              );
            }
            return EpubReaderPage(
              source: AndroidLibrary.documentKey(selectedBook.path),
              quote: quote,
              isMobi: selectedBook.format == "mobi",
              path: localPath,
              title: selectedBook.title,
              author: selectedBook.author,
              wordCount: selectedBook.wordCount,
            );
          },
        ),
      );
    } finally {
      if (mounted) widget.queue?.setReading(false);
    }
    await _refreshReaderStats();
  }

  Future<void> _openPhoto(LibraryPhoto photo) async {
    await _rememberSelection(
      _ContinueItem(kind: 'photo', path: photo.path, title: photo.name),
    );
    if (!mounted) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => PhotoViewer(photo: photo)));
  }

  Future<void> _openMediaFile(
    LibraryMediaFile file, {
    List<LibraryMediaFile>? from,
  }) async {
    if (file.kind == MediaKind.video) {
      await _historyReady;
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (_player.book != null) {
        await _player.command('pause');
      } else {
        await MusicPlayerPage.pauseForVideo();
      }
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final route = MaterialPageRoute<void>(
        builder: (_) => VideoPage(file: file, history: _history),
      );
      await Navigator.of(context, rootNavigator: true).push(route);
      await route.completed;
      if (mounted) setState(() {});
      return;
    }
    final playInBanner = widget.queue != null && file.kind == MediaKind.music;
    final saved = _rememberSelection(
      _ContinueItem(kind: file.kind.name, path: file.path, title: file.name),
    );
    if (playInBanner) widget.queue!.select(file, from: from);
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
        if (book != null && _player.book?.id != book.id) {
          await _player.start(book);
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

  Future<void> _scanFolder() async {
    if (_isPickingFolder || _isScanning || _isLoadingLibrary) return;

    String? folderPath;
    _isPickingFolder = true;
    try {
      folderPath = Platform.isAndroid
          ? await AndroidLibrary.pickFolder(_scannedFolderPath)
          : await FilePicker.platform.getDirectoryPath(
              dialogTitle: 'Choose a folder to scan for books, audiobooks, photos, videos, and music',
              initialDirectory: _scannedFolderPath,
            );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open the folder picker: $error')),
      );
      return;
    } finally {
      _isPickingFolder = false;
    }
    if (folderPath == null || !mounted) return;

    setState(() {
      _isScanning = true;
    });

    try {
      if (Platform.isAndroid) {
        final folder = await _scanAndroidFolder(folderPath);
        final next = _androidIndex.replacingFolder(folder);
        await _libraryStore.saveAndroid(next);
        if (!mounted) return;
        setState(() {
          _androidIndex = next;
          _showLibrary(next.library);
          _isScanning = false;
        });
        return;
      }
      final snapshot = LibrarySnapshot(
        folderPath: folderPath,
        books: await _epubScanner.scan(folderPath),
        photos: await _photoScanner.scan(folderPath),
        mediaFiles: await _mediaScanner.scan(folderPath),
      );
      if (!mounted) return;
      setState(() {
        _showLibrary(snapshot);
        _isScanning = false;
      });
      try {
        await _libraryStore.save(snapshot);
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Library scanned, but could not save it: $error'),
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _isScanning = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not scan this folder: $error')),
      );
    }
  }

  Future<LibrarySnapshot> _scanAndroidFolder(String folderUri) async {
    final books = <EpubBook>[];
    final photos = <LibraryPhoto>[];
    final media = <LibraryMediaFile>[];
    for (final file in await AndroidLibrary.listFiles(folderUri)) {
      final format = EpubScanner.formatOf(file.name, file.mimeType);
      if (format != null) {
        final title = format == 'epub'
            ? EpubScanner.titleFromName(file.name)
            : file.name.replaceFirst(RegExp(r'\.[^.]+$'), '');
        String? temporaryPath;
        try {
          temporaryPath = await AndroidLibrary.localFile(
            file.uri,
            temporary: true,
          );
          books.add(
            await _epubScanner.readBook(
              temporaryPath,
              source: file.uri,
              format: format,
              title: title,
            ),
          );
        } catch (_) {
          books.add(EpubBook(path: file.uri, title: title, format: format));
        } finally {
          if (temporaryPath != null) {
            try {
              await File(temporaryPath).delete();
            } on FileSystemException {
              // Android can evict temporary files from the app cache.
            }
          }
        }
      } else if (PhotoScanner.supports(file.name)) {
        photos.add(LibraryPhoto(path: file.uri, name: file.name));
      } else {
        final kind = MediaScanner.kindFor(file.name);
        if (kind != null) {
          media.add(
            LibraryMediaFile(
              path: file.uri,
              name: file.name,
              kind: kind,
              folder: file.folder,
            ),
          );
        }
      }
    }
    return LibrarySnapshot(
      folderPath: folderUri,
      books: books,
      photos: photos,
      mediaFiles: media,
    );
  }
}

enum _Section {
  home('Home', Icons.home_rounded),
  books('Books', Icons.menu_book_rounded),
  notes('Notes', Icons.edit_note_rounded),
  audiobooks('Audiobooks', Icons.headphones_rounded),
  pictures('Pictures', Icons.photo_library_outlined),
  music('Music', Icons.music_note_rounded),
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
    required this.lastSelected,
    required this.onContinue,
    required this.onScanFolder,
    required this.isLoading,
  });

  final int wordsRead;
  final String period;
  final ValueChanged<String> onPeriodChanged;
  final int photoCount;
  final _ContinueItem? lastSelected;
  final VoidCallback onContinue;
  final VoidCallback onScanFolder;
  final bool isLoading;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        _greeting(),
        style: const TextStyle(
          color: _muted,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 7),
      const Text(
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
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 10,
        children: [
          const Text(
            'Your activity',
            style: TextStyle(
              color: _ink,
              fontSize: 19,
              fontWeight: FontWeight.w700,
            ),
          ),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'week', label: Text('Week')),
              ButtonSegment(value: 'month', label: Text('Month')),
              ButtonSegment(value: 'year', label: Text('Year')),
            ],
            selected: {period},
            onSelectionChanged: (selection) => onPeriodChanged(selection.first),
          ),
        ],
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
                child: const _StatCard(
                  icon: Icons.headphones_outlined,
                  title: 'Music listened',
                  value: '—',
                  caption: 'Listening time tracking is planned',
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
      const Text(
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
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFECEDE8)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 18, color: const Color(0xFF617E3E)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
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
          style: const TextStyle(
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
          style: const TextStyle(color: _muted, fontSize: 11, height: 1.35),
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
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFECEDE8)),
      ),
      child: Row(
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: const Color(0xFFEFF8E2),
              borderRadius: BorderRadius.circular(15),
            ),
            child: Icon(icon, color: const Color(0xFF617E3E), size: 27),
          ),
          const SizedBox(width: 15),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  media?.title ?? 'Choose something to enjoy',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  media == null
                      ? 'Your last selected media will appear here.'
                      : 'Last selected · ${media.kind}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _muted, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          FilledButton.icon(
            onPressed: media == null ? onScanFolder : onContinue,
            icon: Icon(
              media == null
                  ? Icons.folder_open_outlined
                  : Icons.play_arrow_rounded,
            ),
            label: Text(media == null ? 'Scan folder' : 'Continue'),
            style: FilledButton.styleFrom(
              backgroundColor: _ink,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class _SideNavigation extends StatelessWidget {
  const _SideNavigation({required this.selected, required this.onSelect});
  final _Section selected;
  final ValueChanged<_Section> onSelect;

  @override
  Widget build(BuildContext context) => Container(
    width: 228,
    padding: const EdgeInsets.fromLTRB(18, 25, 14, 20),
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(right: BorderSide(color: Color(0xFFECEDE8))),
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
        const Padding(
          padding: EdgeInsets.only(left: 12, bottom: 12),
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
        for (final section in _Section.values)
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
    color: selected ? const Color(0xFFEFF8E2) : Colors.transparent,
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        child: Row(
          children: [
            Icon(
              item.icon,
              size: 19,
              color: selected ? const Color(0xFF456326) : _muted,
            ),
            const SizedBox(width: 12),
            Text(
              item.label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? _ink : const Color(0xFF606660),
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
    this.addSeries,
    required this.compact,
    required this.title,
    required this.onScanFolder,
  });
  final VoidCallback? addSeries;
  final bool compact;
  final String title;
  final VoidCallback onScanFolder;

  @override
  Widget build(BuildContext context) => Container(
    height: 76,
    padding: EdgeInsets.symmetric(horizontal: compact ? 18 : 38),
    decoration: const BoxDecoration(
      color: _paper,
      border: Border(bottom: BorderSide(color: Color(0xFFE9EAE5))),
    ),
    child: Row(
      children: [
        if (compact) ...[
          const _BrandMark(size: 31),
          const SizedBox(width: 9),
          Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const Spacer(),
        ] else ...[
          Text(title, style: const TextStyle(color: _muted, fontSize: 13)),
          const Spacer(),
        ],
        PopupMenuButton<String>(
          tooltip: 'More options',
          onSelected: (value) {
            if (value == 'series') addSeries?.call();
            if (value == 'scan') onScanFolder();
          },
          itemBuilder: (context) => [
            if (addSeries != null)
              const PopupMenuItem(
                value: 'series',
                child: Text('Add book to series'),
              ),
            const PopupMenuItem(
              value: 'scan',
              child: Row(
                children: [
                  Icon(Icons.folder_open_outlined),
                  SizedBox(width: 12),
                  Text('Scan folder for all media'),
                ],
              ),
            ),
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
  const _EmptyLibrary({required this.section, required this.onScanFolder});
  final _Section section;
  final VoidCallback onScanFolder;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 64),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xFFECEDE8)),
    ),
    child: Column(
      children: [
        Icon(section.icon, size: 36, color: _muted),
        const SizedBox(height: 16),
        Text(
          'No ${section.label.toLowerCase()} found',
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: _ink,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Scan a folder to find media in it and its subfolders.',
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
  const _ScanningLibrary();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 64),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('Scanning for media…', style: TextStyle(color: _muted)),
        ],
      ),
    ),
  );
}

class _BookList extends StatelessWidget {
  final Organization org;
  const _BookList({
    required this.org,
    required this.books,
    required this.onOpen,
  });
  final List<EpubBook> books;
  final ValueChanged<EpubBook> onOpen;

  @override
  Widget build(BuildContext context) {
    final sorted = [...books]..sort(org.compare);
    final groups = <String, List<EpubBook>>{};
    for (final b in sorted) {
      final name = b.fields['series'];
      if (name != null) (groups[name] ??= []).add(b);
    }
    final visible = sorted.where((b) => org.visible('books', b.path)).toList();
    if (!org.bySeries) {
      visible.sort(
        (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${visible.length} ${visible.length == 1 ? 'book' : 'books'} found',
          style: const TextStyle(color: _muted, fontSize: 13),
        ),
        const SizedBox(height: 14),
        for (final book in visible)
          MediaMenu(
            edit: () => org.edit(context, 'books', book.path, {
              'Title': book.title,
              'Author': book.author ?? '',
              'Series': book.fields['series'] ?? '',
            }, books: books),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => onOpen(book),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFECEDE8)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.menu_book_outlined,
                          color: Color(0xFF617E3E),
                          size: 26,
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
                                  color: _ink,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (groups[book.fields['series']]
                                  case final members?)
                                Text(
                                  "${book.fields['series']} · #${members.indexOf(book) + 1}",
                                ),
                              if (book.format != 'epub')
                                Text(book.format.toUpperCase()),
                              if (book.author != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  book.author!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: _muted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 4),
                              if (!AndroidLibrary.isContentUri(book.path))
                                Text(
                                  book.path,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: _muted,
                                    fontSize: 10,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        if (groups[book.fields['series']] case final members?)
                          Column(
                            children: [
                              for (final d in [-1, 1])
                                IconButton(
                                  tooltip: d < 0
                                      ? 'Move up in series'
                                      : 'Move down in series',
                                  onPressed:
                                      members.asMap().containsKey(
                                        members.indexOf(book) + d,
                                      )
                                      ? () => org.move(
                                          members,
                                          members.indexOf(book),
                                          d,
                                        )
                                      : null,
                                  icon: Icon(
                                    d < 0
                                        ? Icons.arrow_upward
                                        : Icons.arrow_downward,
                                  ),
                                ),
                            ],
                          )
                        else
                          const Icon(
                            Icons.menu_book_rounded,
                            color: _muted,
                            size: 19,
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
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        '${photos.length} ${photos.length == 1 ? 'picture' : 'pictures'}',
        style: const TextStyle(color: _muted, fontSize: 13),
      ),
      const SizedBox(height: 14),
      LayoutBuilder(
        builder: (context, constraints) {
          final columns = (constraints.maxWidth / 190)
              .floor()
              .clamp(2, 6)
              .toInt();
          return GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: photos.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 1,
            ),
            itemBuilder: (context, index) {
              final photo = photos[index];
              return MediaMenu(
                edit: () => org.edit(context, 'pictures', photo.path, {
                  'Title': photo.name,
                }),
                child: Material(
                  color: Colors.white,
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
                              unavailable: const ColoredBox(
                                color: Color(0xFFECEDE8),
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
                              style: const TextStyle(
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
              );
            },
          );
        },
      ),
    ],
  );
}

class PhotoViewer extends StatelessWidget {
  const PhotoViewer({super.key, required this.photo});
  final LibraryPhoto photo;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF101210),
    appBar: AppBar(
      backgroundColor: const Color(0xFF101210),
      foregroundColor: Colors.white,
      title: Text(photo.name, maxLines: 1, overflow: TextOverflow.ellipsis),
    ),
    body: Center(
      child: InteractiveViewer(
        minScale: 0.5,
        maxScale: 5,
        child: _LibraryImage(
          path: photo.path,
          fit: BoxFit.contain,
          unavailable: const Text(
            'Photo unavailable. Select the library folder again.',
            style: TextStyle(color: Colors.white),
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

  @override
  void didUpdateWidget(covariant _LibraryImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _localPath = AndroidLibrary.localFile(widget.path);
    }
  }

  Widget _image(String path) => Image.file(
    File(path),
    fit: widget.fit,
    cacheWidth: widget.thumbnail && AndroidLibrary.isContentUri(widget.path)
        ? 480
        : null,
    errorBuilder: (_, _, _) => widget.unavailable,
  );

  @override
  Widget build(BuildContext context) {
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
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        '${files.length} ${files.length == 1 ? (kind == MediaKind.video ? 'video' : 'music file') : (kind == MediaKind.video ? 'videos' : 'music files')}',
        style: const TextStyle(color: _muted, fontSize: 13),
      ),
      const SizedBox(height: 14),
      Text(
        title,
        style: const TextStyle(
          color: _ink,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 12),
      for (final file in files)
        MediaMenu(
          edit: () =>
              org.edit(context, kind.name, file.path, mediaFields(file)),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                onTap: () => onOpen(file),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFECEDE8)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        kind == MediaKind.video
                            ? Icons.movie_outlined
                            : Icons.music_note_outlined,
                        color: const Color(0xFF617E3E),
                        size: 24,
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              file.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: _ink,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              history == null
                                  ? file.path
                                  : 'Resume at ${history!.resume(file.path).toString().split('.').first}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: _muted,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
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

class _BrandMark extends StatelessWidget {
  const _BrandMark({required this.size});
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: _ink,
      borderRadius: BorderRadius.circular(size * .31),
    ),
    child: Icon(Icons.play_arrow_rounded, size: size * .67, color: _green),
  );
}
