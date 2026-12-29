import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/catalog.dart';
import 'package:mybrev_flutter/bible_plans/domain/model.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_providers.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:mybrev_flutter/providers/settings_provider.dart';
import 'package:mybrev_flutter/repositories/bible_repository.dart';

export 'package:mybrev_flutter/bible_plans/ui/plan_page.dart';

/// What a passage reader gets. plan_app.dart maps it to the reader.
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

/// Shows the entries to the plans. Off where they are not connected.
final biblePlansAvailableProvider = Provider<bool>((ref) => false);

final biblePlanJourneyHooksProvider = Provider<BiblePlanJourneyHooks>(
  (ref) => throw UnimplementedError('Connected by biblePlanAppOverrides'),
);

/// Watched by the open list of plans: looks for a published catalog when a
/// check is due. Does nothing where published plans are not connected.
final biblePlanCatalogCheckProvider = Provider.autoDispose<void>((ref) {});

/// The validated plans offered for a new start.
final biblePlanCatalogProvider = FutureProvider<BiblePlanCatalog>(
  (ref) => throw UnimplementedError('Connected by biblePlanAppOverrides'),
);

/// Rebuilds a screen after every confirmed change of the store.
final biblePlanChangesProvider = StreamProvider<BiblePlanChange>((ref) async* {
  final store = await ref.watch(biblePlanStoreProvider.future);
  yield* store.changes;
});

/// The translation chosen in the Bible, for the names and the texts alike. A
/// place kept inside a run never brings back another one.
final biblePlanVersionProvider = Provider<BiblePlanVersion>(
  (ref) =>
      BiblePlanVersion.values.asNameMap()[ref.watch(
        settingsProvider.select((settings) => settings.bibleVersionId),
      )] ??
      BiblePlanVersion.bel,
);

/// Book names of one translation. Only this translation is opened.
final biblePlanNamesProvider = FutureProvider.family<void, BiblePlanVersion>(
  (ref, version) => BibleRepository.ensureVersion(version.name),
);
