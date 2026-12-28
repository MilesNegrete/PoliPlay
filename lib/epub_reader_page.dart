import 'reader_metadata.dart';
import 'eink.dart';
import 'device.dart';

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:galley/galley.dart' as galley;
import 'package:url_launcher/url_launcher.dart';

import 'book_notes.dart';
import 'linked_quote.dart';
import 'note_controls.dart';
import 'reader_state_store.dart';
import 'reader_controls.dart';
import 'reader_selection.dart';
import 'reader_progress.dart';
import 'mobi_reader.dart';
import 'epub_scanner.dart';
import 'stable_viewport.dart';

const _lightReaderBackground = Color(0xFFF2EEE5);
const _darkReaderBackground = Color(0xFF151719);
const _lightReaderForeground = Color(0xFF25231F);
const _darkReaderForeground = Color(0xFFE4E2DE);

class _ReaderAppearance {
  const _ReaderAppearance({
    this.fontSize = 18,
    this.isDark = false,
    this.isSerif = false,
  });

  final double fontSize;
  final bool isDark;
  final bool isSerif;

  _ReaderAppearance copyWith({double? fontSize, bool? isDark, bool? isSerif}) =>
      _ReaderAppearance(
        fontSize: fontSize ?? this.fontSize,
        isDark: isDark ?? this.isDark,
        isSerif: isSerif ?? this.isSerif,
      );

  factory _ReaderAppearance.fromJson(Map<String, dynamic> json) {
    final storedFontSize = json['fontSize'];
    return _ReaderAppearance(
      fontSize: storedFontSize is num
          ? storedFontSize.toDouble().clamp(14, 30).toDouble()
          : 18,
      isDark: json['isDark'] is bool ? json['isDark'] as bool : false,
      isSerif: json['isSerif'] is bool ? json['isSerif'] as bool : false,
    );
  }

  Map<String, Object?> toJson() => {
    'fontSize': fontSize,
    'isDark': isDark,
    'isSerif': isSerif,
  };

  galley.ReaderPreferences get preferences => galley.ReaderPreferences(
    fontFamily: isSerif
        ? const galley.Preference(
            'serif',
            policy: galley.PreferencePolicy.force,
          )
        : null,
    fontSize: galley.Preference(
      fontSize,
      policy: galley.PreferencePolicy.force,
    ),
    theme: galley.Preference(
      galley.ReaderTheme(
        background: display.enabled
            ? 0xffffffff
            : isDark
            ? 0xFF151719
            : 0xFFF2EEE5,
        text: display.enabled
            ? 0xff000000
            : isDark
            ? 0xFFE4E2DE
            : 0xFF25231F,
        link: display.enabled
            ? 0xff333333
            : isDark
            ? 0xFF91BDF5
            : 0xFF285EA8,
      ),
      policy: galley.PreferencePolicy.force,
    ),
  );
}

// Galley owns the page layouts and chapter prefetcher. Keep one detached
// session briefly so returning from the library can reuse both.
class _RecentBook with WidgetsBindingObserver {
  _RecentBook(
    this.path,
    this.stat,
    this.controller,
    this.book,
    this.appearance,
  );

  final String path;
  final FileStat stat;
  final galley.GalleyController controller;
  final galley.EpubBook book;
  final _ReaderAppearance appearance;
  late final Timer _expiry;
  bool _alive = true;
  static final _recent = <_RecentBook>[];

  void retain() {
    _recent.removeWhere((item) {
      if (item.path == path) {
        item.discard();
        return true;
      }
      return false;
    });
    while (_recent.length >= 3) {
      _recent.removeAt(0).discard();
    }
    _recent.add(this);
    WidgetsBinding.instance.addObserver(this);
    _expiry = Timer(const Duration(minutes: 10), discard);
  }

  static _RecentBook? take(String path, FileStat stat) {
    final index = _recent.indexWhere((item) => item.path == path);
    if (index < 0) return null;
    final cached = _recent[index];
    if (stat.type != FileSystemEntityType.file ||
        cached.stat.modified != stat.modified ||
        cached.stat.changed != stat.changed ||
        cached.stat.size != stat.size ||
        cached.controller.value.status is! galley.ReaderReady) {
      cached.discard();
      return null;
    }
    cached._detach();
    return cached;
  }

  void _detach() {
    _recent.remove(this);
    _expiry.cancel();
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didHaveMemoryPressure() => discard();

  void discard() {
    if (!_alive) return;
    _alive = false;
    _detach();
    controller.dispose();
    unawaited(book.close());
  }
}

class EpubReaderPage extends StatefulWidget {
  static void clearRecent() {
    for (final item in _RecentBook._recent.toList()) {
      item.discard();
    }
  }

  const EpubReaderPage({
    super.key,
    required this.path,
    required this.title,
    this.wordCount = 0,
    this.isMobi = false,
    this.source,
    this.quote,
    this.author,
    this.libraryPath,
    this.nextTitle,
    this.onMetadata,
  });

  final String path;
  final bool isMobi;
  final String? source;
  final String? libraryPath;
  final String? nextTitle;
  final SaveMetadata? onMetadata;
  final LinkedQuote? quote;
  final String title;
  final int wordCount;
  final String? author;

  @override
  State<EpubReaderPage> createState() => _EpubReaderPageState();
}

class _EpubReaderPageState extends State<EpubReaderPage>
    with NoteControls<EpubReaderPage>, NextBookPrompt<EpubReaderPage> {
  @override
  String? get nextTitle => widget.nextTitle;

  @override
  bool get atBookEnd =>
      !_isOpening &&
      _controller.value.status is galley.ReaderReady &&
      _controller.value.isLastPage;

  void _turnForward() {
    if (atBookEnd && nextTitle != null) {
      promptNextBook();
    } else {
      _controller.next();
    }
  }

  @override
  String get quoteSource => widget.source ?? widget.path;
  @override
  LinkedQuote? get initialQuote => widget.quote;
  @override
  String quoteLabel(BookNote note) {
    final spine = note.anchor['start']['spine'] as int;
    return 'Chapter ${spine + 1}';
  }

  @override
  Future<void> locateQuote(LinkedQuote quote) async {
    final r = quote.ranges.single;
    if (r.length != 5) throw const FormatException();
    final start = galley.DocumentPosition(r[0], r[1], r[2]);
    final end = galley.DocumentPosition(r[0], r[3], r[4]);
    if (start >= end ||
        !quote.matches(await _controller.textBetween(start, end))) {
      throw const FormatException();
    }
    if (!mounted) return;
    await _navigateWithoutReadingCredit(() => _controller.goTo(start));
    if (mounted) _controller.select(start, end);
  }

  @override
  void applyHighlights(List<BookNote> notes) {
    final marks = <galley.Highlight>[];
    for (final n in notes) {
      try {
        marks.add(
          galley.Highlight(
            id: n.id,
            start: galley.DocumentPosition.fromJson(n.anchor['start']),
            end: galley.DocumentPosition.fromJson(n.anchor['end']),
            style: galley.HighlightStyle.background(
              display.monochrome ? 0x50000000 : 0x70FFC107,
            ),
          ),
        );
      } catch (_) {
        noteMessage('A saved passage could not be located.');
      }
    }
    _controller.highlights = marks;
  }

  void _loadNotes() {
    _controller.clearSelection();
    _controller.highlights = [];
    unawaited(loadNotes(Future.value(_book!.contentFingerprint), widget.title));
  }

  late galley.GalleyController _controller;
  FileStat? _fileStat;
  final _stateStore = ReaderStateStore();
  galley.EpubBook? _book;
  StreamSubscription<galley.ReaderEvent>? _eventSubscription;
  AppLifecycleListener? _lifecycleListener;
  Timer? _positionSaveTimer;
  _ReaderAppearance _appearance = const _ReaderAppearance();
  double? _lastReadingProgress;
  double _partialWordCount = 0;
  late int _wordCount = widget.wordCount;
  bool _ignoreProgrammaticProgress = false;
  String? _error;
  bool _isOpening = true;

  @override
  void initState() {
    super.initState();
    _controller = galley.GalleyController();

    _lifecycleListener = AppLifecycleListener(
      onPause: _saveCurrentPosition,
      onHide: _saveCurrentPosition,
    );
    unawaited(_openBook());
  }

  Future<void> _countWords() async {
    final words = await EpubScanner().countWords(widget.path);
    if (mounted && words > 0) setState(() => _wordCount = words);
  }

  Future<void> _openBook() async {
    try {
      final stat = await FileStat.stat(widget.path);
      if (!mounted) return;
      _fileStat = stat;
      final cached = _RecentBook.take(widget.path, stat);
      if (cached != null) {
        _controller.dispose();
        _controller = cached.controller;
        _book = cached.book;
        _appearance = cached.appearance;
        _controller.preferences = _appearance.preferences;
        _lastReadingProgress = _controller.value.progress;
        _eventSubscription = _controller.events.listen(_handleReaderEvent);
        setState(() => _isOpening = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _loadNotes();
        });
        return;
      }

      _eventSubscription = _controller.events.listen(_handleReaderEvent);
      final savedState = await _stateStore.load();
      if (!mounted) return;
      _appearance = _ReaderAppearance.fromJson(savedState.settings);
      _controller.preferences = _appearance.preferences;

      final galley.EpubBook book;
      if (widget.isMobi) {
        final cached = await cachedMobiEpub(widget.path);
        book = cached != null
            ? await galley.EpubBook.open(cached)
            : await galley.EpubBook.fromBytes(await openMobi(widget.path));
      } else {
        book = await galley.EpubBook.open(widget.path);
      }
      if (!mounted) {
        await book.close();
        return;
      }
      _book = book;
      galley.DocumentPosition? resumePosition;
      final savedProgress = savedState.positions[book.contentFingerprint];
      if (savedProgress is Map) {
        try {
          final positionJson = savedProgress['position'] ?? savedProgress;
          resumePosition = galley.DocumentPosition.fromJson(positionJson);
          final progress = savedProgress['progress'];
          if (progress is num) _lastReadingProgress = progress.toDouble();
        } catch (_) {
          resumePosition = null;
        }
      }
      await _controller.open(book, at: resumePosition);
      _lastReadingProgress ??= _controller.value.progress;
      if (mounted) setState(() => _isOpening = false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadNotes();
      });
      if (!widget.isMobi && _wordCount == 0) {
        unawaited(_countWords());
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _isOpening = false;
        });
      }
    }
  }

  void _handleReaderEvent(galley.ReaderEvent event) {
    switch (event) {
      case galley.PositionSettled(:final position, :final progress):
        _recordReadingProgress(event.origin, progress);
        _schedulePositionSave(position, progress);
        break;
      case galley.HighlightTapped(:final ids):
        final note = notebook?.notes
            .where((n) => ids.contains(n.id))
            .firstOrNull;
        if (note != null) unawaited(editNote(note));
        break;
      case galley.InternalLinkTapped(:final target):
        unawaited(
          _navigateWithoutReadingCredit(() => _controller.goTo(target)),
        );
        break;
      case galley.ExternalLinkTapped(:final uri):
        unawaited(_openExternalLink(uri));
        break;
      default:
        break;
    }
  }

  void _recordReadingProgress(galley.PageChangeOrigin origin, double progress) {
    final previous = _lastReadingProgress ?? progress;
    final countsAsReading =
        origin == galley.PageChangeOrigin.gesture ||
        origin == galley.PageChangeOrigin.accessibility ||
        origin == galley.PageChangeOrigin.program &&
            !_ignoreProgrammaticProgress;
    if (countsAsReading && progress > previous && _wordCount > 0) {
      _partialWordCount += _wordCount * (progress - previous);
      final words = _partialWordCount.floor();
      if (words > 0) {
        _partialWordCount -= words;
        unawaited(_stateStore.recordWordsRead(words).catchError((_) {}));
      }
    }
    _lastReadingProgress = progress;
  }

  bool _seeking = false;

  Future<void> _seek(double fraction) async {
    if (_seeking) return;
    setState(() => _seeking = true);
    try {
      final target = await progressTarget(_controller, fraction);
      if (!mounted || target == null) return;
      _controller.clearSelection();
      await _navigateWithoutReadingCredit(() => _controller.goTo(target));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not jump to this position. $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _seeking = false);
    }
  }

  Future<void> _navigateWithoutReadingCredit(
    Future<void> Function() navigate,
  ) async {
    _ignoreProgrammaticProgress = true;
    try {
      await navigate();
    } finally {
      _ignoreProgrammaticProgress = false;
    }
  }

  Future<void> _openExternalLink(Uri uri) async {
    if (!const {
      'http',
      'https',
      'mailto',
      'tel',
      'sms',
    }.contains(uri.scheme.toLowerCase())) {
      _showLinkError(uri);
      return;
    }
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) _showLinkError(uri);
    } catch (_) {
      if (mounted) _showLinkError(uri);
    }
  }

  void _showLinkError(Uri uri) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Could not open this link: $uri')));
  }

  void _schedulePositionSave(
    galley.DocumentPosition position,
    double progress,
  ) {
    final book = _book;
    if (book == null) return;
    _positionSaveTimer?.cancel();
    _positionSaveTimer = Timer(const Duration(milliseconds: 450), () {
      unawaited(_savePosition(book.contentFingerprint, position, progress));
    });
  }

  void _saveCurrentPosition() {
    _positionSaveTimer?.cancel();
    final book = _book;
    final position = _controller.value.resumePosition;
    if (book != null && position != null) {
      unawaited(
        _savePosition(
          book.contentFingerprint,
          position,
          _controller.value.progress,
        ),
      );
    }
  }

  Future<void> _savePosition(
    String fingerprint,
    galley.DocumentPosition position,
    double progress,
  ) async {
    try {
      await _stateStore.savePosition(
        fingerprint,
        position.toJson(),
        progress: progress,
        path: widget.libraryPath ?? widget.source ?? widget.path,
      );
    } catch (_) {
      // A failed progress write should not interrupt reading.
    }
  }

  void _changeAppearance(_ReaderAppearance appearance) {
    setState(() => _appearance = appearance);
    _controller.preferences = appearance.preferences;
    unawaited(_stateStore.saveSettings(appearance.toJson()).catchError((_) {}));
  }

  void _showSettings() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _ReaderSettingsSheet(
        appearance: _appearance,
        onChanged: _changeAppearance,
      ),
    );
  }

  @override
  void dispose() {
    _saveCurrentPosition();
    _positionSaveTimer?.cancel();
    unawaited(_eventSubscription?.cancel());
    _lifecycleListener?.dispose();
    final book = _book;
    final stat = _fileStat;
    final state = _controller.value;
    if (book != null &&
        stat != null &&
        !_isOpening &&
        _error == null &&
        state.status is galley.ReaderReady &&
        !state.isRepaginating) {
      _controller.clearSelection();
      _RecentBook(widget.path, stat, _controller, book, _appearance).retain();
    } else {
      _controller.dispose();
      if (book != null) unawaited(book.close());
    }
    super.dispose();
  }

  void _showContents() {
    final book = _book;
    if (book == null) return;

    final entries = <({galley.NavPoint point, int depth})>[];
    void addEntries(List<galley.NavPoint> points, int depth) {
      for (final point in points) {
        entries.add((point: point, depth: depth));
        addEntries(point.children, depth + 1);
      }
    }

    addEntries(book.navigation.toc, 0);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: (!display.enabled && _appearance.isDark)
          ? const Color(0xFF202326)
          : Colors.white,
      builder: (context) => SafeArea(
        child: entries.isEmpty
            ? SizedBox(
                height: 160,
                child: Center(
                  child: Text(
                    'This book has no table of contents.',
                    style: TextStyle(
                      color: (!display.enabled && _appearance.isDark)
                          ? _darkReaderForeground
                          : display.enabled
                          ? Colors.black
                          : _lightReaderForeground,
                    ),
                  ),
                ),
              )
            : ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.7,
                ),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: entries.length,
                  itemBuilder: (context, index) {
                    final entry = entries[index];
                    return ListTile(
                      contentPadding: EdgeInsets.only(
                        left: 16 + entry.depth * 20,
                        right: 16,
                      ),
                      title: Text(
                        entry.point.label,
                        style: TextStyle(
                          color: (!display.enabled && _appearance.isDark)
                              ? _darkReaderForeground
                              : display.enabled
                              ? Colors.black
                              : _lightReaderForeground,
                        ),
                      ),
                      onTap: () {
                        unawaited(
                          _navigateWithoutReadingCredit(
                            () => _controller.goToTocEntry(entry.point),
                          ),
                        );
                        Navigator.of(context).pop();
                      },
                    );
                  },
                ),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ReaderControls(
    enabled: !_isOpening && _error == null && _book != null,
    turn: (direction) {
      if (direction < 0) {
        _controller.previous();
      } else {
        _turnForward();
      }
    },
    child: Scaffold(
      backgroundColor: (!display.enabled && _appearance.isDark)
          ? _darkReaderBackground
          : display.enabled
          ? Colors.white
          : _lightReaderBackground,
      appBar: AppBar(
        backgroundColor: (!display.enabled && _appearance.isDark)
            ? _darkReaderBackground
            : display.enabled
            ? Colors.white
            : _lightReaderBackground,
        foregroundColor: (!display.enabled && _appearance.isDark)
            ? _darkReaderForeground
            : display.enabled
            ? Colors.black
            : _lightReaderForeground,
        titleSpacing: 8,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16),
            ),
            if (widget.author != null)
              Text(
                widget.author!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: Color(0xFF77736B)),
              ),
          ],
        ),
        actions: [
          ValueListenableBuilder<galley.ReaderSelection?>(
            valueListenable: _controller.selection,
            builder: (_, selection, _) => notesButton(
              highlight: selection == null || selection.text.trim().isEmpty
                  ? null
                  : () {
                      _controller.clearSelection();
                      editNote(
                        BookNote({
                          'start': selection.start.toJson(),
                          'end': selection.end.toJson(),
                        }, selection.text),
                      );
                    },
            ),
          ),
          markdownButton(),
          const ReaderVolumeButton(),
          IconButton(
            tooltip: 'Reader settings',
            onPressed: _isOpening ? null : _showSettings,
            icon: const Icon(Icons.text_format_rounded),
          ),
          IconButton(
            tooltip: 'Table of contents',
            onPressed: _book == null || _isOpening ? null : _showContents,
            icon: const Icon(Icons.format_list_bulleted_rounded),
          ),
        ],
      ),
      body: withMarkdown(
        Column(
          children: [
            Expanded(
              child: ValueListenableBuilder<galley.ReaderState>(
                valueListenable: _controller,
                builder: (context, state, _) {
                  final readerError =
                      _error ??
                      (state.status is galley.ReaderFailed
                          ? (state.status as galley.ReaderFailed).error
                                .toString()
                          : null);
                  if (readerError != null) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'Could not open this book.\n$readerError',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    );
                  }
                  checkBookEnd();
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      StableViewport(
                        delay: display.reduced
                            ? Duration.zero
                            : const Duration(milliseconds: 120),
                        builder: (_, _) => LayoutBuilder(
                          builder: (_, constraints) => galley.GalleyReader(
                            onTap: display.device.has(DeviceOption.leftHanded)
                                ? (point) {
                                    final edge = edgeDirection(
                                      point.dx,
                                      constraints.maxWidth,
                                    );
                                    if (edge < 0) _turnForward();
                                    if (edge > 0) _controller.previous();
                                  }
                                : null,
                            edgeTaps:
                                display.device.has(DeviceOption.leftHanded)
                                ? null
                                : const galley.EdgeTapZones(
                                    fraction: edgeFraction,
                                  ),
                            controller: _controller,
                            turnDuration: display.reduced
                                ? Duration.zero
                                : const Duration(milliseconds: 140),
                          ),
                        ),
                      ),
                      ValueListenableBuilder<galley.ReaderSelection?>(
                        valueListenable: _controller.selection,
                        child: ReaderMouseSelection(
                          positionAt: _controller.positionAt,
                          select: _controller.select,
                        ),
                        builder: (context, selection, child) {
                          final save = widget.onMetadata;
                          if (save == null ||
                              selection == null ||
                              selection.text.trim().isEmpty) {
                            return GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              child: child,
                            );
                          }
                          Future<void> menu(Offset point) async {
                            final overlay =
                                Overlay.of(context).context.findRenderObject()!
                                    as RenderBox;
                            final add = await showMenu<bool>(
                              context: context,
                              position: RelativeRect.fromRect(
                                overlay.globalToLocal(point) & Size.zero,
                                Offset.zero & overlay.size,
                              ),
                              items: const [
                                PopupMenuItem(
                                  value: true,
                                  child: Text('Add metadata'),
                                ),
                              ],
                            );
                            if (add == true && context.mounted) {
                              await reviewMetadata(
                                context,
                                save,
                                selection: selection.text,
                              );
                            }
                          }

                          return GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onSecondaryTapUp: (d) => menu(d.globalPosition),
                            onLongPressStart: (d) => menu(d.globalPosition),
                            child: child,
                          );
                        },
                      ),

                      if (_isOpening || state.status is galley.ReaderOpening)
                        ColoredBox(
                          color: (!display.enabled && _appearance.isDark)
                              ? _darkReaderBackground
                              : display.enabled
                              ? Colors.white
                              : _lightReaderBackground,
                          child: const Center(child: DisplayLoading()),
                        ),
                    ],
                  );
                },
              ),
            ),
            if (_error == null &&
                _controller.value.status is! galley.ReaderFailed)
              SafeArea(
                top: false,
                child: ValueListenableBuilder<galley.ReaderState>(
                  valueListenable: _controller,
                  builder: (context, state, _) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ReaderProgress(
                        progress: state.progress,
                        dark: (!display.enabled && _appearance.isDark),
                        onSeek:
                            !_isOpening &&
                                state.status is galley.ReaderReady &&
                                state.estimatedTotalPages > 1 &&
                                !_seeking
                            ? _seek
                            : null,
                      ),
                      Container(
                        height: 58,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        decoration: BoxDecoration(
                          color: (!display.enabled && _appearance.isDark)
                              ? _darkReaderBackground
                              : display.enabled
                              ? Colors.white
                              : _lightReaderBackground,
                          border: Border(
                            top: BorderSide(
                              color: (!display.enabled && _appearance.isDark)
                                  ? const Color(0xFF34383A)
                                  : const Color(0xFFE2DED5),
                            ),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            IconButton(
                              tooltip: 'Previous page',
                              onPressed: _book == null || _isOpening
                                  ? null
                                  : () => _controller.previous(),
                              icon: const Icon(Icons.chevron_left_rounded),
                            ),
                            Text(
                              state.page == null
                                  ? 'Opening…'
                                  : '${state.page} / ${state.pageIsEstimate ? '~' : ''}${state.estimatedTotalPages}  ·  ${(state.progress * 100).round()}%',
                              style: TextStyle(
                                color: (!display.enabled && _appearance.isDark)
                                    ? const Color(0xFFB7B8B5)
                                    : const Color(0xFF77736B),
                                fontSize: 12,
                              ),
                            ),
                            IconButton(
                              tooltip: atBookEnd && nextTitle != null
                                  ? 'Next book'
                                  : 'Next page',
                              onPressed: _book == null || _isOpening
                                  ? null
                                  : _turnForward,
                              icon: const Icon(Icons.chevron_right_rounded),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _ReaderSettingsSheet extends StatelessWidget {
  const _ReaderSettingsSheet({
    required this.appearance,
    required this.onChanged,
  });

  final _ReaderAppearance appearance;
  final ValueChanged<_ReaderAppearance> onChanged;

  @override
  Widget build(BuildContext context) {
    var current = appearance;
    return StatefulBuilder(
      builder: (context, setSheetState) {
        final foreground = !display.enabled && current.isDark
            ? _darkReaderForeground
            : display.enabled
            ? Colors.black
            : _lightReaderForeground;
        return Container(
          decoration: BoxDecoration(
            color: !display.enabled && current.isDark
                ? const Color(0xFF202326)
                : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Reading settings',
                    style: TextStyle(
                      color: foreground,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Font size',
                          style: TextStyle(
                            color: foreground,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        '${current.fontSize.round()} pt',
                        style: TextStyle(color: foreground),
                      ),
                    ],
                  ),
                  Slider(
                    value: current.fontSize,
                    min: 14,
                    max: 30,
                    divisions: 8,
                    label: '${current.fontSize.round()} pt',
                    onChanged: (value) {
                      setSheetState(
                        () => current = current.copyWith(fontSize: value),
                      );
                    },
                    onChangeEnd: (_) => onChanged(current),
                  ),
                  const SizedBox(height: 8),
                  if (!display.enabled)
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(
                          value: false,
                          icon: Icon(Icons.wb_sunny_outlined),
                          label: Text('Light'),
                        ),
                        ButtonSegment(
                          value: true,
                          icon: Icon(Icons.dark_mode_outlined),
                          label: Text('Dark'),
                        ),
                      ],
                      selected: {current.isDark},
                      onSelectionChanged: (selection) {
                        final updated = current.copyWith(
                          isDark: selection.first,
                        );
                        current = updated;
                        setSheetState(() {});
                        onChanged(updated);
                      },
                    ),
                  const SizedBox(height: 14),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Book')),
                      ButtonSegment(value: true, label: Text('Serif')),
                    ],
                    selected: {current.isSerif},
                    onSelectionChanged: (selection) {
                      final updated = current.copyWith(
                        isSerif: selection.first,
                      );
                      current = updated;
                      setSheetState(() {});
                      onChanged(updated);
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
