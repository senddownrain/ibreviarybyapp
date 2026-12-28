import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/services/bible_seed_loader.dart';
import 'package:mybrev_flutter/models/source_documents.dart';

// Display labels follow Catholic.by (2017 official Belarusian New Testament).
// The four Gospel labels omit «святога» for compact navigation.
// IDs and bundled Bible text are intentionally unchanged.
const Map<String, String> _belarusianNewTestamentNames = {
  'mt': 'Евангелле паводле Мацвея',
  'mk': 'Евангелле паводле Марка',
  'lk': 'Евангелле паводле Лукі',
  'jn': 'Евангелле паводле Яна',
  'acts': 'Дзеі Апосталаў',
  'rom': 'Пасланне да Рымлянаў',
  '1co': 'Першае пасланне да Карынцянаў',
  '2co': 'Другое пасланне да Карынцянаў',
  'gal': 'Пасланне да Галатаў',
  'eph': 'Пасланне да Эфесцаў',
  'php': 'Пасланне да Філіпянаў',
  'col': 'Пасланне да Каласянаў',
  '1th': 'Першае пасланне да Тэсаланікійцаў',
  '2th': 'Другое пасланне да Тэсаланікійцаў',
  '1ti': 'Першае пасланне да Цімафея',
  '2ti': 'Другое пасланне да Цімафея',
  'tit': 'Пасланне да Ціта',
  'phm': 'Пасланне да Філімона',
  'heb': 'Пасланне да Габрэяў',
  'jas': 'Пасланне святога Якуба',
  '1pe': 'Першае пасланне святога Пятра',
  '2pe': 'Другое пасланне святога Пятра',
  '1jn': 'Першае пасланне святога Яна',
  '2jn': 'Другое пасланне святога Яна',
  '3jn': 'Трэцяе пасланне святога Яна',
  'jud': 'Пасланне святога Юды',
  'rev': 'Апакаліпсіс святога Яна',
};

class BibleVerse {
  /// The number printed in the edition.
  final int verse;
  final String text;

  /// The number under which personal saves name this verse. It differs from
  /// [verse] only in chapters completed after saves could already exist, so
  /// that every older bookmark, note and highlight stays on its own text.
  final int id;

  const BibleVerse({required this.verse, required this.text, int? id})
    : id = id ?? verse;
}

class BibleBookInfo {
  final String id;
  final String name;
  final int chapterCount;
  final String versionId;

  /// Position in the version's book list (the New Testament starts at `mt`).
  final int order;

  /// Whether verses use Russified spelling (e.g. RST text)
  final bool isVerseTextRussian;
  final bool isNewTestament;

  const BibleBookInfo({
    required this.id,
    required this.name,
    required this.chapterCount,
    required this.versionId,
    this.order = 0,
    this.isVerseTextRussian = false,
    this.isNewTestament = false,
  });
}

class BibleVersionMeta {
  final String id;
  final String name;
  final String shortName;
  final String langLabel;
  final String shortLabel;
  String get attribution =>
      bibleAttribution(versionId: id, isNewTestament: false);

  const BibleVersionMeta({
    required this.id,
    required this.name,
    required this.shortName,
    required this.langLabel,
    required this.shortLabel,
  });
}

const kBibleVersionMeta = {
  // assets/bible_seed_bel.json.gz is MyBrev
  // scripts/bible/bible_seed_bel_mixed.json.gz (the same text as Firestore
  // bible_bel): Old Testament Chernyavski, New Testament Catholic.by.
  'bel': BibleVersionMeta(
    id: 'bel',
    name: 'Беларуская Біблія',
    shortName: 'ББ',
    langLabel: 'Беларуская',
    shortLabel: 'БЕЛ',
  ),
  'ru': BibleVersionMeta(
    id: 'ru',
    name: 'Сінадальны пераклад',
    shortName: 'СП',
    langLabel: 'Руская',
    shortLabel: 'РУС',
  ),
};

String bibleAttribution({
  required String versionId,
  required bool isNewTestament,
}) {
  return SourceRegistry.current?.bibleLabel(versionId, isNewTestament) ?? '';
}

class BibleRepository {
  static final _versions =
      <String, ({Map<String, dynamic> data, String? sha256})>{};

  static void setData(String versionId, Map<String, dynamic> data) {
    _versions[versionId] = (data: data, sha256: null);
  }

  /// Fingerprint of the exact bundled gzip backing the current chapter view.
  /// Legacy or injected data has no attested fingerprint.
  static String? loadedSeedSha256(String versionId) =>
      _versions[versionId]?.sha256;

  static Map<String, dynamic>? _versionData(String versionId) =>
      _versions[versionId]?.data;

  static List<BibleVersionMeta> getAvailableVersions() {
    final result = <BibleVersionMeta>[];
    for (final version in kBibleVersionMeta.values) {
      if (_versions.containsKey(version.id)) result.add(version);
    }
    if (result.isEmpty) result.add(kBibleVersionMeta['bel']!);
    return result;
  }

  static List<BibleBookInfo> getBooks(String versionId) {
    final d = _versionData(versionId);
    if (d == null) return [];
    final books = d['books'];
    if (books is! List) return const [];
    final newTestamentIndex = books.indexWhere(
      (book) => book is Map && book['id']?.toString() == 'mt',
    );
    return books.asMap().entries.where((entry) => entry.value is Map).map((
      entry,
    ) {
      final b = entry.value as Map;
      final order = (b['order'] as num?)?.toInt() ?? (entry.key + 1);
      return BibleBookInfo(
        id: b['id']?.toString() ?? '',
        name: versionId == 'bel'
            ? (_belarusianNewTestamentNames[b['id']?.toString()] ??
                  b['name']?.toString() ??
                  '')
            : (b['name']?.toString() ?? ''),
        chapterCount: _chapterCount(b),
        versionId: versionId,
        order: order,
        isVerseTextRussian: versionId == 'ru',
        isNewTestament:
            newTestamentIndex >= 0 && entry.key >= newTestamentIndex,
      );
    }).toList();
  }

  static BibleBookInfo? getBook(String versionId, String bookId) {
    return getBooks(versionId).where((b) => b.id == bookId).firstOrNull;
  }

  static String _canonicalKey(String versionId, String bookId) {
    final version = BiblePlanVersion.values
        .where((version) => version.name == versionId)
        .firstOrNull;
    return version == null
        ? bookId
        : canonicalBiblePlanBookId(bookId, version) ?? bookId;
  }

  /// Returns the same book in another translation, or null if unavailable.
  static BibleBookInfo? getParallelBook(
    String fromVersionId,
    String bookId,
    String toVersionId,
  ) {
    final key = _canonicalKey(fromVersionId, bookId);
    for (final book in getBooks(toVersionId)) {
      if (_canonicalKey(toVersionId, book.id) == key) return book;
    }
    return null;
  }

  static List<({int chapter, BibleVerse verse})> searchBook(
    String versionId,
    String bookId,
    String query, {
    int limit = 60,
  }) {
    final book = getBook(versionId, bookId);
    final normalized = query.trim().toLowerCase();
    if (book == null || normalized.length < 2) return const [];
    final results = <({int chapter, BibleVerse verse})>[];
    for (var chapter = 1; chapter <= book.chapterCount; chapter++) {
      for (final verse in getChapter(versionId, bookId, chapter)) {
        if (verse.text.toLowerCase().contains(normalized)) {
          results.add((chapter: chapter, verse: verse));
          if (results.length >= limit) return results;
        }
      }
    }
    return results;
  }

  /// Returns chapter verses as typed [BibleVerse] objects.
  /// Handles both the asset list-of-lists format and the Firestore map format.
  static List<BibleVerse> getChapter(
    String versionId,
    String bookId,
    int chapter, {
    String? seedSha256,
  }) {
    if (seedSha256 != null && loadedSeedSha256(versionId) != seedSha256) {
      return const [];
    }
    final d = _versionData(versionId);
    if (d == null) return [];
    final books = d['books'];
    if (books is! List) return const [];
    for (final b in books) {
      if (b is! Map) continue;
      final bm = b;
      if (bm['id'] == bookId) {
        final rawVerses = _chapterVerses(bm, chapter);
        return rawVerses.asMap().entries.map((e) {
          final v = e.value;
          if (v is Map) {
            return BibleVerse(
              verse: (v['num'] as num?)?.toInt() ?? (e.key + 1),
              text: v['text']?.toString() ?? '',
              id: (v['id'] as num?)?.toInt(),
            );
          }
          return BibleVerse(verse: e.key + 1, text: v.toString());
        }).toList();
      }
    }
    return [];
  }

  /// Printed numbers of saved verse ids, in Bible order. An id the text does
  /// not have is kept as it is.
  static List<int> printedVerses(
    String versionId,
    String bookId,
    int chapter,
    Iterable<int> ids,
  ) {
    final books = _versionData(versionId)?['books'];
    final book = books is List
        ? books.where((b) => b is Map && b['id'] == bookId).firstOrNull
        : null;
    final rows = book is Map ? _chapterVerses(book, chapter) : const [];
    if (!rows.any((row) => row is Map && row['id'] != null)) {
      return ids.toList()..sort();
    }
    final printed = {
      for (final verse in getChapter(versionId, bookId, chapter))
        verse.id: verse.verse,
    };
    return [for (final id in ids) printed[id] ?? id]..sort();
  }

  /// Chapter count — supports both List and Map formats.
  static int _chapterCount(Map b) {
    final explicit = b['chapterCount'];
    if (explicit is num) return explicit.toInt();
    final chapters = b['chapters'];
    if (chapters is List) return chapters.length;
    if (chapters is Map) return chapters.length;
    return 0;
  }

  /// Raw verse list for [chapter] (1-based) — supports both formats.
  static List _chapterVerses(Map book, int chapter) {
    final chapters = book['chapters'];
    if (chapters is List) {
      final idx = chapter - 1;
      if (idx < 0 || idx >= chapters.length) return [];
      final value = chapters[idx];
      return value is List ? value : const [];
    }
    if (chapters is Map) {
      final value = chapters[chapter.toString()];
      return value is List ? value : const [];
    }
    return [];
  }

  static final Map<String, Future<void>> _loading = {};

  static Future<void> ensureVersion(String versionId) {
    if (_versionData(versionId) != null) return Future.value();
    return _loading.putIfAbsent(versionId, () async {
      try {
        // The Bible ships with the app; it is never downloaded.
        final seed = await BibleSeedLoader.loadVerified(lang: versionId);
        _versions.putIfAbsent(versionId, () => seed);
      } finally {
        _loading.remove(versionId);
      }
    });
  }

  /// Prepare the requested edition for a fingerprint-bound getChapter call.
  /// Returns false when this repository cannot supply that edition.
  static Future<bool> ensureEdition(String versionId, String seedSha256) async {
    await ensureVersion(versionId);
    return loadedSeedSha256(versionId) == seedSha256;
  }

  /// Offline data is decoded lazily, after the first frame.
  static Future<void> preload() =>
      Future.wait([ensureVersion('bel'), ensureVersion('ru')]);

  /// Replaces missing or corrupt in-memory corpora from bundled offline data.
  static Future<void> reloadBundled() async {
    final bel = await BibleSeedLoader.loadVerified(lang: 'bel');
    final ru = await BibleSeedLoader.loadVerified(lang: 'ru');
    _versions.addAll({'bel': bel, 'ru': ru});
  }
}
