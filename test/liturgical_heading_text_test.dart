import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mybrev_flutter/widgets/liturgical_date_navigation_row.dart';
import 'package:mybrev_flutter/widgets/liturgical_heading_text.dart';
import 'package:mybrev_flutter/widgets/wrapping_title.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('be');
    // Ahem assigns the same square width to every letter. Use bundled
    // Belarusian glyph metrics for the date's word-boundary assertion.
    await (FontLoader(
          'DateTest',
        )..addFont(rootBundle.load('assets/google_fonts/Literata-Regular.ttf')))
        .load();
  });

  testWidgets(
    'celebration heading keeps words intact inside an intrinsic band row',
    (tester) async {
      tester.view.physicalSize = const Size(320, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(320, 844),
              textScaler: TextScaler.linear(2),
            ),
            child: Scaffold(
              body: Padding(
                padding: EdgeInsets.all(20),
                child: IntrinsicHeight(
                  child: Row(
                    children: [
                      SizedBox(width: 16),
                      Expanded(
                        child: LiturgicalHeadingText(
                          'XXVII звычайны тыдзень',
                          maxWidth: 264,
                          style: TextStyle(fontSize: 29),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final paragraph = tester.renderObject<RenderParagraph>(
        find.text('XXVII звычайны тыдзень'),
      );
      expect(
        paragraph.getBoxesForSelection(
          const TextSelection(baseOffset: 6, extentOffset: 14),
        ),
        hasLength(1),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a category title keeps whole words at 200 percent', (
    tester,
  ) async {
    const title = 'Штодзённыя малітвы з доўгай назвай катэгорыі';
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: WrappingTitle(
                title,
                style: TextStyle(
                  fontFamily: 'DateTest',
                  fontSize: 32,
                  fontWeight: FontWeight.w700,
                ),
                compactFontSize: 20,
              ),
            ),
          ),
        ),
      ),
    );
    final paragraph = tester.renderObject<RenderParagraph>(find.text(title));
    expect(paragraph.textScaler.scale(20), 40);
    var offset = 0;
    for (final word in title.split(' ')) {
      expect(
        paragraph.getBoxesForSelection(
          TextSelection(baseOffset: offset, extentOffset: offset + word.length),
        ),
        hasLength(1),
        reason: word,
      );
      offset += word.length + 1;
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('320 dp at 200 percent keeps whole Belarusian heading words', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var opens = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: 'DateTest'),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 844),
            textScaler: TextScaler.linear(2),
          ),
          child: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const LiturgicalHeadingText(
                    'Літургічны дзень',
                    style: TextStyle(fontSize: 33),
                  ),
                  LiturgicalDateNavigationRow(
                    date: DateTime(2026, 10, 13),
                    keyPrefix: 'date',
                    onDateTap: () => opens++,
                    onPrevious: () {},
                    onNext: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final title = find.text('Літургічны дзень');
    final paragraph = tester.renderObject<RenderParagraph>(title);
    expect(
      paragraph.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: 10),
      ),
      hasLength(1),
    );
    expect(tester.widget<Text>(title).style!.fontSize, 33);
    final dateText = find.byWidgetPredicate(
      (widget) =>
          widget is Text && (widget.data?.contains('кастрычніка') ?? false),
    );
    final text = tester.widget<Text>(dateText).data!;
    final start = text.indexOf('кастрычніка');
    final dateParagraph = tester.renderObject<RenderParagraph>(dateText);
    expect(dateParagraph.textScaler.scale(17), 34);
    expect(
      dateParagraph.getBoxesForSelection(
        TextSelection(
          baseOffset: start,
          extentOffset: start + 'кастрычніка'.length,
        ),
      ),
      hasLength(1),
    );
    // The full date, including the year, is now a single calendar action.
    expect(find.textContaining('2026'), findsWidgets);
    await tester.tap(find.byKey(const Key('date-date-action')));
    expect(opens, 1);
    expect(tester.takeException(), isNull);
  });
}
