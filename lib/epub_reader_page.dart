import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:galley/galley.dart' as galley;
import 'package:url_launcher/url_launcher.dart';

import 'reader_state_store.dart';
import 'reader_controls.dart';
import 'mobi_reader.dart';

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
        background: isDark ? 0xFF151719 : 0xFFF2EEE5,
        text: isDark ? 0xFFE4E2DE : 0xFF25231F,
        link: isDark ? 0xFF91BDF5 : 0xFF285EA8,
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
  static _RecentBook? _recent;

  void retain() {
    _recent?.discard();
    _recent = this;
    WidgetsBinding.instance.addObserver(this);
    _expiry = Timer(const Duration(minutes: 2), discard);
  }

  static _RecentBook? take(String path, FileStat stat) {
    final cached = _recent;
    if (cached == null) return null;
    if (cached.path != path ||
        stat.type != FileSystemEntityType.file ||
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
    _recent = null;
    _expiry.cancel();
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didHaveMemoryPressure() => discard();

  void discard() {
    if (_recent != this) return;
    _detach();
    controller.dispose();
    unawaited(book.close());
  }
}

class EpubReaderPage extends StatefulWidget {
  const EpubReaderPage({
    super.key,
    required this.path,
    required this.title,
    this.wordCount = 0,
    this.isMobi = false,
    this.author,
  });

  final String path;
  final bool isMobi;
  final String title;
  final int wordCount;
  final String? author;

  @override
  State<EpubReaderPage> createState() => _EpubReaderPageState();
}

class _EpubReaderPageState extends State<EpubReaderPage> {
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
        _lastReadingProgress = _controller.value.progress;
        _eventSubscription = _controller.events.listen(_handleReaderEvent);
        setState(() => _isOpening = false);
        return;
      }

      _eventSubscription = _controller.events.listen(_handleReaderEvent);
      final savedState = await _stateStore.load();
      if (!mounted) return;
      _appearance = _ReaderAppearance.fromJson(savedState.settings);
      _controller.preferences = _appearance.preferences;

      final book = widget.isMobi
          ? await galley.EpubBook.fromBytes(await openMobi(widget.path))
          : await galley.EpubBook.open(widget.path);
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
    if (countsAsReading && progress > previous && widget.wordCount > 0) {
      _partialWordCount += widget.wordCount * (progress - previous);
      final words = _partialWordCount.floor();
      if (words > 0) {
        _partialWordCount -= words;
        unawaited(_stateStore.recordWordsRead(words).catchError((_) {}));
      }
    }
    _lastReadingProgress = progress;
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
      backgroundColor: _appearance.isDark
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
                      color: _appearance.isDark
                          ? _darkReaderForeground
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
                          color: _appearance.isDark
                              ? _darkReaderForeground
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
        _controller.next();
      }
    },
    child: Scaffold(
      backgroundColor: _appearance.isDark
          ? _darkReaderBackground
          : _lightReaderBackground,
      appBar: AppBar(
        backgroundColor: _appearance.isDark
            ? _darkReaderBackground
            : _lightReaderBackground,
        foregroundColor: _appearance.isDark
            ? _darkReaderForeground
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
      body: Column(
        children: [
          Expanded(
            child: ValueListenableBuilder<galley.ReaderState>(
              valueListenable: _controller,
              builder: (context, state, _) {
                final readerError =
                    _error ??
                    (state.status is galley.ReaderFailed
                        ? (state.status as galley.ReaderFailed).error.toString()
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
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    galley.GalleyReader(
                      edgeTaps: const galley.EdgeTapZones(
                        fraction: edgeFraction,
                      ),
                      controller: _controller,
                      turnDuration: const Duration(milliseconds: 140),
                    ),
                    if (_isOpening || state.status is galley.ReaderOpening)
                      ColoredBox(
                        color: _appearance.isDark
                            ? _darkReaderBackground
                            : _lightReaderBackground,
                        child: const Center(child: CircularProgressIndicator()),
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
                    LinearProgressIndicator(
                      value: state.progress.clamp(0.0, 1.0).toDouble(),
                      minHeight: 2,
                      backgroundColor: _appearance.isDark
                          ? const Color(0xFF33383B)
                          : const Color(0xFFE2DED5),
                      color: _appearance.isDark
                          ? const Color(0xFFB9EF6A)
                          : const Color(0xFF617E3E),
                    ),
                    Container(
                      height: 58,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      decoration: BoxDecoration(
                        color: _appearance.isDark
                            ? _darkReaderBackground
                            : _lightReaderBackground,
                        border: Border(
                          top: BorderSide(
                            color: _appearance.isDark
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
                              color: _appearance.isDark
                                  ? const Color(0xFFB7B8B5)
                                  : const Color(0xFF77736B),
                              fontSize: 12,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Next page',
                            onPressed: _book == null || _isOpening
                                ? null
                                : () => _controller.next(),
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
        final foreground = current.isDark
            ? _darkReaderForeground
            : _lightReaderForeground;
        return Container(
          decoration: BoxDecoration(
            color: current.isDark ? const Color(0xFF202326) : Colors.white,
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
                      final updated = current.copyWith(isDark: selection.first);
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
