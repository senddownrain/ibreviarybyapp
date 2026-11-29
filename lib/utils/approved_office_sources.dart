// Ports Web daysResult/adventVespers runtime source selection. The immutable
// bundle remains intact; reviewed old values alone receive the Web bridge.
import 'package:mybrev_flutter/generated/approved_office_sources.dart';
import 'package:mybrev_flutter/models/day.dart';
import 'package:mybrev_flutter/utils/liturgical_alternatives.dart';
import 'package:mybrev_flutter/utils/liturgical_day_resolution.dart';

LiturgicalDay? applyReviewedAdventVespers(LiturgicalDay? day) {
  if (day == null) return null;
  final fields = (approvedOfficeSources['advent'] as Map)['documents'][day.id];
  if (fields is! Map) return day;
  final data = day.toMap();
  for (final entry in fields.entries) {
    final correction = entry.value as Map;
    if (data[entry.key] != correction['before']) continue;
    data[entry.key as String] = correction['value'];
    if (data['_fromDayFields'] case final List refs) {
      data['_fromDayFields'] = refs.where((f) => f != entry.key).toList();
    }
  }
  return LiturgicalDay.fromMap(data);
}

const _cycles = {'A': 'A', 'А': 'A', 'B': 'B', 'В': 'B', 'C': 'C', 'С': 'C'};

/// Web `selectAdventBenedictus`: by the printed «Год X» label, never by
/// position or a nonempty fallback.
String selectAdventBenedictus(String html, String? cycle) {
  final matches = getLiturgicalAlternatives(html, kind: 'gospel-antiphon')
      .where((option) {
        final label = RegExp(
          r'^Год ([AАBВCС])(?: · \d+)?$',
        ).firstMatch(option.title);
        return label != null && _cycles[label.group(1)] == cycle;
      })
      .toList();
  return matches.length == 1 ? matches.single.html : '';
}

/// These three dates keep their own Benedictus on Sunday IV of Advent.
const _datedBenedictus = ['advent-21-12', 'advent-23-12', 'advent-24-12'];

LiturgicalDay? resolveAdventDateAgainstPeriod(
  LiturgicalDay? dateDay,
  LiturgicalDay? periodDay,
  int dow, {
  String? sundayCycle,
}) {
  final resolved = resolveDayAgainstPeriod(
    dateDay,
    periodDay,
    fillMissing: true,
  );
  if (resolved == null) return null;
  final data = resolved.toMap();
  // Sunday IV of Advent on 17–24 December: «Верш, чытанні і рэспансорыі
  // бяруцца з бягучага дня» — the verse and both readings (with responsories)
  // belong to the calendar date, everything else to the Sunday.
  final fourthSunday = dow == 1 && periodDay?.id == 'advent-w4-d1';
  const datedReadingFields = [
    'officeOfReadingsVers',
    'officeOfReadingsR1',
    'officeOfReadingsR2',
  ];
  // III Sunday on 17 December: these are the texts of 17 December; I Vespers
  // (vesper1*) stays the Sunday's.
  final thirdSundayOn17 =
      dow == 1 && !fourthSunday && dateDay?.id == 'advent-17-12';
  const thirdSundayDatedFields = [
    'officeOfReadingsHymn',
    ...datedReadingFields,
    'laudesHymn',
    'laudesInter',
    'vesperHymn',
    'vesperInter',
    'sext1Hymn',
    'sext2Hymn',
    'sext3Hymn',
  ];
  for (final field
      in (approvedOfficeSources['fields'] as List).cast<String>()) {
    if (fourthSunday && datedReadingFields.contains(field)) {
      final dated = dateDay?.field(field);
      if (dated != null &&
          dated.trim().isNotEmpty &&
          !isFromDayReference(dated)) {
        data[field] = dated;
        continue;
      }
    }
    if (thirdSundayOn17 && thirdSundayDatedFields.contains(field)) {
      final dated = dateDay?.field(field);
      if (dated != null &&
          dated.trim().isNotEmpty &&
          !isFromDayReference(dated)) {
        data[field] = dated;
        continue;
      }
    }
    if (fourthSunday) {
      final dated = dateDay?.field(field) ?? '';
      final hasDated = dated.trim().isNotEmpty && !isFromDayReference(dated);
      final christmasEve = dateDay?.id == 'advent-24-12';
      // 24 December: its own complete Lauds, and the daytime Hours wherever
      // the dated page has a text; the psalms stay the Sunday's.
      if (field == 'laudesAntBen' && !_datedBenedictus.contains(dateDay?.id)) {
        data[field] = selectAdventBenedictus(
          periodDay?.field(field) ?? '',
          sundayCycle,
        );
        continue;
      }
      if (field == 'laudesAntBen' ||
          (christmasEve &&
              field.startsWith('laudes') &&
              !RegExp(r'^laudesPs[123]$').hasMatch(field))) {
        data[field] = hasDated ? dated : '';
        continue;
      }
      if (christmasEve &&
          field.startsWith('sext') &&
          !RegExp(r'^sext\dPs[123]$').hasMatch(field) &&
          hasDated) {
        data[field] = dated;
        continue;
      }
    }
    final dateProper = ['laudesAntBen', 'vesperAntMag'].contains(field);
    if ((dow == 1 && !dateProper) ||
        ['vesperPs1', 'vesperPs2', 'vesperPs3'].contains(field)) {
      data[field] = periodDay?.data[field] ?? '';
    }
  }
  data.remove('_fromDayFields');
  final day = LiturgicalDay.fromMap(data);
  return dow == 1
      ? day
      : applySeasonalWeekdayAntiphons(day, dow, ownDay: dateDay);
}
