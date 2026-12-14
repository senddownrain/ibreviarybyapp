/// Verse highlights in their existing home: the `settings` box, one key per
/// chapter, `bibleHighlight:<version>:<book>:<chapter>` → `{'<verse>': color}`.
/// Older installations stored a number instead of a color name; those values
/// are read through the same mapping the reader always used. A chapter is
/// rewritten in the current string format only when it is changed.
library;

import 'package:flutter/material.dart';
import 'package:hive/hive.dart';

const kBibleHighlightPrefix = 'bibleHighlight:';

/// The four colors of the reader, in palette order.
const kBibleHighlightColors = <String, Color>{
  'amber': Color(0xFFE2AE34),
  'rose': Color(0xFFD37074),
  'sky': Color(0xFF4F9FC1),
  'leaf': Color(0xFF59A46B),
};

// Preserve the two extra v71 colours on saved verses without changing the
// four choices offered for new highlights.
const savedBibleHighlightColors = {
  ...kBibleHighlightColors,
  'v71-purple': Color(0xFF7E4AF4),
  'v71-gray': Color(0xFFA19F9F),
};

const kBibleHighlightLabels = <String, String>{
  'amber': 'Бурштынавы колер',
  'rose': 'Ружовы колер',
  'sky': 'Блакітны колер',
  'leaf': 'Зялёны колер',
};

/// Short names for lists and filters.
const kBibleHighlightNames = <String, String>{
  'v71-purple': 'Фіялетавы',
  'v71-gray': 'Шэры',
  'amber': 'Бурштынавы',
  'rose': 'Ружовы',
  'sky': 'Блакітны',
  'leaf': 'Зялёны',
};

const _legacyColors = ['amber', 'leaf', 'sky', 'rose', 'amber'];

/// Tint of a highlighted verse on the reader page.
Color bibleHighlightTint(BuildContext context, String id) =>
    savedBibleHighlightColors[id]!.withValues(
      alpha: Theme.of(context).brightness == Brightness.dark ? 0.32 : 0.30,
    );

Map<int, String> decodeBibleHighlights(Object? raw) {
  final result = <int, String>{};
  if (raw is! Map) return result;
  raw.forEach((key, value) {
    final verse = int.tryParse(key.toString());
    if (verse == null) return;
    final color = value is num
        ? _legacyColors[value.toInt().clamp(0, _legacyColors.length - 1)]
        : value.toString();
    if (savedBibleHighlightColors.containsKey(color)) result[verse] = color;
  });
  return result;
}

class BibleHighlightStore {
  const BibleHighlightStore(this.box);

  final Box? box;

  static String keyFor(String chapterKey) =>
      '$kBibleHighlightPrefix$chapterKey';

  /// chapterKey (`version:book:chapter`) → verse → color.
  Map<String, Map<int, String>> readAll() {
    final settings = box;
    if (settings == null) return const {};
    final result = <String, Map<int, String>>{};
    for (final key in settings.keys) {
      if (key is! String || !key.startsWith(kBibleHighlightPrefix)) continue;
      final verses = decodeBibleHighlights(settings.get(key));
      if (verses.isNotEmpty) {
        result[key.substring(kBibleHighlightPrefix.length)] = verses;
      }
    }
    return result;
  }

  Future<void> writeChapter(String chapterKey, Map<int, String> verses) async {
    final settings = box;
    if (settings == null) throw StateError('Settings storage is unavailable');
    await settings.put(keyFor(chapterKey), {
      for (final item in verses.entries) '${item.key}': item.value,
    });
  }
}
