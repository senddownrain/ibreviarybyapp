import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/bible_plans/asset/bundled_catalog.dart';
import 'package:mybrev_flutter/bible_plans/reader/plan_part_reader.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_providers.dart';
import 'package:mybrev_flutter/bible_plans/ui/journal/journal_provider.dart';
import 'package:mybrev_flutter/bible_plans/ui/journal/journal_widgets.dart';
import 'package:mybrev_flutter/bible_plans/ui/journey/journey_hooks.dart';

final _bundledPlansProvider = Provider<BundledBiblePlans>(
  (ref) => BundledBiblePlans(),
);

/// Plans are a feature of the Android and iOS apps only: elsewhere there is no
/// private storage, so there is no entry either.
bool get _supported =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// Connects the stages of Bible plans. Nothing is loaded here: the catalog,
/// the index and the storage open on the first visit to a screen that needs
/// them. There is no network and there are no reminders.
List<Override> biblePlanAppOverrides({bool? supported}) => [
  biblePlansAvailableProvider.overrideWithValue(supported ?? _supported),
  biblePlanNotesEnabledProvider.overrideWithValue(supported ?? _supported),
  biblePlanCatalogProvider.overrideWith(
    (ref) => ref.watch(_bundledPlansProvider).catalog(),
  ),
  biblePlanCorpusResolverProvider.overrideWith(
    (ref) => ref.watch(_bundledPlansProvider).corpus,
  ),
  biblePlanJourneyHooksProvider.overrideWithValue(
    BiblePlanJourneyHooks(
      reader: (_, request) => BiblePlanPartReader(
        part: request.part,
        partCount: request.partCount,
        readingCount: request.readingCount,
        confirmed: request.confirmed,
        initialVerse: request.initialVerse,
        onContinue: request.onContinue,
        onVersionChanged: request.onVersionChanged,
        onPosition: request.onPosition,
        onPrevious: request.onPrevious,
      ),
      journal: (_, session, dayId) =>
          BiblePlanJournalSlot(session: session, dayId: dayId),
    ),
  ),
];
