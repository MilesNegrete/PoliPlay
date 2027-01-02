import 'reader_metadata.dart';
import 'eink.dart';
import 'device.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import 'book_cover.dart';
import 'book_notes.dart';
import 'book_search.dart';
import 'linked_quote.dart';
import 'local_pdf.dart';
import 'note_controls.dart';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import 'reader_state_store.dart';
import 'reader_controls.dart';
import 'stable_viewport.dart';

enum PdfZoom {
  auto('Auto zoom'),
  screen('Fit screen'),
  width('Fit width'),
  height('Fit height'),
  actual('100%'),
  large('150%'),
  doubleSize('200%');

  const PdfZoom(this.label);
  final String label;

  double scale(Size view, Size paper) {
    final w = view.width / paper.width;
    final h = view.height / paper.height;
    return switch (this) {
      auto => view.width < view.height ? w : (w < h ? w : h),
      screen => w < h ? w : h,
      width => w,
      height => h,
      actual => 1,
      large => 1.5,
      doubleSize => 2,
    };
  }
}

({int first, int last}) pdfSpread(int page, int total, {required bool paired}) {
  final first = paired && page.isEven ? page - 1 : page;
  return (first: first, last: paired && first < total ? first + 1 : first);
}

class PdfReaderPage extends StatefulWidget {
  const PdfReaderPage({
    super.key,
    required this.path,
    required this.title,
    required this.source,
    this.quote,
    this.nextTitle,
    this.onMetadata,
    this.libraryPath,
  });
  final String path, title, source;
  final String? libraryPath, nextTitle;
  final SaveMetadata? onMetadata;
  final LinkedQuote? quote;
  @override
  State<PdfReaderPage> createState() => _PdfReaderPageState();
}

class _PdfReaderPageState extends State<PdfReaderPage>
    with NoteControls<PdfReaderPage>, NextBookPrompt<PdfReaderPage> {
  bool selecting = false;
  final _marks = <int, List<PdfRect>>{};

  @override
  String get quoteSource => widget.source;
  @override
  LinkedQuote? get initialQuote => widget.quote;
  @override
  bool get readyForQuote => total > 0 && controller.isReady;
  @override
  String quoteLabel(BookNote note) =>
      'Page ${note.anchor['pages'].first['page']}';

  @override
  Future<void> locateQuote(LinkedQuote quote) async {
    final parts = <PdfPageTextRange>[];
    for (final r in quote.ranges) {
      if (r.length != 3 ||
          r[0] < 1 ||
          r[0] > total ||
          r[1] >= r[2] ||
          (parts.isNotEmpty && r[0] <= parts.last.pageNumber)) {
        throw const FormatException();
      }
      final text = await controller.pages[r[0] - 1].loadStructuredText(
        ensureLoaded: true,
      );
      if (!mounted) return;
      parts.add(PdfPageTextRange(pageText: text, start: r[1], end: r[2]));
    }
    if (!quote.matches(parts.map((r) => r.text).join('\n'))) {
      throw const FormatException();
    }
    final first = parts.first, last = parts.last;
    await controller.goToRectInsidePage(
      pageNumber: first.pageNumber,
      rect: first.pageText.charRects[first.start],
    );
    if (!mounted) return;
    await controller.textSelectionDelegate.setTextSelectionPointRange(
      PdfTextSelectionRange.fromPoints(
        PdfTextSelectionPoint(first.pageText, first.start),
        PdfTextSelectionPoint(last.pageText, last.end - 1),
      ),
    );
  }

  @override
  void applyHighlights(List<BookNote> notes) {
    _marks.clear();
    for (final note in notes) {
      try {
        for (final range in note.anchor['pages']) {
          for (final box in range['boxes']) {
            final coords = (box as List)
                .cast<num>()
                .map((n) => n.toDouble())
                .toList();
            (_marks[range['page'] as int] ??= []).add(
              PdfRect(coords[0], coords[1], coords[2], coords[3]),
            );
          }
        }
      } catch (_) {
        noteMessage('A saved PDF passage could not be located.');
      }
    }
    if (controller.isReady) controller.invalidate();
  }

  Future<void> _highlight() async {
    final selection = controller.textSelectionDelegate;
    if (!selection.isCopyAllowed) return;
    final ranges = await selection.getSelectedTextRanges();
    if (!mounted || ranges.isEmpty) return;
    final anchor = {
      'pages': [
        for (final r in ranges)
          {
            'page': r.pageNumber,
            'start': r.start,
            'end': r.end,
            'boxes': [
              for (final b in r.enumerateFragmentBoundingRects().map(
                (f) => f.bounds,
              ))
                [b.left, b.top, b.right, b.bottom],
            ],
          },
      ],
    };
    await selection.clearTextSelection();
    if (mounted) {
      await editNote(BookNote(anchor, ranges.map((r) => r.text).join('\n')));
    }
  }

  Duration get _duration =>
      display.reduced ? Duration.zero : const Duration(milliseconds: 200);
  final controller = PdfViewerController();
  late final PdfTextSearchSession _searcher = PdfTextSearchSession(
    controller,
    contextLength: 60,
    onNavigateToMatch: (c, match) => c.ensureVisible(
      c.calcRectForRectInsidePage(
        pageNumber: match.pageNumber,
        rect: match.bounds,
      ),
      duration: _duration,
      margin: 50,
    ),
  );
  final store = ReaderStateStore();
  String get keyName => 'pdf:${widget.source}';
  int page = 1, total = 0;
  Widget? viewer;
  bool _finding = false;
  final _searchInput = TextEditingController();
  final _searchFocus = FocusNode();
  String _activeQuery = '';

  @override
  void initState() {
    super.initState();
    loadNotes(_pdfIdentity(widget.path), widget.title);
    controller.addListener(checkBookEnd);
    _searcher.addListener(_onSearchUpdated);
    _open();
  }

  void _onSearchUpdated() {
    if (mounted) setState(() {});
  }

  void _openFind() {
    if (total <= 0) return;
    if (!_finding) setState(() => _finding = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_finding) return;
      _searchFocus.requestFocus();
      if (_searchInput.text.isNotEmpty) {
        _searchInput.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _searchInput.text.length,
        );
      }
    });
  }

  void _closeFind() {
    _activeQuery = '';
    _searcher.resetTextSearch();
    if (mounted) setState(() => _finding = false);
  }

  void _onSearchChanged(String raw) {
    final query = raw.trim();
    if (query.isEmpty) {
      _activeQuery = '';
      _searcher.resetTextSearch();
      return;
    }
    _runSearch(query, immediate: false);
  }

  void _onSearchSubmitted(String query) {
    if (query == _activeQuery &&
        _searcher.hasMatches &&
        !_searcher.isSearching) {
      _stepSearch(1);
      return;
    }
    _runSearch(query, immediate: true);
  }

  void _runSearch(String query, {required bool immediate}) {
    _activeQuery = query;
    _searcher.startTextSearch(
      query,
      caseInsensitive: true,
      goToFirstMatch: true,
      searchImmediately: immediate,
      startPageNumber: page,
      maxResults: 1000,
    );
  }

  void _stepSearch(int delta) {
    final count = _searcher.matches.length;
    if (count == 0) return;
    final base = _searcher.currentIndex ?? (delta > 0 ? -1 : 0);
    final next = (base + delta) % count;
    unawaited(_searcher.goToMatchOfIndex(next));
    setState(() {});
  }

  void _selectSearch(int index) {
    if (index < 0 || index >= _searcher.matches.length) return;
    unawaited(_searcher.goToMatchOfIndex(index));
    setState(() {});
  }

  bool paired = false;
  late final document = LocalPdf(widget.path);
  ({int first, int last}) get _spread => pdfSpread(page, total, paired: paired);

  Rect _bounds(int number) {
    final pages = controller.layout.pageLayouts;
    final range = pdfSpread(number, pages.length, paired: paired);
    return pages[range.first - 1].expandToInclude(pages[range.last - 1]);
  }

  void _toggleLayout() {
    final target = page;
    setState(() {
      paired = !paired;
      zoom = PdfZoom.auto;
      viewer = _buildViewer();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _go(target, animate: false);
    });
  }

  PdfZoom? zoom = PdfZoom.auto;

  @override
  void dispose() {
    _searcher.removeListener(_onSearchUpdated);
    _searcher.dispose();
    _searchInput.dispose();
    _searchFocus.dispose();
    controller.removeListener(checkBookEnd);
    super.dispose();
  }

  @override
  String? get nextTitle => widget.nextTitle;

  @override
  bool get atBookEnd =>
      total > 0 &&
      controller.isReady &&
      controller.visibleRect.bottom >=
          _bounds(total).bottom - 1 / controller.currentZoom;

  void _go(int number, {bool animate = true}) {
    if (!controller.isReady) return;
    final mode = zoom;
    final duration = animate ? _duration : Duration.zero;
    if (mode == null && !paired) {
      controller.goToPage(pageNumber: number, duration: duration);
      return;
    }
    final rect = _bounds(number);
    final view = controller.viewSize;
    final scale = (mode?.scale(view, rect.size) ?? controller.currentZoom)
        .clamp(controller.minScale, controller.maxScale);
    final center = Offset(
      rect.center.dx,
      rect.top + (view.height / scale).clamp(0, rect.height) / 2,
    );
    controller.goTo(
      controller.calcMatrixFor(center, zoom: scale),
      duration: duration,
    );
  }

  Future<void> _setCover([PdfPage? target]) async {
    if (!controller.isReady || total <= 0) return;
    final pdfPage = target ?? controller.pages[page - 1];
    final bytes = await pdfPageCover(pdfPage);
    if (!mounted) return;
    if (bytes == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This page could not be used as the cover.'),
        ),
      );
      return;
    }
    await applyBookCover(
      context,
      widget.libraryPath ?? widget.source,
      bytes,
    );
  }

  void _turn(int direction) {
    if (!controller.isReady) return;
    final target = direction > 0 ? _spread.last + 1 : _spread.first - 1;
    if (target >= 1 && target <= total) {
      _go(target);
    } else if (direction > 0 && _spread.last == total) {
      promptNextBook();
    }
  }

  Future<void> _open() async {
    final state = await store.load();
    if (!mounted) return;
    final entry = state.positions[keyName];
    final position = entry is Map ? entry['position'] : null;
    final saved = position is Map ? position['page'] : null;
    if (saved is int && saved > 0) page = saved;
    setState(() => viewer = _buildViewer());
  }

  Widget _buildViewer() => PdfViewer(
    document,
    controller: controller,
    initialPageNumber: page,
    params: PdfViewerParams(
      layoutStrategy: paired
          ? const FacingPagesLayout(coverPage: false)
          : const SequentialPagesLayout(),
      sizeDelegateProvider: const PdfViewerSizeDelegateProviderLegacy(
        useAlternativeFitScaleAsMinScale: false,
      ),
      onInteractionUpdate: (details) {
        if (details.scale != 1) zoom = null;
      },
      onViewSizeChanged: (_, old, c) {
        if (old == null) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && total > 0 && zoom != null) {
            _go(page, animate: false);
          }
        });
      },
      backgroundColor: display.enabled ? Colors.white : Colors.grey,
      pageDropShadow: display.enabled
          ? null
          : const PdfViewerParams().pageDropShadow,
      textSelectionParams: PdfTextSelectionParams(
        onTextSelectionChange: (s) {
          final active = s.hasSelectedText && s.isCopyAllowed;
          if (mounted && selecting != active) {
            setState(() => selecting = active);
          }
        },
      ),
      customizeContextMenuItems: (params, items) {
        final save = widget.onMetadata;
        final selection = params.textSelectionDelegate;
        if (save != null &&
            selection.isCopyAllowed &&
            selection.hasSelectedText) {
          items.insert(
            0,
            ContextMenuButtonItem(
              label: 'Add metadata',
              onPressed: () async {
                params.dismissContextMenu();
                final ranges = await selection.getSelectedTextRanges();
                if (mounted && ranges.isNotEmpty) {
                  await reviewMetadata(
                    context,
                    save,
                    selection: ranges.map((r) => r.text).join(' '),
                  );
                }
              },
            ),
          );
        }
        final hit = controller.getPdfPageHitTestResult(
          params.anchorA,
          useDocumentLayoutCoordinates: false,
        );
        if (hit == null) return;
        items.add(
          ContextMenuButtonItem(
            label: 'Set as cover',
            onPressed: () async {
              params.dismissContextMenu();
              await _setCover(hit.page);
            },
          ),
        );
        if (save == null || !selection.isCopyAllowed) return;
        for (final publisher in [false, true]) {
          final label = publisher ? 'Publisher page' : 'Title page';
          items.add(
            ContextMenuButtonItem(
              label: 'Use as ${label.toLowerCase()}',
              onPressed: () async {
                params.dismissContextMenu();
                String text = '';
                try {
                  text = (await hit.page.loadText())?.fullText ?? '';
                } catch (_) {
                  // Unreadable pages still support manual entry.
                }
                if (mounted) {
                  await reviewMetadata(
                    context,
                    save,
                    pageLabel: '$label · ${hit.page.pageNumber}',
                    suggestions: pageMetadata(text, publisher: publisher),
                  );
                }
              },
            ),
          );
        }
      },
      matchTextColor: display.monochrome
          ? const Color(0x30000000)
          : const Color(0x66FFEB3B),
      activeMatchTextColor: display.monochrome
          ? const Color(0x66000000)
          : const Color(0x99FF9800),
      pagePaintCallbacks: [
        _searcher.pageTextMatchPaintCallback,
        (canvas, rect, page) {
          final paint = Paint()
            ..color = display.monochrome
                ? const Color(0x50000000)
                : const Color(0x70FFC107);
          for (final box in _marks[page.pageNumber] ?? const <PdfRect>[]) {
            canvas.drawRect(
              box.toRectInDocument(page: page, pageRect: rect),
              paint,
            );
          }
        },
      ],
      onGeneralTap: (_, c, details) {
        if (details.type != PdfViewerGeneralTapType.tap ||
            details.tapOn == PdfViewerPart.selectedText) {
          return false;
        }
        final direction = edgeDirection(
          details.localPosition.dx,
          c.viewSize.width,
        );
        if (direction == 0) return false;
        _turn(
          display.device.has(DeviceOption.leftHanded) ? -direction : direction,
        );
        return true;
      },
      errorBannerBuilder: (_, error, stack, ref) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Could not open this PDF.\n$error'),
        ),
      ),
      onViewerReady: (doc, c) {
        if (!mounted) return;
        setState(() {
          total = doc.pages.length;
          page = c.pageNumber ?? page;
        });
        if (widget.quote == null) _go(page, animate: false);
        followInitialQuote();
        checkBookEnd();
      },
      onPageChanged: (n) {
        if (!mounted || n == null || !controller.isReady) return;
        setState(() {
          page = n;
          total = controller.pageCount;
        });
        if (total > 0) {
          store.savePosition(
            keyName,
            {'page': page},
            progress: _spread.last / total,
            path: widget.libraryPath ?? widget.source,
          );
        }
      },
    ),
  );

  @override
  Widget build(BuildContext context) => ReaderControls(
    enabled: total > 0,
    onFind: _openFind,
    turn: _turn,
    child: Scaffold(
      appBar: AppBar(
        title: Text(widget.title, overflow: TextOverflow.ellipsis),
        actions: [
          notesButton(highlight: selecting ? _highlight : null),
          markdownButton(),
          const ReaderVolumeButton(),
          IconButton(
            tooltip: 'Find in book',
            onPressed: total > 0 ? _openFind : null,
            icon: const Icon(Icons.search),
          ),
          IconButton(
            tooltip: 'Set as cover',
            onPressed: total > 0 ? _setCover : null,
            icon: const Icon(Icons.image_outlined),
          ),
          PopupMenuButton<PdfZoom>(
            tooltip: 'PDF zoom',
            enabled: total > 0,
            icon: const Icon(Icons.fit_screen),
            itemBuilder: (_) => [
              for (final mode in PdfZoom.values)
                CheckedPopupMenuItem(
                  value: mode,
                  checked: zoom == mode,
                  child: Text(mode.label),
                ),
            ],
            onSelected: (mode) {
              zoom = mode;
              _go(page);
            },
          ),
          IconButton(
            tooltip: 'Zoom out',
            onPressed: total > 0
                ? () {
                    zoom = null;
                    controller.zoomDown(duration: _duration);
                  }
                : null,
            icon: const Icon(Icons.zoom_out),
          ),
          IconButton(
            tooltip: 'Zoom in',
            onPressed: total > 0
                ? () {
                    zoom = null;
                    controller.zoomUp(duration: _duration);
                  }
                : null,
            icon: const Icon(Icons.zoom_in),
          ),
        ],
      ),
      body: withMarkdown(
        Column(
          children: [
            if (_finding)
              BookSearchBar(
                controller: _searchInput,
                focusNode: _searchFocus,
                matches: [
                  for (final match in _searcher.matches)
                    pdfSearchMatch(
                      pageNumber: match.pageNumber,
                      contextText: match.contextText,
                      contextStart: match.contextStart,
                      matchStart: match.start,
                      matchEnd: match.end,
                      pageTextLength: match.pageTextLength,
                    ),
                ],
                currentIndex: _searcher.currentIndex,
                searching: _searcher.isSearching,
                truncated: _searcher.isResultLimitReached,
                onQueryChanged: _onSearchChanged,
                onSubmitted: _onSearchSubmitted,
                onPrevious: () => _stepSearch(-1),
                onNext: () => _stepSearch(1),
                onSelect: _selectSearch,
                onClose: _closeFind,
              ),
            Expanded(
              child: viewer == null
                  ? const Center(child: DisplayLoading())
                  : StableViewport(
                      delay: display.reduced
                          ? Duration.zero
                          : const Duration(milliseconds: 120),
                      builder: (_, _) => viewer!,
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
                        onPressed: _toggleLayout,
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

Future<String> _pdfIdentity(String path) async {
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
      if (value.startsWith('pdf:')) return value;
    }
    final hash = await sha256.bind(file.openRead()).first;
    final identity = 'pdf:$hash';
    await cached.writeAsString(identity, flush: true);
    return identity;
  } catch (_) {
    final hash = await sha256.bind(file.openRead()).first;
    return 'pdf:$hash';
  }
}
