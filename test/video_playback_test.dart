import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/video_playback.dart';

void main() {
  test('local library paths skip network cache tuning', () {
    expect(isLocalMediaPath('/Movies/movie.mp4'), isTrue);
    expect(isLocalMediaPath('file:///Movies/movie.mp4'), isTrue);
    expect(isLocalMediaPath('content://media/external/video/media/12'), isTrue);
    expect(isLocalMediaPath('fd://7'), isTrue);
    expect(isLocalMediaPath('https://example.com/clip.mp4'), isFalse);
  });

  test('Linux video output does not block on mpv present-sync', () {
    final gl = File('third_party/media_kit_video/linux/texture_gl.cc')
        .readAsStringSync();
    final sw = File('third_party/media_kit_video/linux/video_output.cc')
        .readAsStringSync();
    expect(gl, contains('MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME'));
    expect(gl, contains('int block_for_target_time = 0;'));
    expect(sw, contains('MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME'));
    expect(sw, contains('int block_for_target_time = 0;'));
  });
}
