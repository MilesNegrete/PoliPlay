import 'eink.dart';
import 'device.dart';

import 'dart:io';

import 'package:crypto/crypto.dart';

import 'book_notes.dart';
import 'linked_quote.dart';
import 'local_pdf.dart';
import 'note_controls.dart';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import 'reader_state_store.dart';
import 'reader_controls.dart';

class PdfReaderPage extends StatefulWidget {
  const PdfReaderPage({
    super.key,
    required this.path,
    required this.title,
    required this.source,
    this.quote,
  });
  final String path, title, source;
  final LinkedQuote? quote;
  @override
  State<PdfReaderPage> createState() => _PdfReaderPageState();
}

class _PdfReaderPageState extends State<PdfReaderPage>
    with NoteControls<PdfReaderPage> {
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
  final store = ReaderStateStore();
  String get keyName => 'pdf:${widget.source}';
  int page = 1, total = 0;
  Widget? viewer;
  @override
  void initState() {
    super.initState();
    loadNotes(
      sha256
          .bind(File(widget.path).openRead())
          .first
          .then((hash) => 'pdf:$hash'),
      widget.title,
    );
    _open();
  }

  void _turn(int direction) {
    if (!controller.isReady) return;
    final target = page + direction;
    if (target >= 1 && target <= total) {
      controller.goToPage(duration: _duration, pageNumber: target);
    }
  }

  Future<void> _open() async {
    final state = await store.load();
    if (!mounted) return;
    final entry = state.positions[keyName];
    final position = entry is Map ? entry['position'] : null;
    final saved = position is Map ? position['page'] : null;
    if (saved is int && saved > 0) page = saved;
    setState(
      () => viewer = PdfViewer(
        LocalPdf(widget.path),
        controller: controller,
        initialPageNumber: page,
        params: PdfViewerParams(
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
          pagePaintCallbacks: [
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
              display.device.has(DeviceOption.leftHanded)
                  ? -direction
                  : direction,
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
            followInitialQuote();
          },
          onPageChanged: (n) {
            if (!mounted || n == null || !controller.isReady) return;
            setState(() {
              page = n;
              total = controller.pageCount;
            });
            if (total > 0) {
              store.savePosition(keyName, {
                'page': page,
              }, progress: page / total);
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ReaderControls(
    enabled: total > 0,
    turn: _turn,
    child: Scaffold(
      appBar: AppBar(
        title: Text(widget.title, overflow: TextOverflow.ellipsis),
        actions: [
          notesButton(highlight: selecting ? _highlight : null),
          markdownButton(),
          const ReaderVolumeButton(),
          IconButton(
            tooltip: 'Zoom out',
            onPressed: total > 0
                ? () => controller.zoomDown(duration: _duration)
                : null,
            icon: const Icon(Icons.zoom_out),
          ),
          IconButton(
            tooltip: 'Zoom in',
            onPressed: total > 0
                ? () => controller.zoomUp(duration: _duration)
                : null,
            icon: const Icon(Icons.zoom_in),
          ),
        ],
      ),
      body: withMarkdown(
        Column(
          children: [
            Expanded(child: viewer ?? const Center(child: DisplayLoading())),
            if (total > 0)
              SafeArea(
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Previous page',
                      onPressed: page > 1
                          ? () => controller.goToPage(
                              duration: _duration,
                              pageNumber: page - 1,
                            )
                          : null,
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
                        onChangeEnd: (v) => controller.goToPage(
                          duration: _duration,
                          pageNumber: v.round(),
                        ),
                      ),
                    ),
                    Text('$page / $total'),
                    IconButton(
                      tooltip: 'Next page',
                      onPressed: page < total
                          ? () => controller.goToPage(
                              duration: _duration,
                              pageNumber: page + 1,
                            )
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
