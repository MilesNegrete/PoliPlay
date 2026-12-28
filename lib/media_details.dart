import 'package:material_ui/material_ui.dart';

import 'media_scanner.dart';
import 'organization.dart';

enum VideoChoice { video, audio }

Future<VideoChoice?> chooseVideo(BuildContext context) =>
    showDialog<VideoChoice>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Play as'),
        children: [
          for (final mode in VideoChoice.values)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, mode),
              child: Text(mode == VideoChoice.video ? 'Video' : 'Audio only'),
            ),
        ],
      ),
    );

class MediaDetails extends StatelessWidget {
  const MediaDetails(this.path, this.fields, {super.key, this.child});
  MediaDetails.file(LibraryMediaFile file, {super.key, this.child})
    : path = file.path,
      fields = mediaFields(file);
  final String path;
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
          scrollable: true,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final entry in fields.entries)
                if (entry.value.isNotEmpty)
                  Text('${entry.key} · ${entry.value}'),
              const SizedBox(height: 12),
              const Text('File location'),
              SelectableText(path),
            ],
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
          top: 2,
          right: 2,
          child: Material(shape: const CircleBorder(), child: button),
        ),
      ],
    );
  }
}
