import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart';
import 'package:mybrev_flutter/models/psalmody_preferences.dart';
import 'package:mybrev_flutter/utils/liturgical_html.dart';

void main() {
  for (final mode in PsalmodyMode.values) {
    test(
      '${mode.name}: invitatory ignores an active choir and keeps cadence',
      () {
        final formatted = formatPsalmHtml(
          '<p>First *<br>half</p><p>Second † third *</p>',
        );
        final psalm = preparePsalmChoirHtml(
          formatted,
          mode: mode,
          selectedChoir: 2,
        );
        final invitatory = preparePsalmChoirHtml(
          formatted,
          block: PsalmodyBlock.invitatoryPsalm,
          mode: mode,
          selectedChoir: 2,
        );
        expect(invitatory, isNot(contains('psalm-choir:')));
        final expected = parseFragment(psalm);
        final actual = parseFragment(invitatory);
        for (final selector in [
          '.psalm-strophe',
          '.psalm-line',
          '.psalm-marker',
        ]) {
          final before = expected.querySelectorAll(selector);
          final after = actual.querySelectorAll(selector);
          expect(
            after.map((node) => node.className),
            before.map((node) => node.className),
          );
          expect(
            after.map((node) => node.text.replaceAll(RegExp(r'\s+'), '')),
            before.map((node) => node.text.replaceAll(RegExp(r'\s+'), '')),
          );
        }
      },
    );

    test('${mode.name}: whole hymn strophes keep verse lines and gaps', () {
      const source =
          '<p>A first<br>A second</p><p class="liturgical-rubric">Direction</p>'
          '<div><em>B first<br>B second<br> <br>C first<br>C second</em></div>';
      final rendered = parseFragment(
        preparePsalmChoirHtml(source, block: PsalmodyBlock.hymn, mode: mode),
      );
      final strophes = rendered.querySelectorAll('a');
      expect(strophes.map((strophe) => strophe.attributes['href']), [
        'psalm-choir:1',
        'psalm-choir:2',
        'psalm-choir:1',
      ]);
      expect(strophes.map((strophe) => strophe.querySelectorAll('br').length), [
        1,
        1,
        1,
      ]);
      expect(strophes[1].querySelector('em'), isNotNull);
      expect(
        strophes[1].classes.contains('psalm-choir-muted'),
        mode == PsalmodyMode.alternatingStanzas,
      );
      expect(rendered.querySelectorAll('br'), hasLength(5));
      expect(
        rendered.querySelector('.psalm-line, .psalm-strophe-even'),
        isNull,
      );
      expect(
        rendered.querySelector('.liturgical-rubric')!.innerHtml,
        'Direction',
      );
    });

    test(
      '${mode.name}: opening has four units and keeps cantillation marks attached',
      () {
        final rendered = parseFragment(
          keepCadenceWithWord(
            preparePsalmChoirHtml(
              formatLiturgicalHtml(
                '<p><span class="office-speaker">К.</span> Opening.</p>'
                '<p><span class="office-speaker">Н.</span> Response.</p>'
                '<p>First <em>word,</em> * half.</p>'
                '<p>Second word, *<br> half. Амэн.<br>Аллелюя.</p>',
              ),
              block: PsalmodyBlock.opening,
              mode: mode,
            ),
          ),
        );
        final strophes = rendered.querySelectorAll('p');
        expect(strophes, hasLength(4));
        for (var i = 0; i < strophes.length; i++) {
          final links = strophes[i].querySelectorAll('a');
          expect(links, isNotEmpty);
          expect(links.map((link) => link.attributes['href']).toSet(), {
            'psalm-choir:${i % 2 + 1}',
          });
          expect(
            links.every((link) => link.classes.contains('psalm-choir-muted')),
            mode == PsalmodyMode.alternatingStanzas && i.isOdd,
          );
        }
        expect(
          rendered.querySelectorAll('a .office-speaker, a .psalm-marker'),
          isEmpty,
        );
        expect(
          rendered.querySelectorAll('.office-speaker, .psalm-marker'),
          hasLength(4),
        );
        expect(strophes[2].text, contains('word,\u00a0\u2060*'));
        expect(strophes[3].text, contains('word,\u00a0\u2060*'));
        expect(strophes[3].text, contains('Амэн.Аллелюя.'));
        expect(strophes[3].querySelectorAll('br'), hasLength(1));
        expect(
          rendered.querySelectorAll('.psalm-cadence-indent'),
          hasLength(mode == PsalmodyMode.leftBreakIndent ? 2 : 0),
        );
      },
    );
  }

  test('semantic choir overrides visual parity class', () {
    const source =
        '<p class="psalm-strophe psalm-strophe-even" data-psalm-choir="1">A * B</p>';
    for (final mode in PsalmodyMode.values) {
      final root = parseFragment(
        preparePsalmChoirHtml(
          markLiturgicalCadenceSigns(source),
          mode: mode,
          selectedChoir: 1,
        ),
      );
      expect(
        root
            .querySelectorAll('a')
            .every(
              (a) =>
                  a.attributes['href'] == 'psalm-choir:1' &&
                  a.classes.contains('psalm-choir-muted'),
            ),
        isTrue,
      );
    }
  });
  for (final name in [
    'Ютрань',
    'Нешпары',
    'Гадзіна чытанняў',
    'Камплета',
    'Benedictus',
    'Magnificat',
    'Nunc dimittis',
  ]) {
    for (final mode in PsalmodyMode.values) {
      test(
        '$name ${mode.name}: one continuous strophe or non-nested continuations',
        () {
          // Already structured content: several verses and a nested source br
          // belong to ONE strophe; the second strophe is semantic choir 2.
          final source =
              '<h3>$name</h3><p class="ora-ant">Ант. Тэкст<br>антыфоны</p>'
              '<p class="psalm-strophe" data-psalm-choir="1">'
              '1. <b>Пачатак <em>†</em> працяг<br>верша *</b> '
              '<i>канец</i><br>2. <strong>Яшчэ † словы *</strong> завяршэнне.</p>'
              '<p class="psalm-strophe psalm-strophe-even" data-psalm-choir="2">'
              '3. Доўгая страфа * ${List.filled(30, 'слова').join(' ')} † Амэн.</p>'
              '<p class="liturgical-rubric">Рубрыка<br>без зменаў.</p>';
          final marked = markLiturgicalCadenceSigns(source);
          final output = preparePsalmChoirHtml(
            marked,
            mode: mode,
            selectedChoir: 2,
          );
          final root = parseFragment(output);
          final strophes = root.querySelectorAll('.psalm-strophe');
          expect(strophes, hasLength(2));
          final before = parseFragment(marked);
          String words(String html) => parseFragment(
            html.replaceAll(RegExp(r'<br\s*/?>'), ' '),
          ).text!.replaceAll(RegExp(r'\s+'), ' ').trim();
          expect(words(output), words(marked));
          expect(
            root.querySelector('.ora-ant')!.outerHtml,
            before.querySelector('.ora-ant')!.outerHtml,
          );
          expect(
            root.querySelector('.liturgical-rubric')!.outerHtml,
            before.querySelector('.liturgical-rubric')!.outerHtml,
          );
          expect(strophes.first.querySelector('b em'), isNotNull);
          expect(strophes.first.querySelector('i')!.text, 'канец');
          expect(root.querySelectorAll('.psalm-choir-muted'), isNotEmpty);
          expect(
            root
                .querySelectorAll('.psalm-choir-muted')
                .every((a) => a.attributes['href'] == 'psalm-choir:2'),
            isTrue,
          );
          for (final strophe in strophes) {
            if (mode == PsalmodyMode.alternatingStanzas) {
              expect(strophe.querySelector('br'), isNull);
              expect(strophe.querySelector('.psalm-line'), isNull);
              expect(strophe.querySelector('.psalm-continuation'), isNull);
            } else {
              expect(strophe.querySelectorAll('.psalm-line'), isNotEmpty);
              expect(
                strophe.querySelector(
                  '.psalm-continuation .psalm-continuation',
                ),
                isNull,
              );
            }
          }
          expect(root.querySelectorAll('.psalm-marker'), hasLength(6));
        },
      );
    }
  }
}
