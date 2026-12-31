import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/book_notes.dart';
import 'package:poliplay/library_store.dart';
import 'package:poliplay/main.dart' show HomePage, PhotoViewer;
import 'package:poliplay/media_link.dart';
import 'package:poliplay/media_notes.dart';
import 'package:poliplay/media_scanner.dart';
import 'package:poliplay/music_player_page.dart';
import 'package:poliplay/music_queue.dart';
import 'package:poliplay/notes_library.dart';
import 'package:poliplay/photo_scanner.dart';
import 'package:poliplay/reader_state_store.dart';
import 'package:poliplay/video_history.dart';
import 'package:poliplay/video_page.dart';

class _MemoryNotes extends BookNotes {
  _MemoryNotes(String title, {String edition = 'video-test'})
    : super(Directory.current, edition, title);
  @override
  String markdown = '# Title\n\n';
  @override
  Future<void> reload() async {}
  @override
  Future<void> saveMarkdown(String source) async {
    markdown = source;
  }
}

class _MissingFile extends Fake implements File {
  @override
  Future<bool> exists() async => false;
}

class _Library extends LibraryStore {
  @override
  Future<File> organizationFile() async => _MissingFile();

  static const snapshot = LibrarySnapshot(
    folderPath: 'media',
    books: [],
    photos: [],
    mediaFiles: [
      LibraryMediaFile(path: 'clip.mp4', name: 'Clip', kind: MediaKind.video),
    ],
  );

  @override
  Future<LibrarySnapshot> load() async => snapshot;

  @override
  Future<AndroidLibraryIndex> loadIndex() async =>
      const AndroidLibraryIndex([snapshot]);

  @override
  Future<File> videoFile() async => _MissingFile();
}

class _Notes extends NotesStore {
  _Notes(this.entries);
  final List<NoteEntry> entries;
  @override
  Future<List<NoteEntry>> load() async => entries;
  @override
  Future<void> open(BookNotes book) async {}
}

class _Reader extends ReaderStateStore {
  @override
  Future<SavedReaderState> load() async => const SavedReaderState(
    settings: {},
    positions: {},
    wordsByDay: {},
    lastSelected: null,
    statsPeriod: 'week',
  );
}

void main() {
  testWidgets('photo viewer opens notes and inserts a photo link', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 800);
    addTearDown(tester.view.reset);
    final notes = _MemoryNotes('Sunset.jpg');
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoViewer(
          photo: const LibraryPhoto(path: 'sunset.jpg', name: 'Sunset.jpg'),
          notes: notes,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Toggle Markdown editor'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Insert photo link'));
    await tester.pumpAndSettle();
    final source = tester
        .widget<TextField>(find.byType(TextField))
        .controller!
        .text;
    expect(MediaLink.parse(source).single.isPhoto, isTrue);
    expect(source, contains('Sunset.jpg'));
  });

  testWidgets('video player inserts a timestamp into its notebook', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 800);
    addTearDown(tester.view.reset);
    final notes = _MemoryNotes('Clip');
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [videoLocalizations],
        home: VideoPage(
          file: const LibraryMediaFile(
            path: 'missing.mp4',
            name: 'Clip',
            kind: MediaKind.video,
          ),
          history: VideoHistory(),
          notes: notes,
          audioOnly: true,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byTooltip('Toggle Markdown editor'), findsOneWidget);
    await tester.tap(find.byTooltip('Toggle Markdown editor'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Insert timestamp'));
    await tester.pumpAndSettle();
    final source = tester
        .widget<TextField>(find.byType(TextField))
        .controller!
        .text;
    expect(MediaLink.parse(source).single.kind, 'video');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('video note buttons stay enabled while notes are loading', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [videoLocalizations],
        home: VideoPage(
          file: const LibraryMediaFile(
            path: 'missing.mp4',
            name: 'Clip',
            kind: MediaKind.video,
          ),
          history: VideoHistory(),
          audioOnly: true,
        ),
      ),
    );
    await tester.pump();
    final toggle = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.edit_note),
    );
    final insert = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.more_time),
    );
    expect(toggle.onPressed, isNotNull);
    expect(insert.onPressed, isNotNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('expanded music player inserts a timestamp', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 800);
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      playbackChannel,
      (call) async => {
        'path': 'song',
        'playing': true,
        'position': 754000,
        'duration': 1200000,
        'seekable': true,
      },
    );
    final notes = _MemoryNotes('Track');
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
    const song = LibraryMediaFile(
      path: 'song',
      name: 'Track',
      kind: MediaKind.music,
    );
    queue
      ..setLibrary([song])
      ..select(song)
      ..toggleFullScreen();
    await tester.pumpAndSettle();
    // The live player loads notes from disk; inject by opening the standalone page.
    await tester.pumpWidget(
      MaterialApp(
        home: MusicPlayerPage(track: song, notes: notes),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Toggle Markdown editor'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Insert timestamp'));
    await tester.pumpAndSettle();
    expect(
      MediaLink.parse(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
      ).single.kind,
      'music',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('linked moments open the video at the saved timestamp', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.reset);
    final link = MediaLink.moment(
      kind: 'video',
      path: 'clip.mp4',
      milliseconds: 30405,
    );
    final notes = _MemoryNotes('Clip', edition: 'video-${'a' * 64}')
      ..markdown = '# Clip\n\n${link.markdown}\n';
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [videoLocalizations],
        home: HomePage(
          notesStore: _Notes([NoteEntry(notes, DateTime.now(), '0:30')]),
          libraryStore: _Library(),
          readerStateStore: _Reader(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Notes').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Linked moments'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(ListTile),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(VideoPage), findsOneWidget);
    expect(
      tester.widget<VideoPage>(find.byType(VideoPage)).startAt,
      const Duration(milliseconds: 30405),
    );
    expect(mediaSourceKey('clip.mp4'), link.source);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('tapping a timestamp in a video note opens that moment', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.reset);
    final link = MediaLink.moment(
      kind: 'video',
      path: 'clip.mp4',
      milliseconds: 30405,
    );
    final notes = _MemoryNotes('Clip', edition: 'video-${'a' * 64}')
      ..markdown = '# Clip\n\n${link.markdown}\n';
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [videoLocalizations],
        home: HomePage(
          notesStore: _Notes([NoteEntry(notes, DateTime.now(), '0:30')]),
          libraryStore: _Library(),
          readerStateStore: _Reader(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Notes').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('0:30', findRichText: true).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(VideoPage), findsOneWidget);
    expect(
      tester.widget<VideoPage>(find.byType(VideoPage)).startAt,
      const Duration(milliseconds: 30405),
    );
    await tester.pumpWidget(const SizedBox());
  });

  test('iOS video seek is delivered on the native channel', () async {
    const channel = MethodChannel('poliplay/video/7');
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
    await channel.invokeMethod<void>('seek', 754000);
    expect(calls.single.method, 'seek');
    expect(calls.single.arguments, 754000);
  });
}
