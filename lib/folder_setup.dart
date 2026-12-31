import 'eink.dart';

import 'package:material_ui/material_ui.dart';

class FolderWelcome extends StatelessWidget {
  const FolderWelcome({super.key, required this.choose, required this.skip});
  final VoidCallback choose, skip;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 32,
            backgroundColor: display.palette.accent,
            child: Icon(
              Icons.folder_open_rounded,
              color: display.palette.player,
              size: 32,
            ),
          ),
          const SizedBox(height: 24),
          const Text(
            'Welcome to PoliPlay',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          const Text(
            'Bring your books, music, podcasts, videos and photos together. Files stored on this device work offline.',
            style: TextStyle(fontSize: 16, height: 1.45),
          ),
          const SizedBox(height: 24),
          const Text(
            'Start with one folder',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'Open a folder like Books or Music in the Android picker. Tap “Use this folder”, then “Allow”. If the button is disabled, open a subfolder.',
            style: TextStyle(height: 1.45),
          ),
          const SizedBox(height: 16),
          const Text(
            'PoliPlay remembers read-only access to that folder and its subfolders. Your originals stay in place. Add or remove access later under More options → Library folders.',
            style: TextStyle(height: 1.45),
          ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: choose,
                icon: const Icon(Icons.create_new_folder_outlined),
                label: const Text('Choose a folder'),
              ),
              TextButton(onPressed: skip, child: const Text('Skip for now')),
            ],
          ),
          const SizedBox(height: 12),
          const Text('You can write notes without granting folder access.'),
        ],
      ),
    ),
  );
}

String folderLabel(String path) {
  final segments = Uri.tryParse(path)?.pathSegments;
  if (segments == null || segments.isEmpty) return 'Library folder';
  if (segments.length >= 3 && segments[segments.length - 3] == 'Volumes') {
    return '${segments[segments.length - 2]} / ${segments.last}';
  }
  return segments.last.replaceFirst('primary:', 'Internal storage / ');
}

enum FolderAction { add, rescan, reconnect, remove }

typedef FolderChoice = ({FolderAction action, String? path});

class FolderManager extends StatelessWidget {
  const FolderManager({
    super.key,
    required this.folders,
    required this.unavailable,
  });
  final List<String> folders;
  final Set<String> unavailable;
  @override
  Widget build(BuildContext context) {
    void select(FolderAction action, [String? path]) =>
        Navigator.pop(context, (action: action, path: path));
    return AlertDialog(
      title: const Text('Library folders'),
      scrollable: true,
      content: SizedBox(
        width: 450,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'PoliPlay reads selected folders and their subfolders, including folders on different volumes. Rescan to pick up new files. Removing a folder leaves the originals on your device.',
            ),
            if (folders.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Text('No folders connected.'),
              ),
            for (final path in folders) ...[
              const Divider(height: 28),
              Text(
                folderLabel(path),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              Text(
                unavailable.contains(path)
                    ? 'Unavailable. Check the storage device or choose this folder again.'
                    : 'Read-only access',
              ),
              Wrap(
                children: [
                  if (unavailable.contains(path))
                    TextButton(
                      onPressed: () => select(FolderAction.reconnect, path),
                      child: const Text('Reconnect'),
                    )
                  else
                    TextButton(
                      onPressed: () => select(FolderAction.rescan, path),
                      child: const Text('Rescan'),
                    ),
                  TextButton(
                    onPressed: () => select(FolderAction.remove, path),
                    child: const Text('Remove'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
        FilledButton(
          onPressed: () => select(FolderAction.add),
          child: const Text('Add folder'),
        ),
      ],
    );
  }
}
