import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/isbn_lookup.dart';

void main() {
  test('validates ISBNs before lookup', () {
    expect(normalizeIsbn('ISBN-13: 978-0-306-40615-7'), '9780306406157');
    expect(normalizeIsbn('urn:isbn:0-8044-2957-x'), '080442957X');
    expect(normalizeIsbn('9780306406158'), isNull);
    expect(normalizeIsbn('0306406153'), isNull);
    expect(normalizeIsbn('1234567890128'), isNull);
  });
  test('reads only the requested edition and available fields', () {
    expect(openLibraryFields('0306406152', {}), isEmpty);
    expect(
      openLibraryFields('0306406152', {
        'ISBN:0306406152': {
          'title': 'Example',
          'authors': [
            {'name': 'A'},
            {'name': 'B'},
          ],
          'publish_date': 'May 1980',
          'publishers': [
            {'name': 'Press'},
          ],
        },
      }),
      {
        'Title': 'Example',
        'Author': 'A, B',
        'Publisher': 'Press',
        'Year': '1980',
        'ISBN': '0306406152',
      },
    );
  });
  testWidgets('lookup is explicit and unchecked fields are excluded', (
    tester,
  ) async {
    Map<String, String>? applied;
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: IsbnLookup(
            input: '0-306-40615-2',
            lookup: (isbn) async {
              calls++;
              return {'Title': 'Example', 'ISBN': isbn};
            },
            apply: (changes) => applied = changes,
          ),
        ),
      ),
    );
    expect(calls, 0);
    for (final label in ['Look up ISBN on Open Library', 'Title', 'Apply']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(calls, 1);
    expect(applied, {'ISBN': '0306406152'});
  });
}
