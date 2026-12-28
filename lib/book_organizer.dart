import 'package:material_ui/material_ui.dart';

import 'epub_scanner.dart';

class BookOrganizer extends StatelessWidget {
  const BookOrganizer({
    super.key,
    required this.root,
    required this.books,
    required this.record,
  });
  final String root;
  final List<EpubBook> books;
  final Future<void> Function(Map<String, String>) record;
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Organize books'),
    scrollable: true,
    content: Text(
      '${books.length} books in $root\n\nFile moves are unavailable in this temporary build.',
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  );
}
