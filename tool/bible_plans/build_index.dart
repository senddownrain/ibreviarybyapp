import 'dart:io';

import 'package:archive/archive.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/corpus_index.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';

void main(List<String> args) {
  if (args.length != 3 || !args[2].endsWith('.json.gz')) {
    stderr.writeln(
      'Usage: dart run tool/bible_plans/build_index.dart BEL.gz RU.gz OUTPUT.json.gz',
    );
    exitCode = 64;
    return;
  }
  final index = BiblePlanCorpusIndex.fromSeeds(
    bel: File(args[0]).readAsBytesSync(),
    ru: File(args[1]).readAsBytesSync(),
  );
  final bytes = index.canonicalBytes();
  final compressed = GZipEncoder().encode(bytes);
  compressed[9] = 0x0a; // The gzip OS byte otherwise depends on the host.
  File(args[2]).writeAsBytesSync(compressed, flush: true);
  final mapping = jcsBytes(biblePlanBookIdsByVersion);
  stdout.writeln(
    jcsEncode({
      'corpusSha256': index.corpusSha256,
      'canonicalBytes': bytes.length,
      'gzipBytes': compressed.length,
      'gzipSha256': sha256Hex(compressed),
      'mapSha256': sha256Hex(mapping),
      'mapBytes': mapping.length,
      'seedSha256': index.versions.map(
        (version, value) => MapEntry(version.name, value.seedSha256),
      ),
    }),
  );
}
