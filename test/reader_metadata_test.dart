import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/reader_metadata.dart';

void main() {
  test('extracts title, byline and publisher details', () {
    expect(
      pageMetadata('River Ice\r\nBy\nA. Smith\nNorth Press', publisher: false),
      {'Title': 'River Ice', 'Author': 'A. Smith', 'Publisher': 'North Press'},
    );
    expect(
      pageMetadata(
        'Copyright © 2023\nPublished by North Press\nISBN-13: 978-0-306-40615-7',
        publisher: true,
      ),
      {'Year': '2023', 'Publisher': 'North Press', 'ISBN': '9780306406157'},
    );
    expect(pageMetadata('', publisher: true), isEmpty);
  });
  testWidgets('assigns selected text to the chosen field only', (tester) async {
    Map<String, String>? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => reviewMetadata(
                context,
                (v) => result = v,
                selection: ' Ada\nLovelace ',
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    for (final label in ['Open', 'Title', 'Author', 'Save']) {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }
    expect(result, {'Author': 'Ada Lovelace'});
  });
}
