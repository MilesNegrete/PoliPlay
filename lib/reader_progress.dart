import 'eink.dart';

import 'package:galley/galley.dart';
// Galley 0.2.3 exposes page starts only through its reader engine.
// ignore: implementation_imports
import 'package:galley/src/features/reader/presentation/galley_controller.dart'
    as engine;
import 'package:material_ui/material_ui.dart';

/// Use the same per-chapter estimates as Galley's progressOf. Global page
/// indices only cover pages already laid out, so don't index them by estimate.
Future<DocumentPosition?> progressTarget(
  GalleyController controller,
  double fraction,
) async {
  // ignore: invalid_use_of_internal_member
  final pages = engine.readerEngineOf(controller).paginator;
  if (pages == null || pages.estimatedTotalPages == 0) return null;
  final total = pages.estimatedTotalPages;
  var remaining = (fraction * total).floor().clamp(0, total - 1);
  for (var i = 0; i < pages.chapterCount; i++) {
    final count = pages.estimatedPagesOf(i);
    if (remaining >= count) {
      remaining -= count;
      continue;
    }
    if (remaining < pages.index.pageCountOf(i)) {
      return pages.positionOf(pages.index.firstPageOfChapter(i) + remaining);
    }
    final start = DocumentPosition(i, 0, 0);
    const beyondLastNode = 1 << 30;
    final end = DocumentPosition(i, beyondLastNode, 0);
    if (fraction >= 1) return end;
    if (remaining == 0) return start;
    final text = await controller.textBetween(start, end);
    return controller.positionAfter(
      start,
      (text.length * remaining / count).floor(),
    );
  }
  return null;
}

class ReaderProgress extends StatefulWidget {
  const ReaderProgress({
    super.key,
    required this.progress,
    required this.onSeek,
    required this.dark,
  });
  final double progress;
  final ValueChanged<double>? onSeek;
  final bool dark;

  @override
  State<ReaderProgress> createState() => _ReaderProgressState();
}

class _ReaderProgressState extends State<ReaderProgress> {
  double? preview;
  String percent(double value) => '${(value * 100).round()}%';

  @override
  Widget build(BuildContext context) {
    final value = preview ?? widget.progress.clamp(0.0, 1.0);
    return Semantics(
      label: 'Reading progress',
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: display.enabled ? 6 : 3,
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
          showValueIndicator: ShowValueIndicator.onDrag,
        ),
        child: Slider(
          activeColor: widget.dark
              ? (display.enabled ? Colors.white : const Color(0xFFB9EF6A))
              : (display.enabled ? Colors.black : const Color(0xFF617E3E)),
          inactiveColor: widget.dark
              ? const Color(0xFF33383B)
              : const Color(0xFFE2DED5),
          value: value,
          label: percent(value),
          semanticFormatterCallback: percent,
          onChanged: widget.onSeek == null
              ? null
              : (v) => setState(() => preview = v),
          onChangeEnd: (v) {
            setState(() => preview = null);
            widget.onSeek?.call(v);
          },
        ),
      ),
    );
  }
}
