import 'package:material_ui/material_ui.dart';

class IsbnLookup extends StatelessWidget {
  const IsbnLookup({super.key, required this.input, required this.apply});
  final String input;
  final ValueChanged<Map<String, String>> apply;
  @override
  Widget build(BuildContext context) =>
      const Text('ISBN lookup is unavailable. Enter book details manually.');
}
