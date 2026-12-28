import 'dart:io';
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/device.dart';
import 'package:poliplay/device_setup.dart';
import 'package:poliplay/eink.dart';

void main() {
  test('legacy settings bypass setup and retain E Ink preferences', () async {
    final root = await Directory.systemTemp.createTemp('poliplay-setup');
    addTearDown(() => root.delete(recursive: true));
    await File('${root.path}/display.json')
        .writeAsString('{"enabled":true,"seconds":30,"video":"audio"}');
    final settings = DisplaySettings(directory: root);
    await settings.load();
    expect(settings.device.complete, isTrue);
    expect(settings.enabled, isTrue);
    expect(settings.video, VideoChoice.audio);
    expect(settings.seconds, 30);
  });
  test('interrupted setup restores combined options and layout safeguards', () {
    final profile = DeviceProfile()
      ..step = 3
      ..layout = InterfaceLayout.desktop
      ..colorInk = true;
    profile.set(DeviceOption.folding, true);
    profile.set(DeviceOption.laptop, true);
    profile.set(DeviceOption.pageKeys, true);
    final restored = DeviceProfile()..restore(profile.toJson());
    expect(restored.step, 3);
    expect(restored.complete, isFalse);
    expect(restored.colorInk, isTrue);
    expect(restored.options, profile.options);
    expect(restored.resolve(360), InterfaceLayout.mobile);
    expect(restored.resolve(1024), InterfaceLayout.desktop);
    restored.detected.add(DeviceOption.lowMemory);
    restored.automatic();
    expect(restored.layout, InterfaceLayout.automatic);
    expect(restored.options, {DeviceOption.lowMemory});
  });
  final hidden = <String>{};
  late Map saved;
  Future<void> launch(WidgetTester tester, {bool settings = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 720);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<SetupResult>(
                  builder: (_) => DeviceSetup(
                    settings: settings,
                    sections: const {
                      'home': 'Home',
                      'music': 'Music',
                      'books': 'Books',
                    },
                    hidden: hidden,
                    saveSections: () {},
                    persist: () async {
                      saved = display.device.toJson();
                    },
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  setUp(() {
    hidden.clear();
    display.enabled = false;
    display.device.options.clear();
    display.device
      ..step = 0
      ..complete = false
      ..start = 'home'
      ..colorInk = false;
  });
  testWidgets(
    'Android setup advances, personalizes and finishes without a folder',
    (tester) async {
      await launch(tester);
      expect(find.text('Welcome to PoliPlay'), findsOneWidget);
      await tap(tester, 'Get started');
      await tap(tester, 'Standard');
      await tap(tester, 'Color E Ink');
      expect(display.enabled, isTrue);
      expect(display.device.colorInk, isTrue);
      await tap(tester, 'Android laptop or Chromebook');
      await tap(tester, 'Continue');
      expect(saved['step'], 2);
      await tap(tester, 'Left-handed reading');
      await tap(tester, 'Continue');
      await tap(tester, 'Books');
      expect(hidden, {'books'});
      await tap(tester, 'Continue');
      await tap(tester, 'Set up later');
      expect(saved['setupDone'], isTrue);
      expect(find.text('Open'), findsOneWidget);
    },
  );
  testWidgets('resume and skip do not reset the selected library', (
    tester,
  ) async {
    display.device.step = 3;
    hidden.add('books');
    await launch(tester);
    expect(find.text('Your library'), findsOneWidget);
    await tap(tester, 'Skip setup');
    expect(saved['setupDone'], isTrue);
    expect(hidden, {'books'});
  });
  testWidgets('settings uses a single pane on a physical hinge', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(850, 700);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(850, 700),
            displayFeatures: [
              DisplayFeature(
                bounds: Rect.fromLTWH(415, 0, 20, 700),
                type: DisplayFeatureType.hinge,
                state: DisplayFeatureState.unknown,
              ),
            ],
          ),
          child: DeviceSetup(
            settings: true,
            sections: const {'home': 'Home'},
            hidden: hidden,
            saveSections: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(Scaffold)).right, lessThanOrEqualTo(415));
  });
}
