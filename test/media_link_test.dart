import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/media_link.dart';

void main() {
  test('timestamp, audiobook and photo links round-trip through Markdown', () {
    const video = MediaLink(
      kind: 'video',
      source: '0123456789abcdef',
      milliseconds: 754000,
      label: '12:34',
    );
    const music = MediaLink(
      kind: 'music',
      source: 'fedcba9876543210',
      milliseconds: 181000,
      label: '3:01',
    );
    const book = MediaLink(
      kind: 'audiobook',
      source: 'aaaaaaaaaaaaaaaa',
      file: 'bbbbbbbbbbbbbbbb',
      milliseconds: 181000,
      label: 'Chapter 2 · 3:01',
    );
    const photo = MediaLink(
      kind: 'photo',
      source: 'cccccccccccccccc',
      label: 'Sunset.jpg',
    );

    expect(
      video.markdown,
      '> [12:34](poliplay://time/video/0123456789abcdef/754000)',
    );
    expect(
      book.markdown,
      '> [Chapter 2 · 3:01](poliplay://time/audiobook/aaaaaaaaaaaaaaaa/bbbbbbbbbbbbbbbb/181000)',
    );
    expect(photo.markdown, '> [Sunset.jpg](poliplay://photo/cccccccccccccccc)');

    final parsed = MediaLink.parse(
      '${video.markdown}\n\n${music.markdown}\n\n${book.markdown}\n\n${photo.markdown}',
    );
    expect(parsed, hasLength(4));
    expect(parsed[0].href, video.href);
    expect(parsed[1].kind, 'music');
    expect(parsed[2].file, book.file);
    expect(parsed[3].isPhoto, isTrue);
    expect(parsed.every((link) => link.valid), isTrue);
  });

  test('invalid media URLs are ignored and incomplete links stay invalid', () {
    expect(MediaLink.fromHref('poliplay://time/video/short/1'), isNull);
    expect(MediaLink.fromHref('https://example.com'), isNull);
    expect(
      MediaLink.parse('> [bad](poliplay://time/video/not-a-key/12)'),
      isEmpty,
    );
    const broken = MediaLink(
      kind: 'audiobook',
      source: 'aaaaaaaaaaaaaaaa',
      milliseconds: 10,
      label: 'Missing file',
    );
    expect(broken.valid, isFalse);
    expect(
      const MediaLink(
        kind: 'video',
        source: '0123456789abcdef',
        milliseconds: -1,
        label: '1:00',
      ).valid,
      isFalse,
    );
  });

  test('media time labels omit hours until needed', () {
    expect(formatMediaTime(754000), '12:34');
    expect(formatMediaTime(3661000), '1:01:01');
  });
}
