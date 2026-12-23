import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_providers.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';

/// Turns on «Планы» in the notes list. Off where plans are not connected, so the
/// ordinary notes never open the plan storage by themselves.
final biblePlanNotesEnabledProvider = Provider<bool>((ref) => false);

/// Counts confirmed note changes, so that lists read the store again.
final biblePlanNoteChangesProvider = StreamProvider<int>((ref) async* {
  final store = await ref.watch(biblePlanStoreProvider.future);
  var count = 0;
  yield* store.changes
      .where((change) => change.kind == BiblePlanChangeKind.note)
      .map((_) => ++count);
});

/// Notes of every run, archived ones too, latest change first.
final biblePlanNotesProvider = FutureProvider<List<BiblePlanNote>>((ref) async {
  final store = await ref.watch(biblePlanStoreProvider.future);
  ref.watch(biblePlanNoteChangesProvider);
  return store.notes();
});
