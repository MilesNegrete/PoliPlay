import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/progress_sync.dart';
import 'package:poliplay/reader_state_store.dart';
import 'package:poliplay/sync_users.dart';
import 'package:poliplay/video_history.dart';
import 'package:poliplay/wifi_page.dart';

void main() {
  testWidgets('host code displays all 24 characters in six groups', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: HostCode('0123456789abcdef01234567')),
      ),
    );
    expect(find.text('Verification code (24 characters)'), findsOneWidget);
    expect(find.text('0123 4567 89ab cdef 0123 4567'), findsOneWidget);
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
    await tester.pumpWidget(MaterialApp(home: WifiPage(users, progress)));
    expect(find.text('Find devices'), findsOneWidget);
    await tester.tap(find.text('Host'));
    await tester.pumpAndSettle();
    expect(find.text('Start sharing'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField).last).obscureText,
      isTrue,
    );
    await tester.tap(find.text('Add sync user'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Use a new username'), findsOneWidget);
    expect(users.names, isEmpty);
  });
}
