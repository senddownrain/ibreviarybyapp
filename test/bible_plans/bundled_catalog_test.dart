import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mybrev_flutter/bible_plans/asset/bundled_catalog.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/open_part.dart';

class _EditedBundle extends CachingAssetBundle {
  bool edited = true;

  @override
  Future<ByteData> load(String key) async {
    final data = await rootBundle.load(key);
    if (!edited || !key.endsWith('catalog.json')) return data;
    final text = utf8.decode(data.buffer.asUint8List());
    return ByteData.sublistView(
      utf8.encode(text.replaceFirst('"revision":1', '"revision":2')),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('packs exactly the approved plans', () async {
    final catalog = await BundledBiblePlans().catalog();
    expect(
      {for (final plan in catalog.plans) plan.plan.id: plan.planSha256},
      {
        'mary-to-jesus-new-year-7':
            '448c17339c09d0be43746661fb85085e8406c0aa32f3f3d817de36d8b9df7a77',
        'bible-365-malitounik':
            'f1fb4b2ab990b0460604413b67ecd719962ed9893feb3e3c9c2a464460aec5a2',
      },
    );
    final sizes = {
      for (final plan in catalog.plans)
        plan.plan.id: (
          plan.plan.days.length,
          plan.plan.days.expand((day) => day.readings).length,
        ),
    };
    expect(sizes, {
      'mary-to-jesus-new-year-7': (7, 19),
      'bible-365-malitounik': (365, 1433),
    });
  });

  test('every reading opens offline in both translations', () async {
    final opened = <String, int>{};
    for (final plan in (await BundledBiblePlans().catalog()).plans) {
      for (final day in plan.plan.days) {
        for (var i = 0; i < day.readings.length; i++) {
          for (final version in BiblePlanVersion.values) {
            for (final part in plan.partsFor(day.id, i, version)) {
              final verses = await openBiblePlanPart(part);
              expect(verses.map((verse) => verse.verse), part.numbers);
              final key = '${plan.plan.id} ${version.name}';
              opened[key] = (opened[key] ?? 0) + 1;
            }
          }
        }
      }
    }
    expect(opened, {
      'mary-to-jesus-new-year-7 bel': 19,
      'mary-to-jesus-new-year-7 ru': 19,
      'bible-365-malitounik bel': 1433,
      'bible-365-malitounik ru': 1435,
    });
  });

  test('changed bytes are refused, a later load can succeed', () async {
    final bundle = _EditedBundle();
    final plans = BundledBiblePlans(bundle: bundle);
    await expectLater(plans.catalog(), throwsFormatException);
    bundle.edited = false;
    expect((await plans.catalog()).sha256, bundledBiblePlanCatalogSha256);
    expect(await plans.corpus('0' * 64), isNull);
  });
}
