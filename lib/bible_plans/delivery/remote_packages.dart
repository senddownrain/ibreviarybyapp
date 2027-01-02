import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:mybrev_flutter/bible_plans/domain/catalog.dart';
import 'package:mybrev_flutter/bible_plans/domain/catalog_schema.dart';
import 'package:mybrev_flutter/bible_plans/domain/strict_json.dart';
import 'package:mybrev_flutter/content/release_v1/transport.dart';

final remoteBiblePackagesProvider = Provider<RemoteBiblePackages?>(
  (ref) => null,
);

/// Only a user action starts a request. The pointer is trusted exclusively
/// on the fixed DEV Hosting origin, without redirects or runtime overrides.
class RemoteBiblePackages {
  RemoteBiblePackages(this.store, this.client, this.accept, this.cleanup);
  final Future<void> Function() cleanup;
  final BiblePackageStore store;
  final http.Client client;
  final Future<void> Function(int seq, String root) accept;
  static final _root = Uri.parse(
    'https://malitounik-dev.web.app/bible-plans/v2/',
  );
  Future<Uint8List> _get(String path, int max, {bool fresh = false}) =>
      fetchTrustedArtifact(
        client,
        _root,
        path,
        maxBytes: max,
        revalidate: fresh,
        timeout: const Duration(seconds: 20),
      );
  Future<Uint8List> _object(String sha, int limit) {
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(sha)) throw const FormatException();
    return _get('objects/$sha.json', limit);
  }

  BiblePackageIndex? _active;
  Future<BiblePackageIndex> list() async {
    final raw = planObject(
      decodeBiblePlanJson(await _get('current.json', 4096, fresh: true)),
      '',
    );
    planFields(raw, '', {'format', 'seq', 'root', 'corpus'});
    final seq = raw['seq'];
    if (raw['format'] != 2 ||
        seq is! int ||
        seq < 1 ||
        raw['corpus'] != store.corpus.corpusSha256) {
      throw const FormatException();
    }
    final root = raw['root'] as String;
    final index = await BiblePackageIndex.open(root, _object, store.corpus);
    await accept(seq, root);
    return _active = index;
  }

  Future<void> install(BiblePackageIndex index, String id) async {
    if (!identical(index, _active)) throw const FormatException();
    await store.install(index, id, _object, requireComplete: true);
    try {
      await cleanup();
    } catch (_) {
      // Retain unreachable objects for a later pass on any read failure.
    }
  }
}
