import 'package:flutter_test/flutter_test.dart';
import 'package:mybrev_flutter/utils/prayer_markdown.dart';
import 'package:mybrev_flutter/utils/prayer_legacy_html.dart';
import 'package:mybrev_flutter/utils/prayer_link.dart';
import 'package:mybrev_flutter/models/prayer.dart';
import 'package:html/parser.dart' show parseFragment;

void main() {
  test('joined legacy prayer turns render once on separate lines', () {
    final root = parseFragment(
      prayerMarkdownToHtml(
        '*С. Кланяемся Табе, Пане Езу Хрыстэ!**Усе: Бо праз Крыж і Муку сваю свет адкупіў Ты!*'
        '\n\n**Стацыя I. Езус асуджаны на смерць**',
      ),
    );
    expect(root.querySelectorAll('.prayer-speaker').map((e) => e.text), [
      'С.',
      'Усе:',
    ]);
    expect(root.querySelectorAll('em'), hasLength(2));
    expect(root.querySelector('p br'), isNotNull);
    expect(root.querySelector('h2')!.text, 'Стацыя I. Езус асуджаны на смерць');
  });

  test('blessing crosses retain their glyph, emphasis and line', () {
    const source =
        'Ойча, спашлі сваё благаслаўленне, *✠* каб ён вызнаваў веру.\n\n'
        'Благаславі ✠ гэтыя аплаткі.\n\n'
        'У імя Айца і Сына, ✠ і Духа Святога.\n\n'
        'Просім за слугу Твайго N. (імя). Благаславі ✠ яго.\n\n'
        'Бог Айцец, і Сын, ✠ і Дух Святы.\n\n'
        'Прымаюць гэты шкаплер ✠ у гонар Найсвяцейшай Марыі.\n\n'
        'З дапамогаю гэтага малітоўніка ✠ будзе ўзносіць малітвы.\n\n'
        '✠ Чытанне святога Евангелля. Сімвалы ✠ ✝ † +. '
        '`Благаславі ✠ гэтыя` і [благаславі ✠](/prayers).';
    final doc = parseFragment(prayerMarkdownToHtml(source));
    final marks = doc.querySelectorAll('.prayer-blessing-cross');
    expect(marks.map((mark) => mark.text), List.filled(7, '✠'));
    expect(marks.first.parent!.localName, 'em');
    expect(doc.querySelectorAll('br'), isEmpty);
    expect(doc.querySelector('.prayer-name-slot')!.text, 'N.');
    expect(doc.text, contains('Сімвалы ✠ ✝ † +.'));
    expect(doc.querySelector('code')!.text, 'Благаславі ✠ гэтыя');
  });

  test('name slots are distinct from speaker marks and initials', () {
    final doc = parseFragment(
      prayerMarkdownToHtml(
        'Цэлебрант: Просім Цябе за слугу Твайго N. _(імя)_.\n'
        'Змілуйся над сваім слугою N., які маліўся.\n'
        'Н. Амэн.\nN. Скарына. [N. (імя)](/prayer/id) `N. (імя)`',
      ),
    );
    expect(doc.querySelectorAll('.prayer-name-slot').map((e) => e.text), [
      'N.',
      'N.',
    ]);
    expect(doc.querySelectorAll('.prayer-speaker').map((e) => e.text), [
      'Цэлебрант:',
      'Н.',
    ]);
    expect(doc.querySelector('em')!.text, '(імя)');
  });

  test('prayer invitations and section headings keep author formatting', () {
    const source =
        '**Малітва**\n\n'
        'Гэты велічны Сакрамэнт\n   Ушануйма шчыра ўсе.\n\n'
        'С. _Молiмся_: _Божа, пачуй нас._\n**Ц**. _Рэпліка._\n'
        '_**Усе**: Каб сталіся мы годнымі абяцанняў Хрыстовых._\n'
        '_**С.**: Маліся за нас, Беззаганная Панна._\n'
        'Усе\nНяхай будзе.\n\n'
        'Молімся за ўсіх.\n\n> Молімся:\n\nN. _(імя)_\n\nМолімся\n\nПамолімся.';
    final document = parseFragment(prayerMarkdownToHtml(source, verse: true));
    expect(document.querySelector('h2 strong')!.text, 'Малітва');
    expect(document.querySelector('.prayer-strophe br'), isNotNull);
    expect(document.querySelector('.prayer-line-indent')!.text, '   ');
    expect(document.querySelectorAll('.prayer-invitation').map((e) => e.text), [
      'Молiмся',
      ':',
      'Молімся',
      'Памолімся.',
    ]);
    expect(document.querySelector('em .prayer-invitation')!.text, 'Молiмся');
    expect(document.querySelector('blockquote .prayer-invitation'), isNull);
    expect(document.querySelectorAll('.prayer-speaker').map((e) => e.text), [
      'С.',
      'Ц.',
      'Усе:',
      'С.:',
      'Усе',
    ]);
    expect(
      document.querySelectorAll('em').map((e) => e.text),
      containsAll([
        'Божа, пачуй нас.',
        'Каб сталіся мы годнымі абяцанняў Хрыстовых.',
        '(імя)',
      ]),
    );
    expect(document.text, contains('Молімся за ўсіх.'));
    expect(document.querySelector('.prayer-name-slot')!.text, 'N.');
  });

  test('portable editor links preserve escaped labels and encoded IDs', () {
    const source =
        r'[Малітва \[вечар\] \*і\* \_ноч\_](/prayer/local_one_two%20be)';
    final link = parseFragment(
      prayerMarkdownToHtml(source),
    ).querySelector('a')!;
    expect(link.text, 'Малітва [вечар] *і* _ноч_');
    expect(link.attributes['href'], '/prayer/local_one_two%20be');
    expect(
      prayerLinkLocation(link.attributes['href']),
      '/prayers/prayer/local_one_two%20be',
    );
    expect(const Prayer(id: 'one', title: '', body: source).isMarkdown, isTrue);
  });

  test('only an explicit leading heading can duplicate the document title', () {
    const title = 'Гэты велічны Сакрамэнт';
    const poem = '$title\r\nУшануйма шчыра ўсе.\r\n\r\nБогу вечнаму ў Тройцы';
    final strophes = parseFragment(
      prayerMarkdownToHtml(poem, documentTitle: title),
    ).querySelectorAll('p');
    expect(strophes, hasLength(2));
    expect(strophes.first.text, startsWith(title));

    final headed = parseFragment(
      prayerMarkdownToHtml('## **$title**\n\n$poem', documentTitle: title),
    );
    expect(headed.querySelector('h2'), isNull);
    expect(
      headed.querySelectorAll('p').map((p) => p.text),
      strophes.map((p) => p.text),
    );
    expect(
      prayerMarkdownToHtml('## $title', documentTitle: title),
      contains('<h2>$title</h2>'),
    );
    expect(
      prayerMarkdownToHtml(
        '## [$title](/prayer/id)\n\n$poem',
        documentTitle: title,
      ),
      contains('<a href="/prayer/id">'),
    );
  });

  test(
    'strophes keep authored indentation within Markdown and legacy HTML',
    () {
      const markdown =
          'Кірые, элейсон,\n     _Хрыстэ, элейсон._\n\n'
          'Ойча з неба, Божа,\n\u00a0\u00a0_— змілуйся над намі._';
      final fragment = parseFragment(prayerMarkdownToHtml(markdown));
      expect(fragment.querySelectorAll('p'), hasLength(2));
      expect(
        fragment
            .querySelectorAll('.prayer-line-indent')
            .map((node) => node.text),
        ['     ', '  '],
      );
      expect(fragment.querySelectorAll('em'), hasLength(2));
      expect(fragment.querySelectorAll('br'), hasLength(2));

      final legacy = prayerLegacyHtmlToMarkdown(
        '<p>Кірые, элейсон,<br>&nbsp;&nbsp;<em>Хрыстэ, элейсон.</em></p>'
        '<p>Ойча з неба, Божа,</p>',
      );
      final legacyFragment = parseFragment(prayerMarkdownToHtml(legacy));
      expect(legacyFragment.querySelectorAll('p'), hasLength(2));
      expect(legacyFragment.querySelector('.prayer-line-indent')?.text, '  ');
      expect(prayerMarkdownToHtml('    прыклад кода'), contains('<pre>'));
    },
  );

  test('only relative prayer reader links resolve internally', () {
    expect(
      prayerLinkLocation('/prayer/abc?lang=be#text'),
      '/prayers/prayer/abc',
    );
    expect(prayerLinkLocation('/prayers/prayer/abc'), '/prayers/prayer/abc');
    for (final href in [
      null,
      '/prayer/',
      '/prayer/add',
      '/prayer/a/edit',
      '/prayer/a%2Fb',
      '/prayer/%ZZ',
      'https://example.com/prayer/abc',
      '//example.com/prayer/abc',
      '/settings',
    ]) {
      expect(prayerLinkLocation(href), isNull, reason: '$href');
    }
  });

  test('prayer Markdown renders the formatting offered by the editor', () {
    final html = prayerMarkdownToHtml('''## Загаловак

**Тлусты** і *курсіў*.

- Першы радок
- Другі радок''');

    expect(html, contains('<h2>Загаловак</h2>'));
    expect(html, contains('<strong>Тлусты</strong>'));
    expect(html, contains('<em>курсіў</em>'));
    expect(html, contains('<ul>'));
    expect(html, contains('<li>Першы радок</li>'));
    expect(html, contains('<li>Другі радок</li>'));
  });
}
