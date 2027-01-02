import 'eink.dart';
import 'device.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const edgeFraction = .28;

int edgeDirection(double x, double width) {
  if (width <= 0 || x < 0 || x > width) return 0;
  if (x < width * edgeFraction) return -1;
  if (x > width * (1 - edgeFraction)) return 1;
  return 0;
}

class ReaderControls extends StatefulWidget {
  const ReaderControls({
    super.key,
    required this.enabled,
    required this.turn,
    required this.child,
    this.onFind,
  });
  final bool enabled;
  final ValueChanged<int> turn;
  final VoidCallback? onFind;
  final Widget child;
  @override
  State<ReaderControls> createState() => _ReaderControlsState();
}

class _ReaderControlsState extends State<ReaderControls>
    with WidgetsBindingObserver {
  static const channel = EventChannel('poliplay/reader_keys');
  StreamSubscription<dynamic>? subscription;
  bool current = false, iosVolume = false;
  bool foreground =
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  bool get active => widget.enabled && current && foreground;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FocusManager.instance.addEarlyKeyEventHandler(handleKey);
  }

  KeyEventResult handleKey(KeyEvent event) {
    if (!active || event is! KeyDownEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final key = event.logicalKey;
    if (widget.onFind != null &&
        key == LogicalKeyboardKey.keyF &&
        !keys.isAltPressed &&
        !keys.isShiftPressed &&
        (Platform.isMacOS
            ? keys.isMetaPressed && !keys.isControlPressed
            : keys.isControlPressed && !keys.isMetaPressed)) {
      widget.onFind!();
      return KeyEventResult.handled;
    }
    final focus = FocusManager.instance.primaryFocus?.context;
    if (focus?.findAncestorWidgetOfExactType<EditableText>() != null ||
        focus?.widget is EditableText) {
      return KeyEventResult.ignored;
    }
    if (keys.isAltPressed ||
        keys.isControlPressed ||
        keys.isMetaPressed ||
        keys.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    if (key != LogicalKeyboardKey.arrowLeft &&
        key != LogicalKeyboardKey.arrowRight &&
        !((display.enabled ||
                display.device.has(DeviceOption.pageKeys) ||
                display.device.layout == InterfaceLayout.desktop ||
                display.device.has(DeviceOption.laptop)) &&
            (key == LogicalKeyboardKey.pageUp ||
                key == LogicalKeyboardKey.pageDown))) {
      return KeyEventResult.ignored;
    }
    widget.turn(
      key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.pageUp
          ? -1
          : 1,
    );
    return KeyEventResult.handled;
  }

  void sync() {
    if (active && ((Platform.isAndroid && display.volume) || iosVolume)) {
      subscription ??= channel.receiveBroadcastStream().listen(
        (direction) {
          if (active && (direction == 1 || direction == -1)) {
            widget.turn(direction as int);
          }
        },
        onError: (Object error) {
          if (!mounted) return;
          setState(() => iosVolume = false);
          sync();
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(content: Text('Volume controls unavailable.')),
          );
        },
      );
    } else {
      subscription?.cancel();
      subscription = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    current = ModalRoute.isCurrentOf(context) ?? true;
    sync();
  }

  @override
  void didUpdateWidget(ReaderControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    sync();
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(handleKey);
    WidgetsBinding.instance.removeObserver(this);
    subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ReaderVolumeScope(
    enabled: iosVolume,
    toggle: widget.enabled
        ? () {
            setState(() => iosVolume = !iosVolume);
            sync();
            if (iosVolume) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Volume changes turn pages and still adjust sound.',
                  ),
                ),
              );
            }
          }
        : null,
    child: widget.child,
  );
}

class ReaderVolumeScope extends InheritedWidget {
  const ReaderVolumeScope({
    super.key,
    required this.enabled,
    required this.toggle,
    required super.child,
  });
  final bool enabled;
  final VoidCallback? toggle;
  @override
  bool updateShouldNotify(ReaderVolumeScope oldWidget) =>
      enabled != oldWidget.enabled || toggle != oldWidget.toggle;
}

class ReaderVolumeButton extends StatelessWidget {
  const ReaderVolumeButton({super.key});
  @override
  Widget build(BuildContext context) {
    if (!Platform.isIOS) return const SizedBox.shrink();
    final scope = context
        .dependOnInheritedWidgetOfExactType<ReaderVolumeScope>()!;
    return IconButton(
      tooltip: scope.enabled
          ? 'Stop turning pages with volume'
          : 'Turn pages with volume changes',
      onPressed: scope.toggle,
      icon: Icon(scope.enabled ? Icons.volume_up : Icons.volume_up_outlined),
    );
  }
}

mixin NextBookPrompt<T extends StatefulWidget> on State<T> {
  String? get nextTitle;
  bool get atBookEnd;

  bool _prompted = false;
  bool _showing = false;

  void checkBookEnd() {
    if (nextTitle == null || _prompted || _showing || !atBookEnd) return;
    _prompted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (atBookEnd && ModalRoute.of(context)?.isCurrent == true) {
        promptNextBook();
      } else {
        _prompted = false;
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> promptNextBook() async {
    if (_showing || nextTitle == null) return;
    _showing = _prompted = true;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Next Book?'),
        content: Text(nextTitle!),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Stay here'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Open next book'),
          ),
        ],
      ),
    );
    _showing = false;
    if (mounted && accepted == true) Navigator.pop(context, true);
  }
}
