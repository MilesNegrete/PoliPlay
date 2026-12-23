import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/markdown_controller.dart';

void main() {
  testWidgets(
    'formats while typing without replacing selection or composing text',
    (tester) async {
      final controller = MarkdownController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TextField(controller: controller, maxLines: null),
          ),
        ),
      );
      final field = find.byType(TextField);
      await tester.enterText(field, '**bold');
      await tester.pump();
      final editable = tester.widget<EditableText>(find.byType(EditableText));
      TextSpan render() => controller.buildTextSpan(
        context: tester.element(field),
        style: editable.style,
        withComposing: true,
      );
      expect(
        render().children!.cast<TextSpan>().any(
          (s) => s.style?.fontWeight == FontWeight.bold,
        ),
        isFalse,
      );
      await tester.enterText(field, '**bold**');
      await tester.pump();
      expect(
        (render().children!.first as TextSpan).style!.fontWeight,
        FontWeight.bold,
      );
      const draft = TextEditingValue(
        text: '**bold** 🌊\r\n# Title\n',
        selection: TextSelection(baseOffset: 6, extentOffset: 3),
        composing: TextRange(start: 3, end: 6),
      );
      controller.value = draft;
      await tester.pump();
      final rendered = render();
      expect(rendered.toPlainText(), draft.text);
      expect(controller.value, draft);
      final runs = rendered.children!.cast<TextSpan>();
      final composed = runs.firstWhere((s) => s.text == 'old');
      expect(composed.style!.decoration, TextDecoration.underline);
      expect(composed.style!.fontWeight, FontWeight.bold);
      expect(runs.last.style!.fontSize, greaterThan(editable.style.fontSize!));
    },
  );

  testWidgets('inline styles respect code, escapes and note metadata', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final controller = MarkdownController();
    addTearDown(controller.dispose);
    controller.text =
        r'''- [x] **done** _word_ ~~old~~ [link](book:123) `**literal**`
> Quote
\*plain* snake_case_name
~~~dart
**code**
~~~
<!-- poliplay **hidden** -->
''';
    final span = controller.buildTextSpan(
      context: tester.element(find.byType(Scaffold)),
      withComposing: false,
    );
    expect(span.toPlainText(), controller.text);
    final runs = span.children!.cast<TextSpan>();
    TextStyle style(String text) =>
        runs.firstWhere((s) => s.text == text).style!;
    expect(style('**done**').fontWeight, FontWeight.bold);
    expect(style('_word_').fontStyle, FontStyle.italic);
    expect(style('~~old~~').decoration, TextDecoration.lineThrough);
    expect(style('[link](book:123)').decoration, TextDecoration.underline);
    expect(style('`**literal**`').fontFamily, 'monospace');
    expect(style('**code**\n').fontFamily, 'monospace');
    expect(
      runs
          .where((s) => s.style?.fontStyle == FontStyle.italic)
          .map((s) => s.text)
          .join(),
      '_word_> Quote\n',
    );
    expect(
      runs
          .where((s) => s.style?.fontWeight == FontWeight.bold)
          .map((s) => s.text)
          .join(),
      '- [x] **done**',
    );
  });
}
