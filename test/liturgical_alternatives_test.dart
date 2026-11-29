import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' show parseFragment;
import 'package:mybrev_flutter/ordo/season.dart';
import 'package:mybrev_flutter/utils/liturgical_alternatives.dart';
import 'package:mybrev_flutter/utils/liturgical_blocks.dart';
import 'package:mybrev_flutter/utils/liturgical_html.dart';

void main() {
  test('Gospel antiphon uses the printed year, not source order', () {
    const html =
        '<p>Ант. да песні Марыі<br>Год С: Тэкст трэці.'
        '<br>Год А: Тэкст першы.<br>Год В: Тэкст другі.</p>';
    expect(gospelCycleIndex(html, 'A'), 1);
    expect(gospelCycleIndex(html, 'B'), 2);
    expect(gospelCycleIndex(html, 'C'), 0);
    expect(gospelCycleIndex('<p>Адзіная антыфона.</p>', 'B'), 0);
    const dates = {
      '2025-11-30': 'A',
      '2026-11-28': 'A',
      '2026-11-29': 'B',
      '2027-11-28': 'C',
      '2028-12-03': 'A',
      '2029-12-02': 'B',
      '2030-12-01': 'C',
      '2031-11-30': 'A',
      '2032-11-28': 'B',
    };
    for (final entry in dates.entries) {
      final cycle = computeSeason(entry.key).readingCycle.sunday;
      expect(cycle, entry.value);
      expect(gospelCycleIndex(html, cycle), {'A': 1, 'B': 2, 'C': 0}[cycle]);
    }
  });

  test('only a standalone final Pater Noster is omitted', () {
    const petition = '<p>Ойча, Ты пажадаў, каб мы служылі Табе.</p>';
    expect(omitTrailingPaterNoster('$petition<p>Ойча наш.</p>'), petition);
    expect(omitTrailingPaterNoster(petition), petition);
    const interior = '<p>Ойча наш.</p>$petition';
    expect(omitTrailingPaterNoster(interior), interior);
    const subsequent = '<p>Ойча наш.</p>Іншы тэкст.';
    expect(omitTrailingPaterNoster(subsequent), subsequent);
    const full = '<p>Ойча наш, каторы ёсць у небе.</p>';
    expect(omitTrailingPaterNoster(full), full);
    expect(
      omitTrailingPaterNoster(
        '<div>$petition<p><b>Ойча</b>&nbsp;<em>наш</em> .<br></p></div>',
      ),
      '<div>$petition</div>',
    );
    expect(
      omitTrailingPaterNoster('<p><em>Просьба.<br>Ойча наш.</em></p>'),
      '<p><em>Просьба.</em></p>',
    );
    expect(omitTrailingPaterNoster('Просьба.\nОйча наш.'), 'Просьба.');
    expect(
      omitTrailingPaterNoster('<p>Ойча наш.</p><hr>'),
      '<p>Ойча наш.</p><hr>',
    );
  });

  test('red Gospel antiphon prayer is not a rubric', () {
    const html =
        '<p style="color: #ff0000">'
        '<span style="color:red">Ант. да песні Захарыі:</span> '
        '<span style="color: #ff0000">Калі б гаспадар дому ведаў.</span> '
        '<span style="color:red">*</span></p>';
    final out = parseFragment(normalizeAntiphonColor(html));
    expect(out.querySelector('p')!.attributes['style'], '');
    final spans = out.querySelectorAll('span');
    expect(spans[0].attributes['style'], 'color:red');
    expect(spans[1].attributes['style'], '');
    expect(spans[2].attributes['style'], 'color:red');
    expect(out.text, parseFragment(html).text);
  });

  group('getLiturgicalAlternatives', () {
    test('a hymn stanza «Для …» ending a later line with a colon is verse', () {
      final stanza =
          '<p>Для адданых слугаў Божых<br>Хай гучыць хвала й падзяка:<br>Трэці радок</p>';
      final options = getLiturgicalAlternatives(
        '<p>Пра аднаго святога:<br>Першы радок</p>'
        '<p>Пра некалькіх святых:<br>Другі радок</p>$stanza',
        kind: 'hymn',
      );
      expect(options, hasLength(2));
      expect(options.last.html, contains('Для адданых слугаў Божых'));

      final headings = getLiturgicalAlternatives(
        '<p>Пра адну панну:<br>Першы радок</p>'
        '<p>Для адданых слугаў:<br>Трэці радок</p>',
        kind: 'hymn',
      );
      expect(headings, hasLength(2));
    });

    test('office category is a whole heading line, never quoted prose', () {
      for (final prose in [
        'Пра гэта сведчыць нам і Дух Святы, бо сказана: «Вось запавет».',
        'Пра гэты келіх казалі мучанікі: «Келіх збаўлення ўзніму».',
        'Пра такія ганенні кажа Апостал: «Усе пераследаваныя будуць».',
      ]) {
        final options = getLiturgicalAlternatives(
          '<p>Казанне св. Аўгустына</p><p>$prose</p><p>Заканчэнне і рэспансорый.</p>',
          kind: 'office-reading',
        );
        expect(options, hasLength(1));
        expect(options.single.title, 'Казанне св. Аўгустына');
        expect(options.single.html, contains(prose));
      }
      for (final boundary in [
        '<p><span style="color:red">Пра прэзбітэра:</span></p>',
        '<p>Пра прэзбітэра:<br>Кніга Рут 1, 1-5</p>',
      ]) {
        final options = getLiturgicalAlternatives(
          '<p>Кніга Зыходу 1, 1-5</p><p>Тэкст адзін.</p>$boundary<p>Тэкст два.</p>',
          kind: 'office-reading',
        );
        expect(options, hasLength(2), reason: boundary);
        expect(options.last.html, contains('Тэкст два.'));
      }
    });

    test('splits legacy hr-delimited alternatives and derives titles', () {
      final options = getLiturgicalAlternatives(
        '<p><span style="color:red">Пра біскупа:</span></p>'
        '<p>Першая малітва.</p><hr>'
        '<p><span style="color:red">Або:</span></p>'
        '<p>Другая малітва.</p>',
        kind: 'prayer',
      );

      expect(options, hasLength(2));
      expect(options.first.title, 'Пра біскупа');
      expect(options.last.title, 'Варыянт 2');
      expect(options.first.html, contains('Першая малітва'));
      expect(options.last.html, contains('Другая малітва'));
    });

    test('combines shared content, structured option and suffix', () {
      final options = getLiturgicalAlternatives(
        '<p>Агульны пачатак.</p>'
        '<div data-alternative-title="Першы"><p>Тэкст 1.</p></div>'
        '<div data-alternative-title="Другі"><p>Тэкст 2.</p></div>'
        '<div data-alternative-suffix><p>Амэн.</p></div>',
      );

      expect(options, hasLength(2));
      expect(options.map((option) => option.title), ['Першы', 'Другі']);
      expect(options.first.html, contains('Агульны пачатак'));
      expect(options.first.html, contains('Тэкст 1'));
      expect(options.first.html, contains('Амэн'));
      expect(options.last.html, isNot(contains('Тэкст 1')));
    });

    test('08.11.2026 XXXII Sunday repairs broken Gospel antiphon spans', () {
      // Sanitized excerpt from shipped days/ordinary-w32-d1.laudesAntBen.
      // The bad <span"> tags previously hid the text after the Year A label.
      const html =
          '<p><span style="color: #ff0000;">Ант. да песні Захарыі</span></p>'
          '<p><span style="color: #ff0000;">Год А:</span>'
          '<span"> Сярод ночы ўзняўся крык: </span>'
          '<span style="color: #ff0000;">*</span>'
          '<span"> Вось жаніх! Выходзьце яму насустрач.</span></p>'
          '<p><span style="color: #ff0000;">Год В:</span>'
          '<span"> Сапраўды кажу вам, </span></p>'
          '<p><span style="color: #ff0000;">Год С:</span>'
          '<span"> Майсей засведчыў, </span></p>';
      final options = getLiturgicalAlternatives(html, kind: 'gospel-antiphon');

      expect(options, hasLength(3));
      expect(options.map((option) => option.title), [
        'Год А',
        'Год В',
        'Год С',
      ]);
      expect(options.first.html, isNot(contains('<span">')));
      expect(options.first.html, contains('Сярод ночы ўзняўся крык'));
      expect(options.first.html, contains('Выходзьце яму насустрач'));
      expect(options.first.html, isNot(contains('Сапраўды кажу вам')));
      expect(options[1].html, contains('Сапраўды кажу вам'));
      expect(options[2].html, contains('Майсей засведчыў'));
    });

    test('recognizes gospel-antiphon cycles', () {
      final options = getLiturgicalAlternatives(
        '<p>Год A: Антыфона A.<br>Год B: Антыфона B.<br>'
        'Год C: Антыфона C.</p>',
        kind: 'gospel-antiphon',
      );

      expect(options, hasLength(3));
      expect(options.map((option) => option.title), [
        'Год A',
        'Год B',
        'Год C',
      ]);
      expect(options.first.html, contains('Антыфона A.'));
      expect(options.first.html, isNot(contains('Год A:')));
    });

    test('keeps antiphon text outside a paragraph after a cycle marker', () {
      final options = getLiturgicalAlternatives(
        '<p><span style="color:red">Год А:</span></p>'
        'Антыфона нядзелі.'
        '<p><span style="color:red">Год В:</span></p>'
        'Другая антыфона.',
        kind: 'gospel-antiphon',
      );

      expect(options, hasLength(2));
      expect(options.first.html, contains('Антыфона нядзелі.'));
      expect(options.last.html, contains('Другая антыфона.'));
      expect(options.first.html, isNot(contains('Год А:')));
    });

    test('keeps Psalm 26:7-14 whole when verse 8 begins with “Пра ...:”', () {
      final psalm = [
        '<p>II (7-14)</p>',
        '<p>Пачуй, Пане, мой голас, калі я клічу, * змілуйся нада мною і адкажы мне.</p>',
        '<p>Пра Цябе кажа маё сэрца: † «Шукай Ягонага аблічча!» * Буду шукаць Твайго аблічча, Пане.</p>',
        '<p>Не хавай ад мяне свайго твару.</p>',
      ].join();
      final options = getLiturgicalAlternatives(psalm, kind: 'psalm');

      expect(options, hasLength(1));
      expect(hasLiturgicalAlternatives(psalm, kind: 'psalm'), isFalse);
      expect(options.single.html, contains('Пачуй, Пане, мой голас'));
      expect(options.single.html, contains('Пра Цябе кажа маё сэрца:'));
      expect(options.single.html, contains('Не хавай ад мяне'));
    });

    test('still permits explicit hr-delimited psalm alternatives', () {
      final options = getLiturgicalAlternatives(
        '<p>Псальм 1.</p><hr><p>Або:</p><p>Іншы псальм.</p>',
        kind: 'psalm',
      );
      expect(options, hasLength(2));
    });

    test('does not split narrative “У тыя дні” as a category', () {
      final options = getLiturgicalAlternatives(
        '<p>У тыя дні: Езус сказаў вучням.</p><p>Працяг чытання.</p>',
        kind: 'reading',
      );

      expect(options, hasLength(1));
    });
  });

  test('formatIntercessions adds semantic prayer classes', () {
    final html = formatIntercessions(
      '<p>Будзем маліцца:</p>'
      '<p><em>Пане, выслухай нас.</em></p>'
      '<p>За Касцёл,</p><p>– Пане, выслухай нас.</p>',
    );

    expect(html, contains('intercessions__intro'));
    expect(html, contains('intercessions__refrain'));
    expect(html, contains('intercessions__petition'));
    expect(html, contains('intercessions__response'));
    expect(html, contains('intercessions__marker'));
    expect(html.replaceAll(RegExp(r'<[^>]+>'), ''), contains('– Пане'));
  });
}
