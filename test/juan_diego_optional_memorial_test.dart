import 'package:flutter_test/flutter_test.dart';
import 'package:mybrev_flutter/ordo/definitions.dart';
import 'support/ordo_fixture.dart';

void main() {
  test(
    '9 December offers the optional memorial of Juan Diego in all four dioceses',
    () {
      final doc = bundledCollection('liturgicalCelebrations')['sv-juan-diego']!;
      expect(doc['enabled'], isTrue);
      expect(doc['dateRule'], containsPair('month', 12));
      expect(doc['dateRule'], containsPair('day', 9));
      final retained = bundledCollection('liturgicalProperTexts');
      expect(retained.keys.any((id) => id.contains('juan-diego')), isTrue);
      final isolated = OrdoDefinitions.fromDocuments(
        celebrations: [
          {...doc, 'enabled': true},
        ],
      );
      expect(
        isolated.celebrations.single['title'],
        'Св. Хуана Дыега Куаўтлатаацына',
      );
      for (final diocese in kDioceses) {
        for (var year = 2025; year <= 2035; year++) {
          final day = bundledOrdoEngine().resolve(
            '$year-12-09',
            diocese: diocese,
          );
          expect(
            day.primary.id,
            isNot('sv-juan-diego'),
            reason: '$year $diocese',
          );
          // Not offered on a Sunday, nor on 9 December 2030, which takes the
          // transferred Immaculate Conception.
          if (DateTime(year, 12, 9).weekday != DateTime.sunday &&
              year != 2030) {
            expect(
              day.option('sv-juan-diego'),
              isNotNull,
              reason: '$year $diocese',
            );
          }
        }
      }
    },
  );
}
