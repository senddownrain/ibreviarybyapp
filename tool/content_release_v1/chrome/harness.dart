// Web build target of the V1 browser acceptance (run.mjs drives it). Real
// app wiring: HiveService.init (IndexedDB + content bundle), the HTTP
// transport and the V1 updater. Local fixture server only; no Firebase.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/content/content_store.dart';
import 'package:mybrev_flutter/content/release_v1/errors.dart';
import 'package:mybrev_flutter/content/release_v1/format.dart';
import 'package:mybrev_flutter/content/release_v1/mode.dart';
import 'package:mybrev_flutter/content/release_v1/release_v1_updater.dart';
import 'package:mybrev_flutter/content/release_v1/transport.dart';
import 'package:mybrev_flutter/content/release_v1/verifier.dart';
import 'package:mybrev_flutter/services/hive_service.dart';

import '../../../test/support/release_v1_access.dart';

@JS('v1')
external set _v1(JSFunction value);

final _store = ContentStore.instance;
final _updater = ContentReleaseV1Updater(
  transport: HttpReleaseV1Transport(root: kContentReleaseV1Root),
);

/// What the reader would see: the active generation and its recomputed
/// contentVersion over ALL effective records. They are equal only when no
/// record of another generation (or of the bundle) is visible.
Future<Map<String, Object?>> _state() async {
  await _store.ensureLoaded([...kReleaseV1Collections, 'songs']);
  final active = _store.activeGeneration;
  final digests = {
    for (final name in kReleaseV1Collections)
      name: collectionDigest({
        for (final id in _store.collection(name).keys)
          id: Map<String, dynamic>.from(
            _store.collection(name).get(id) as Map,
          ),
      }),
  };
  final tag = (active?['catalogTagRevision'] as num?)?.toInt();
  return {
    'mode': kContentDeliveryMode.name,
    'releaseSeq': active?['releaseSeq'],
    'contentVersion': active?['contentVersion'],
    'effectiveVersion': contentVersionOf(digests, tag),
    'days': _store.collection('days').length,
    'prayers': _store.collection('prayers').length,
    'bundleSongs': _store.collection('songs').length,
    'fontScale': HiveService.settingsBox.get('harnessFontScale'),
    'localPrayer': HiveService.localPrayersBox.get('harness-own'),
    'storageIssues': [for (final i in HiveService.storageIssues) i.name],
  };
}

Future<Object?> _run(String step) async {
  switch (step) {
    case 'state':
      return _state();
    case 'update':
      final result = await _updater.update();
      return {
        'status': result.status.name,
        'releaseSeq': result.releaseSeq,
        'downloaded': result.downloaded,
      };
    case 'start-update': // not awaited: the page is killed in the middle
      _updater.update().ignore();
      return null;
    case 'seed-user':
      await HiveService.settingsBox.put('harnessFontScale', 1.3);
      await HiveService.localPrayersBox.put('harness-own', 'Мая малітва');
      await _store.ensureLoaded(const ['songs']);
      return null;
    case 'ready': // stop the durable commit right after the READY marker
    case 'staged':
      await _store.ensureLoaded(const ['days']);
      await _store.commit(
        {
          'days': _store.collection('days').planReplaceAll({
            'ready-only': {'id': 'ready-only', '_date': '01.01'},
          }, DateTime.now().millisecondsSinceEpoch),
        },
        DateTime.now().millisecondsSinceEpoch,
        generation: {
          ..._store.activeGeneration!,
          'releaseSeq': 90,
          'manifestSha': 'f' * 64,
        },
        stopAfter: step == 'ready'
            ? ContentCommitPhase.ready
            : ContentCommitPhase.staged,
      );
      return _state();
    case 'catalog':
      final catalog = await _updater.prayerCatalog();
      return {
        'releaseSeq': catalog.releaseSeq,
        'tagRevision': catalog.tagRevision,
        'prayers': catalog.prayers.keys.toList()..sort(),
        'categories': catalog.categories.keys.toList()..sort(),
        'tagRefs': [
          for (final row in [
            ...catalog.prayers.values,
            ...catalog.categories.values,
          ])
            if (row['prayerTagRefs'] != null) row['id'],
        ],
      };
    case 'access':
      return runAccessRevocation(_updater);
    case 'close':
      await _store.idle();
      await Hive.close();
      return null;
  }
  throw ArgumentError(step);
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
  await HiveService.init();
  _v1 = ((JSString step) {
    return () async {
      try {
        return jsonEncode({'ok': await _run(step.toDart)}).toJS;
      } on ReleaseV1Error catch (error) {
        return jsonEncode({'code': error.code, 'message': error.message}).toJS;
      } catch (error) {
        return jsonEncode({'code': 'other', 'message': '$error'}).toJS;
      }
    }().toJS;
  }).toJS;
}
