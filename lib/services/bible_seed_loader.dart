import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';

typedef BundledBibleSeed = ({Map<String, dynamic> data, String sha256});

/// Loads bundled seeds lazily, sharing in-flight decoding per translation.
class BibleSeedLoader {
  static final _cache = <String, Future<BundledBibleSeed>>{};

  static Future<Map<String, dynamic>> load({String lang = 'bel'}) async =>
      (await loadVerified(lang: lang)).data;

  static Future<BundledBibleSeed> loadVerified({required String lang}) async {
    final pending = _cache.putIfAbsent(lang, () async {
      final bytes = await rootBundle.load('assets/bible_seed_$lang.json.gz');
      return compute(
        _decodeSeed,
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        debugLabel: 'bible-seed-$lang',
      );
    });
    try {
      return await pending;
    } catch (_) {
      if (identical(_cache[lang], pending)) _cache.remove(lang);
      rethrow;
    }
  }

  static void clearCache([String? lang]) {
    if (lang != null) {
      _cache.remove(lang);
    } else {
      _cache.clear();
    }
  }
}

BundledBibleSeed _decodeSeed(Uint8List bytes) => (
  data:
      jsonDecode(utf8.decode(GZipDecoder().decodeBytes(bytes)))
          as Map<String, dynamic>,
  sha256: sha256Hex(bytes),
);
