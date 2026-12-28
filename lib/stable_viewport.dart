import 'dart:async';

import 'package:flutter/widgets.dart';

/// Holds the last settled size while a resize is in flight, then rebuilds once.
class StableViewport extends StatefulWidget {
  const StableViewport({
    super.key,
    required this.builder,
    this.delay = const Duration(milliseconds: 120),
  });

  final Widget Function(BuildContext context, Size size) builder;
  final Duration delay;

  @override
  State<StableViewport> createState() => _StableViewportState();
}

class _StableViewportState extends State<StableViewport> {
  Size? _settled;
  Size? _pending;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        if (_settled == null || widget.delay == Duration.zero) {
          _settled = size;
          _pending = null;
          _timer?.cancel();
        } else if (size != _settled && size != _pending) {
          _pending = size;
          _timer?.cancel();
          _timer = Timer(widget.delay, () {
            if (!mounted || _pending == null) return;
            setState(() {
              _settled = _pending;
              _pending = null;
            });
          });
        } else if (size == _settled) {
          _pending = null;
          _timer?.cancel();
        }
        final shown = _settled ?? size;
        return ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: shown.width,
            maxWidth: shown.width,
            minHeight: shown.height,
            maxHeight: shown.height,
            child: widget.builder(context, shown),
          ),
        );
      },
    );
  }
}
