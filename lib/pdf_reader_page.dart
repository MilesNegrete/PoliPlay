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
  });
  final String path, title, source;
  @override
  State<PdfReaderPage> createState() => _PdfReaderPageState();
}

class _PdfReaderPageState extends State<PdfReaderPage> {
  final controller = PdfViewerController();
  final store = ReaderStateStore();
  String get keyName => 'pdf:${widget.source}';
  int page = 1, total = 0;
  Widget? viewer;
  @override
  void initState() {
    super.initState();
    _open();
  }

  void _turn(int direction) {
    if (!controller.isReady) return;
    final target = page + direction;
    if (target >= 1 && target <= total) controller.goToPage(pageNumber: target);
  }

  Future<void> _open() async {
    final state = await store.load();
    if (!mounted) return;
    final entry = state.positions[keyName];
    final position = entry is Map ? entry['position'] : null;
    final saved = position is Map ? position['page'] : null;
    if (saved is int && saved > 0) page = saved;
    setState(
      () => viewer = PdfViewer.file(
        widget.path,
        controller: controller,
        initialPageNumber: page,
        params: PdfViewerParams(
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
            _turn(direction);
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
          const ReaderVolumeButton(),
          IconButton(
            tooltip: 'Zoom out',
            onPressed: total > 0 ? () => controller.zoomDown() : null,
            icon: const Icon(Icons.zoom_out),
          ),
          IconButton(
            tooltip: 'Zoom in',
            onPressed: total > 0 ? () => controller.zoomUp() : null,
            icon: const Icon(Icons.zoom_in),
          ),
        ],
      ),
      body: viewer ?? const Center(child: CircularProgressIndicator()),
      bottomNavigationBar: total == 0
          ? null
          : SafeArea(
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Previous page',
                    onPressed: page > 1
                        ? () => controller.goToPage(pageNumber: page - 1)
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
                      onChangeEnd: (v) =>
                          controller.goToPage(pageNumber: v.round()),
                    ),
                  ),
                  Text('$page / $total'),
                  IconButton(
                    tooltip: 'Next page',
                    onPressed: page < total
                        ? () => controller.goToPage(pageNumber: page + 1)
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
    ),
  );
}
