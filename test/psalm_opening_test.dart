import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' show parseFragment;
import 'package:mybrev_flutter/models/psalmody_preferences.dart';
import 'package:mybrev_flutter/utils/liturgical_html.dart';
import 'package:mybrev_flutter/utils/psalm_opening.dart';

void main() {
  test('only an exact opening antiphon echo is hidden', () {
    final prepared = formatPsalmHtml(
      '<p>Псальм 10</p>'
      '<p><b>Слава нашаму Пану <em>†</em> далей паём *</b> вечна.</p>'
      '<p>Наступная страфа * заўсёды.</p>',
    );
    final result = omitEchoedPsalmOpening(
      prepared,
      '<p><span>1 ант.</span> Слава нашаму Пану.</p>',
    );
    final root = parseFragment(result);
    final verses = root.querySelectorAll('.psalm-strophe');
    expect(verses, hasLength(2));
    expect(verses.first.text.trim().replaceAll('\u00a0', ' ').startsWith('† далей паём'), isTrue);
    expect(verses.first.querySelector('.psalm-opening-flexa'), isNotNull);
    expect(verses.first.text, isNot(contains('Слава нашаму Пану')));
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
      expect(omitEchoedPsalmOpening(prepared, ant), prepared);
    }
  });

  test('exact antiphon through * retains continuation and next stanza', () {
    final prepared = formatPsalmHtml(
      '<p>Божа наш * благаслаўляем Цябе.</p>'
      '<p>Хвала Айцу * Амэн.</p>',
    );
    final result = omitEchoedPsalmOpening(prepared, 'Ант. Божа наш');
    final text = parseFragment(result).text;
    expect(text, contains('благаслаўляем Цябе'));
    expect(text, contains('Хвала Айцу'));
    expect(text, isNot(contains('Божа наш')));
    expect(parseFragment(result).querySelector('.psalm-opening-flexa')?.text, '†');
  });

  test('ordinary † and * end their current lines, with mode break enabled', () {
    final html = formatPsalmHtml('<p>Першае † другое * трэцяе.</p>');
    for (final mode in [
      PsalmodyMode.leftBreak,
      PsalmodyMode.leftBreakIndent,
    ]) {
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
  test('only special leading † stays with its phrase in break modes', () {
    final source = formatPsalmHtml(
      '<p>Божа наш † працяг першай страфы * канец.</p>'
      '<p>Іншы верш † адказ * апошняе.</p>',
    );
    final rendered = omitEchoedPsalmOpening(source, 'Ант. Божа наш');
    for (final mode in [
      PsalmodyMode.leftBreak,
      PsalmodyMode.leftBreakIndent,
    ]) {
      final lines = parseFragment(
        preparePsalmChoirHtml(rendered, mode: mode),
      ).querySelectorAll('.psalm-line');
      expect(lines.first.text.trim().replaceAll('\u00a0', ' ').startsWith('† працяг першай'), isTrue);
      expect(lines.first.querySelector('.psalm-opening-flexa'), isNotNull);
      expect(lines[1].text.trim(), 'канец.');
      if (mode == PsalmodyMode.leftBreakIndent) {
        expect(lines[2].text.trim(), 'Іншы верш † адказ *');
        expect(lines[3].text.trim(), 'апошняе.');
      } else {
        expect(lines[2].text.trim(), 'Іншы верш †');
        expect(lines[3].text.trim(), 'адказ *');
      }
    }
  });

  test('opening antiphon is ended by exactly one †', () {
    final original = '<p>Ант. Божа наш.</p>';
    final changed = addOpeningAntiphonFlexa(original);
    final root = parseFragment(changed);
    expect(root.querySelector('p .psalm-antiphon-flexa')?.text, '†');
    expect(root.querySelectorAll('.psalm-antiphon-flexa'), hasLength(1));
    expect(addOpeningAntiphonFlexa(changed), changed);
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
      final root = parseFragment(omitEchoedPsalmOpening(prepared, antiphon));
      final verses = root.querySelectorAll('.psalm-strophe');
      expect(verses, hasLength(2));
      final first = verses.first.text.replaceAll('\u00a0', ' ').trim();
      expect(first.startsWith(expected), isTrue, reason: first);
      expect('†'.allMatches(first), hasLength(1));
      expect(verses.last.text, contains('Другі верш † пасярэдзіне'));
      for (final other in ['', 'Ант. Іншая антыфона.']) {
        expect(omitEchoedPsalmOpening(prepared, other), prepared);
      }
    });
  }
}
