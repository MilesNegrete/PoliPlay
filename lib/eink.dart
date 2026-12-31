import 'device.dart';

import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

enum VideoChoice { ask, audio, video }

enum CoverStyle { original, grayscale, hidden }

enum ColorMode { paper, night, oled, sepia, forest, slate }

class Palette {
  const Palette({
    required this.brightness,
    required this.paper,
    required this.ink,
    required this.muted,
    required this.card,
    required this.line,
    required this.accent,
    required this.accentInk,
    required this.wash,
    required this.sidebar,
    required this.barLine,
    required this.player,
    required this.art,
    required this.artInk,
    required this.soft,
  });

  final Brightness brightness;
  final Color paper, ink, muted, card, line, accent, accentInk, wash;
  final Color sidebar, barLine, player, art, artInk, soft;

  static const contrast = Palette(
    brightness: Brightness.light,
    paper: Colors.white,
    ink: Colors.black,
    muted: Colors.black,
    card: Colors.white,
    line: Colors.black,
    accent: Colors.white,
    accentInk: Colors.black,
    wash: Colors.white,
    sidebar: Colors.white,
    barLine: Colors.black,
    player: Colors.black,
    art: Colors.white,
    artInk: Colors.black,
    soft: Colors.black,
  );

  static const paperMode = Palette(
    brightness: Brightness.light,
    paper: Color(0xFFF7F7F3),
    ink: Color(0xFF18201D),
    muted: Color(0xFF858B85),
    card: Colors.white,
    line: Color(0xFFECEDE8),
    accent: Color(0xFFB9EF6A),
    accentInk: Color(0xFF617E3E),
    wash: Color(0xFFEFF8E2),
    sidebar: Color(0xFFFBFBF8),
    barLine: Color(0xFFE9EAE5),
    player: Color(0xFF18201D),
    art: Color(0xFFE5EBDC),
    artInk: Color(0xFF38522A),
    soft: Color(0xFF606660),
  );

  static const night = Palette(
    brightness: Brightness.dark,
    paper: Color(0xFF121614),
    ink: Color(0xFFE8EBE6),
    muted: Color(0xFF9AA39A),
    card: Color(0xFF1C2420),
    line: Color(0xFF2C3832),
    accent: Color(0xFFB9EF6A),
    accentInk: Color(0xFFB9EF6A),
    wash: Color(0xFF243028),
    sidebar: Color(0xFF151A18),
    barLine: Color(0xFF2C3832),
    player: Color(0xFF18201D),
    art: Color(0xFF243028),
    artInk: Color(0xFFB9EF6A),
    soft: Color(0xFFB7C0B8),
  );

  static const oled = Palette(
    brightness: Brightness.dark,
    paper: Colors.black,
    ink: Color(0xFFF2F2F2),
    muted: Color(0xFFA0A0A0),
    card: Color(0xFF0C0C0C),
    line: Color(0xFF242424),
    accent: Color(0xFFB9EF6A),
    accentInk: Color(0xFFB9EF6A),
    wash: Color(0xFF161616),
    sidebar: Colors.black,
    barLine: Color(0xFF242424),
    player: Colors.black,
    art: Color(0xFF161616),
    artInk: Color(0xFFB9EF6A),
    soft: Color(0xFFC8C8C8),
  );

  static const sepia = Palette(
    brightness: Brightness.light,
    paper: Color(0xFFF2EEE5),
    ink: Color(0xFF3B3228),
    muted: Color(0xFF8A7B6A),
    card: Color(0xFFFBF6EC),
    line: Color(0xFFE4D9C8),
    accent: Color(0xFFD4C08A),
    accentInk: Color(0xFF6B5A32),
    wash: Color(0xFFEFE4CC),
    sidebar: Color(0xFFEDE6D8),
    barLine: Color(0xFFE4D9C8),
    player: Color(0xFF2A241C),
    art: Color(0xFFE8DCC8),
    artInk: Color(0xFF5A4A32),
    soft: Color(0xFF6F6254),
  );

  static const forest = Palette(
    brightness: Brightness.dark,
    paper: Color(0xFF0E1612),
    ink: Color(0xFFE4F0E6),
    muted: Color(0xFF8AA392),
    card: Color(0xFF15201A),
    line: Color(0xFF24352C),
    accent: Color(0xFFB9EF6A),
    accentInk: Color(0xFFB9EF6A),
    wash: Color(0xFF1B2A22),
    sidebar: Color(0xFF101A15),
    barLine: Color(0xFF24352C),
    player: Color(0xFF0E1612),
    art: Color(0xFF1B2A22),
    artInk: Color(0xFFB9EF6A),
    soft: Color(0xFFB7CDBB),
  );

  static const slate = Palette(
    brightness: Brightness.light,
    paper: Color(0xFFF4F6F8),
    ink: Color(0xFF1C2430),
    muted: Color(0xFF6B7580),
    card: Colors.white,
    line: Color(0xFFDDE3EA),
    accent: Color(0xFFB9EF6A),
    accentInk: Color(0xFF3F5C4A),
    wash: Color(0xFFE7F0EA),
    sidebar: Color(0xFFEEF1F4),
    barLine: Color(0xFFDDE3EA),
    player: Color(0xFF1C2430),
    art: Color(0xFFE4EAF0),
    artInk: Color(0xFF2C3C4C),
    soft: Color(0xFF5C6770),
  );
}

extension ColorModePalette on ColorMode {
  Palette get colors => switch (this) {
    ColorMode.paper => Palette.paperMode,
    ColorMode.night => Palette.night,
    ColorMode.oled => Palette.oled,
    ColorMode.sepia => Palette.sepia,
    ColorMode.forest => Palette.forest,
    ColorMode.slate => Palette.slate,
  };

  String get label => switch (this) {
    ColorMode.paper => 'Paper',
    ColorMode.night => 'Night',
    ColorMode.oled => 'OLED',
    ColorMode.sepia => 'Sepia',
    ColorMode.forest => 'Forest',
    ColorMode.slate => 'Slate',
  };
}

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
  Palette get palette => contrast ? Palette.contrast : colorMode.colors;
  Color get playerColor => enabled ? Colors.black : palette.player;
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
  ColorMode colorMode = ColorMode.paper;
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
      colorMode =
          ColorMode.values
              .where((v) => v.name == data['colorMode'])
              .firstOrNull ??
          ColorMode.paper;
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
      'colorMode': colorMode.name,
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

ThemeData appTheme() {
  if (display.contrast) return inkTheme();
  final palette = display.palette;
  final dark = palette.brightness == Brightness.dark;
  return ThemeData(
    useMaterial3: true,
    brightness: palette.brightness,
    fontFamily: 'Arial',
    scaffoldBackgroundColor: palette.paper,
    canvasColor: palette.paper,
    dividerColor: palette.line,
    colorScheme:
        ColorScheme.fromSeed(
          seedColor: palette.accent,
          brightness: palette.brightness,
        ).copyWith(
          surface: palette.paper,
          onSurface: palette.ink,
          onSurfaceVariant: palette.muted,
          primary: dark ? palette.accent : palette.accentInk,
          onPrimary: dark ? palette.player : Colors.white,
          secondary: palette.accent,
          outline: palette.line,
          outlineVariant: palette.line,
        ),
    cardTheme: CardThemeData(
      color: palette.card,
      elevation: 0,
      margin: EdgeInsets.zero,
    ),
    dialogTheme: DialogThemeData(backgroundColor: palette.card),
    popupMenuTheme: PopupMenuThemeData(color: palette.card),
    chipTheme: ChipThemeData(
      backgroundColor: palette.card,
      selectedColor: palette.accent,
      side: BorderSide(color: palette.line),
      labelStyle: TextStyle(color: palette.ink),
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
