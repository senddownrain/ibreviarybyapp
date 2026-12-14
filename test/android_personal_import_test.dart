import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/bible_personal/bible_highlight_store.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_store.dart';
import 'package:mybrev_flutter/models/prayer.dart';
import 'package:mybrev_flutter/services/android_personal_import.dart';
import 'package:mybrev_flutter/services/hive_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('mybrev/android-personal-v71');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory dir;
  Future<void> start() async {
    await HiveService.init(path: dir.path);
    await HiveBiblePersonalBox.open();
  }

  BiblePersonalState personal() => BiblePersonalStore(
    HiveBiblePersonalBox(Hive.box<String>(kBiblePersonalBoxName)),
  ).read();
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('upgrade71-');
    await start();
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test(
    'Android v71 channel: partial pages, retry, durable completion, no resurrection',
    () async {
      final settings = HiveService.settingsBox;
      await settings.put(
        'userCategories',
        '[{"id":"mine","name":"Existing","tags":[]}]',
      );
      await settings.put('bibleHighlight:ru:jo:3', {'2': 'rose'});
      var interrupted = true;
      var reads = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        reads++;
        if (call.arguments != 0) {
          if (interrupted) throw PlatformException(code: 'LEGACY_READ');
          return [];
        }
        if (call.method == 'prayers') {
          return [
            {'id': '2', 'title': 'А', 'text': 'радок\nдва', 'tag': 'added_one'},
            {'id': '4', 'title': 'Б', 'text': 'abc', 'tag': 'Family'},
            {'id': '5', 'title': 'В', 'text': 'def', 'tag': 'Family'},
          ];
        }
        return [
          for (var i = 0; i < 6; i++)
            {
              'id': '${i + 1}',
              'book': 'Иоанн',
              'chapter': '3',
              'verse': '${i + 11}',
              'bookmark': '1',
              'bookmarkTime': '1700000000000',
              'note': i == 5 ? 'Мой\nтэкст' : null,
              'noteTime': '1700000000001',
              'color':
                  '${[0x7f060000, 0x7f060002, 0x7f060003, 0x7f060004, 0x7f060006, 0x7f060005][i]}',
              'colorTime': '1700000000002',
            },
        ];
      });
      await importAndroidPersonalData();
      expect(settings.get('android71.prayers.done'), isNull);
      expect(settings.get('android71.bible.done'), isNull);
      expect(personal().notes, hasLength(1));
      await Hive.close();
      await start();
      interrupted = false;
      await importAndroidPersonalData();
      await Hive.close();
      await start();
      final previous = reads;
      await importAndroidPersonalData();
      expect(reads, previous);
      final local = HiveService.localPrayersBox;
      expect(local.length, 3);
      const id = 'local_android71_2';
      final prayer = Prayer.fromMap(
        Map<String, dynamic>.from(local.get(id)),
        id,
      );
      expect(prayer.isLocal, isTrue);
      expect(prayer.body, 'радок\nдва');
      final loaded = HiveService.settingsBox;
      final cats = jsonDecode(loaded.get('userCategories')) as List;
      expect(cats.map((c) => c['name']), ['Existing', 'Family']);
      final links = jsonDecode(loaded.get('prayerCategoryMap'));
      expect(links['local_android71_4'], [cats.last['id']]);
      expect(links['local_android71_5'], [cats.last['id']]);
      final state = personal();
      expect(state.bookmarks.length, 6);
      expect(state.notes.single.body, 'Мой\nтэкст');
      expect(state.notes.single.anchor.key, 'ru:jo:3:16');
      expect(
        state.notes.single.createdAt.millisecondsSinceEpoch,
        1700000000001,
      );
      expect(
        state.bookmarks.first.createdAt.millisecondsSinceEpoch,
        1700000000000,
      );
      expect(
        state.highlightTimes['ru:jo:3']![11]!.millisecondsSinceEpoch,
        1700000000002,
      );
      expect(BibleHighlightStore(loaded).readAll()['ru:jo:3'], {
        2: 'rose',
        11: 'sky',
        12: 'v71-gray',
        13: 'leaf',
        14: 'v71-purple',
        15: 'amber',
      });
      await local.delete(id);
      await importAndroidPersonalData();
      expect(local.containsKey(id), isFalse);
    },
  );

  test(
    'missing prayer DB does not suppress Bible and a failed Bible retries independently',
    () async {
      await importAndroidPersonalData(
        read: (name, after) async {
          if (name == 'prayers') return null;
          throw const FormatException();
        },
      );
      expect(HiveService.settingsBox.get('android71.prayers.done'), true);
      expect(HiveService.settingsBox.get('android71.bible.done'), isNull);
      await importAndroidPersonalData(
        read: (name, after) async {
          expect(name, 'bible');
          if (after != 0) return [];
          return [
            {
              'id': '1',
              'book': 'Плач Иеремии',
              'chapter': '5',
              'verse': '94',
              'bookmark': '1',
            },
            {
              'id': '2',
              'book': 'Псалтирь',
              'chapter': '121',
              'verse': '10',
              'bookmark': '1',
            },
            {
              'id': '3',
              'book': 'Псалтирь',
              'chapter': '114',
              'verse': '8',
              'bookmark': '1',
            },
            {
              'id': '4',
              'book': 'Иона',
              'chapter': '1',
              'verse': '2',
              'bookmark': '1',
            },
          ];
        },
      );
      expect(
        personal().bookmarks.map((b) => b.anchor.key),
        unorderedEquals([
          'ru:bar:6:72',
          'ru:ps:121:9',
          'ru:ps:114:8,9',
          'ru:jn:1:2',
        ]),
      );
    },
  );

  test(
    'an unmapped resource never loses a note or blocks later rows',
    () async {
      await importAndroidPersonalData(
        read: (name, after) async {
          if (name == 'prayers' || after != 0) return [];
          return [
            {
              'id': '1',
              'book': 'Иоанн',
              'chapter': '3',
              'verse': '15',
              'color': '9999',
              'note': 'Keep',
            },
            {
              'id': '2',
              'book': 'Иоанн',
              'chapter': '3',
              'verse': '16',
              'bookmark': '1',
            },
          ];
        },
      );
      expect(personal().notes.single.body, 'Keep');
      expect(personal().bookmarks.single.anchor.key, 'ru:jo:3:16');
      expect(HiveService.settingsBox.get('android71.bible.done'), isNull);
    },
  );

  const fixture = String.fromEnvironment('ANDROID71_SQLITE_ROWS');
  if (fixture.isNotEmpty) {
    test(
      'locally exported SQL pages from the Play 71 Bible and DEX prayers schema',
      () async {
        final rows = jsonDecode(await File(fixture).readAsString()) as Map;
        await importAndroidPersonalData(
          read: (name, after) async => (rows[name] as List)
              .where((r) => int.parse(r['id']) > after)
              .take(128)
              .map((r) => Map<String, String?>.from(r))
              .toList(),
        );
        await Hive.close();
        await start();
        final state = personal();
        expect(state.unreadable, 0);
        expect(state.bookmarks.length, rows['bible'].length);
        expect(state.notes.length, rows['bible'].length);
        expect(state.notes.map((n) => n.anchor.bookId).toSet().length, 73);
        expect(HiveService.localPrayersBox.length, 2);
        expect(HiveService.settingsBox.get('android71.bible.done'), true);
      },
    );
  }
}
