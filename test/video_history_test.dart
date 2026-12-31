import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/video_history.dart';

void main() {
  test('latest checkpoint wins across restarts and completion clears only its video', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/history.json');
    final history = VideoHistory();
    await history.load(file);
    const a = 'content://library/a';
    const b = '/Movies/another #1.mp4';
    await Future.wait([
      history.save(a, const Duration(seconds: 10)),
      history.save(b, const Duration(seconds: 20)),
      history.save(a, const Duration(milliseconds: 3421)),
    ]);
    final restored = VideoHistory();
    await restored.load(file);
    expect(restored.recent, [a, b]);
    expect(restored.resume(a).inMilliseconds, 3421);
    await restored.save(a, Duration.zero);
    await restored.save(b, const Duration(seconds: 21), flush: false);
    final finished = VideoHistory();
    await finished.load(file);
    expect(finished.recent, [b]);
    expect(finished.resume(a), Duration.zero);
    expect(finished.resume(b).inSeconds, 21);
  });
}
