import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mybrev_flutter/hyphenation/hyphenation_service.dart';
import 'package:mybrev_flutter/hyphenation/justified_hyphen_text.dart';
import 'package:mybrev_flutter/widgets/feast_comment_text.dart';

const _text =
    'Нарадзілася ў Тагасце (Афрыка) каля 331 г. у хрысціянскай сям’і.\n'
    'У маладым узросце выйшла замуж за язычніка Патрыцыя.';

Widget _app({required bool expanded}) => MaterialApp(
  home: Scaffold(
    body: SizedBox(
      width: 360,
      child: FeastCommentText(
        text: _text,
        expanded: expanded,
        selected: TextAlign.justify,
        style: const TextStyle(fontSize: 16, height: 1.45),
      ),
    ),
  ),
);

void main() {
  testWidgets('the preview is never justified without hyphens', (tester) async {
    await tester.pumpWidget(_app(expanded: false));
    final preview = tester.widget<Text>(find.text(_text));
    expect(preview.textAlign, TextAlign.left);
    expect(preview.maxLines, 3);
  });

  testWidgets('the opened text is hyphenated paragraph by paragraph', (
    tester,
  ) async {
    await tester.runAsync(BelarusianHyphenation.ensureLoaded);
    await tester.pumpWidget(_app(expanded: true));
    await tester.pumpAndSettle();
    final blocks = tester.widgetList<HyphenatedJustifiedText>(
      find.byType(HyphenatedJustifiedText),
    );
    expect(blocks.length, 2);
    expect(blocks.map((block) => block.text.toPlainText()).join('\n'), _text);
    expect(tester.takeException(), isNull);
  });
}
