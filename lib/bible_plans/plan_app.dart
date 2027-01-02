import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mybrev_flutter/bible_plans/delivery/remote_packages.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/bible_plans/asset/bundled_catalog.dart';
import 'package:mybrev_flutter/bible_plans/delivery/plan_cache.dart';
import 'package:mybrev_flutter/bible_plans/delivery/plan_delivery.dart';
import 'package:mybrev_flutter/bible_plans/delivery/plan_transport.dart';
import 'package:mybrev_flutter/bible_plans/reader/plan_part_reader.dart';
import 'package:mybrev_flutter/bible_plans/reminders/reminder_control.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_providers.dart';
import 'package:mybrev_flutter/bible_plans/ui/journal/journal_provider.dart';
import 'package:mybrev_flutter/bible_plans/ui/journal/journal_widgets.dart';
import 'package:mybrev_flutter/bible_plans/ui/journey/journey_hooks.dart';
import 'package:mybrev_flutter/providers/content_updates_provider.dart';
import 'package:mybrev_flutter/services/mobile_environment.dart';

final _remoteProvider = FutureProvider<RemoteBiblePackages?>((ref) async {
  final cache = ref.watch(biblePlanCacheProvider);
  if (!devMobile || cache is! HiveBiblePlanCache) return null;
  final client = http.Client();
  ref.onDispose(client.close);
  final corpus = await ref
      .watch(_bundledPlansProvider)
      .corpus(bundledBiblePlanCorpusSha256);
  if (corpus == null) return null;
  final store = cache.packages(corpus);
  return RemoteBiblePackages(
    store,
    client,
    (seq, root) => store.maintenance(() => cache.acceptIndex(seq, root)),
    () => cache.clean(corpus),
  );
});

final _bundledPlansProvider = Provider<BundledBiblePlans>(
  (ref) => BundledBiblePlans(),
);

/// Null while this build has no address of published plans.
final biblePlanTransportProvider = Provider<BiblePlanTransport?>((ref) {
  const root = kBiblePlanDeliveryRoot;
  if (root == null) return null;
  final transport = HttpBiblePlanTransport(root);
  ref.onDispose(transport.close);
  return transport;
});

final biblePlanCacheProvider = Provider<BiblePlanCache>(
  (ref) => HiveBiblePlanCache(),
);

final _deliveryProvider = Provider<BiblePlanDelivery?>((ref) {
  final transport = ref.watch(biblePlanTransportProvider);
  if (transport == null) return null;
  final plans = ref.watch(_bundledPlansProvider);
  final delivery = BiblePlanDelivery(
    transport: transport,
    cache: ref.watch(biblePlanCacheProvider),
    corpus: plans.corpus,
    bundled: plans.catalog,
  );
  ref.onDispose(delivery.close);
  return delivery;
});

/// Plans are a feature of the Android and iOS apps only: elsewhere there is no
/// private storage, so there is no entry either.
bool get _supported =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// The catalog is only checked while the list is open, after the prayer
/// and Office update. Enabled reminders reopen only their pinned runs.
List<Override> biblePlanAppOverrides({bool? supported}) => [
  if (devMobile)
    remoteBiblePackagesProvider.overrideWith(
      (ref) => ref.watch(_remoteProvider).valueOrNull,
    ),
  if (_supported) planMenuReadyProvider.overrideWith((_) => false),
  biblePlansAvailableProvider.overrideWithValue(supported ?? _supported),
  biblePlanNotesEnabledProvider.overrideWithValue(supported ?? _supported),
  biblePlanCatalogProvider.overrideWith((ref) async {
    final bundled = ref.watch(_bundledPlansProvider);
    final cache = ref.watch(biblePlanCacheProvider);
    final current =
        await ref.watch(_deliveryProvider)?.saved() ?? await bundled.catalog();
    if (devMobile && cache is HiveBiblePlanCache) {
      final corpus = await bundled.corpus(current.corpusSha256);
      if (corpus != null) {
        try {
          return await cache.installed(current, corpus);
        } catch (_) {
          return current;
        }
      }
    }
    return current;
  }),
  biblePlanCatalogCheckProvider.overrideWith((ref) {
    final delivery = ref.watch(_deliveryProvider);
    if (delivery == null) return;
    // The list is shown first; a slow or failed request changes nothing.
    final contentBusy = ref.watch(
      contentUpdatesProvider.select((state) => state.isBusy),
    );
    if (contentBusy) return;
    unawaited(
      () async {
        await ref.read(biblePlanCatalogProvider.future);
        if (await delivery.updateIfDue()) {
          ref.container.invalidate(biblePlanCatalogProvider);
        }
      }().catchError((Object _) {}),
    );
  }),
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
      reminder: (_, run) => PlanReminderControl(runId: run.id),
      journal: (_, session, dayId) =>
          BiblePlanJournalSlot(session: session, dayId: dayId),
    ),
  ),
];
