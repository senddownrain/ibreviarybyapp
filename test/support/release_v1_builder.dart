// Synthetic full 13-collection V1 releases built with the parity-checked
// Dart encoder, and an in-memory Hosting root to serve them.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mybrev_flutter/content/release_v1/codec.dart';
import 'package:mybrev_flutter/content/release_v1/errors.dart';
import 'package:mybrev_flutter/content/release_v1/format.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';
import 'package:mybrev_flutter/content/release_v1/lookup.dart';
import 'package:mybrev_flutter/content/release_v1/transport.dart';
import 'package:mybrev_flutter/content/release_v1/verifier.dart';

typedef Records = Map<String, Map<String, Map<String, dynamic>>>;

/// Path → bytes of a pretend Hosting root; `current.json` is mutable.
class FakeTransport implements ReleaseV1Transport {
  final Map<String, Uint8List> files = {};
  final List<String> requests = [];
  final Map<String, Uint8List> corrupt = {};

  @override
  Future<Uint8List> fetch(
    String path, {
    required int maxBytes,
    bool revalidate = false,
  }) async {
    requests.add(path);
    expect(kReleaseV1PathPattern.hasMatch(path), isTrue, reason: path);
    final bytes = corrupt[path] ?? files[path];
    if (bytes == null) throw const ReleaseV1Error('transport', 'HTTP 404');
    if (bytes.length > maxBytes) {
      throw const ReleaseV1Error('limit', 'Artifact exceeds its limit');
    }
    return bytes;
  }

  int get objectRequests =>
      requests.where((path) => path.startsWith('objects/')).length;
}

class Release {
  Release(this.seq, this.manifestSha, this.pointer, this.files);
  final int seq;
  final String manifestSha;
  final Uint8List pointer;
  final Map<String, Uint8List> files;

  void publish(FakeTransport transport) {
    transport.files.addAll(files);
    transport.files['current.json'] = pointer;
  }
}

Release build(
  Records records, {
  required int seq,
  Release? parent,
  int? restores,
  int? tagRevision,
  Map<String, dynamic>? requires,
  Records? lookupOf,
  String publishedAt = '2026-12-11T10:00:00.000Z',
}) {
  final files = <String, Uint8List>{};
  Map<String, dynamic> add(Object value) {
    final bytes = jcsBytes(value);
    final sha = sha256Hex(bytes);
    files[objectPath(sha)] = bytes;
    return {'sha256': sha, 'bytes': bytes.length};
  }

  final collections = <String, dynamic>{};
  final digests = <String, String>{};
  for (final name in kReleaseV1Collections) {
    final rows = records[name] ?? const {};
    final groups = <String, Map<String, Map<String, dynamic>>>{};
    for (final MapEntry(:key, :value) in rows.entries) {
      (groups[partitionOf(key, kReleaseV1ProfileA[name]!)] ??= {})[key] = value;
    }
    final partitions = groups.keys.toList()..sort();
    digests[name] = collectionDigest(rows);
    collections[name] = {
      'count': rows.length,
      'digest': digests[name],
      'objects': [
        for (final partition in partitions)
          {
            ...add(encodeShard(name, partition, groups[partition]!)),
            'partition': partition,
            'count': groups[partition]!.length,
          },
      ],
    };
  }
  final manifest = jcsBytes({
    'schemaVersion': 1,
    'releaseSeq': seq,
    'parent': parent == null
        ? null
        : {'releaseSeq': parent.seq, 'sha256': parent.manifestSha},
    'publishedAt': publishedAt,
    'requires':
        requires ??
        {
          'minReaderVersion': 1,
          'codecVersions': [1],
          'liturgyDataVersion': 1,
        },
    'collections': collections,
    'lookup': add(makeLookup(lookupOf ?? records)),
    'contentVersion': contentVersionOf(digests, tagRevision),
    'catalogTagRevision': ?tagRevision,
    'restoresReleaseSeq': ?restores,
  });
  final sha = sha256Hex(manifest);
  files[releasePath(seq, sha)] = manifest;
  final pointer = jcsBytes({
    'schemaVersion': 1,
    'releaseSeq': seq,
    'manifest': {'sha256': sha, 'bytes': manifest.length},
  });
  return Release(seq, sha, pointer, files);
}

Records corpus({String antiphon = 'Ant. 1', bool withPrayer = true}) => {
  'days': {
    for (var i = 1; i <= 20; i++)
      'day-$i': {
        'id': 'day-$i',
        '_date': '${i.toString().padLeft(2, '0')}.12',
        'laudesAnt1': i == 3 ? antiphon : 'Ant. ${'Хвала Богу. ' * 4}$i',
      },
    'office-for-dead': {'id': 'office-for-dead', 'title': 'За памерлых'},
  },
  'readings': {
    'r-1': {
      'id': 'r-1',
      '_date': '25.12',
      '_dayIds': ['day-1'],
      'title': 'Слова Божага ${'ў' * 40}',
    },
  },
  'liturgicalProperTexts': {
    'p-1': {
      'id': 'p-1',
      '_date': '08.12',
      '_schema': 2,
      '_celebrationId': 'cel-1',
    },
  },
  'liturgicalTemplates': {
    't-1': {'id': 't-1', '_kind': 'common', 'title': 'Template'},
  },
  'invitatoriums': {
    'i-1': {'id': 'i-1', 'invitatoriumAnt': 'Invitatory'},
  },
  'completoriums': {
    'c-1': {'id': 'c-1', '_periodType': 'any', 'compAnt1': 'Compline'},
  },
  'liturgicalCalendarMeta': {
    'current': {'id': 'current', 'schemaVersion': 1, 'revision': 2},
  },
  'liturgicalCelebrations': {
    'cel-1': {
      'id': 'cel-1',
      'rank': 'feast',
      'scope': 'universal',
      'title': 'Свята',
      'dateRule': {'type': 'fixed', 'month': 12, 'day': 8},
    },
  },
  'liturgicalDioceseOverrides': {},
  'liturgicalYearOverrides': {},
  'liturgicalOrdoNotes': {
    'n-1': {
      'id': 'n-1',
      'title': 'Note',
      'selector': {'date': '08.12'},
      'scope': {'level': 'universal'},
    },
  },
  'prayers': {
    'pr-1': {
      'id': 'pr-1',
      'title': 'Ойча наш',
      'categoryIds': ['cat-1'],
    },
    if (withPrayer)
      'pr-2': {
        'id': 'pr-2',
        'title': 'Багародзіца',
        'categoryIds': ['cat-1'],
      },
  },
  'prayerCategories': {
    'cat-1': {'id': 'cat-1', 'name': 'Асноўныя', 'comment': 'Каментар'},
  },
};
