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
      },
    );
    final days = catalog.plans.single.plan.days;
    expect(days, hasLength(7));
    expect(days.expand((day) => day.readings), hasLength(19));
  });

  test('every reading opens offline in both translations', () async {
    final plan = (await BundledBiblePlans().catalog()).plans.single;
    var opened = 0;
    for (final day in plan.plan.days) {
      for (var i = 0; i < day.readings.length; i++) {
        for (final version in BiblePlanVersion.values) {
          for (final part in plan.partsFor(day.id, i, version)) {
            final verses = await openBiblePlanPart(part);
            expect(verses.map((verse) => verse.verse), part.numbers);
            opened++;
          }
        }
      }
    }
    expect(opened, 38);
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
