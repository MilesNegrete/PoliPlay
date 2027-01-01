import 'dart:io';

import 'package:material_ui/material_ui.dart';

class LibraryActions extends InheritedWidget {
  const LibraryActions({super.key, required this.remove, required super.child});

  final ValueChanged<Set<String>> remove;

  @override
  bool updateShouldNotify(LibraryActions oldWidget) =>
      remove != oldWidget.remove;

  static String? get revealLabel {
    if (Platform.isMacOS) return 'Show in Finder';
    if (Platform.isWindows) return 'Show in File Explorer';
    if (Platform.isLinux) return 'Show in File Manager';
    return null;
  }

  static List<(String, VoidCallback)> items(
    BuildContext context,
    Set<String> paths,
  ) {
    final scope = context.dependOnInheritedWidgetOfExactType<LibraryActions>();
    if (scope == null || paths.isEmpty) return [];
    return [
      if (revealLabel case final label?)
        (label, () => reveal(context, paths.first)),
      ('Remove from Library', () => scope.remove(paths)),
    ];
  }

  static Future<void> reveal(BuildContext context, String path) async {
    try {
      final file = File(path).absolute;
      if (!await file.exists()) throw const FileSystemException();
      if (Platform.isWindows) {
        // Explorer can return a nonzero exit code after handing off to an existing window.
        await Process.start('explorer.exe', [
          '/select,',
          file.path,
        ], mode: ProcessStartMode.detached);
        return;
      }
      if (Platform.isLinux) {
        try {
          final uri = file.uri.toString().replaceAll("'", '%27');
          final result = await Process.run('gdbus', [
            'call',
            '--session',
            '--dest',
            'org.freedesktop.FileManager1',
            '--object-path',
            '/org/freedesktop/FileManager1',
            '--method',
            'org.freedesktop.FileManager1.ShowItems',
            "['$uri']",
            "''",
          ]);
          if (result.exitCode == 0) return;
        } on ProcessException {
          // Some desktops only provide xdg-open.
        }
      }
      final result = Platform.isMacOS
          ? await Process.run('/usr/bin/open', ['-R', file.path])
          : await Process.run('xdg-open', [file.parent.path]);
      if (result.exitCode == 0) return;
    } on IOException {
      // Missing files and unavailable file managers both need visible feedback.
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not show the file at $path')),
      );
    }
  }
}
