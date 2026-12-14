import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';
import 'package:mybrev_flutter/bible_personal/bible_highlight_store.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_models.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_store.dart';
import 'package:mybrev_flutter/models/prayer.dart';
import 'package:mybrev_flutter/repositories/bible_repository.dart';
import 'package:mybrev_flutter/services/hive_service.dart';

const _channel = MethodChannel('mybrev/android-personal-v71');
typedef Android71Row = Map<String, String?>;
typedef Android71Page =
    Future<List<Android71Row>?> Function(String source, int after);

Future<List<Android71Row>?> _read(String source, int after) async {
  final rows = await _channel.invokeListMethod<Object?>(source, after);
  return rows?.map((row) => Map<String, String?>.from(row as Map)).toList();
}

// DataBase and DataBaseBible are independent. Never mark either complete on
// unavailable storage, a failed read, or a failed write. A restart can replay
// the same pages without replacing edits or adding a second copy.
Future<void> importAndroidPersonalData({Android71Page read = _read}) async {
  final issues = HiveService.storageIssues;
  if (issues.contains(StorageIssue.settingsVolatile)) return;
  final settings = HiveService.settingsBox;
  for (final source in ['prayers', 'bible']) {
    final marker = 'android71.$source.done';
    if (settings.get(marker) == true) continue;
    if (source == 'prayers' &&
        issues.contains(StorageIssue.localPrayersVolatile)) {
      continue;
    }
    if (source == 'bible' && !Hive.isBoxOpen(kBiblePersonalBoxName)) continue;
    try {
      int after = 0;
      _BibleImport? bible;
      while (true) {
        final rows = await read(source, after);
        if (rows == null) {
          if (after != 0) throw const FormatException('Source disappeared');
          break;
        }
        if (rows.isEmpty) break;
        for (final row in rows) {
          final id = int.parse(row['id']!);
          if (id <= after) throw const FormatException('Invalid source order');
          after = id;
        }
        if (source == 'prayers') {
          await _prayers(rows, settings);
        } else {
          bible ??= await _BibleImport.open();
          await bible.save(rows, settings);
        }
      }
      await settings.flush();
      if (source == 'prayers') {
        await HiveService.localPrayersBox.flush();
      } else {
        await Hive.box<String>(kBiblePersonalBoxName).flush();
      }
      if (bible?.unresolved == true) {
        debugPrint('[Android71] unresolved Bible references or colors');
        continue;
      }
      await settings.put(marker, true);
      await settings.flush();
    } catch (_) {
      // No personal content or SQL in logs. Original files remain read-only.
      debugPrint('[Android71] $source import deferred');
    }
  }
}

Future<void> _prayers(List<Android71Row> rows, Box settings) async {
  final box = HiveService.localPrayersBox;
  final categories =
      jsonDecode(settings.get('userCategories', defaultValue: '[]') as String)
          as List;
  final links =
      jsonDecode(
            settings.get('prayerCategoryMap', defaultValue: '{}') as String,
          )
          as Map;
  final additions = <String, Map<String, dynamic>>{};
  bool changed = false;
  for (final row in rows) {
    final id = 'local_android71_${row['id']}';
    if (!box.containsKey(id)) {
      additions[id] = Prayer(
        id: id,
        title: row['title'] ?? '',
        body: row['text'] ?? '',
        textFormat: 'mybrev-markdown',
        isLocal: true,
      ).toMap();
    }
    // Constants.ADDED_TAG is a technical marker for all user prayers.
    final tag = row['tag']?.trim() ?? '';
    if (tag.isEmpty || tag == 'added_one') continue;
    var category = categories.where((c) => c['name'] == tag).firstOrNull;
    if (category == null) {
      category = {
        'id': 'android71_${row['id']}',
        'name': tag,
        'tags': <String>[],
      };
      categories.add(category);
    }
    final ids = links[id] ??= <String>[];
    if (!ids.contains(category['id'])) ids.add(category['id']);
    changed = true;
  }
  if (changed) {
    await settings.putAll({
      'userCategories': jsonEncode(categories),
      'prayerCategoryMap': jsonEncode(links),
    });
  }
  if (additions.isNotEmpty) await box.putAll(additions);
}

// Resource IDs from the original Play bundle, never the new R.color.
// _red denotes a note alone in ChapterActivity, not a user highlight.
const _colors = {
  0x7f060000: 'sky',
  0x7f060002: 'v71-gray',
  0x7f060003: 'leaf',
  0x7f060004: 'v71-purple',
  0x7f060006: 'amber',
};

class _BibleImport {
  _BibleImport(this.box, this.books, this.bookmarks);
  final Box<String> box;
  final Map<String, String> books;
  final Set<String> bookmarks;
  bool unresolved = false;

  static Future<_BibleImport> open() async {
    await BibleRepository.ensureVersion('ru');
    final box = Hive.box<String>(kBiblePersonalBoxName);
    final state = BiblePersonalStore(HiveBiblePersonalBox(box)).read();
    return _BibleImport(box, {
      for (final book in BibleRepository.getBooks('ru')) book.name: book.id,
      'Судей': 'jud',
      'Ездры': 'ezr',
      'Песнь Песней': 'so',
      'Премудрость': 'wis',
      'Сираха': 'sir',
      'Матфей': 'mt',
      'Марк': 'mk',
      'Лука': 'lk',
      'Иоанн': 'jo',
      'Деяния': 'act',
    }, state.bookmarks.map((b) => b.anchor.key).toSet());
  }

  static DateTime _date(String? value) => DateTime.fromMillisecondsSinceEpoch(
    int.tryParse(value ?? '') ?? 0,
    isUtc: true,
  );

  Future<void> save(List<Android71Row> rows, Box settings) async {
    final personal = <String, String>{};
    final highlights = <String, Map>{};
    final times = <String, Map>{};
    for (final row in rows) {
      var book = books[row['book']];
      var chapter = int.tryParse(row['chapter'] ?? '');
      var verse = int.tryParse(row['verse'] ?? '');
      if (book == null ||
          chapter == null ||
          chapter < 1 ||
          verse == null ||
          verse < 1) {
        unresolved = true;
        continue;
      }
      // The Letter of Jeremiah moved to Baruch. Ps 114:8 was split.
      // Ps 121 counted its title as verse 1; retain title notes at chapter level.
      if (book == 'lm' && chapter == 5 && verse > 22) {
        book = 'bar';
        chapter = 6;
        verse -= 22;
      }
      if (book == 'ps' && chapter == 121) verse--;
      final verses = [
        if (verse > 0) verse,
        if (book == 'ps' && chapter == 114 && verse == 8) 9,
      ];
      final anchor = BibleAnchor(
        versionId: 'ru',
        bookId: book,
        chapter: chapter,
        verses: verses,
      );
      final id = "android71_${row['id']}";
      if (row['bookmark'] == '1' &&
          bookmarks.add(anchor.key) &&
          !box.containsKey('b:$id')) {
        final t = _date(row['bookmarkTime']);
        personal['b:$id'] = jsonEncode(
          BibleBookmark(
            id: id,
            anchor: anchor,
            createdAt: t,
            updatedAt: t,
          ).toMap(),
        );
      }
      final note = row['note'];
      if (note != null && note.trim().isNotEmpty && !box.containsKey('n:$id')) {
        final t = _date(row['noteTime']);
        personal['n:$id'] = jsonEncode(
          BibleNote(
            id: id,
            anchor: anchor,
            body: note,
            createdAt: t,
            updatedAt: t,
          ).toMap(),
        );
      }
      final raw = row['color']?.trim() ?? '';
      if (raw.isEmpty) continue;
      final resource = int.tryParse(raw);
      if (resource == 0x7f060005) continue;
      final color = _colors[resource];
      if (color == null) {
        unresolved = true;
        continue;
      }
      final key = BibleHighlightStore.keyFor(anchor.chapterKey);
      final hm = 'hm:${anchor.chapterKey}';
      final map = highlights.putIfAbsent(
        key,
        () => Map.of(settings.get(key, defaultValue: {}) as Map),
      );
      final dates = times.putIfAbsent(
        hm,
        () => jsonDecode(box.get(hm) ?? '{}') as Map,
      );
      for (final v in verses.isEmpty ? [1] : verses) {
        if (map.containsKey(v) || map.containsKey('$v') && map['$v'] != color) {
          continue;
        }
        map['$v'] = color;
        dates.putIfAbsent(
          '$v',
          () => _date(row['colorTime']).toIso8601String(),
        );
      }
    }
    for (final entry in times.entries) {
      personal[entry.key] = jsonEncode(entry.value);
    }
    if (personal.isNotEmpty) await box.putAll(personal);
    if (highlights.isNotEmpty) await settings.putAll(highlights);
  }
}
