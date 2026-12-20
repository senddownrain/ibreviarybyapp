import 'dart:typed_data';

import 'package:hive/hive.dart';

/// Hive encodes a putAll synchronously. Limit both the number of frames and
/// their estimated size. An oversized frame must still be written whole.
/// The caller owns the flush and the generation's READY boundary.
Future<void> putContentBatches(BoxBase box, Map<String, dynamic> values) async {
  const budget = 256 * 1024;
  var batch = <String, dynamic>{};
  var bytes = 0;
  for (final entry in values.entries) {
    final size = 16 + entry.key.length * 3 + _estimate(entry.value);
    if (batch.isNotEmpty && (batch.length >= 64 || bytes + size > budget)) {
      await box.putAll(batch);
      await Future<void>.delayed(Duration.zero);
      batch = {};
      bytes = 0;
    }
    batch[entry.key] = entry.value;
    bytes += size;
  }
  if (batch.isNotEmpty) await box.putAll(batch);
}

int _estimate(Object? value) {
  if (value is Uint8List) return value.length + 5;
  if (value is String) return value.length * 3 + 5;
  var size = 9;
  if (value is Map) {
    for (final entry in value.entries) {
      size += _estimate(entry.key) + _estimate(entry.value);
    }
  } else if (value is List) {
    for (final element in value) {
      size += _estimate(element);
    }
  }
  return size;
}
