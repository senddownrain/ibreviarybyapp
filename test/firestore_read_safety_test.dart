import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_firestore_platform_interface/cloud_firestore_platform_interface.dart'
    as platform;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mybrev_flutter/content/content_updater.dart';
import 'package:mybrev_flutter/providers/priest_access_provider.dart';
import 'package:mybrev_flutter/services/access_sets_v2_gateway.dart';
import 'package:mybrev_flutter/services/firebase_priest_access.dart';
import 'package:mybrev_flutter/services/priest_access_gateway.dart';

import 'access_sets_v2_test.dart' show TestAccessSets;
import 'priest_access_test.dart' show MemoryStorage, SparkGateway;

typedef _Read = ({String collection, List<String>? ids, int? limit});

class _App extends Fake implements FirebaseApp {
  _App(this.name);

  @override
  final String name;
}

class _Firestore extends platform.FirebaseFirestorePlatform {
  static int _nextApp = 0;
  late final client = _createClient();
  final rows = <String, Map<String, Map<String, dynamic>>>{};
  final requests = <_Read>[];
  final delivered = <String, int>{};
  int? failRequest;
  String? cachedCollection;
  Future<void>? categoryDelay;

  FirebaseFirestore _createClient() {
    platform.FirebaseFirestorePlatform.instance = this;
    return FirebaseFirestore.instanceFor(app: _App('b3-${++_nextApp}'));
  }

  @override
  platform.FirebaseFirestorePlatform delegateFor({
    required FirebaseApp app,
    required String databaseId,
  }) => this;

  @override
  platform.CollectionReferencePlatform collection(String collectionPath) =>
      _Query(this, collectionPath);
}

class _Query extends platform.CollectionReferencePlatform {
  _Query(this.db, String path, {this.ids, this.maxDocuments})
    : super(db, path) {
    parameters['where'] = <List<dynamic>>[];
  }

  final _Firestore db;
  final List<String>? ids;
  final int? maxDocuments;

  @override
  platform.QueryPlatform where(List<List<dynamic>> conditions) {
    final condition = conditions.single;
    expect(condition[0], FieldPath.documentId);
    expect(condition[1], 'in');
    return _Query(db, path, ids: (condition[2] as List).cast<String>());
  }

  @override
  platform.QueryPlatform limit(int limit) =>
      _Query(db, path, ids: ids, maxDocuments: limit);

  @override
  Future<platform.QuerySnapshotPlatform> get([
    GetOptions options = const GetOptions(),
  ]) async {
    expect(options.source, Source.server);
    db.requests.add((collection: path, ids: ids, limit: maxDocuments));
    if (db.failRequest == db.requests.length) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );
    }
    if (path == 'prayerCategories') await db.categoryDelay;
    final matches = (db.rows[path] ?? const {}).entries.where(
      (row) => ids == null || ids!.contains(row.key),
    );
    final selected = maxDocuments == null
        ? matches
        : matches.take(maxDocuments!);
    final cached = db.cachedCollection == path;
    final metadata = platform.PigeonSnapshotMetadata(
      hasPendingWrites: false,
      isFromCache: cached,
    );
    final docs = [
      for (final row in selected)
        platform.DocumentSnapshotPlatform(
          db,
          '$path/${row.key}',
          row.value,
          metadata,
        ),
    ];
    db.delivered.update(
      path,
      (previous) => previous + docs.length,
      ifAbsent: () => docs.length,
    );
    return platform.QuerySnapshotPlatform(
      docs,
      [],
      platform.SnapshotMetadataPlatform(false, cached),
    );
  }
}

class _PublicGateway extends SparkGateway implements PrayerTagRevisions {
  _PublicGateway(this.client);

  final FirebasePriestAccess client;
  int revisionReads = 0;

  @override
  Future<PrayerAccessContent> publicContent() => client.publicContent();

  @override
  Future<int> publicPrayerTagRevision() async {
    revisionReads++;
    return 17;
  }

  @override
  Future<Map<String, int>> protectedPrayerTagRevisions(
    Set<String> sets, {
    bool legacy = false,
  }) async => const {};
}

class _PagedAccess extends TestAccessSets {
  _PagedAccess(int count) {
    indexes['marian'] = [
      for (var index = 0; index < count; index++)
        'p-${index.toString().padLeft(3, '0')}',
    ];
    indexes['priest'] = indexes['marian']!.take(1).toList();
  }

  bool failSecondPage = false;
  final prayerPageSizes = <int>[];

  @override
  Future<AccessIndexPage> listIds(
    AccessContentKind kind,
    String setId, {
    int pageSize = 50,
    String? after,
  }) async {
    expect(pageSize, 25);
    pages.add((kind, setId, after));
    if (kind == AccessContentKind.categories) {
      return (ids: const <String>[], cursor: null);
    }
    if (failSecondPage && after != null) {
      throw const PriestAccessException('QUOTA_EXHAUSTED');
    }
    final page = indexes[setId]!
        .where((id) => after == null || id.compareTo(after) > 0)
        .take(pageSize)
        .toList();
    prayerPageSizes.add(page.length);
    return (ids: page, cursor: page.length == pageSize ? page.last : null);
  }
}

Map<String, Map<String, dynamic>> _prayers(int count) => {
  for (var index = 0; index < count; index++)
    'p-$index': {'title': 'Prayer $index'},
};

void main() {
  test(
    'manifest IDs have explicit batch limits and no duplicate reads',
    () async {
      final db = _Firestore()..rows['prayers'] = _prayers(80);
      final requested = db.rows['prayers']!.keys.take(61).toList();
      final remote = FirestoreContentRemote(db.client);

      final result = await remote.fetchDocuments('prayers', [
        ...requested,
        requested.first,
      ]);

      expect(result.keys, unorderedEquals(requested));
      expect(db.requests.map((request) => request.limit), [30, 30, 1]);
      expect(db.requests.expand((request) => request.ids!), requested);
      expect(db.delivered, {'prayers': 61});
      expect(await remote.fetchDocuments('prayers', []), isEmpty);
      expect(db.requests, hasLength(3));
      final missing = await remote.fetchDocuments('prayers', ['missing']);
      expect(missing, isEmpty);
      expect(db.requests.last.limit, 1);
    },
  );

  test('failure at the batch boundary stops the manifest download', () async {
    final db = _Firestore()
      ..rows['prayers'] = _prayers(61)
      ..failRequest = 2;
    await expectLater(
      FirestoreContentRemote(
        db.client,
      ).fetchDocuments('prayers', db.rows['prayers']!.keys.toList()),
      throwsA(isA<FirebaseException>()),
    );
    expect(db.requests.map((request) => request.limit), [30, 30]);
    expect(db.delivered, {'prayers': 30});
  });

  test(
    'unusable category snapshot skips the full public prayer read',
    () async {
      for (final fromCache in [false, true]) {
        final db = _Firestore()
          ..rows['prayers'] = _prayers(80)
          ..rows['prayerCategories'] = _prayers(3)
          ..failRequest = fromCache ? null : 1
          ..cachedCollection = fromCache ? 'prayerCategories' : null;
        final gateway = FirebasePriestAccess(publicDb: db.client);
        addTearDown(gateway.close);

        await expectLater(
          gateway.publicContent(),
          throwsA(isA<PriestAccessException>()),
        );

        expect(db.requests.map((request) => request.collection), [
          'prayerCategories',
        ]);
        expect(db.delivered['prayers'], isNull);
      }
    },
  );

  testWidgets('a late category result cannot start the second request', (
    tester,
  ) async {
    final blocked = Completer<void>();
    final db = _Firestore()..categoryDelay = blocked.future;
    final gateway = FirebasePriestAccess(publicDb: db.client);
    Object? failure;
    unawaited(
      gateway.publicContent().then<void>(
        (_) {},
        onError: (Object error) {
          failure = error;
        },
      ),
    );

    await tester.pump(const Duration(seconds: 16));
    expect(failure, isA<PriestAccessException>());
    blocked.complete();
    await tester.pump();
    await gateway.close();

    expect(db.requests.map((request) => request.collection), [
      'prayerCategories',
    ]);
  });

  test(
    'public catalog remains complete and a fresh visit only checks revision',
    () async {
      final db = _Firestore()
        ..rows['prayers'] = {
          ..._prayers(80),
          'restricted': {'categoryId': 'restricted'},
        }
        ..rows['prayerCategories'] = {
          'restricted': {'priestOnly': true},
        };
      final client = FirebasePriestAccess(publicDb: db.client);
      addTearDown(client.close);
      final gateway = _PublicGateway(client);
      var commits = 0;
      final controller = PriestAccessController(
        gateway,
        MemoryStorage(),
        persistPublic: (_) async => commits++,
      );
      addTearDown(controller.dispose);

      await controller.initialize();
      expect(
        controller.state.publicContent!.prayers.keys,
        unorderedEquals(_prayers(80).keys),
      );
      expect(controller.state.publicContent!.categories, isEmpty);
      expect(db.requests.map((request) => request.collection), [
        'prayerCategories',
        'prayers',
      ]);
      expect(db.delivered, {'prayers': 81, 'prayerCategories': 1});
      expect(gateway.revisionReads, 2);

      await controller.refresh();
      expect(db.requests, hasLength(2));
      expect(gateway.revisionReads, 3);
      expect(commits, 1);
    },
  );

  test(
    'empty public snapshots still return both complete collections',
    () async {
      final db = _Firestore();
      final gateway = FirebasePriestAccess(publicDb: db.client);
      addTearDown(gateway.close);
      final snapshot = await gateway.publicContent();
      expect(snapshot.prayers, isEmpty);
      expect(snapshot.categories, isEmpty);
      expect(db.delivered, {'prayerCategories': 0, 'prayers': 0});
    },
  );

  const public = PrayerAccessContent({}, {});
  for (final (count, pages) in [
    (0, [0, 0]),
    (25, [25, 0, 1]),
    (53, [25, 25, 3, 1]),
  ]) {
    test(
      'Access Sets keeps all $count IDs and reuses duplicate payloads',
      () async {
        final gateway = _PagedAccess(count);
        addTearDown(gateway.events.close);
        final catalog = IndexedAccessSetsCatalog(
          gateway,
        ).open({'marian', 'priest'}, () => true);

        final first = await catalog.load(public);
        expect(first.prayers.keys, unorderedEquals(gateway.indexes['marian']!));
        expect(gateway.prayerPageSizes, pages);
        expect(gateway.reads, hasLength(count));

        final repeat = await catalog.load(public);
        expect(repeat.prayers.keys, unorderedEquals(first.prayers.keys));
        expect(gateway.reads, hasLength(count));
      },
    );
  }

  test('Access Sets stops before later pages on a page error', () async {
    final gateway = _PagedAccess(53)..failSecondPage = true;
    addTearDown(gateway.events.close);
    final catalog = IndexedAccessSetsCatalog(
      gateway,
    ).open({'marian', 'priest'}, () => true);

    await expectLater(
      catalog.load(public),
      throwsA(
        isA<PriestAccessException>().having(
          (error) => error.code,
          'code',
          'QUOTA_EXHAUSTED',
        ),
      ),
    );
    expect(
      gateway.pages.where((page) => page.$1 == AccessContentKind.prayers),
      [
        (AccessContentKind.prayers, 'marian', null),
        (AccessContentKind.prayers, 'marian', 'p-024'),
      ],
    );
    expect(gateway.reads, hasLength(25));
  });
}
