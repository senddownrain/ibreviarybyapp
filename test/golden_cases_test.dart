// Independent reference cases (test/parity/golden_cases.json) against the Dart
// Ordo engine on the bundled calendar. The expectations come from the general
// norms, not from an engine: Web ↔ Flutter parity alone would accept a shared
// mistake. Web twin: mybrev tests/liturgy-golden-cases.test.mjs.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mybrev_flutter/ordo/engine.dart';

import 'support/ordo_fixture.dart';

void main() {
  final golden =
      jsonDecode(File('test/parity/golden_cases.json').readAsStringSync())
          as Map<String, dynamic>;
  final engine = bundledOrdoEngine();
  final dioceses = (golden['dioceses'] as List).cast<String>();
  final cases = (golden['cases'] as List).cast<Map<String, dynamic>>();

  Object? actualOf(OrdoDay day, String key) => switch (key) {
    'period' => day.period,
    'week' => day.week,
    'psalterWeek' => day.psalterWeek,
    'cycle' => [day.readingCycle.sunday, day.readingCycle.weekday],
    'color' => day.color,
    'primary' => day.primary.id,
    'hoursVolume' => engine.booksOf(day)?.hoursVolume,
    'eveningType' => day.evening.vespersType,
    'eveningOf' => day.evening.celebrationId,
    _ => throw StateError('unknown expectation $key'),
  };

  for (final MapEntry(key: rule, value: source)
      in (golden['rules'] as Map<String, dynamic>).entries) {
    test('golden: $rule, 2025–2035 × four dioceses', () {
      final selected = cases.where((item) => item['rule'] == rule).toList();
      expect(selected, isNotEmpty);
      final failures = <String>[];
      for (final diocese in dioceses) {
        for (final item in selected) {
          final date = item['date'] as String;
          final day = engine.resolve(date, diocese: diocese);
          for (final MapEntry(:key, :value)
              in (item['expect'] as Map<String, dynamic>).entries) {
            if (key == 'offers') {
              final ids = [
                day.primary.id,
                for (final option in day.alternatives) option.id,
                for (final option in day.commemorations) option.id,
              ];
              if (!ids.contains(value)) {
                failures.add(
                  '$date $diocese offers: expected $value, got $ids',
                );
              }
              continue;
            }
            final actual = actualOf(day, key);
            if (jsonEncode(actual) != jsonEncode(value)) {
              failures.add(
                '$date $diocese $key: expected ${jsonEncode(value)}, '
                'Flutter ${jsonEncode(actual)}',
              );
            }
          }
        }
      }
      expect(
        failures.take(12).toList(),
        isEmpty,
        reason: '${failures.length} differences. Rule: $source',
      );
    });
  }
}
