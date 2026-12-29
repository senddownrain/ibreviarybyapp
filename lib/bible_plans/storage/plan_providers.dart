import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/bible_plans/platform/bible_plan_private_storage.dart';
import 'package:mybrev_flutter/ordo/dates.dart';

import 'plan_box.dart';
import 'plan_store.dart';

/// Replaced with a fake in tests and in the Chrome preview.
final biblePlanPrivateStorageProvider = Provider<BiblePlanPrivateStorage>(
  (ref) => const NativeBiblePlanPrivateStorage(),
);

/// 02A supplies the indexes packed with the app. Without them a started plan
/// reports an unavailable edition instead of opening another text.
final biblePlanCorpusResolverProvider = Provider<BiblePlanCorpusResolver>(
  (ref) =>
      (_) async => null,
);

final biblePlanClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

final biblePlanTodayProvider = Provider<String>(
  (ref) => isoOf(ref.watch(biblePlanClockProvider)().toLocal()),
);

/// Opens on first use, including a previously enabled reminder.
/// On error there is no temporary replacement storage.
final biblePlanStoreProvider = FutureProvider<BiblePlanStore>((ref) async {
  final access = await ref.watch(biblePlanPrivateStorageProvider).resolve();
  if (access is! BiblePlanStorageReady) {
    throw const BiblePlanStoreException(BiblePlanStoreError.unavailable);
  }
  final HiveBiblePlanBox box;
  try {
    box = await HiveBiblePlanBox.open(access);
  } catch (_) {
    throw const BiblePlanStoreException(BiblePlanStoreError.unavailable);
  }
  final store = await BiblePlanStore.open(
    box,
    corpus: ref.watch(biblePlanCorpusResolverProvider),
    clock: ref.watch(biblePlanClockProvider),
  );
  ref.onDispose(store.close);
  return store;
});
