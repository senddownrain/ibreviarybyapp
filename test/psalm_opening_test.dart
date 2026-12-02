import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' show parseFragment;
import 'package:mybrev_flutter/models/psalmody_preferences.dart';
import 'package:mybrev_flutter/utils/liturgical_html.dart';
import 'package:mybrev_flutter/utils/psalm_opening.dart';

void main() {
  test('exact opening echo retains source words and both crosses', () {
    final prepared = formatPsalmHtml(
      '<p>Псальм 10</p>'
      '<p><b>Слава нашаму Пану <em>†</em> далей паём *</b> вечна.</p>'
      '<p>Наступная страфа * заўсёды.</p>',
    );
    final result = formatPsalmOpening(
      prepared,
      '<p><span>1 ант.</span> Слава нашаму Пану.</p>',
    );
    final root = parseFragment(result);
    final verses = root.querySelectorAll('.psalm-strophe');
    expect(verses, hasLength(2));
    expect(
      verses.first.text
          .trim()
          .replaceAll('\u00a0', ' ')
          .contains('† далей паём'),
      isTrue,
    );
    expect(verses.first.querySelector('.psalm-opening-flexa'), isNotNull);
    expect(verses.first.text, contains('Слава нашаму Пану'));
    expect('†'.allMatches(verses.first.text), hasLength(2));
    expect(verses.last.text, contains('Наступная страфа'));
    expect(verses.first.querySelector('b'), isNotNull);
  });

  test('partial, different or missing antiphon retains entire original', () {
    final prepared = formatPsalmHtml(
      '<p>Слава нашаму Пану † далей паём * вечна.</p>',
    );
    for (final ant in <String?>[
      'Ант. Слава нашаму',
      'Ант. Пану слава',
      '',
      null,
    ]) {
      expect(formatPsalmOpening(prepared, ant), prepared);
    }
  });

  test('exact antiphon through * retains continuation and next stanza', () {
    final prepared = formatPsalmHtml(
      '<p>Божа наш * благаслаўляем Цябе.</p>'
      '<p>Хвала Айцу * Амэн.</p>',
    );
    final result = formatPsalmOpening(prepared, 'Ант. Божа наш');
    final text = parseFragment(result).text;
    expect(text, contains('благаслаўляем Цябе'));
    expect(text, contains('Хвала Айцу'));
    expect(text, contains('Божа наш'));
    expect(text, contains('*'));
    expect(
      parseFragment(result).querySelector('.psalm-opening-flexa')?.text,
      '†',
    );
  });

  test('ordinary † and * end their current lines, with mode break enabled', () {
    final html = formatPsalmHtml('<p>Першае † другое * трэцяе.</p>');
    for (final mode in [PsalmodyMode.leftBreak, PsalmodyMode.leftBreakIndent]) {
      final result = preparePsalmChoirHtml(html, mode: mode);
      final lines = parseFragment(result).querySelectorAll('.psalm-line');
      if (mode == PsalmodyMode.leftBreakIndent) {
        expect(lines.length, 2);
        expect(lines[0].text.trim(), 'Першае † другое *');
        expect(lines[1].text.trim(), 'трэцяе.');
      } else {
        expect(lines.length, 3);
        expect(lines[0].text, contains('†'));
        expect(lines[1].text.trim(), 'другое *');
        expect(lines[2].text.trim(), 'трэцяе.');
      }
    }
  });
  test('Psalm 18 starts a new line with † in every mode', () {
    final source = formatPsalmHtml(
      '<p>Буду любіць Цябе, Пане, моц мая. <em>†</em>'
      '<br class="legacy"><em>†</em><b>Пан</b> – мая скала * Ён мой Збаўца.</p>'
      '<p>Іншы верш † адказ * апошняе.</p>',
    );
    final rendered = formatPsalmOpening(
      source,
      'Ант. Буду любіць Цябе, Пане, моц мая.',
    );
    for (final mode in PsalmodyMode.values) {
      final strophes = parseFragment(
        preparePsalmChoirHtml(rendered, mode: mode),
      ).querySelectorAll('.psalm-strophe');
      expect(strophes, hasLength(2));
      final lines = strophes.first.querySelectorAll('.psalm-line');
      String text(int index) =>
          lines[index].text.replaceAll('\u00a0', ' ').trim();
      expect(lines.first.querySelector('.psalm-opening-flexa'), isNull);
      expect(text(0), 'Буду любіць Цябе, Пане, моц мая. †');
      expect(lines[1].querySelector('.psalm-opening-flexa'), isNotNull);
      expect(lines[1].querySelector('b')?.text, 'Пан');
      expect(lines[1].classes, isNot(contains('psalm-cadence-indent')));
      expect(strophes.first.querySelector('br'), isNull);
      if (mode == PsalmodyMode.alternatingStanzas) {
        expect(lines, hasLength(2));
        expect(text(1), '† Пан – мая скала * Ён мой Збаўца.');
      } else {
        expect(lines, hasLength(3));
        expect(text(1), '† Пан – мая скала *');
        expect(text(2), 'Ён мой Збаўца.');
        expect(
          lines[2].classes.contains('psalm-cadence-indent'),
          mode == PsalmodyMode.leftBreakIndent,
        );
      }
    }
  });

  test('an asterisk and continuation share one break before the next word', () {
    final psalm = formatPsalmOpening(
      formatPsalmHtml('<p>Божа наш * працяг.</p>'),
      'Ант. Божа наш',
    );
    for (final mode in PsalmodyMode.values) {
      final lines = parseFragment(
        preparePsalmChoirHtml(psalm, mode: mode),
      ).querySelectorAll('.psalm-line');
      expect(lines, hasLength(2));
      expect(lines[0].text.trim(), 'Божа наш *');
      expect(lines[1].text.replaceAll('\u00a0', ' ').trim(), '† працяг.');
      expect(
        lines[1].classes.contains('psalm-cadence-indent'),
        mode == PsalmodyMode.leftBreakIndent,
      );
    }
  });

  test(
    'Psalm 27 keeps full opening and relocates isolated continuation cross',
    () {
      final html = formatPsalmHtml(
        '<p>Пан – маё святло і маё збаўленне, *</p>'
        '<p>каго ж мне баяцца?</p><p>†</p>'
        '<p><em>Пан</em> – ахова жыцця майго, * каго ж мне палохацца?</p>',
      );
      final result = formatPsalmOpening(
        html,
        'Пан – маё святло і маё збаўленне, * каго ж мне баяцца?',
      );
      final root = parseFragment(result);
      final strophes = root.querySelectorAll('.psalm-strophe');
      expect(strophes.first.nextElementSibling?.text, 'каго ж мне баяцца?');
      expect(
        strophes.last.text.replaceAll('\u00a0', ' '),
        startsWith('† Пан – ахова'),
      );
      expect(
        root.querySelectorAll('p').where((p) => p.text.trim() == '†'),
        isEmpty,
      );
      expect(
        formatPsalmOpening(
          result,
          'Пан – маё святло і маё збаўленне, * каго ж мне баяцца?',
        ),
        result,
      );
      expect(strophes.last.querySelector('em')?.text, 'Пан');
    },
  );

  test('opening antiphon is ended by exactly one †', () {
    final original = '<p>Ант. Божа наш.</p>';
    final changed = addOpeningAntiphonFlexa(original);
    final root = parseFragment(changed);
    expect(root.querySelector('p .psalm-antiphon-flexa')?.text, '†');
    expect(root.querySelectorAll('.psalm-antiphon-flexa'), hasLength(1));
    expect(addOpeningAntiphonFlexa(changed), changed);
  });

  test('an authored strophe-initial dagger does not break or add a sign', () {
    final prepared = formatPsalmHtml(
      '<p><em>†</em><br class="legacy">Пан * працяг.</p>',
    );
    expect(formatPsalmOpening(prepared, 'Іншая антыфона.'), prepared);
    final rendered = keepCadenceWithWord(preparePsalmChoirHtml(prepared));
    final lines = parseFragment(rendered).querySelectorAll('.psalm-line');
    expect(lines, hasLength(2));
    expect(lines.first.querySelector('br'), isNull);
    expect(lines.first.text.trim(), '†\u2060\u00a0\u2060Пан\u00a0\u2060*');
    expect(lines.last.text.trim(), 'працяг.');
  });

  // ADV-01/07/08: opening verses of Psalms 18, 81 and 147 (doc5 l.1122, 4148, 4535).
  for (final (name, antiphon, source, expected) in [
    (
      'ADV-01 02.12',
      '1 ант. Буду любіць Цябе, Пане, моц мая.',
      '<p>Буду любіць Цябе, Пане, моц мая. †<br />† Пан – мая скала i мая цвярдыня, *<br />Ён мой Збаўца.</p>',
      '† Пан – мая скала',
    ),
    (
      'ADV-07 10.12',
      '3 ант. Радасна спявайце Богу, нашай моцы.',
      '<p>Радасна спявайце Богу, нашай моцы, *<br />† усклікайце Богу Якуба.</p>',
      '† усклікайце Богу Якуба.',
    ),
    (
      'ADV-08 11.12',
      '3 ант. Хвалі, Ерузалем, Пана.',
      '<p>Хвалі, Ерузалем, Пана, *<br />† праслаўляй, Сіён, твайго Бога.</p>',
      '† праслаўляй, Сіён, твайго Бога.',
    ),
  ]) {
    test('$name: one † opens the continuation', () {
      final prepared = formatPsalmHtml(
        '$source<p>Другі верш † пасярэдзіне, *<br />канец.</p>',
      );
      final root = parseFragment(formatPsalmOpening(prepared, antiphon));
      final verses = root.querySelectorAll('.psalm-strophe');
      expect(verses, hasLength(2));
      final first = verses.first.text.replaceAll('\u00a0', ' ').trim();
      expect(first.contains(expected), isTrue, reason: first);
      final echoed = antiphon.replaceFirst(RegExp(r'^\d ант\. '), '');
      expect(first, startsWith(echoed.substring(0, echoed.length - 1)));
      expect(
        '†'.allMatches(first),
        hasLength(name.startsWith('ADV-01') ? 2 : 1),
      );
      expect(
        verses.first.querySelectorAll('.psalm-opening-flexa'),
        hasLength(1),
      );
      expect(verses.last.text, contains('Другі верш † пасярэдзіне'));
      for (final other in ['', 'Ант. Іншая антыфона.']) {
        expect(formatPsalmOpening(prepared, other), prepared);
      }
    });
  }
}
