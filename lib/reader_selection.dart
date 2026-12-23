import 'package:flutter/gestures.dart';
import 'package:galley/galley.dart';
import 'package:material_ui/material_ui.dart';

/// Place above Galley in the reader stack so mouse drags enter the gesture
/// arena before page turns. Taps and touch input still reach the page.
class ReaderMouseSelection extends StatefulWidget {
  const ReaderMouseSelection({
    super.key,
    required this.positionAt,
    required this.select,
  });

  final DocumentPosition? Function(Offset) positionAt;
  final void Function(DocumentPosition, DocumentPosition) select;

  @override
  State<ReaderMouseSelection> createState() => _ReaderMouseSelectionState();
}

class _ReaderMouseSelectionState extends State<ReaderMouseSelection> {
  DocumentPosition? origin;

  void start(DragStartDetails details) {
    origin = widget.positionAt(details.localPosition);
  }

  void update(DragUpdateDetails details) {
    final start = origin;
    final end = widget.positionAt(details.localPosition);
    if (start != null && end != null) widget.select(start, end);
  }

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: HitTestBehavior.translucent,
    excludeFromSemantics: true,
    gestures: {
      _MousePan: GestureRecognizerFactoryWithHandlers<_MousePan>(
        _MousePan.new,
        (pan) => pan
          ..dragStartBehavior = DragStartBehavior.down
          ..onStart = start
          ..onUpdate = update,
      ),
    },
  );
}

// Match the page-turn threshold even for very slow horizontal drags.
class _MousePan extends PanGestureRecognizer {
  _MousePan() : super(supportedDevices: const {PointerDeviceKind.mouse});

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind kind,
    double? slop,
  ) => globalDistanceMoved.abs() > computeHitSlop(kind, gestureSettings);
}
