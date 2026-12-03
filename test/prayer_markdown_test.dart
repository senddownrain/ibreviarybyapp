import 'package:flutter_test/flutter_test.dart';
import 'package:mybrev_flutter/utils/prayer_markdown.dart';
import 'package:mybrev_flutter/utils/prayer_legacy_html.dart';
import 'package:mybrev_flutter/utils/prayer_link.dart';
import 'package:mybrev_flutter/models/prayer.dart';
import 'package:html/parser.dart' show parseFragment;

void main() {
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
