import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/catalog.dart';
import 'package:mybrev_flutter/bible_plans/domain/model.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_providers.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:mybrev_flutter/repositories/bible_repository.dart';

/// What a passage reader gets. BIBLE-03I maps it to the reader of BIBLE-03R.
final class BiblePlanReaderRequest {
  const BiblePlanReaderRequest({
    required this.part,
    required this.partCount,
    required this.readingCount,
    required this.confirmed,
    required this.initialVerse,
    required this.onContinue,
    required this.onVersionChanged,
    required this.onPosition,
    required this.onPrevious,
  });

  final BiblePlanPart part;
  final int partCount;
  final int readingCount;
  final bool confirmed;
  final int? initialVerse;
  final Future<void> Function() onContinue;
  final ValueChanged<BiblePlanVersion> onVersionChanged;
  final ValueChanged<int> onPosition;
  final VoidCallback? onPrevious;
}

/// Pieces owned by other stages. The journey never reaches into them.
final class BiblePlanJourneyHooks {
  const BiblePlanJourneyHooks({
    required this.reader,
    this.journal,
    this.reminder,
  });

  final Widget Function(BuildContext, BiblePlanReaderRequest) reader;

  /// «Мая нататка да дня». Hidden while there is no journal.
  final Widget Function(BuildContext, BiblePlanSession, String dayId)? journal;

  /// Access to reminders of one run. Hidden without the service.
  final Widget Function(BuildContext, BiblePlanRun)? reminder;
}

final biblePlanJourneyHooksProvider = Provider<BiblePlanJourneyHooks>(
  (ref) => throw UnimplementedError('Connected by BIBLE-03I'),
);

/// The validated plans offered for a new start.
final biblePlanCatalogProvider = FutureProvider<BiblePlanCatalog>(
  (ref) => throw UnimplementedError('Connected by BIBLE-03I'),
);

/// Rebuilds a screen after every confirmed change of the store.
final biblePlanChangesProvider = StreamProvider<BiblePlanChange>((ref) async* {
  final store = await ref.watch(biblePlanStoreProvider.future);
  yield* store.changes;
});

/// Book names of one translation. Only this translation is opened.
final biblePlanNamesProvider = FutureProvider.family<void, BiblePlanVersion>(
  (ref, version) => BibleRepository.ensureVersion(version.name),
);

/// Pages open on the navigator of the Bible branch; no plan, run or day ever
/// becomes a part of an address. BIBLE-03I can replace this one function.
Future<T?> openBiblePlanPage<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(MaterialPageRoute<T>(builder: (_) => page));
