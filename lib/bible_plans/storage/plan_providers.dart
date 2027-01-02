import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/bible_plans/platform/bible_plan_private_storage.dart';
import 'package:mybrev_flutter/ordo/dates.dart';
import 'package:mybrev_flutter/services/hive_service.dart';
import 'package:mybrev_flutter/services/mobile_environment.dart';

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
  ref.read(planMenuReadyProvider.notifier).state = true;
  void remember() {
    if (!HiveService.isSettingsReady) return;
    final active = store.runs().any(
      (item) => item.status == BiblePlanRunStatus.active,
    );
    final settings = HiveService.settingsBox;
    if (settings.get(_activeKey) != active) {
      unawaited(settings.put(_activeKey, active).catchError((Object _) {}));
    }
  }

  remember();
  final subscription = store.changes
      .where(_affectsMenu)
      .listen((_) => remember());
  ref.onDispose(subscription.cancel);
  return store;
});

const _activeKey = '${projectPrefix}activeBiblePlans';

/// The native app defers even the upgrade probe until after its first frame.
/// Other hosts supply their own in-memory store.
final planMenuReadyProvider = StateProvider<bool>((ref) => true);

Future<void> restorePlanMenu(ProviderContainer container) async {
  if (container.read(planMenuReadyProvider) || !HiveService.isSettingsReady) {
    return;
  }
  final settings = HiveService.settingsBox;
  try {
    final active =
        settings.get(_activeKey) ??
        await NativeBiblePlanPrivateStorage.hasRecords();
    if (container.read(planMenuReadyProvider)) return;
    if (active == true) {
      container.read(planMenuReadyProvider.notifier).state = true;
    } else if (settings.get(_activeKey) == null) {
      await settings.put(_activeKey, false);
    }
  } on Exception {
    // Leave the hint unknown for a later retry. Explicit opening still works.
  }
}

bool _affectsMenu(BiblePlanChange event) =>
    event.kind != BiblePlanChangeKind.note &&
    event.kind != BiblePlanChangeKind.progress;

final _menuChangesProvider = StreamProvider<BiblePlanChange>((ref) async* {
  final store = await ref.watch(biblePlanStoreProvider.future);
  yield* store.changes.where(_affectsMenu);
});

final _activeRunsProvider = Provider<List<BiblePlanRunSummary>>((ref) {
  if (!ref.watch(planMenuReadyProvider)) return const [];
  ref.watch(_menuChangesProvider);
  final store = ref.watch(biblePlanStoreProvider).valueOrNull;
  return store
          ?.runs()
          .where((item) => item.status == BiblePlanRunStatus.active)
          .toList() ??
      const [];
});

final hasActiveBiblePlansProvider = Provider<bool>(
  (ref) => ref.watch(_activeRunsProvider).isNotEmpty,
);

/// A missed day counts once per run. A later closed day cannot fill a gap.
final pendingBiblePlansProvider = FutureProvider<int>((ref) async {
  final active = ref.watch(_activeRunsProvider);
  if (active.isEmpty) return 0;
  final today = ref.watch(biblePlanTodayProvider);
  final store = ref.watch(biblePlanStoreProvider).requireValue;
  var count = 0;
  for (final item in active) {
    final due = item.run.calendarDay(today);
    if (due <= 0) continue;
    if (item.run.cyclic) {
      if (store.currentCycle(item.run.id) < due) count++;
      continue;
    }
    if (item.closedDays < due && !item.run.hasRest) {
      count++;
      continue;
    }
    // Only out-of-order progress needs the pinned day order.
    try {
      final session = await store.session(item.run.id);
      if (session.plan.plan.days
          .take(due)
          .any(
            (day) => !day.isRest && !store.day(item.run.id, day.id).closed,
          )) {
        count++;
      }
    } on BiblePlanStoreException {
      // One unavailable snapshot cannot hide other plans.
    }
  }
  return count;
});
