import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/folder_setup.dart';

void main() {
  testWidgets(
    'welcome supports large text and does not request access on its own',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      var requests = 0, skips = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: FolderWelcome(
                  choose: () => requests++,
                  skip: () => skips++,
                ),
              ),
            ),
          ),
        ),
      );
      expect(requests, 0);
      for (final label in ['Skip for now', 'Choose a folder']) {
        await tester.ensureVisible(find.text(label));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        if (label == 'Skip for now') expect(requests, 0);
      }
      expect(requests, 1);
      expect(skips, 1);
    },
  );

  testWidgets('only inaccessible folders prompt for renewed access', (
    tester,
  ) async {
    const music = 'content://provider/tree/primary%3AMusic';
    const books = 'content://provider/tree/primary%3AMy%20Books';
    FolderChoice? choice;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () async {
                choice = await showDialog<FolderChoice>(
                  context: ctx,
                  builder: (_) => const FolderManager(
                    folders: [music, books],
                    unavailable: {books},
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    for (final pair in {
      'Rescan': (action: FolderAction.rescan, path: music),
      'Reconnect': (action: FolderAction.reconnect, path: books),
    }.entries) {
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Internal storage / My Books'), findsOneWidget);
      expect(find.text('Read-only access'), findsOneWidget);
      await tester.tap(find.text(pair.key));
      await tester.pumpAndSettle();
      expect(choice, pair.value);
    }
  });

  test('volume folders keep the volume name in the label', () {
    expect(folderLabel('/Volumes/BulkSSD/Music'), 'BulkSSD / Music');
  });
}
