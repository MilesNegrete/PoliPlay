import 'package:material_ui/material_ui.dart';

import 'device.dart';

enum CoverStyle { color, grayscale, hidden }

final display = DisplaySettings();

class DisplaySettings extends ChangeNotifier {
  final device = Device();
  bool enabled = false;
  bool get contrast => enabled;
  bool get monochrome => enabled;
  bool get reduced => enabled;
  bool get volume => false;
  CoverStyle get covers => enabled ? CoverStyle.grayscale : CoverStyle.color;
  bool defer(int previous, int current) =>
      enabled && previous ~/ 5000 == current ~/ 5000;
  Future<void> initialize() async {}
  void update(bool ink) {
    enabled = ink;
    notifyListeners();
  }
}

class DisplayScope extends InheritedNotifier<DisplaySettings> {
  const DisplayScope({
    super.key,
    required super.notifier,
    required super.child,
  });
}

ThemeData inkTheme() => ThemeData(
  colorScheme: const ColorScheme.light(
    primary: Colors.black,
    surface: Colors.white,
  ),
  scaffoldBackgroundColor: Colors.white,
);

class _Instant extends PageTransitionsBuilder {
  const _Instant();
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
  builders: {
    for (final platform in TargetPlatform.values) platform: const _Instant(),
  },
);

class DisplayLoading extends StatelessWidget {
  const DisplayLoading({super.key});
  @override
  Widget build(BuildContext context) => display.reduced
      ? const Text('Loading…')
      : const CircularProgressIndicator();
}
