import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/diagnostics.dart';

void main() {
  test(
    'reports retain only the latest scan and ten recent issues across restarts',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/private-title.json');
      DiagnosticLog create() => DiagnosticLog(() async => file);
      final log = create();
      await log.record(
        DiagnosticEvent.scanFailed,
        duration: const Duration(seconds: 1),
      );
      await log.record(
        DiagnosticEvent.scanCompleted,
        duration: const Duration(milliseconds: 850),
      );
      await log.record(DiagnosticEvent.audiobook);
      await Future.wait(
        List.generate(10, (_) => log.record(DiagnosticEvent.video)),
      );
      final restored = create();
      await restored.load();
      expect(restored.summary, contains('850 ms'));
      expect(restored.summary, isNot(contains('Scan failed')));
      expect(restored.summary, isNot(contains('Audiobook')));
      expect(
        'Video playback failed'.allMatches(restored.summary),
        hasLength(10),
      );
      expect(restored.summary, isNot(contains('private-title')));
      await restored.clear();
      final cleared = create();
      await cleared.load();
      expect(cleared.summary, contains('None recorded'));
      expect(cleared.summary, contains('No scan recorded'));
    },
  );
}
