import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' show parseFragment;
import 'package:mybrev_flutter/content/content_bundle.dart';
import 'package:mybrev_flutter/models/prayer.dart';
import 'package:mybrev_flutter/services/priest_access_policy.dart';
import 'package:mybrev_flutter/utils/prayer_markdown.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'real bundled short prayer and litany render offline without source changes',
    () async {
      final prayers = decodeContentCollection(
        (await rootBundle.load(
          'assets/content/prayers.json.gz',
        )).buffer.asUint8List(),
      );
      final categories = decodeContentCollection(
        (await rootBundle.load(
          'assets/content/prayerCategories.json.gz',
        )).buffer.asUint8List(),
      );
      final policy = PriestAccessPolicy(categories.docs);
      final public = [
        for (final entry in prayers.docs.entries)
          if (!policy.prayerRestricted(entry.value))
            Prayer.fromMap(entry.value, entry.key),
      ];
      final sacrament = public.firstWhere(
        (prayer) => prayer.id == 'vOPJ0pF4oUt52DTr6JL6',
      );
      final sacramentHtml = parseFragment(
        prayerMarkdownToHtml(
          sacrament.displayText,
          documentTitle: sacrament.displayTitle,
          verse: sacrament.tags.contains('Спевы'),
        ),
      );
      final strophes = sacramentHtml.querySelectorAll('p');
      expect(strophes.first.text, startsWith('Гэты велічны Сакрамэнт'));
      expect(strophes.first.querySelectorAll('br'), hasLength(5));
      expect(strophes[1].text, startsWith('Богу вечнаму ў Тройцы'));
      expect(strophes[1].querySelectorAll('br'), hasLength(5));

      expect(sacramentHtml.querySelectorAll('.prayer-strophe'), hasLength(2));
      expect(
        sacramentHtml.querySelector('.prayer-invitation')!.text,
        'Молімся:',
      );

      final litany = public.firstWhere(
        (prayer) => prayer.id == 'YYn88Cm7zbOelAtb03aQ',
      );
      final short = public.firstWhere(
        (prayer) =>
            prayer.isMarkdown &&
            prayer.displayText.length > 40 &&
            prayer.displayText.length < 600,
      );
      for (final prayer in [short, litany]) {
        final source = prayer.displayText;
        final doc = parseFragment(prayerMarkdownToHtml(source));
        expect(doc.text!.trim(), isNotEmpty);
        expect(doc.querySelectorAll('script, iframe, img'), isEmpty);
        expect(prayer.toMap()['text'], source);
      }
      final doc = parseFragment(prayerMarkdownToHtml(litany.displayText));
      expect(doc.text, contains('Святы Міхале, слаўны князю,'));
      expect(doc.querySelectorAll('br').length, greaterThan(20));
      expect(
        doc.querySelectorAll('.prayer-speaker').map((e) => e.text),
        // `text` is what both platforms show; it prints «С.». The legacy
        // `textVersions` copy still has «С.:» and is not displayed.
        contains('С.'),
      );
      expect(doc.querySelectorAll('em'), isNotEmpty);
    },
  );
}
