import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

typedef Chapter = ({int start, String title});
typedef ReadRange = Future<Uint8List> Function(int offset, int length);

Future<List<Chapter>> readM4b(String path) async {
  if (path.startsWith('content://')) {
    const channel = MethodChannel('poliplay/android_library');
    return parseM4b(
      (offset, length) async => (await channel.invokeMethod<Uint8List>(
        'range',
        {'uri': path, 'offset': offset, 'length': length},
      ))!,
    );
  }
  final file = await File(path).open();
  try {
    return await parseM4b((offset, length) async {
      await file.setPosition(offset);
      return file.read(length);
    });
  } finally {
    await file.close();
  }
}

// Only fetch the movie index and referenced text samples, never the audio payload.
Future<List<Chapter>> parseM4b(ReadRange read) async {
  int offset = 0;
  for (int i = 0; i < 4096; i++) {
    final header = await read(offset, 16);
    if (header.length < 8) break;
    final box = _Box(header);
    final extended = box.u32(0) == 1;
    final size = extended ? box.u64(8) : box.u32(0);
    final prefix = extended ? 16 : 8;
    if (size < prefix || offset + size <= offset) break;
    if (box.text(4, 4) == 'moov') {
      if (size > 32 * 1024 * 1024) break;
      final movie = _Box(await read(offset + prefix, size - prefix));
      final nero = movie.child('udta').child('chpl');
      if (nero.data.isNotEmpty) {
        try {
          int p = nero.data[0] == 0 ? 4 : 8;
          final count = nero.data[p++];
          final chapters = <Chapter>[];
          for (int n = 0; n < count; n++) {
            final start = nero.u64(p) ~/ 10000;
            p += 8;
            final length = nero.data[p++];
            chapters.add((start: start, title: nero.text(p, length)));
            p += length;
          }
          if (chapters.isNotEmpty) return chapters;
        } on RangeError {
          /* Try the QuickTime chapter track. */
        }
      }
      final tracks = movie.children('trak');
      for (final track in tracks) {
        final ref = track.child('tref').child('chap');
        if (ref.data.isEmpty) continue;
        for (final candidate in tracks) {
          final h = candidate.child('tkhd');
          if (h.u32(h.data[0] == 1 ? 20 : 12) != ref.u32(0)) continue;
          return _textTrack(candidate.child('mdia'), read);
        }
      }
      break;
    }
    offset += size;
  }
  return [];
}

Future<List<Chapter>> _textTrack(_Box media, ReadRange read) async {
  final header = media.child('mdhd');
  final scale = header.u32(header.data[0] == 1 ? 20 : 12);
  final table = media.child('minf').child('stbl');
  final sizes = table.child('stsz'),
      times = table.child('stts'),
      chunks = table.child('stsc');
  final wide = table.child('co64');
  final offsets = wide.data.isEmpty ? table.child('stco') : wide;
  final count = sizes.u32(8);
  if (scale == 0 || count > 10000) return [];
  final result = <Chapter>[];
  int ticks = 0, run = 0, left = 0, rule = 8;
  for (int c = 0; c < offsets.u32(4) && result.length < count; c++) {
    if (rule + 12 < chunks.data.length && chunks.u32(rule + 12) == c + 1) {
      rule += 12;
    }
    int pos = wide.data.isEmpty ? offsets.u32(8 + c * 4) : wide.u64(8 + c * 8);
    final samples = chunks.u32(rule + 4);
    if (samples == 0) break;
    for (int j = 0; j < samples && result.length < count; j++) {
      if (left == 0) {
        run += 8;
        left = times.u32(run);
      }
      final size = sizes.u32(4) == 0
          ? sizes.u32(12 + 4 * result.length)
          : sizes.u32(4);
      if (size < 2 || size > 65536) return [];
      final sample = _Box(await read(pos, size));
      final len = ByteData.sublistView(sample.data).getUint16(0);
      result.add((start: ticks * 1000 ~/ scale, title: sample.text(2, len)));
      ticks += times.u32(run + 4);
      left--;
      pos += size;
    }
  }
  return result;
}

class _Box {
  _Box(this.data);
  final Uint8List data;
  int u32(int i) => ByteData.sublistView(data).getUint32(i);
  int u64(int i) => ByteData.sublistView(data).getUint64(i);
  String text(int i, int n) =>
      utf8.decode(data.sublist(i, i + n), allowMalformed: true);
  _Box child(String name) => children(name).firstOrNull ?? _Box(Uint8List(0));
  Iterable<_Box> children(String name) sync* {
    int p = 0;
    while (p + 8 <= data.length) {
      final size = u32(p);
      if (size < 8 || p + size > data.length) break;
      if (text(p + 4, 4) == name) {
        yield _Box(Uint8List.sublistView(data, p + 8, p + size));
      }
      p += size;
    }
  }
}
