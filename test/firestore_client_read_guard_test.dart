import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Firestore reads stay at the reviewed client call sites', () {
    final firestoreDependency = RegExp(
      r'package:cloud_firestore(?:_platform_interface|_web)?/|'
      r'firestore\.googleapis\.com|\bpart\s+of\s+[^;]*firebase_priest_access\.dart',
    );
    final readOperation = RegExp(
      r'\.\s*(collection|collectionGroup|get|snapshots|count|aggregate|namedQueryGet)\s*\('
      r'|\b(_get|_query|runQuery)\s*\(',
    );
    // Include local lookalikes in these files so new SDK calls through an
    // intermediate variable or wrapper also change the inventory.
    const reviewed = {
      'lib/main.dart': <String, int>{},
      'lib/services/firebase_bootstrap.dart': <String, int>{},
      'lib/providers/calendar_provider.dart': <String, int>{},
      'lib/utils/firestore_cache.dart': <String, int>{},
      'lib/utils/retry.dart': <String, int>{},
      'lib/providers/admin_songbook_access_provider.dart': {
        'collection': 1,
        'snapshots': 1,
      },
      'lib/widgets/admin_songbook_login_section.dart': {
        'collection': 1,
        'get': 1,
      },
      'lib/content/content_updater.dart': {'collection': 6, 'get': 3},
      'lib/services/firebase_access_sets_v2.dart': {
        'collection': 2,
        '_query': 1,
        '_get': 6,
        'get': 1,
        'snapshots': 1,
      },
      'lib/services/firebase_priest_access.dart': {
        'collection': 6,
        '_query': 3,
        '_get': 7,
        'get': 5,
        'snapshots': 1,
      },
    };

    final checked = <String, String>{};
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll('\\', '/');
      final source = entity.readAsStringSync();
      if (!firestoreDependency.hasMatch(source) &&
          !reviewed.containsKey(path)) {
        continue;
      }
      expect(
        reviewed.keys,
        contains(path),
        reason: 'New Firestore client at $path',
      );
      final operations = <String, int>{};
      for (final match in readOperation.allMatches(source)) {
        final method = (match[1] ?? match[2])!;
        operations.update(method, (count) => count + 1, ifAbsent: () => 1);
      }
      expect(operations, reviewed[path], reason: 'Review read sites at $path');
      checked[path] = source.replaceAll(RegExp(r'\s+'), '');
    }
    expect(checked.keys, unorderedEquals(reviewed.keys));

    void requireRead(String path, String chain) {
      expect(checked[path], contains(chain), reason: 'Read contract at $path');
    }

    requireRead(
      'lib/content/content_updater.dart',
      '.collection(collection).where(FieldPath.documentId,whereIn:batch)'
          '.limit(batch.length).get(_server)',
    );
    requireRead(
      'lib/content/content_updater.dart',
      '.collection(kContentManifestCollection).doc(id).get(_server)',
    );
    requireRead(
      'lib/services/firebase_access_sets_v2.dart',
      r"varquery=_db.collection('accessSetsV2/$setId/${kind.name}')"
          '.orderBy([[FieldPath.documentId,false],]).limit(pageSize);'
          'if(after!=null)query=query.startAfter([after]);'
          r"finalpage=await_owner._query('index.${kind.name}',query);",
    );
    requireRead(
      'lib/services/firebase_access_sets_v2.dart',
      '.collection(kind.collection).doc(id)',
    );
    requireRead(
      'lib/services/firebase_access_sets_v2.dart',
      "'documents',kind.collection,id,],queryParameters:",
    );

    // Full public snapshots drive membership validation and deletion from
    // Hive. The legacy protected snapshots are gated by server authorization.
    const priestGateway = 'lib/services/firebase_priest_access.dart';
    requireRead(priestGateway, ".collection('prayers').get(_server)");
    requireRead(priestGateway, ".collection('prayerCategories').get(_server)");
    requireRead(
      priestGateway,
      "_query('legacy.prayers',_privateDb!.collection('priestProtectedPrayers'),)",
    );
    requireRead(
      priestGateway,
      "_query('legacy.categories',"
      "_privateDb!.collection('priestProtectedCategories'),)",
    );
    requireRead(priestGateway, ".collection('priestDeviceGrants').doc(uid)");
    requireRead(priestGateway, ".collection('priestProtectedPrayers').doc(id)");
    requireRead(
      'lib/providers/admin_songbook_access_provider.dart',
      ".collection('admins').doc(user.uid).snapshots(",
    );
    requireRead(
      'lib/widgets/admin_songbook_login_section.dart',
      ".collection('admins').doc(uid).get(",
    );
  });
}
