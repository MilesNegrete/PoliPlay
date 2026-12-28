import 'dart:io';
import 'dart:ui' show DisplayFeatureType;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

enum InterfaceLayout { automatic, mobile, tablet, desktop }

enum DeviceOption {
  folding,
  laptop,
  audioPlayer,
  pageKeys,
  lowMemory,
  largeText,
  largeControls,
  contrast,
  motion,
  leftHanded,
  battery,
}

class DeviceProfile {
  final options = <DeviceOption>{};
  final detected = <DeviceOption>{};
  bool colorInk = false, complete = false, existing = false, customized = false;
  int step = 0;
  String start = 'home';
  InterfaceLayout layout = InterfaceLayout.automatic;
  bool has(DeviceOption flag) => options.contains(flag);
  void set(DeviceOption flag, bool value) {
    if (value) {
      options.add(flag);
    } else {
      options.remove(flag);
    }
    if (flag.index <= DeviceOption.lowMemory.index) customized = true;
  }

  void automatic() {
    customized = false;
    options.removeWhere((v) => v.index <= DeviceOption.lowMemory.index);
    options.addAll(detected);
    layout = InterfaceLayout.automatic;
  }

  void restore(Map data) {
    existing = true;
    complete = data['setupDone'] != false;
    step = data['step'] is int ? (data['step'] as int).clamp(0, 4) : 0;
    start = data['start'] is String ? data['start'] : 'home';
    colorInk = data['colorInk'] == true;
    customized = data['customized'] == true;
    layout =
        InterfaceLayout.values
            .where((e) => e.name == data['layout'])
            .firstOrNull ??
        InterfaceLayout.automatic;
    if (data['options'] case final List list) {
      options.addAll(DeviceOption.values.where((v) => list.contains(v.name)));
    }
  }

  Map<String, Object> toJson() => {
    'version': 2,
    'setupDone': complete,
    'step': step,
    'start': start,
    'colorInk': colorInk,
    'layout': layout.name,
    'customized': customized,
    'options': options.map((v) => v.name).toList(),
  };
  Future<void> detect(Directory root) async {
    if (!Platform.isAndroid) return;
    if (!existing) {
      complete =
          await File('${root.path}/reader_state.json').exists() ||
          await Directory('${root.path}/poliplay').exists() &&
              await Directory('${root.path}/poliplay')
                  .list()
                  .isEmpty
                  .then((empty) => !empty);
    }
    try {
      final flags =
          await const MethodChannel('poliplay/diagnostics')
              .invokeMapMethod<String, bool>('capabilities') ??
          {};
      if (!existing && flags['upgrade'] == true) complete = true;
      for (final flag in DeviceOption.values) {
        if (flags[flag.name] == true) detected.add(flag);
      }
      if (!customized) {
        options.removeAll({
          DeviceOption.lowMemory,
          DeviceOption.laptop,
          DeviceOption.folding,
        });
        options.addAll(detected);
      }
    } on PlatformException catch (e) {
      debugPrint('Device detection unavailable: $e');
    }
  }

  InterfaceLayout resolve(double width) {
    if (width < 600 || layout == InterfaceLayout.mobile) {
      return InterfaceLayout.mobile;
    }
    if (layout == InterfaceLayout.tablet) return InterfaceLayout.tablet;
    if (layout == InterfaceLayout.desktop || has(DeviceOption.laptop)) {
      return width >= 720 ? InterfaceLayout.desktop : InterfaceLayout.tablet;
    }
    return width >= 1000
        ? InterfaceLayout.desktop
        : width >= 760
        ? InterfaceLayout.tablet
        : InterfaceLayout.mobile;
  }
}

final hingePose = ValueNotifier<bool>(false);
void observeHinge() {
  if (!Platform.isIOS) return;
  const channel = MethodChannel('poliplay/hinge');
  channel.setMethodCallHandler((call) async {
    hingePose.value = call.arguments == true;
  });
  channel
      .invokeMethod<bool>('partial')
      .then((v) => hingePose.value = v == true)
      .catchError((Object _) => false);
}

Rect? dividingHinge(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  for (final f in MediaQuery.displayFeaturesOf(context)) {
    if (f.type != DisplayFeatureType.hinge &&
        f.type != DisplayFeatureType.fold) {
      continue;
    }
    final b = f.bounds;
    if (b.height >= size.height * .8 && b.left > 0 && b.right < size.width ||
        b.width >= size.width * .8 && b.top > 0 && b.bottom < size.height) {
      return b;
    }
  }
  return null;
}

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, required this.size, required this.ink});
  final double size;
  final bool ink;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .2),
    child: Image.asset(
      ink ? 'Assets/poliplay_ink.png' : 'Assets/poliplay.png',
      width: size,
      height: size,
      excludeFromSemantics: true,
    ),
  );
}
