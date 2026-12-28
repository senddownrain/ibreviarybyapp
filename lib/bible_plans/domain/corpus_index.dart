import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';

import 'book_ids.dart';
import 'model.dart';

const biblePlanOriginalCorpusSha256 =
    'a78e56f9baf1f819775ad350821879b582111ecf45c84adcf7ccbed3b4b8af00';

/// The bundled texts after 02C: bel Ps 119 and Dn 3 are complete and ru Ps 114
/// has its ninth verse. Every other chapter equals the original corpus.
const biblePlanCorpusSha256 =
    'bedd0b35dc24870f460e324844778d1b0a8b840491eb73bf18caaa0530492d06';

final class BiblePlanChapterIndex {
  BiblePlanChapterIndex(List<int> numbers, List<int> empty)
    : numbers = List.unmodifiable(numbers),
      empty = List.unmodifiable(empty);

  final List<int> numbers;
  final List<int> empty;

  Map<String, Object> toJson() => {'numbers': numbers, 'empty': empty};
}

final class BiblePlanVersionIndex {
  BiblePlanVersionIndex(
    this.seedSha256,
    Map<String, List<BiblePlanChapterIndex>> books,
  ) : books = Map.unmodifiable(
        books.map(
          (id, chapters) =>
              MapEntry(id, List<BiblePlanChapterIndex>.unmodifiable(chapters)),
        ),
      );

  final String seedSha256;
  final Map<String, List<BiblePlanChapterIndex>> books;

  Map<String, Object> toJson() => {
    'seedSha256': seedSha256,
    'books': books.map(
      (id, chapters) =>
          MapEntry(id, chapters.map((chapter) => chapter.toJson()).toList()),
    ),
  };
}

final class BiblePlanCorpusIndex {
  BiblePlanCorpusIndex._(this.versions, this.corpusSha256);

  final Map<BiblePlanVersion, BiblePlanVersionIndex> versions;
  final String corpusSha256;

  Map<String, Object> toJson() =>
      versions.map((version, index) => MapEntry(version.name, index.toJson()));

  Uint8List canonicalBytes() => jcsBytes(toJson());

  BiblePlanChapterIndex? chapter(
    BiblePlanVersion version,
    String bookId,
    int number,
  ) {
    final chapters = versions[version]?.books[bookId];
    if (chapters == null || number < 1 || number > chapters.length) return null;
    return chapters[number - 1];
  }

  /// A compact distribution copy must expand to the exact attested JCS bytes.
  factory BiblePlanCorpusIndex.fromBytes(
    Uint8List bytes, {
    required String expectedCorpusSha256,
  }) {
    if (sha256Hex(bytes) != expectedCorpusSha256) {
      throw const FormatException('CORPUS_MISMATCH');
    }
    final value = parseCanonical(bytes);
    if (value is! Map || value.length != BiblePlanVersion.values.length) {
      throw const FormatException('Invalid corpus index root');
    }
    final versions = <BiblePlanVersion, BiblePlanVersionIndex>{};
    for (final version in BiblePlanVersion.values) {
      final raw = value[version.name];
      if (raw is! Map || raw.length != 2 || raw['books'] is! Map) {
        throw FormatException('Invalid corpus index for ${version.name}');
      }
      final digest = raw['seedSha256'];
      if (digest is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(digest)) {
        throw const FormatException('Invalid seed digest');
      }
      final books = <String, List<BiblePlanChapterIndex>>{};
      for (final entry in (raw['books'] as Map).entries) {
        final id = entry.key as String;
        final chapters = entry.value;
        if (chapters is! List || chapters.isEmpty) {
          throw FormatException('Invalid chapters for $id');
        }
        books[id] = [
          for (final chapter in chapters)
            _parseChapterIndex(chapter, '${version.name}/$id'),
        ];
      }
      _requireBookSet(version, books.keys);
      versions[version] = BiblePlanVersionIndex(digest, books);
    }
    return BiblePlanCorpusIndex._(
      Map.unmodifiable(versions),
      expectedCorpusSha256,
    );
  }

  /// Build offline from the exact compressed bundled seeds. No verse text is
  /// retained in the index, including when a seed needs to be audited for 02C.
  factory BiblePlanCorpusIndex.fromSeeds({
    required Uint8List bel,
    required Uint8List ru,
  }) {
    final versions = Map<BiblePlanVersion, BiblePlanVersionIndex>.unmodifiable({
      BiblePlanVersion.bel: _indexSeed(BiblePlanVersion.bel, bel),
      BiblePlanVersion.ru: _indexSeed(BiblePlanVersion.ru, ru),
    });
    final serialized = versions.map(
      (version, index) => MapEntry(version.name, index.toJson()),
    );
    return BiblePlanCorpusIndex._(versions, jcsDigest(serialized));
  }

  Iterable<BiblePlanVerseAddress> addresses() sync* {
    for (final versionEntry in versions.entries) {
      for (final book in versionEntry.value.books.entries) {
        for (var chapter = 0; chapter < book.value.length; chapter++) {
          for (final verse in book.value[chapter].numbers) {
            yield (
              version: versionEntry.key,
              bookId: book.key,
              chapter: chapter + 1,
              verse: verse,
            );
          }
        }
      }
    }
  }
}

BiblePlanChapterIndex _parseChapterIndex(Object? value, String path) {
  if (value is! Map ||
      value.length != 2 ||
      value['numbers'] is! List ||
      value['empty'] is! List) {
    throw FormatException('Invalid chapter index for $path');
  }
  final numbers = _numbers(value['numbers'] as List, path);
  final empty = _numbers(value['empty'] as List, path);
  if (numbers.isEmpty || !numbers.toSet().containsAll(empty)) {
    throw FormatException('Invalid verse index for $path');
  }
  return BiblePlanChapterIndex(numbers, empty);
}

List<int> _numbers(List values, String path) {
  final numbers = <int>[];
  var previous = 0;
  for (final value in values) {
    if (value is! int || value <= previous || value > kMaxSafeInteger) {
      throw FormatException('Invalid verse order or number for $path');
    }
    numbers.add(value);
    previous = value;
  }
  return numbers;
}

BiblePlanVersionIndex _indexSeed(BiblePlanVersion version, Uint8List bytes) {
  final decoded = jsonDecode(
    utf8.decode(GZipDecoder().decodeBytes(bytes, verify: true)),
  );
  if (decoded is! Map || decoded['books'] is! List) {
    throw FormatException('Invalid seed for ${version.name}');
  }
  final books = <String, List<BiblePlanChapterIndex>>{};
  for (final raw in decoded['books'] as List) {
    if (raw is! Map || raw['id'] is! String || raw['chapters'] is! List) {
      throw FormatException('Invalid book in ${version.name}');
    }
    final id = raw['id'] as String;
    final chapters = raw['chapters'] as List;
    if (books.containsKey(id) || chapters.isEmpty) {
      throw FormatException('Invalid chapters or duplicate book for $id');
    }
    books[id] = [
      for (var i = 0; i < chapters.length; i++)
        _indexChapter(chapters[i], '${version.name}/$id/${i + 1}'),
    ];
  }
  _requireBookSet(version, books.keys);
  return BiblePlanVersionIndex(sha256Hex(bytes), books);
}

BiblePlanChapterIndex _indexChapter(Object? raw, String path) {
  if (raw is! List || raw.isEmpty) {
    throw FormatException('Invalid chapter for $path');
  }
  final numbers = <Object?>[];
  final empty = <int>[];
  for (var i = 0; i < raw.length; i++) {
    final row = raw[i];
    final (number, text) = switch (row) {
      String() => (i + 1, row),
      {'num': int number, 'text': String text} => (number, text),
      _ => throw FormatException('Invalid verse for $path at row ${i + 1}'),
    };
    numbers.add(number);
    if (text.trim().isEmpty) empty.add(number);
  }
  return BiblePlanChapterIndex(_numbers(numbers, path), empty);
}

void _requireBookSet(BiblePlanVersion version, Iterable<String> ids) {
  final expected = {
    for (final canonical in biblePlanBookIds)
      biblePlanBookId(canonical, version)!,
  };
  if (expected.length != 73 ||
      ids.length != expected.length ||
      !expected.containsAll(ids)) {
    throw FormatException('Book map is not a bijection for ${version.name}');
  }
}
