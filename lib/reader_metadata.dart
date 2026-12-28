import 'package:material_ui/material_ui.dart';

typedef SaveMetadata = void Function(Map<String, String>);
const bookFields = {
  'Publisher': 'publisher',
  'ISBN': 'identifier',
  'Language': 'language',
  'Edition': 'edition',
  'Series': 'series',
  'Series number': 'seriesIndex',
  'Date': 'date',
};

Map<String, String> pageMetadata(String text, {required bool publisher}) {
  final lines = text
      .split('\n')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty);
  if (lines.isEmpty) return {};
  return {publisher ? 'Publisher' : 'Title': lines.first};
}

Future<void> reviewMetadata(
  BuildContext context,
  SaveMetadata save, {
  String? selection,
  String? pageLabel,
  Map<String, String>? suggestions,
}) async {
  var field = suggestions?.keys.firstOrNull ?? 'Title';
  var value = selection ?? suggestions?[field] ?? '';
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(pageLabel ?? 'Review metadata'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: field,
            items: [
              for (final key in ['Title', 'Author', ...bookFields.keys])
                DropdownMenuItem(value: key, child: Text(key)),
            ],
            onChanged: (v) => field = v ?? field,
          ),
          TextFormField(
            initialValue: value,
            maxLines: 3,
            onChanged: (v) => value = v,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Save'),
        ),
      ],
    ),
  );
  if (result == true && value.trim().isNotEmpty) save({field: value.trim()});
}
