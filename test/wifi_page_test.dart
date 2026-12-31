import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/progress_sync.dart';
import 'package:poliplay/reader_state_store.dart';
import 'package:poliplay/sync_users.dart';
import 'package:poliplay/video_history.dart';
import 'package:poliplay/wifi_page.dart';
import 'package:poliplay/wifi_sync.dart';
import 'package:poliplay/pair_store.dart';
import 'package:poliplay/auto_sync.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:flutter/rendering.dart';

import 'dart:ui' as ui;

void main() {
  testWidgets('QR image contains a scannable, local-only invitation', (
    tester,
  ) async {
    final data = PairCode(['10.0.0.107', '172.17.0.1'], 'a' * 64, newSecret());
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RepaintBoundary(
            key: key,
            child: QrImageView(
              data: data.encode(),
              size: 320,
              padding: const EdgeInsets.all(28),
              backgroundColor: Colors.white,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = await Directory.systemTemp.createTemp();
      try {
        final file = await File('${dir.path}/code.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
        final scanned = PairCode.parse(readPairImage(file.path));
        expect(scanned.invite, data.invite);
        expect(scanned.addresses, data.addresses);
        expect(scanned.pin, data.pin);
      } finally {
        image.dispose();
        await dir.delete(recursive: true);
      }
    });
    expect(
      () => PairCode.parse(data.encode().replaceFirst('10.0.0.107', '8.8.8.8')),
      throwsFormatException,
    );
  });
  testWidgets('sharing is opt-in and requires a local sync user', (
    tester,
  ) async {
    final users = SyncUsers(File('unused'));
    final progress = ProgressSync(
      [],
      [],
      ReaderStateStore(),
      VideoHistory(),
      (_) => 'M',
    );
    final sync = AutoSync(
      users,
      PairStore(File('unused')),
      () => progress,
      () {},
    );
    addTearDown(sync.dispose);
    await tester.pumpWidget(MaterialApp(home: WifiPage(sync)));
    expect(find.text('Open QR image'), findsOneWidget);
    await tester.tap(find.text('Host'));
    await tester.pumpAndSettle();
    expect(find.text('Show QR code'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField).last).obscureText,
      isTrue,
    );
    await tester.tap(find.text('Create user and show QR code'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Use a new username'), findsOneWidget);
    expect(users.names, isEmpty);
  });
}
