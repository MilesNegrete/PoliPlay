import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/book_notes.dart';
import 'package:poliplay/note_location.dart';

class _File extends Fake implements File {
  @override
  File get absolute => File('Folder with spaces/Résumé.md').absolute;

  @override
  Future<bool> exists() async => true;
}

class _Notes extends BookNotes {
  _Notes() : super(Directory.current, 'edition', 'Title');
  @override
  File get file => _File();
}

void main() {
  for (final platform in [TargetPlatform.macOS, TargetPlatform.windows]) {
    testWidgets('reveals the saved Markdown file on $platform', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      const channel = MethodChannel('poliplay/library');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
      try {
        var saved = false;
        final book = _Notes();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: NoteLocation(book: book, beforeReveal: () async => saved),
            ),
          ),
        );
        final button = find.byTooltip(
          platform == TargetPlatform.macOS
              ? 'Show in Finder'
              : 'Show in File Explorer',
        );
        await tester.tap(button);
        await tester.pump();
        expect(calls, isEmpty);
        saved = true;
        await tester.tap(button);
        await tester.pump();
        expect(calls.single.method, 'revealNote');
        expect(calls.single.arguments, book.file.absolute.path);
      } finally {
        messenger.setMockMethodCallHandler(channel, null);
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
