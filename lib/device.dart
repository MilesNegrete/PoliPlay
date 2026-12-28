import 'dart:ui' show DisplayFeatureType;

import 'package:material_ui/material_ui.dart';

enum DeviceOption {
  largeText,
  largeControls,
  leftHanded,
  lowMemory,
  folding,
  pageKeys,
  laptop,
}

enum InterfaceLayout { mobile, tablet, desktop }

class Device {
  final detected = <DeviceOption>{};
  final options = <DeviceOption>{};
  bool customized = false, complete = false;
  String start = 'home';
  InterfaceLayout? layout;
  bool has(DeviceOption option) => options.contains(option);
  InterfaceLayout resolve(double width) =>
      layout ??
      (width < 720
          ? InterfaceLayout.mobile
          : width < 1100
          ? InterfaceLayout.tablet
          : InterfaceLayout.desktop);
}

final hingePose = ValueNotifier(false);
Rect? dividingHinge(BuildContext context) =>
    MediaQuery.displayFeaturesOf(context)
        .where(
          (f) =>
              f.type == DisplayFeatureType.fold ||
              f.type == DisplayFeatureType.hinge,
        )
        .firstOrNull
        ?.bounds;
