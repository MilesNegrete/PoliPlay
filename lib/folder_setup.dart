import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

String folderLabel(String path) {
  if (!path.startsWith('content://')) return p.basename(path);
  final name = p.basename(Uri.decodeComponent(path)).split(':').last;
  return name.isEmpty ? path : name;
}

enum FolderAction { add, rescan, reconnect, remove }

class FolderChoice {
  const FolderChoice(this.action, [this.path]);
  final FolderAction action;
  final String? path;
}

class FolderWelcome extends StatelessWidget {
  const FolderWelcome({super.key, required this.choose, required this.skip});
  final VoidCallback choose, skip;
  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('Choose a folder to start your library.'),
        FilledButton(onPressed: choose, child: const Text('Add folder')),
        TextButton(onPressed: skip, child: const Text('Skip for now')),
      ],
    ),
  );
}

class FolderManager extends StatelessWidget {
  const FolderManager({
    super.key,
    required this.folders,
    required this.unavailable,
  });
  final List<String> folders;
  final Set<String> unavailable;
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Library folders'),
    scrollable: true,
    content: SizedBox(
      width: 420,
      child: Column(
        children: [
          for (final path in folders)
            ListTile(
              title: Text(folderLabel(path)),
              subtitle: Text(
                unavailable.contains(path) ? 'Unavailable · $path' : path,
              ),
              trailing: PopupMenuButton<FolderAction>(
                onSelected: (action) =>
                    Navigator.pop(context, FolderChoice(action, path)),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: FolderAction.rescan,
                    child: Text('Rescan'),
                  ),
                  PopupMenuItem(
                    value: FolderAction.reconnect,
                    child: Text('Reconnect'),
                  ),
                  PopupMenuItem(
                    value: FolderAction.remove,
                    child: Text('Remove'),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
      FilledButton(
        onPressed: () =>
            Navigator.pop(context, const FolderChoice(FolderAction.add)),
        child: const Text('Add folder'),
      ),
    ],
  );
}
