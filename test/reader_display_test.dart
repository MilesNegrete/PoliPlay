import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:galley/galley.dart';
import 'package:poliplay/reader_display.dart';

void main() {
  test('pagination and progress invalidate only visible reader controls', () {
    final source = ValueNotifier(const ReaderState(status: ReaderOpening()));
    final display = ReaderDisplay(source);
    var overlays = 0;
    var footers = 0;
    display.overlay.addListener(() => overlays++);
    display.footer.addListener(() => footers++);
    expect(display.overlay.value.opening, isTrue);

    source.value = const ReaderState(
      status: ReaderReady(),
      page: 1,
      estimatedTotalPages: 10,
    );
    expect(display.overlay.value.opening, isFalse);
    expect(display.footer.value.label, '1 / ~10  ·  0%');
    source.value = source.value.copyWith(layoutComplete: true);
    expect(footers, 1);

    source.value = source.value.copyWith(
      pageIsEstimate: false,
      estimatedTotalPages: 12,
    );
    expect(display.footer.value.label, '1 / 12  ·  0%');
    source.value = source.value.copyWith(page: 4, progress: .25);
    expect(display.footer.value, (progress: .25, label: '4 / 12  ·  25%'));
    expect(footers, 3);
    expect(overlays, 1);
    display.dispose();
    expect(() => source.value = ReaderState.initial, returnsNormally);
    source.dispose();
  });
}
