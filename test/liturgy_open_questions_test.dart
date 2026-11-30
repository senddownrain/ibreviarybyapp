// Regressions for the open editorial questions of
// docs/liturgical-open-questions.md. Web twin: tests/liturgy-open-questions.test.mjs.
import 'package:flutter_test/flutter_test.dart';
import 'package:mybrev_flutter/models/prayer.dart';
import 'package:mybrev_flutter/utils/office_collect_conclusion.dart';

void main() {
  test('a short collect ending without its full stop is still expanded', () {
    for (final source in [
      'Учыні так. Праз Пана нашага',
      '<p>Учыні так. Праз Пана нашага</p>',
      '<p><span>Учыні так. Праз Пана нашага</span></p>',
      '<p>Учыні так. Праз Пана нашага.</p>',
    ]) {
      final result = expandOfficeCollectConclusion(source);
      expect(result, contains(fullOfficeCollectConclusion), reason: source);
      expect(expandOfficeCollectConclusion(result), result);
    }
    for (final untouched in [
      '<p>Праз Пана нашага Езуса Хрыста, Твайго Сына.</p>',
      '<p>Праз Пана нашага, які жыве.</p>',
    ]) {
      expect(expandOfficeCollectConclusion(untouched), untouched);
    }
  });

  test('a prayer shows `text`, not the legacy textVersions copy', () {
    final prayer = Prayer.fromMap({
      'title': 'Літанія',
      'text': 'С. Маліся за нас.',
      'textVersions': {'be': 'С.: Маліся за нас.'},
    }, 'id');
    expect(prayer.displayText, 'С. Маліся за нас.');
  });
}
