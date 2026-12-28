import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

String? normalizeIsbn(String input) {
  final code = input
      .trim()
      .toUpperCase()
      .replaceFirst(RegExp(r'^(?:URN:)?ISBN(?:-1[03])?[:\s]*'), '')
      .replaceAll(RegExp(r'[\s‐‑–-]'), '');
  final short = RegExp(r'^\d{9}[\dX]$').hasMatch(code);
  if (!short && !RegExp(r'^97[89]\d{10}$').hasMatch(code)) return null;
  var sum = 0;
  for (var i = 0; i < code.length; i++) {
    final digit = code[i] == 'X' ? 10 : int.parse(code[i]);
    sum +=
        digit *
        (short
            ? 10 - i
            : i.isEven
            ? 1
            : 3);
  }
  return sum % (short ? 11 : 10) == 0 ? code : null;
}

Map<String, String> openLibraryFields(
  String isbn,
  Map<String, dynamic> response,
) {
  final book = response['ISBN:$isbn'];
  if (book is! Map) return {};
  String names(String key) => (book[key] as List? ?? [])
      .whereType<Map>()
      .map((v) => v['name'])
      .whereType<String>()
      .map((v) => v.trim())
      .where((v) => v.isNotEmpty)
      .join(', ');
  final result = {
    'Title': (book['title'] as String? ?? '').trim(),
    'Author': names('authors'),
    'Publisher': names('publishers'),
    'Year':
        RegExp(r'\b\d{4}\b')
            .firstMatch(book['publish_date'] as String? ?? '')?[0] ??
        '',
  }..removeWhere((_, v) => v.isEmpty);
  if (result.isNotEmpty) result['ISBN'] = isbn;
  return result;
}

Future<Map<String, String>> _fetch(String isbn) async {
  final client = HttpClient()..userAgent = 'PoliPlay (ISBN metadata lookup)';
  try {
    Future<Map<String, String>> request() async {
      final req = await client.getUrl(
        Uri.https('openlibrary.org', '/api/books', {
          'bibkeys': 'ISBN:$isbn',
          'format': 'json',
          'jscmd': 'data',
        }),
      );
      final res = await req.close();
      if (res.statusCode != 200) throw const HttpException('Lookup failed');
      return openLibraryFields(
        isbn,
        jsonDecode(await utf8.decoder.bind(res).join()) as Map<String, dynamic>,
      );
    }

    return await request().timeout(const Duration(seconds: 12));
  } finally {
    client.close(force: true);
  }
}

class IsbnLookup extends StatelessWidget {
  const IsbnLookup({
    super.key,
    required this.input,
    required this.apply,
    this.lookup = _fetch,
  });
  final String input;
  final ValueChanged<Map<String, String>> apply;
  final Future<Map<String, String>> Function(String) lookup;
  @override
  Widget build(BuildContext context) => TextButton.icon(
    icon: const Icon(Icons.search),
    label: const Text('Look up ISBN on Open Library'),
    onPressed: () async {
      final isbn = normalizeIsbn(input);
      final future = isbn == null ? null : lookup(isbn);
      final skipped = <String>{};
      final result = await showDialog<Map<String, String>>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, refresh) => FutureBuilder<Map<String, String>>(
            future: future,
            builder: (context, snapshot) {
              final fields = snapshot.data ?? {};
              return AlertDialog(
                title: const Text('ISBN lookup'),
                content: SingleChildScrollView(
                  child: isbn == null
                      ? const Text('Enter one valid ISBN-10 or ISBN-13.')
                      : snapshot.hasError
                      ? const Text(
                          'Could not reach Open Library. Check your connection and try again.',
                        )
                      : !snapshot.hasData
                      ? const LinearProgressIndicator()
                      : fields.isEmpty
                      ? Text('No metadata found for $isbn on Open Library.')
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              'Choose which fields to replace with Open Library data.',
                            ),
                            for (final e in fields.entries)
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(e.key),
                                subtitle: Text(e.value),
                                value: !skipped.contains(e.key),
                                onChanged: (checked) => refresh(() {
                                  if (checked == true) {
                                    skipped.remove(e.key);
                                  } else {
                                    skipped.add(e.key);
                                  }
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
                  if (fields.isNotEmpty)
                    FilledButton(
                      onPressed: skipped.length == fields.length
                          ? null
                          : () => Navigator.pop(context, <String, String>{
                              for (final e in fields.entries)
                                if (!skipped.contains(e.key)) e.key: e.value,
                            }),
                      child: const Text('Apply'),
                    ),
                ],
              );
            },
          ),
        ),
      );
      if (context.mounted && result != null) apply(result);
    },
  );
}
