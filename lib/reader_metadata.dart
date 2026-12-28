import 'isbn_lookup.dart';

import 'package:material_ui/material_ui.dart';

typedef SaveMetadata = void Function(Map<String, String> changes);

const bookFields = {
  'Title': 'title',
  'Author': 'author',
  'Series': 'series',
  'Publisher': 'publisher',
  'Year': 'year',
  'ISBN': 'identifier',
  'Edition': 'edition',
  'Language': 'language',
};

Map<String, String> pageMetadata(String text, {required bool publisher}) {
  final lines = text
      .split(RegExp(r'[\r\n]+'))
      .map((s) => s.trim().replaceAll(RegExp(r'\s+'), ' '))
      .where((s) => s.isNotEmpty)
      .toList();
  final values = <String, String>{};
  final label = RegExp(
    r'^(title|author|series|publisher|edition|language|year)\s*:\s*(.+)$',
    caseSensitive: false,
  );
  final plain = <String>[];
  for (final line in lines) {
    final match = label.firstMatch(line);
    if (match != null) {
      final key = bookFields.keys.firstWhere(
        (k) => k.toLowerCase() == match[1]!.toLowerCase(),
      );
      values.putIfAbsent(key, () => match[2]!.trim());
      continue;
    }
    final isbn = RegExp(
      r'\bISBN(?:-1[03])?[: ]+([0-9](?:[ -]*[0-9]){8}(?:[ -]*[0-9]){0,3}[ -]*[0-9X])\b',
      caseSensitive: false,
    ).firstMatch(line);
    if (isbn != null) {
      final code = isbn[1]!.replaceAll(RegExp('[ -]'), '');
      if (code.length == 10 || code.length == 13) {
        values.putIfAbsent('ISBN', () => code);
      }
      continue;
    }
    final year = RegExp(r'\b(?:18|19|20)\d\d\b').firstMatch(line);
    if (year != null && publisher) values.putIfAbsent('Year', () => year[0]!);
    final press = RegExp(
      r'^(?:first )?published (?:in \d{4} )?by\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(line);
    if (press != null) {
      values['Publisher'] = press[1]!;
      continue;
    }
    if (RegExp(
      r'©|copyright|all rights reserved',
      caseSensitive: false,
    ).hasMatch(line)) {
      continue;
    }
    if (RegExp(
          r'\b(press|publishing|publishers|books)\b$',
          caseSensitive: false,
        ).hasMatch(line) &&
        (publisher || plain.isNotEmpty)) {
      values.putIfAbsent('Publisher', () => line);
      continue;
    }
    if (RegExp(r'^by\s+', caseSensitive: false).hasMatch(line)) {
      values['Author'] = line.substring(3).trim();
    } else if (line.toLowerCase() != 'by' && !RegExp(r'^\d+$').hasMatch(line)) {
      plain.add(line);
    }
  }
  if (!publisher) {
    if (!values.containsKey('Title') && plain.isNotEmpty) {
      values['Title'] = plain.removeAt(0);
    }
    if (plain.isNotEmpty) values.putIfAbsent('Author', () => plain.first);
  }
  return values;
}

Future<void> reviewMetadata(
  BuildContext context,
  SaveMetadata save, {
  String? selection,
  String? pageLabel,
  Map<String, String> suggestions = const {},
}) async {
  var field = selection != null && normalizeIsbn(selection) != null
      ? 'ISBN'
      : 'Title';
  var single = selection != null;
  var revision = 0;
  final values = selection == null
      ? {for (final key in bookFields.keys) key: suggestions[key] ?? ''}
      : {'Value': selection.trim().replaceAll(RegExp(r'\s+'), ' ')};
  final result = await showDialog<Map<String, String>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, refresh) => AlertDialog(
        title: Text(pageLabel ?? 'Add metadata'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (single)
                DropdownButtonFormField<String>(
                  initialValue: field,
                  decoration: const InputDecoration(
                    labelText: 'Metadata field',
                  ),
                  items: [
                    for (final key in bookFields.keys)
                      DropdownMenuItem(value: key, child: Text(key)),
                  ],
                  onChanged: (v) => refresh(() => field = v!),
                )
              else
                Text(
                  revision == 0 && suggestions.isEmpty
                      ? 'No metadata found. Enter values manually.'
                      : 'Review the suggestions. Leave a field blank to keep its current value.',
                ),
              for (final key in values.keys)
                TextFormField(
                  key: ValueKey((revision, key)),
                  initialValue: values[key],
                  decoration: InputDecoration(labelText: key),
                  onChanged: (v) => refresh(() => values[key] = v.trim()),
                ),
              if (!single || field == 'ISBN')
                IsbnLookup(
                  input: values[single ? 'Value' : 'ISBN']!,
                  apply: (data) => refresh(() {
                    if (single) {
                      values.clear();
                      for (final key in bookFields.keys) {
                        values[key] = '';
                      }
                      single = false;
                    }
                    values.addAll(data);
                    revision++;
                  }),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: values.values.every((v) => v.isEmpty)
                ? null
                : () => Navigator.pop(context, <String, String>{
                    for (final e in values.entries)
                      if (e.value.isNotEmpty) single ? field : e.key: e.value,
                  }),
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
  if (result != null && context.mounted) save(result);
}
