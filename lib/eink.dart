import 'device.dart';

import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

enum VideoChoice { ask, audio, video }

enum CoverStyle { original, grayscale, hidden }

final display = DisplaySettings();

class DisplayScope extends InheritedNotifier<DisplaySettings> {
  const DisplayScope({
    super.key,
    required super.notifier,
    required super.child,
  });
}

class DisplaySettings extends ChangeNotifier {
  DisplaySettings({this.directory});
  final Directory? directory;
  final device = DeviceProfile();
  bool get monochrome => enabled && !device.colorInk;
  bool get contrast => enabled || device.has(DeviceOption.contrast);
  bool get reduced =>
      enabled ||
      device.has(DeviceOption.motion) ||
      device.has(DeviceOption.battery) ||
      device.has(DeviceOption.lowMemory);
  Future<void> initialize() async {
    await load();
    if (Platform.isAndroid) {
      try {
        await device.detect(
          directory ?? await getApplicationSupportDirectory(),
        );
        if (!device.existing && device.complete) {
          volume = !enabled;
          if (volume) device.options.add(DeviceOption.pageKeys);
          await update();
        }
      } catch (e) {
        debugPrint('Device settings unavailable: $e');
      }
    }
    observeHinge();
  }

  bool enabled = false, volume = false, heavy = true;
  int seconds = 15;
  VideoChoice video = VideoChoice.ask;
  CoverStyle covers = CoverStyle.original;
  Future<void> _writes = Future.value();

  Future<File> _file() async => File(
    '${(directory ?? await getApplicationSupportDirectory()).path}/display.json',
  );

  Future<void> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return;
      final data = jsonDecode(await file.readAsString()) as Map;
      device.restore(data);
      enabled = data['enabled'] == true;
      volume = data['volume'] == true || (data['version'] == null && !enabled);
      if (volume) device.options.add(DeviceOption.pageKeys);
      heavy = data['heavy'] != false;
      if ([0, 5, 15, 30, 60].contains(data['seconds']) &&
          data['seconds'] is int) {
        seconds = data['seconds'];
      }
      video =
          VideoChoice.values
              .where((v) => v.name == data['video'])
              .firstOrNull ??
          VideoChoice.ask;
      covers =
          CoverStyle.values
              .where((v) => v.name == data['covers'])
              .firstOrNull ??
          CoverStyle.original;
    } catch (e) {
      debugPrint('Display settings unavailable: $e');
    }
  }

  Future<void> update() {
    notifyListeners();
    final data = jsonEncode({
      ...device.toJson(),
      'enabled': enabled,
      'volume': volume,
      'heavy': heavy,
      'seconds': seconds,
      'video': video.name,
      'covers': covers.name,
    });
    final result = _writes.then((_) async {
      final file = await _file();
      await file.parent.create(recursive: true);
      final temp = await File('${file.path}.tmp')
          .writeAsString(data, flush: true);
      await temp.rename(file.path);
    });
    _writes = result.catchError((Object _) {});
    return result;
  }

  bool defer(int previous, int current) =>
      (enabled || device.has(DeviceOption.battery)) &&
      (seconds == 0 ||
          previous ~/ (seconds * 1000) == current ~/ (seconds * 1000));
}

class _Instant extends PageTransitionsBuilder {
  const _Instant();
  @override
  Duration get transitionDuration => Duration.zero;
  @override
  Duration get reverseTransitionDuration => Duration.zero;
  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

final instantTransitions = PageTransitionsTheme(
  builders: {for (final p in TargetPlatform.values) p: const _Instant()},
);
ThemeData inkTheme() {
  final base = ThemeData(
    useMaterial3: true,
    fontFamily: 'Arial',
    colorScheme:
        ColorScheme.fromSeed(
          seedColor: Colors.black,
          dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
          contrastLevel: 1,
        ).copyWith(
          surface: Colors.white,
          primary: Colors.black,
          onPrimary: Colors.white,
          onSurface: Colors.black,
          onSurfaceVariant: Colors.black,
          surfaceContainer: Colors.white,
          surfaceContainerHigh: Colors.white,
          surfaceContainerHighest: Colors.white,
          outline: Colors.black,
          outlineVariant: Colors.black,
        ),
  );
  return base.copyWith(
    textTheme: display.heavy
        ? base.textTheme.copyWith(
            bodyLarge: base.textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
            bodyMedium: base.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
            bodySmall: base.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
            labelSmall: base.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
            labelMedium: base.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
            labelLarge: base.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
            titleMedium: base.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
            titleSmall: base.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          )
        : base.textTheme,
    scaffoldBackgroundColor: Colors.white,
    dividerColor: Colors.black,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    pageTransitionsTheme: instantTransitions,
    cardTheme: const CardThemeData(
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(side: BorderSide()),
    ),
    sliderTheme: const SliderThemeData(
      trackHeight: 6,
      inactiveTrackColor: Color(0xffaaaaaa),
    ),
  );
}

Future<void> showDisplaySettings(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) => ListenableBuilder(
    listenable: display,
    builder: (context, _) {
      void change(VoidCallback change) async {
        change();
        try {
          await display.update();
        } catch (_) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Could not save display settings.')),
            );
          }
        }
      }

      Widget option<T>(
        String label,
        T selected,
        Map<T, String> values,
        ValueChanged<T> set,
      ) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label),
          DropdownButton<T>(
            isExpanded: true,
            value: selected,
            items: [
              for (final entry in values.entries)
                DropdownMenuItem(value: entry.key, child: Text(entry.value)),
            ],
            onChanged: (v) {
              if (v != null) change(() => set(v));
            },
          ),
        ],
      );
      return AlertDialog(
        title: const Text('Appearance'),
        scrollable: true,
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('E Ink mode'),
                subtitle: const Text('High contrast and reduced motion'),
                value: display.enabled,
                onChanged: (v) => change(() => display.enabled = v),
              ),
              if (display.enabled) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Heavier text'),
                  value: display.heavy,
                  onChanged: (v) => change(() => display.heavy = v),
                ),
                if (Platform.isAndroid)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Volume keys turn pages'),
                    value: display.volume,
                    onChanged: (v) => change(() {
                      display.volume = v;
                      display.device.set(DeviceOption.pageKeys, v);
                    }),
                  ),
                option('Artwork', display.covers, {
                  CoverStyle.original: 'Original',
                  CoverStyle.grayscale: 'Grayscale',
                  CoverStyle.hidden: 'Hide images',
                }, (v) => display.covers = v),
                option('Playback updates', display.seconds, {
                  for (final n in [5, 15, 30, 60]) n: 'Every $n seconds',
                  0: 'On interaction',
                }, (v) => display.seconds = v),
                option('Video playback', display.video, {
                  VideoChoice.ask: 'Ask every time',
                  VideoChoice.audio: 'Always play audio only',
                  VideoChoice.video: 'Always play video',
                }, (v) => display.video = v),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      );
    },
  ),
);

Future<VideoChoice?> chooseVideo(BuildContext context) async {
  if (!display.enabled) return VideoChoice.video;
  if (display.video != VideoChoice.ask) return display.video;
  return showDialog<VideoChoice>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Play video on E Ink?'),
      scrollable: true,
      content: const Text(
        'Video can cause frequent screen refreshes, ghosting and higher battery use. You can listen to the soundtrack instead.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, VideoChoice.video),
          child: const Text('Play video'),
        ),
        FilledButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context, VideoChoice.audio),
          child: const Text('Play audio only'),
        ),
      ],
    ),
  );
}

class DisplayLoading extends StatelessWidget {
  const DisplayLoading({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: display,
    builder: (_, _) => display.reduced
        ? const Text('Loading…')
        : const CircularProgressIndicator(),
  );
}
