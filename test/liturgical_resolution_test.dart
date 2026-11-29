import 'package:flutter_test/flutter_test.dart';
import 'package:mybrev_flutter/models/day.dart';
import 'package:mybrev_flutter/utils/approved_office_sources.dart';
import 'package:mybrev_flutter/utils/liturgical_day_resolution.dart';
import 'package:mybrev_flutter/utils/liturgical_office.dart';
import 'package:mybrev_flutter/utils/liturgical_psalter.dart';
import 'package:mybrev_flutter/utils/triduum_compline.dart';

LiturgicalDay day(Map<String, dynamic> data) => LiturgicalDay.fromMap(data);

void main() {
  test('resolves explicit from-day and missing proper fields', () {
    final period = day({
      'id': 'ordinary-w2-d3',
      '_periodType': 'ordinary',
      'laudesHymn': 'period hymn',
      'laudesAnt1': 'period ant 1',
      'laudesAnt2': 'period ant 2',
      'laudesAnt3': 'period ant 3',
    });
    final proper = day({
      'id': 'saint',
      '_date': '03.09',
      'laudesHymn': '[from-day]',
      'laudesAnt1': 'one proper antiphon',
      'laudesAnt2': '',
      'laudesAnt3': '',
    });

    final resolved = resolveDayAgainstPeriod(
      proper,
      period,
      fillMissing: true,
    )!;
    expect(resolved.id, 'saint');
    expect(resolved.field('laudesHymn'), 'period hymn');
    expect(resolved.field('laudesAnt1'), 'one proper antiphon');
    expect(resolved.field('laudesAnt2'), '');
    expect(resolved.field('laudesAnt3'), '');
  });

  test('daytime hours inherit individual fields from Terce', () {
    final value = day({
      'id': 'day',
      'sext1Hymn': 'common hymn',
      'sext1R': 'common reading',
      'sext2Hymn': 'own Sext hymn',
      'sext2R': 'from-day',
    });
    expect(daytimeHourField(value, 2, 'Hymn'), 'own Sext hymn');
    expect(daytimeHourField(value, 2, 'R'), 'common reading');
    expect(daytimeHourField(value, 3, 'Hymn'), 'common hymn');
  });

  test('expands seasonal weekday antiphons into Lauds and Vespers', () {
    final value = day({
      'id': 'advent-17-12',
      'thursday': '<p>A</p><p>B</p><p>C</p>',
    });
    final resolved = applySeasonalWeekdayAntiphons(value, 5);
    expect(resolved.field('laudesAnt1'), '<p>A</p>');
    expect(resolved.field('laudesAnt3'), '<p>C</p>');
    expect(resolved.field('vesperAnt2'), '<p>B</p>');
  });

  test(
    'ADV-12: a dated document keeps its own antiphons over the weekday set',
    () {
      const weekdaySet = '<p>1 ант. W</p><p>2 ант. W</p><p>3 ант. W</p>';
      final own = applySeasonalWeekdayAntiphons(
        day({
          'id': 'advent-24-12',
          'laudesAnt1': '<p>1 ант. Ты, Бэтлеем</p>',
          'laudesAnt2': '<p>2 ант. Падыміце</p>',
          'laudesAnt3': '<p>3 ант. Заўтра</p>',
          'thursday': weekdaySet,
        }),
        5,
        ownDay: day({
          'id': 'advent-24-12',
          'laudesAnt1': '<p>1 ант. Ты, Бэтлеем</p>',
        }),
      );
      expect(own.field('laudesAnt1'), contains('Ты, Бэтлеем'));
      final plain = applySeasonalWeekdayAntiphons(
        day({'id': 'advent-19-12', 'thursday': weekdaySet}),
        5,
        ownDay: day({'id': 'advent-19-12', 'thursday': weekdaySet}),
      );
      expect(plain.field('laudesAnt1'), contains('W'));
      expect(plain.field('vesperAnt2'), contains('W'));
    },
  );

  test('ADV-10: Sunday IV takes verse and readings from the calendar date', () {
    final sunday = day({
      'id': 'advent-w4-d1',
      'officeOfReadingsHymn': '<p>Гімн нядзелі</p>',
      'officeOfReadingsVers': '<p>Верш 21</p>',
      'officeOfReadingsR1': '<p>Чытанне 21.12</p>',
      'officeOfReadingsR2': '<p>Чытанне 2 21.12</p>',
    });
    final dated = day({
      'id': 'advent-20-12',
      'officeOfReadingsHymn': '<p>Гімн даты</p>',
      'officeOfReadingsVers': '<p>Верш 20</p>',
      'officeOfReadingsR1': '<p>Чытанне 20.12</p>',
      'officeOfReadingsR2': '<p>Чытанне 2 20.12</p>',
    });
    final resolved = resolveAdventDateAgainstPeriod(dated, sunday, 1)!;
    expect(resolved.field('officeOfReadingsR1'), '<p>Чытанне 20.12</p>');
    expect(resolved.field('officeOfReadingsR2'), '<p>Чытанне 2 20.12</p>');
    expect(resolved.field('officeOfReadingsVers'), '<p>Верш 20</p>');
    expect(resolved.field('officeOfReadingsHymn'), '<p>Гімн нядзелі</p>');
    final fallback = resolveAdventDateAgainstPeriod(
      day({'id': 'advent-20-12'}),
      sunday,
      1,
    )!;
    expect(fallback.field('officeOfReadingsR1'), '<p>Чытанне 21.12</p>');
  });

  test(
    'Completorium uses Sunday only for solemnities and aliases Holy Week',
    () {
      final feast = day({'id': 'f', '_rank': 'festum'});
      final solemnity = day({'id': 's', '_rank': 'solemnitas'});
      expect(completoriumId('ordinary', 4, feast), 'ordinary-d4');
      expect(completoriumId('ordinary', 4, solemnity), 'ordinary-d1');
      expect(completoriumId('holyweek', 6, feast), 'lent-d6');
    },
  );

  test('Te Deum follows rank, octave and Sunday rules', () {
    expect(shouldShowTeDeum(day({'id': 'f', '_rank': 'festum'})), isTrue);
    expect(
      shouldShowTeDeum(
        day({
          'id': 'palm',
          '_periodType': 'holyweek',
          '_periodWeekNumber': 1,
          '_dayOfWeek': 1,
          '_feast': 'feast-palmsunday',
        }),
      ),
      isFalse,
    );
    expect(
      shouldShowTeDeum(
        day({
          'id': 'easter-weekday',
          '_periodType': 'easter',
          '_periodWeekNumber': 1,
          '_dayOfWeek': 3,
        }),
      ),
      isTrue,
    );
  });

  test('Christmas psalter keeps Advent IV until the first Sunday', () {
    expect(
      calculatePsalterWeek(
        date: DateTime(2026, 12, 26),
        periodType: 'christmas',
        periodWeek: 1,
      ),
      4,
    );
    expect(
      calculatePsalterWeek(
        date: DateTime(2026, 12, 27),
        periodType: 'christmas',
        periodWeek: 1,
      ),
      1,
    );
  });

  test('III Advent Sunday on 17 December takes the dated texts (2028)', () {
    const fields = [
      'officeOfReadingsHymn',
      'officeOfReadingsVers',
      'officeOfReadingsR1',
      'officeOfReadingsR2',
      'laudesHymn',
      'laudesInter',
      'vesperHymn',
      'vesperInter',
      'sext1Hymn',
      'sext2Hymn',
      'sext3Hymn',
    ];
    LiturgicalDay filled(String id, String mark) =>
        day({'id': id, for (final field in fields) field: '$mark:$field'});
    final sunday = resolveAdventDateAgainstPeriod(
      filled('advent-17-12', '17'),
      filled('advent-w3-d1', 'w3'),
      1,
    )!;
    for (final field in fields) {
      expect(sunday.field(field), '17:$field', reason: field);
    }
  });

  test('Compline of 24 December carries the night rubric only that day', () {
    final plain = day({'id': 'advent-24-12'});
    expect(
      complineNotice(plain, DateTime(2026, 12, 24)),
      contains('Імшы ўначы'),
    );
    expect(complineNotice(plain, DateTime(2026, 12, 23)), isEmpty);
  });

  test(
    'Sunday IV: Benedictus of the Sunday year; 24 December keeps its Hours',
    () {
      final sunday = day({
        'id': 'advent-w4-d1',
        'laudesAntBen':
            '<p>Антыфона<br />Год А: першы<br />Год B: другі<br />Год C: трэці</p>',
        'sext1R': 'w4 R',
        'sext1Ps1': 'w4 Ps',
        'laudesR': 'w4 laudes',
      });
      final twentieth = resolveAdventDateAgainstPeriod(
        day({'id': 'advent-20-12', 'laudesAntBen': 'dated'}),
        sunday,
        1,
        sundayCycle: 'B',
      )!;
      expect(twentieth.field('laudesAntBen'), contains('другі'));
      expect(twentieth.field('laudesAntBen'), isNot(contains('першы')));
      final eve = resolveAdventDateAgainstPeriod(
        day({
          'id': 'advent-24-12',
          'laudesAntBen': 'eve',
          'sext1R': 'eve R',
          'laudesR': 'eve laudes',
        }),
        sunday,
        1,
        sundayCycle: 'B',
      )!;
      expect(eve.field('laudesAntBen'), 'eve');
      expect(eve.field('laudesR'), 'eve laudes');
      expect(eve.field('sext1R'), 'eve R');
      expect(eve.field('sext1Ps1'), 'w4 Ps');
    },
  );
}
