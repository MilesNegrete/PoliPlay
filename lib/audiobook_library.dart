import 'package:material_ui/material_ui.dart';

import 'audiobooks.dart';
import 'media_scanner.dart';

class AudiobookLibrary extends StatelessWidget {
  const AudiobookLibrary({
    super.key,
    required this.books,
    required this.music,
    required this.store,
    required this.open,
    required this.changed,
  });
  final List<Recording> books;
  final List<LibraryMediaFile> music;
  final Audiobooks store;
  final ValueChanged<Recording> open;
  final VoidCallback changed;

  Future<void> edit(BuildContext context, Recording? book) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => _Editor(book: book, music: music, store: store),
      ),
    );
    if (saved == true) {
      changed();
      await store.save();
      if (context.mounted && store.saveError != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(store.saveError!)));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 20,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('Recordings', style: Theme.of(context).textTheme.headlineMedium),
          FilledButton.icon(
            onPressed: music.isEmpty ? null : () => edit(context, null),
            icon: const Icon(Icons.add),
            label: const Text('Add from Music'),
          ),
        ],
      ),
      const SizedBox(height: 16),
      if (books.isEmpty)
        const Text(
          'Scan a folder with M4B files or select one or more tracks from Music to make an audiobook.',
        ),
      for (final book in books)
        Card(
          child: ListTile(
            leading: const Icon(Icons.headphones),
            title: Text(book.title),
            subtitle: Text(
              book.files.length == 1
                  ? book.files.first.name
                  : '${book.files.length} files · File ${store.resume(book).$1 + 1}',
            ),
            onTap: () => open(book),
            trailing: IconButton(
              tooltip: 'Edit files and order',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => edit(context, book),
            ),
          ),
        ),
    ],
  );
}

class _Editor extends StatefulWidget {
  const _Editor({required this.book, required this.music, required this.store});
  final Recording? book;
  final List<LibraryMediaFile> music;
  final Audiobooks store;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final files = <LibraryMediaFile>[...?widget.book?.files];
  late final available = [...?widget.book?.files, ...widget.music]
    ..sort(naturalOrder);
  late String title = widget.book?.title ?? '';
  String query = '';
  void save() {
    final store = widget.store;
    final removed =
        widget.book?.files.where((f) => !files.contains(f)).toList() ?? [];
    store.assign(removed, null);
    if (files.isNotEmpty) {
      store.assign(
        files,
        title.trim().isEmpty ? stem(files.first.name) : title.trim(),
        id: widget.book?.id,
      );
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final matches = available
        .where(
          (f) =>
              !files.contains(f) &&
              (f.matches(query) || f.path.toLowerCase().contains(query)),
        )
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Audiobook files'),
        actions: [
          TextButton(
            onPressed: files.isEmpty && widget.book == null ? null : save,
            child: Text(
              files.isEmpty && widget.book != null ? 'Move to Music' : 'Save',
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: files.length + matches.length + 2,
          itemBuilder: (_, i) {
            if (i == 0) {
              return TextFormField(
                initialValue: title,
                decoration: const InputDecoration(labelText: 'Recording title'),
                onChanged: (v) => title = v,
              );
            }
            if (i <= files.length) {
              final index = i - 1;
              final file = files[index];
              return ListTile(
                title: Text('$i. ${file.name}'),
                subtitle: Text(
                  file.path,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Move up',
                      onPressed: index == 0
                          ? null
                          : () => setState(
                              () => files.insert(
                                index - 1,
                                files.removeAt(index),
                              ),
                            ),
                      icon: const Icon(Icons.arrow_upward),
                    ),
                    IconButton(
                      tooltip: 'Move down',
                      onPressed: i == files.length
                          ? null
                          : () => setState(
                              () => files.insert(
                                index + 1,
                                files.removeAt(index),
                              ),
                            ),
                      icon: const Icon(Icons.arrow_downward),
                    ),
                    IconButton(
                      tooltip: 'Return to Music',
                      onPressed: () => setState(() => files.removeAt(index)),
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                  ],
                ),
              );
            }
            if (i == files.length + 1) {
              return Column(
                children: [
                  if (files.isNotEmpty)
                    TextButton(
                      onPressed: () => setState(files.clear),
                      child: const Text('Return all to Music'),
                    ),
                  TextField(
                    key: const ValueKey('search'),
                    controller: search,
                    decoration: const InputDecoration(
                      labelText: 'Find files by name or folder',
                    ),
                    onChanged: (v) => setState(() => query = v.toLowerCase()),
                  ),
                  TextButton(
                    onPressed: matches.isEmpty
                        ? null
                        : () => setState(() => files.addAll(matches)),
                    child: Text('Add all matches (${matches.length})'),
                  ),
                ],
              );
            }
            final file = matches[i - files.length - 2];
            return ListTile(
              title: Text(file.name),
              subtitle: Text(
                file.path,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              leading: const Icon(Icons.add),
              onTap: () => setState(() => files.add(file)),
            );
          },
        ),
      ),
    );
  }

  final search = TextEditingController();
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }
}
