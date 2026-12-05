import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mybrev_flutter/models/prayer.dart';
import 'package:mybrev_flutter/models/prayer_menu_category.dart';
import 'package:mybrev_flutter/ordo/definitions.dart';
import 'package:mybrev_flutter/providers/settings_provider.dart';
import 'package:mybrev_flutter/services/prayer_category_membership.dart';

import 'support/ordo_fixture.dart';

void main() {
  test(
    'public bundle excludes the reviewed devotions moved to protected access',
    () {
      final report =
          jsonDecode(
                File(
                  'docs/release/final-test/nov18-refresh-report.json',
                ).readAsStringSync(),
              )
              as Map<String, dynamic>;
      final docs = bundledCollection('prayers');
      final category = PrayerMenuCategory.global(
        'devotions',
        bundledCollection('prayerCategories')['devotions']!,
      );
      expect(category.name, 'Набажэнствы');
      expect(category.priestOnly, isFalse);
      // The November report identifies these four devotions by stable ID.
      // They now live in protectedPrayers and its authorized legacy mirror.
      final listed = prayersForCategory(
        [for (final doc in docs.entries) Prayer.fromMap(doc.value, doc.key)],
        category,
        const SettingsState(),
      );

      final reviewed = (report['devotions'] as List)
          .cast<Map<String, dynamic>>();
      expect(
        reviewed.map((entry) => entry['id']),
        unorderedEquals([
          'devotion-vigilijny-vechar',
          'devotion-zakanchenne-goda',
          'devotion-vystaulenne-euharystyja',
          'Fd9rN0S9NU1mAmqb2isZ',
        ]),
      );
      expect(docs, isNot(contains('devotion-euharystychnaja-pracesija')));
      for (final entry in reviewed) {
        final id = entry['id'] as String;
        expect(docs, isNot(contains(id)), reason: id);
        expect(
          listed.where((p) => p.id == id || p.displayTitle == entry['title']),
          isEmpty,
          reason: id,
        );
      }

      // The current public catalog has a single litany for St. Thérèse, at
      // the canonical ID. The former Bog Dobry copy was removed from Firestore.
      const retiredLitany = 'd_bd_6d62daf12551d8af';
      const canonicalLitany = 'cn_b410d4bfc5084b7a';
      expect(docs, isNot(contains(retiredLitany)));
      expect(docs, contains(canonicalLitany));
      for (final group in (report['sourceChanges'] as List).cast<Map>()) {
        for (final id in (group['ids'] as List).cast<String>()) {
          if (id == retiredLitany) continue;
          expect(docs[id]![group['field']], group['to'], reason: id);
        }
      }
    },
  );

  test(
    'bundled calendar revision 8 resolves white basilicas on November 18',
    () {
      const basilicas = 'dedication-basilicas-peter-paul';
      final definitions = bundledCollection('liturgicalCelebrations');
      expect(
        bundledCollection('liturgicalCalendarMeta')['current']!['revision'],
        // 8: the Marian Common of the Immaculate Heart (30.11.2026).
        8,
      );
      expect(definitions[basilicas]!['color'], 'albus');
      expect(definitions['sv-juan-diego']!['enabled'], isTrue);
      expect(definitions['immaculate-heart']!['templates'], [
        'blessed-virgin-mary',
      ]);
      expect(definitions['our-lady-guadalupe']!['enabled'], isFalse);
      expect(definitions['sv-andrew-apostle']!['color'], 'ruber');

      for (final diocese in kDioceses) {
        final day = bundledOrdoEngine().resolve('2026-11-18', diocese: diocese);
        expect(day.primary.color, 'viridis', reason: diocese);
        expect(day.option(basilicas)?.color, 'albus', reason: diocese);
      }
    },
  );
}
