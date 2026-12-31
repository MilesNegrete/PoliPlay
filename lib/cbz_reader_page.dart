import 'eink.dart';
import 'device.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import 'book_cover.dart';
import 'book_notes.dart';
import 'cbz_archive.dart';
import 'linked_quote.dart';
import 'note_controls.dart';

import 'package:material_ui/material_ui.dart';

import 'reader_state_store.dart';
import 'reader_controls.dart';
import 'stable_viewport.dart';

({int first, int last}) comicSpread(
  int page,
  int total, {
  required bool paired,
}) {
  final first = paired && page.isEven ? page - 1 : page;
  return (first: first, last: paired && first < total ? first + 1 : first);
}

class CbzReaderPage extends StatefulWidget {
  const CbzReaderPage({
    super.key,
    required this.path,
    required this.title,
    required this.source,
    this.quote,
    this.nextTitle,
    this.libraryPath,
  });
  final String path, title, source;
  final String? libraryPath, nextTitle;
  final LinkedQuote? quote;
  @override
  State<CbzReaderPage> createState() => _CbzReaderPageState();
}

class _CbzReaderPageState extends State<CbzReaderPage>
    with NoteControls<CbzReaderPage>, NextBookPrompt<CbzReaderPage> {
  final store = ReaderStateStore();
  final transform = TransformationController();
  String get keyName => 'cbz:${widget.source}';
  CbzArchive? archive;
  String? error;
  int page = 1, total = 0;
  bool paired = false, rtl = false, fitWidth = false;
  final _bytes = <int, Uint8List>{};

  @override
  String get quoteSource => widget.source;
  @override
  LinkedQuote? get initialQuote => widget.quote;
  @override
  bool get readyForQuote => total > 0;
  @override
  String quoteLabel(BookNote note) => 'Page ${note.anchor['page'] ?? page}';

  @override
  Future<void> locateQuote(LinkedQuote quote) async {
    final target = quote.ranges.isEmpty ? 0 : quote.ranges.first.first;
    if (target < 1 || target > total) throw const FormatException();
    _go(target);
  }

  @override
  void applyHighlights(List<BookNote> notes) {}

  @override
  String? get nextTitle => widget.nextTitle;

  @override
  bool get atBookEnd => total > 0 && _spread.last == total;

  ({int first, int last}) get _spread =>
      comicSpread(page, total, paired: paired);

  @override
  void initState() {
    super.initState();
    loadNotes(_cbzIdentity(widget.path), widget.title);
    _open();
  }

  @override
  void dispose() {
    archive?.close();
    transform.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    try {
      final opened = CbzArchive.open(widget.path);
      archive = opened;
      total = opened.pages.length;
      rtl = opened.rightToLeft;
      if (total == 0) {
        error = 'This comic has no readable pages.';
      } else {
        try {
          final state = await store.load();
          if (!mounted) return;
          final entry = state.positions[keyName];
          final position = entry is Map ? entry['position'] : null;
          final saved = position is Map ? position['page'] : null;
          if (saved is int && saved > 0) page = saved;
        } catch (_) {}
        page = page.clamp(1, total);
        await _loadVisible();
        followInitialQuote();
        checkBookEnd();
      }
    } catch (failure) {
      error = 'Could not open this comic.\n$failure';
    }
    if (mounted) setState(() {});
  }

  Future<void> _loadVisible() async {
    final opened = archive;
    if (opened == null || total == 0) return;
    final wanted = <int>{
      for (var n = _spread.first; n <= _spread.last; n++) n,
      if (_spread.first > 1) _spread.first - 1,
      if (_spread.last < total) _spread.last + 1,
    };
    for (final number in wanted) {
      _bytes[number] ??= opened.pageBytes(number - 1);
    }
    _bytes.removeWhere((number, _) => (number - page).abs() > 3);
    if (mounted) setState(() {});
  }

  void _save() {
    if (total <= 0) return;
    store.savePosition(
      keyName,
      {'page': page},
      progress: _spread.last / total,
      path: widget.libraryPath ?? widget.source,
    );
  }

  void _go(int number) {
    if (total <= 0) return;
    final next = number.clamp(1, total);
    setState(() {
      page = next;
      transform.value = Matrix4.identity();
    });
    _loadVisible();
    _save();
    checkBookEnd();
  }

  void _turn(int direction) {
    if (total <= 0) return;
    final target = direction > 0 ? _spread.last + 1 : _spread.first - 1;
    if (target >= 1 && target <= total) {
      _go(target);
    } else if (direction > 0 && _spread.last == total) {
      promptNextBook();
    }
  }

  Future<void> _setCover([int? number]) async {
    final opened = archive;
    final pageNumber = number ?? page;
    if (opened == null || pageNumber < 1 || pageNumber > total) return;
    try {
      final bytes = _bytes[pageNumber] ?? opened.pageBytes(pageNumber - 1);
      if (!mounted) return;
      await applyBookCover(
        context,
        widget.libraryPath ?? widget.source,
        bytes,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not set the cover. $error')),
        );
      }
    }
  }

  Future<void> _pageMenu(Offset point, int number) async {
    final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        overlay.globalToLocal(point) & Size.zero,
        Offset.zero & overlay.size,
      ),
      items: const [
        PopupMenuItem(value: 'cover', child: Text('Set as cover')),
      ],
    );
    if (action == 'cover' && mounted) await _setCover(number);
  }

  void _zoom(double factor) {
    final current = transform.value.getMaxScaleOnAxis();
    final next = (current * factor).clamp(1.0, 5.0);
    transform.value = Matrix4.identity()..scaleByDouble(next, next, 1, 1);
  }

  Widget _pageImage(int number, {required bool width}) {
    final bytes = _bytes[number];
    if (bytes == null) return const Center(child: DisplayLoading());
    return Image.memory(
      bytes,
      fit: width ? BoxFit.fitWidth : BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => Center(
        child: Text(
          'This comic page could not be shown.',
          style: TextStyle(
            color: display.enabled ? Colors.black : Colors.white,
          ),
        ),
      ),
    );
  }

  Widget _spreadView() {
    final pages = [for (var n = _spread.first; n <= _spread.last; n++) n];
    if (rtl && pages.length == 2) {
      pages.setAll(0, pages.reversed);
    }
    final width = fitWidth && pages.length == 1;
    final images = [
      for (final number in pages)
        Expanded(child: _pageImage(number, width: false)),
    ];
    final content = pages.length == 1
        ? _pageImage(pages.single, width: width)
        : Row(children: images);
    final framed = width ? SingleChildScrollView(child: content) : content;
    return InteractiveViewer(
      transformationController: transform,
      minScale: 1,
      maxScale: 5,
      child: framed,
    );
  }

  @override
  Widget build(BuildContext context) => ReaderControls(
    enabled: total > 0,
    turn: _turn,
    child: Scaffold(
      backgroundColor: display.enabled ? Colors.white : Colors.black,
      appBar: AppBar(
        title: Text(widget.title, overflow: TextOverflow.ellipsis),
        actions: [
          notesButton(),
          markdownButton(),
          const ReaderVolumeButton(),
          IconButton(
            tooltip: 'Set as cover',
            onPressed: total > 0 ? _setCover : null,
            icon: const Icon(Icons.image_outlined),
          ),
          IconButton(
            tooltip: fitWidth ? 'Fit screen' : 'Fit width',
            onPressed: total > 0
                ? () => setState(() => fitWidth = !fitWidth)
                : null,
            icon: Icon(fitWidth ? Icons.fit_screen : Icons.swap_vert),
          ),
          IconButton(
            tooltip: 'Zoom out',
            onPressed: total > 0 ? () => _zoom(0.8) : null,
            icon: const Icon(Icons.zoom_out),
          ),
          IconButton(
            tooltip: 'Zoom in',
            onPressed: total > 0 ? () => _zoom(1.25) : null,
            icon: const Icon(Icons.zoom_in),
          ),
        ],
      ),
      body: withMarkdown(
        Column(
          children: [
            Expanded(
              child: error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(error!, textAlign: TextAlign.center),
                      ),
                    )
                  : archive == null
                  ? const Center(child: DisplayLoading())
                  : StableViewport(
                      delay: display.reduced
                          ? Duration.zero
                          : const Duration(milliseconds: 120),
                      builder: (_, size) => GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onSecondaryTapUp: (details) =>
                            _pageMenu(details.globalPosition, page),
                        onLongPressStart: (details) =>
                            _pageMenu(details.globalPosition, page),
                        onTapUp: (details) {
                          final direction = edgeDirection(
                            details.localPosition.dx,
                            size.width,
                          );
                          if (direction == 0) return;
                          var turn = direction;
                          if (display.device.has(DeviceOption.leftHanded)) {
                            turn = -turn;
                          }
                          if (rtl) turn = -turn;
                          _turn(turn);
                        },
                        child: _spreadView(),
                      ),
                    ),
            ),
            if (total > 0)
              SafeArea(
                child: Row(
                  children: [
                    IconButton(
                      tooltip: paired ? 'Previous spread' : 'Previous page',
                      onPressed: _spread.first > 1 ? () => _turn(-1) : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Expanded(
                      child: Slider(
                        min: 1,
                        max: total.toDouble(),
                        value: page.clamp(1, total).toDouble(),
                        onChanged: total > 1
                            ? (v) => setState(() => page = v.round())
                            : null,
                        onChangeEnd: (v) => _go(v.round()),
                      ),
                    ),
                    Text(
                      _spread.first == _spread.last
                          ? '$page / $total'
                          : '${_spread.first}–${_spread.last} / $total',
                    ),
                    if (total > 1)
                      IconButton(
                        tooltip: paired ? 'Single page' : 'Two pages',
                        icon: Icon(
                          paired ? Icons.description_outlined : Icons.menu_book,
                        ),
                        onPressed: () {
                          setState(() => paired = !paired);
                          _go(page);
                        },
                      ),
                    IconButton(
                      tooltip: _spread.last == total && widget.nextTitle != null
                          ? 'Next book'
                          : paired
                          ? 'Next spread'
                          : 'Next page',
                      onPressed:
                          _spread.last < total || widget.nextTitle != null
                          ? () => _turn(1)
                          : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

Future<String> _cbzIdentity(String path) async {
  final file = File(path);
  final stat = await file.stat();
  try {
    final root = await getApplicationSupportDirectory();
    final dir = Directory('${root.path}/poliplay/fingerprints');
    await dir.create(recursive: true);
    final key = sha256
        .convert(
          utf8.encode(
            '$path:${stat.size}:${stat.modified.millisecondsSinceEpoch}',
          ),
        )
        .toString();
    final cached = File('${dir.path}/$key');
    if (await cached.exists()) {
      final value = (await cached.readAsString()).trim();
      if (value.startsWith('cbz:')) return value;
    }
    final hash = await sha256.bind(file.openRead()).first;
    final identity = 'cbz:$hash';
    await cached.writeAsString(identity, flush: true);
    return identity;
  } catch (_) {
    final hash = await sha256.bind(file.openRead()).first;
    return 'cbz:$hash';
  }
}
