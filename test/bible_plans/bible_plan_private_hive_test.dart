@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/bible_plans/platform/bible_plan_private_storage.dart';
import 'package:mybrev_flutter/bible_plans/platform/fake_bible_plan_private_storage.dart';

void main() {
  test(
    'fixture box reopens with its key and preserves data on key failure',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'bible-plan-test-',
      );
      addTearDown(() async {
        await Hive.close();
        await directory.delete(recursive: true);
      });
      final key = Uint8List(32);
      final fixture = FakeBiblePlanPrivateStorage(
        BiblePlanStorageReady(path: directory.path, hiveKey: key),
      );
      final access = await fixture.resolve() as BiblePlanStorageReady;
      const boxName = 'bible_plan_fixture';
      const note = 'synthetic local note';

      Future<Box<String>> open(BiblePlanStorageReady storage) => Hive.openBox(
        boxName,
        path: storage.path,
        encryptionCipher: storage.encryptionCipher,
        crashRecovery: false,
      );

      final box = await open(access);
      await box.put('note', note);
      await box.flush();
      final file = File(box.path!);
      await box.close();
      final original = await file.readAsBytes();
      expect(String.fromCharCodes(original), isNot(contains(note)));

      final wrongKey = Uint8List.fromList(List.filled(32, 1));
      final wrongAccess = BiblePlanStorageReady(
        path: directory.path,
        hiveKey: wrongKey,
      );
      // Hive 2.2.3 reports a failed open to the caller and to its internal
      // future for concurrent openers. Observe both failure paths.
      await Future.wait([
        expectLater(open(wrongAccess), throwsA(isA<HiveError>())),
        expectLater(open(wrongAccess), throwsA(isA<HiveError>())),
      ]);
      expect(await file.readAsBytes(), orderedEquals(original));

      final reopened = await open(
        BiblePlanStorageReady(path: directory.path, hiveKey: key),
      );
      expect(reopened.get('note'), note);
      await reopened.close();
    },
  );
}
