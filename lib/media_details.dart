import 'media_serial.dart';
import 'eink.dart';

import 'package:material_ui/material_ui.dart';

import 'media_scanner.dart';
import 'organization.dart';

class MediaDetails extends StatelessWidget {
  const MediaDetails(
    this.path,
    this.fields, {
    super.key,
    this.child,
    required this.prefix,
  });

  factory MediaDetails.file(
    LibraryMediaFile file, {
    Widget? child,
    String? prefix,
  }) => MediaDetails(
    file.path,
    {
      ...mediaFields(file),
      if (file.number > 0) 'Track': file.number.toString(),
      if (file.folder != null) 'Folder': file.folder!,
    },
    prefix: prefix ?? mediaPrefix(file, null),
    child: child,
  );

  final String path;
  final String prefix;
  final Map<String, String> fields;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final button = IconButton(
      tooltip: 'Details',
      icon: const Icon(Icons.info_outline),
      onPressed: () => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Details'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                SerialLabel(path, prefix),
                const SizedBox(height: 12),
                for (final entry in {...fields, 'File location': path}.entries)
                  if (entry.value.isNotEmpty) ...[
                    Text(
                      entry.key,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    SelectableText(entry.value),
                    const SizedBox(height: 12),
                  ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
    if (child == null) return button;
    return Stack(
      fit: StackFit.expand,
      children: [
        child!,
        Positioned(
          top: 4,
          right: 4,
          child: Material(
            color: display.palette.card,
            shape: const CircleBorder(),
            child: button,
          ),
        ),
      ],
    );
  }
}
