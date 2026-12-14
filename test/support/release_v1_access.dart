// The Prayers access flow in V1 mode with synthetic rights: the PUBLIC
// catalogue comes from the active V1 generation, protected texts only from
// the (fake) Access Sets V2 gateway. Shared by the VM and Chrome runs.
import 'dart:convert';

import 'package:mybrev_flutter/content/release_v1/release_v1_updater.dart';
import 'package:mybrev_flutter/providers/priest_access_provider.dart';
import 'package:mybrev_flutter/services/access_sets_v2_code.dart';
import 'package:mybrev_flutter/services/priest_access_gateway.dart';

import '../access_sets_v2_test.dart'
    show TestAccessSets, privateMarker, syntheticCode;
import '../priest_access_test.dart' show MemoryStorage, SparkGateway;

class V1PublicGateway extends SparkGateway implements PrayerTagRevisions {
  V1PublicGateway(this.updater);
  final ContentReleaseV1Updater updater;

  @override
  Future<PrayerAccessContent> publicContent() async {
    final catalog = await updater.prayerCatalog();
    return PrayerAccessContent(catalog.prayers, catalog.categories).publicOnly;
  }

  @override
  Future<int?> publicPrayerTagRevision() async =>
      (await updater.prayerCatalog()).tagRevision;

  @override
  Future<Map<String, int>> protectedPrayerTagRevisions(
    Set<String> sets, {
    bool legacy = false,
  }) async => const {};
}

/// Same fake without the `expect` of the original: it also runs in Chrome,
/// outside a test.
class _Sets extends TestAccessSets {
  @override
  Future<void> activate(
    String uid,
    AccessSetsV2Code code,
    String deviceName,
  ) async {
    if (code.canonical != syntheticCode) {
      throw const PriestAccessException('INVALID_CODE');
    }
    activatedUid = uid;
    grant = (codeId: code.codeId, active: true);
  }
}

/// Grant → protected catalogue → server-side revocation. The result names
/// what was visible and persisted at each step.
Future<Map<String, Object?>> runAccessRevocation(
  ContentReleaseV1Updater updater,
) async {
  final gateway = V1PublicGateway(updater);
  final sets = _Sets();
  final storage = MemoryStorage();
  final controller = PriestAccessController(
    gateway,
    storage,
    accessSets: sets,
    persistPublic: persistPublicPrayerContent,
  );
  List<String> ids(PrayerAccessContent? content) =>
      [...?content?.prayers.keys]..sort();
  bool private() => jsonEncode(
    controller.state.content?.prayers ?? {},
  ).contains(privateMarker);
  try {
    await controller.initialize();
    final guest = ids(controller.state.publicContent);
    await controller.activate(syntheticCode, 'Device');
    await controller.loadCatalog();
    final granted = ids(controller.state.content);
    final grantedPrivate = private();
    sets.grant = (codeId: sets.grant!.codeId, active: false);
    await controller.refresh();
    return {
      'guest': guest,
      'granted': granted,
      'grantedPrivate': grantedPrivate,
      'registeredAfter': controller.state.registered,
      'privateAfter': private(),
      'contentAfter': ids(controller.state.content),
      'publicAfter': ids(controller.state.publicContent),
      'readerAfter': await controller.readPrayer('marian-one') != null,
      'legacyProtectedReads': gateway.reads,
      'storage': jsonEncode(storage.record).contains(privateMarker),
    };
  } finally {
    controller.dispose();
    await sets.events.close();
    await gateway.close();
  }
}
