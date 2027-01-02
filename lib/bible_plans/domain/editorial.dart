import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';

import 'catalog.dart';

/// Compare the validated source, not a projection through the UI model.
/// Unknown properties and the exact order of arrays must survive.
String _structure(Uint8List bytes) {
  final plan = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
  plan.remove('revision');
  for (final day in (plan['days'] as List).cast<Map<String, dynamic>>()) {
    for (final key in const [
      'title',
      'before',
      'after',
      'question',
      'prayer',
    ]) {
      day.remove(key);
    }
  }
  return jcsEncode(plan);
}

bool _equal((Uint8List, Uint8List) pair) =>
    _structure(pair.$1) == _structure(pair.$2);

Future<bool> compatibleEditorialRevision(
  ValidatedBiblePlan pinned,
  ValidatedBiblePlan candidate,
) async {
  if (candidate.plan.id != pinned.plan.id ||
      candidate.plan.revision <= pinned.plan.revision ||
      candidate.corpusSha256 != pinned.corpusSha256 ||
      candidate.schemaVersion != pinned.schemaVersion ||
      candidate.locale != pinned.locale ||
      candidate.bookIdScheme != pinned.bookIdScheme ||
      jcsEncode(candidate.bookIdsByVersion) !=
          jcsEncode(pinned.bookIdsByVersion)) {
    return false;
  }
  final pair = (pinned.canonicalBytes, candidate.canonicalBytes);
  // Keep the full annual comparison off the UI isolate.
  if (pair.$1.length + pair.$2.length > 64 * 1024) return compute(_equal, pair);
  return _equal(pair);
}
