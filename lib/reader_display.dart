import 'package:flutter/foundation.dart';
import 'package:galley/galley.dart';

typedef ReaderOverlay = ({bool opening, String? error});
typedef ReaderFooter = ({double progress, String label});

/// Galley manages its own viewport. Only notify the surrounding UI when
/// something it actually displays changes, including late pagination estimates.
class ReaderDisplay {
  ReaderDisplay(this._source)
    : overlay = ValueNotifier(_overlay(_source.value)),
      footer = ValueNotifier(_footer(_source.value)) {
    _source.addListener(_update);
  }

  final ValueListenable<ReaderState> _source;
  final ValueNotifier<ReaderOverlay> overlay;
  final ValueNotifier<ReaderFooter> footer;

  static ReaderOverlay _overlay(ReaderState state) => (
    opening: state.status is ReaderOpening,
    error: switch (state.status) {
      ReaderFailed(:final error) => error.toString(),
      _ => null,
    },
  );

  static ReaderFooter _footer(ReaderState state) => (
    progress: state.progress.clamp(0.0, 1.0).toDouble(),
    label: state.page == null
        ? 'Opening…'
        : '${state.page} / ${state.pageIsEstimate ? '~' : ''}${state.estimatedTotalPages}  ·  ${(state.progress * 100).round()}%',
  );

  void _update() {
    final state = _source.value;
    overlay.value = _overlay(state);
    footer.value = _footer(state);
  }

  void dispose() {
    _source.removeListener(_update);
    overlay.dispose();
    footer.dispose();
  }
}
