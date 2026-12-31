import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/audiobook_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/audiobooks.dart';
import 'package:poliplay/m4b.dart';
import 'package:poliplay/media_scanner.dart';
import 'package:poliplay/music_queue.dart';
import 'package:poliplay/music_player_page.dart';

List<int> words(List<int> values) => [
  for (final v in values)
    ...(ByteData(4)..setUint32(0, v)).buffer.asUint8List(),
];
List<int> atom(String name, List<int> data) => [
  ...words([8 + data.length]),
  ...name.codeUnits,
  ...data,
];
Future<List<Chapter>> parse(List<int> bytes) => parseM4b(
  (p, n) async => Uint8List.fromList(bytes.skip(p).take(n).toList()),
);
LibraryMediaFile audio(String path) => LibraryMediaFile(
  path: path,
  name: path.split('/').last,
  kind: MediaScanner.kindFor(path)!,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Nero chapters use 100 ns timestamps and skip audio payload', () async {
    final chpl = atom('chpl', [
      1,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      2,
      ...words([0, 0]),
      1,
      65,
      ...words([0, 12500000]),
      1,
      66,
    ]);
    expect(
      await parse([
        ...atom('mdat', List.filled(120, 0)),
        ...atom('moov', atom('udta', chpl)),
      ]),
      [(start: 0, title: 'A'), (start: 1250, title: 'B')],
    );
    expect(await parse(atom('moov', atom('udta', atom('chpl', [1])))), isEmpty);
  });
  test(
    'QuickTime chapter track resolves chunk offsets and sample times',
    () async {
      final table = atom('stbl', [
        ...atom('stsz', words([0, 3, 2])),
        ...atom('stts', words([0, 1, 2, 2000])),
        ...atom('stsc', words([0, 1, 1, 2, 1])),
        ...atom('stco', words([0, 1, 8])),
      ]);
      final movie = atom('moov', [
        ...atom('trak', [
          ...atom('tkhd', words([0, 0, 0, 1])),
          ...atom('tref', atom('chap', words([2]))),
        ]),
        ...atom('trak', [
          ...atom('tkhd', words([0, 0, 0, 2])),
          ...atom('mdia', [
            ...atom('mdhd', words([0, 0, 0, 1000])),
            ...atom('minf', table),
          ]),
        ]),
      ]);
      expect(
        await parse([
          ...atom('mdat', [0, 1, 65, 0, 1, 66]),
          ...movie,
        ]),
        [(start: 0, title: 'A'), (start: 2000, title: 'B')],
      );
    },
  );
  testWidgets('starting a book preserves the library scroll offset', (
    tester,
  ) async {
    const channel = MethodChannel('test/scrolled-book');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => {
        'duration': 10000,
        'path': '/Audiobooks/0/part.mp3',
        'playing': true,
      },
    );
    final player = BookPlayer(AudioShelf(), null, channel: channel);
    addTearDown(player.dispose);
    final recordings = List.generate(
      24,
      (i) => audio('/Audiobooks/$i/part.mp3'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            key: const PageStorageKey('audiobooks'),
            child: AudiobookView(
              player: player,
              files: recordings,
              classify: (_, _) {},
              onStart: player.start,
            ),
          ),
        ),
      ),
    );
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -250),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(AudiobookView));
    final storage = PageStorage.of(context);
    final offset = storage.readState(context);
    expect(offset, isA<double>());
    await player.start(player.shelf.books(recordings).first);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Chapters'), findsNothing);
    expect(storage.readState(context), offset);
    await tester.pumpWidget(const SizedBox());
  });

  final files = [
    audio('/Audiobooks/Novel/10.mp3'),
    audio('/Audiobooks/Novel/2.mp3'),
  ];
  test('manual classification, file order, settings and file-relative resume persist', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/state.json');
    final shelf = AudioShelf();
    await shelf.restore(file);
    final recording = audio('/Music/Novel.M4B');
    expect(recording.kind, MediaKind.audiobook);
    expect(shelf.contains(recording), isTrue);
    shelf.classify(recording, false);
    final other = audio('/Music/Story.mp3');
    shelf.classify(other, true);
    final book = shelf.books(files).single;
    expect(book.files.first.name, '2.mp3');
    shelf.remember(book, 0, 1234);
    shelf.speed = 1.5;
    shelf.back = 10;
    shelf.forward = 60;
    shelf.move(book, 0, 1);
    await shelf.saved;
    final restored = AudioShelf();
    await restored.restore(file);
    expect(restored.contains(recording), isFalse);
    expect(restored.contains(other), isTrue);
    final reordered = restored.books(files).single;
    expect(reordered.files.first.name, '10.mp3');
    expect(restored.resume(reordered), (index: 1, offset: 1234));
    expect((restored.speed, restored.back, restored.forward), (1.5, 10, 60));
  });
  testWidgets(
    'shared transport resumes, skips across parts, advances and sleeps without changing music',
    (tester) async {
      const channel = MethodChannel('test/book');
      final shelf = AudioShelf()..speed = 2;
      final song = audio('/song.mp3');
      late MusicQueue queue;
      await tester.pumpWidget(
        MaterialApp(
          home: MusicShell(
            builder: (q) {
              queue = q;
              return const Scaffold(body: Text('Library'));
            },
          ),
        ),
      );
      queue
        ..setLibrary([song])
        ..select(song);
      final p = BookPlayer(shelf, queue, channel: channel);
      final book = shelf.books(files).single;
      shelf.remember(book, 0, 9000);
      String? path;
      int pos = 0;
      bool playing = false, ended = false;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        switch (call.method) {
          case 'open':
            path = call.arguments['path'];
            playing = false;
            ended = false;
            pos = 0;
          case 'seek':
            pos = call.arguments['position'];
            ended = false;
          case 'play':
            playing = true;
          case 'pause':
            playing = false;
          case 'speed':
            expect(call.arguments['speed'], 2.0);
        }
        return {
          'duration': 10000,
          'path': path,
          'position': pos,
          'playing': playing,
          'ended': ended,
        };
      });
      await p.start(book);
      expect(queue.suspended, isTrue);
      expect(queue.current, same(song));
      expect(pos, 9000);
      expect(p.remaining, 5500);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);
      await tester.pumpAndSettle();
      expect(find.byType(MusicPlayerPage), findsOneWidget);
      expect(find.byTooltip('Next chapter'), findsOneWidget);
      expect(find.text('Library'), findsOneWidget);
      await tester.tap(find.byTooltip('Pause'));
      await tester.pumpAndSettle();
      expect(playing, isFalse);
      await tester.tap(find.byTooltip('Play'));
      await tester.pumpAndSettle();
      expect(playing, isTrue);
      await tester.tap(find.byTooltip('Full screen'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('−15s'));
      await tester.pumpAndSettle();
      expect(find.text('Book  00:09 / 00:20  ·  00:05 left'), findsOneWidget);
      expect(find.text('Chapter  00:09 / 00:10'), findsOneWidget);
      await tester.tap(find.text('−15s'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('10 seconds'));
      await tester.pumpAndSettle();
      expect(shelf.back, 10);
      await tester.ensureVisible(find.text('Chapters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chapters'));
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsWidgets);
      await tester.tap(find.byTooltip('Minimize player'));
      await tester.pumpAndSettle();
      expect(find.text('Library'), findsOneWidget);
      expect(find.byTooltip('Back 10 seconds'), findsOneWidget);
      await p.skip(3000);
      expect((p.index, pos, p.elapsed), (1, 2000, 12000));
      await p.skip(-4000);
      expect((p.index, pos), (0, 8000));
      ended = true;
      await p.refresh();
      expect((p.index, pos, playing), (1, 0, true));
      await p.navigate(-1);
      expect(p.index, 0);
      p.sleep(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(playing, isFalse);
      expect(p.deadline, isNull);
      await p.navigate(1);
      ended = true;
      await p.refresh();
      expect(shelf.resume(book), (index: 0, offset: 0));
      await tester.pumpWidget(const SizedBox());
      p.dispose();
    },
  );
}
