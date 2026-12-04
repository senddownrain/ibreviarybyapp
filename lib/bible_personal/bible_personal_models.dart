/// Records of «Мая Біблія». Each is one JSON document with a schema number
/// `v`; fields a later version adds are kept on rewrite ([extra]), and a
/// missing optional field reads as absent. Times are UTC ISO-8601.
library;

import 'package:flutter/foundation.dart';
import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';

/// Schema of the records written by this version.
const kBiblePersonalSchema = 1;

DateTime? _time(Object? raw) =>
    raw is String ? DateTime.tryParse(raw)?.toUtc() : null;

String? _text(Object? raw) {
  if (raw is! String) return null;
  return raw.trim().isEmpty ? null : raw;
}

Map<String, Object?> _extra(Map raw, Set<String> known) => {
  for (final entry in raw.entries)
    if (entry.key is String && !known.contains(entry.key))
      entry.key as String: entry.value,
};

@immutable
class BibleBookmark {
  const BibleBookmark({
    required this.id,
    required this.anchor,
    required this.createdAt,
    required this.updatedAt,
    this.title,
    this.extra = const {},
  });

  final String id;
  final BibleAnchor anchor;
  final String? title;
  final DateTime createdAt;
  final DateTime updatedAt;
  final Map<String, Object?> extra;

  static const _known = {
    'v',
    'id',
    'anchor',
    'title',
    'createdAt',
    'updatedAt',
  };

  BibleBookmark copyWith({
    String? title,
    bool clearTitle = false,
    DateTime? updatedAt,
  }) => BibleBookmark(
    id: id,
    anchor: anchor,
    title: clearTitle ? null : (title ?? this.title),
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    extra: extra,
  );

  Map<String, Object?> toMap() => {
    ...extra,
    'v': kBiblePersonalSchema,
    'id': id,
    'anchor': anchor.toMap(),
    'title': ?title,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  static BibleBookmark? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final anchor = BibleAnchor.tryParse(raw['anchor']);
    final created = _time(raw['createdAt']);
    if (id is! String || id.isEmpty || anchor == null || created == null) {
      return null;
    }
    return BibleBookmark(
      id: id,
      anchor: anchor,
      title: _text(raw['title']),
      createdAt: created,
      updatedAt: _time(raw['updatedAt']) ?? created,
      extra: _extra(raw, _known),
    );
  }
}

@immutable
class BibleNote {
  const BibleNote({
    required this.id,
    required this.anchor,
    required this.body,
    required this.createdAt,
    required this.updatedAt,
    this.title,
    this.extra = const {},
  });

  final String id;
  final BibleAnchor anchor;
  final String? title;

  /// Plain text exactly as written (line breaks kept).
  final String body;
  final DateTime createdAt;
  final DateTime updatedAt;
  final Map<String, Object?> extra;

  static const _known = {
    'v',
    'id',
    'anchor',
    'title',
    'body',
    'createdAt',
    'updatedAt',
  };

  Map<String, Object?> toMap() => {
    ...extra,
    'v': kBiblePersonalSchema,
    'id': id,
    'anchor': anchor.toMap(),
    'title': ?title,
    'body': body,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  static BibleNote? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final anchor = BibleAnchor.tryParse(raw['anchor']);
    final body = raw['body'];
    final created = _time(raw['createdAt']);
    if (id is! String ||
        id.isEmpty ||
        anchor == null ||
        body is! String ||
        created == null) {
      return null;
    }
    return BibleNote(
      id: id,
      anchor: anchor,
      title: _text(raw['title']),
      body: body,
      createdAt: created,
      updatedAt: _time(raw['updatedAt']) ?? created,
      extra: _extra(raw, _known),
    );
  }
}

/// One chapter opened on one local calendar day.
@immutable
class BibleHistoryEntry {
  const BibleHistoryEntry({
    required this.versionId,
    required this.bookId,
    required this.chapter,
    required this.day,
    required this.firstOpenedAt,
    required this.lastOpenedAt,
    this.extra = const {},
  });

  final String versionId;
  final String bookId;
  final int chapter;

  /// Local calendar day of the opening, `yyyy-mm-dd`.
  final String day;
  final DateTime firstOpenedAt;
  final DateTime lastOpenedAt;
  final Map<String, Object?> extra;

  static const _known = {
    'v',
    'version',
    'book',
    'chapter',
    'day',
    'firstOpenedAt',
    'lastOpenedAt',
  };

  String get key => historyKey(day, versionId, bookId, chapter);

  BibleAnchor get anchor => BibleAnchor.chapter(
    versionId: versionId,
    bookId: bookId,
    chapter: chapter,
  );

  Map<String, Object?> toMap() => {
    ...extra,
    'v': kBiblePersonalSchema,
    'version': versionId,
    'book': bookId,
    'chapter': chapter,
    'day': day,
    'firstOpenedAt': firstOpenedAt.toUtc().toIso8601String(),
    'lastOpenedAt': lastOpenedAt.toUtc().toIso8601String(),
  };

  static BibleHistoryEntry? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final version = raw['version'];
    final book = raw['book'];
    final chapter = raw['chapter'];
    final day = raw['day'];
    final last = _time(raw['lastOpenedAt']);
    if (version is! String ||
        book is! String ||
        chapter is! num ||
        day is! String ||
        !_dayPattern.hasMatch(day) ||
        last == null) {
      return null;
    }
    return BibleHistoryEntry(
      versionId: version,
      bookId: book,
      chapter: chapter.toInt(),
      day: day,
      firstOpenedAt: _time(raw['firstOpenedAt']) ?? last,
      lastOpenedAt: last,
      extra: _extra(raw, _known),
    );
  }
}

final _dayPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

String historyKey(String day, String versionId, String bookId, int chapter) =>
    '$day|$versionId|$bookId|$chapter';

/// `yyyy-mm-dd` of the local calendar day of [time].
String localDayKey(DateTime time) {
  final local = time.toLocal();
  return '${local.year.toString().padLeft(4, '0')}-'
      '${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')}';
}

DateTime dayFromKey(String day) => DateTime(
  int.parse(day.substring(0, 4)),
  int.parse(day.substring(5, 7)),
  int.parse(day.substring(8, 10)),
);
