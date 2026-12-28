import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/bible_plans/platform/bible_plan_private_storage.dart';

/// The operations the plan store needs. Every write is one record and is on
/// disk when the future completes. After a failed write call [reopen] first.
abstract interface class BiblePlanBox {
  Iterable<String> get keys;
  String? read(String key);
  Future<void> write(String key, String value);
  Future<void> remove(String key);

  /// Pinned plan bytes, kept apart so that opening the store stays light.
  Future<String?> readBlob(String key);
  Future<void> writeBlob(String key, String value);

  Future<void> reopen();
  Future<void> close();
}

/// Two encrypted Hive boxes in the private directory of BIBLE-02P. Nothing is
/// ever reset: an unreadable file is left in place and reported as an error.
final class HiveBiblePlanBox implements BiblePlanBox {
  HiveBiblePlanBox._(this._access);

  static const recordsName = 'bibleplanrecordsv1';
  static const snapshotsName = 'bibleplansnapshotsv1';

  final BiblePlanStorageReady _access;
  late Box<String> _records;
  late LazyBox<String> _snapshots;

  static Future<HiveBiblePlanBox> open(BiblePlanStorageReady access) async {
    final box = HiveBiblePlanBox._(access);
    await box._open();
    return box;
  }

  Future<void> _open() async {
    for (final name in [recordsName, snapshotsName]) {
      if (Hive.isBoxOpen(name)) throw StateError('Plan storage is in use');
      await compute(repairTornTail, '${_access.path}/$name.hive');
    }
    _records = await _guarded(
      () => Hive.openBox<String>(
        recordsName,
        path: _access.path,
        encryptionCipher: _access.encryptionCipher,
        crashRecovery: false,
      ),
    );
    try {
      _snapshots = await _guarded(
        () => Hive.openLazyBox<String>(
          snapshotsName,
          path: _access.path,
          encryptionCipher: _access.encryptionCipher,
          crashRecovery: false,
        ),
      );
    } catch (_) {
      await _records.close();
      rethrow;
    }
  }

  /// Hive 2.2.3 also fails an internal future nobody listens to. Keep that
  /// copy, which can carry a path, out of the global error handlers.
  static Future<T> _guarded<T>(Future<T> Function() open) {
    final result = Completer<T>();
    runZonedGuarded(() async {
      try {
        result.complete(await open());
      } catch (_) {
        result.completeError(StateError('Plan storage cannot be opened'));
      }
    }, (_, _) {});
    return result.future;
  }

  @override
  Iterable<String> get keys => _records.keys.cast<String>();

  @override
  String? read(String key) => _records.get(key);

  @override
  Future<void> write(String key, String value) async {
    await _records.put(key, value);
    await _records.flush();
  }

  @override
  Future<void> remove(String key) async {
    await _records.delete(key);
    await _records.flush();
  }

  @override
  Future<String?> readBlob(String key) => _snapshots.get(key);

  @override
  Future<void> writeBlob(String key, String value) async {
    await _snapshots.put(key, value);
    await _snapshots.flush();
  }

  @override
  Future<void> reopen() async {
    await close();
    await _open();
  }

  @override
  Future<void> close() async {
    if (_records.isOpen) await _records.close();
    if (_snapshots.isOpen) await _snapshots.close();
  }
}

/// A kill or a full disk can leave the last Hive frame incomplete. Hive then
/// refuses the whole file, and its own recovery would also empty a file read
/// with a wrong key. Frames start with their length, so an incomplete last
/// frame is recognized without the key: only that never-acknowledged tail is
/// cut. Any other damage is left untouched for the open to refuse.
void repairTornTail(String path) {
  final file = File(path);
  if (!file.existsSync()) return;
  final raf = file.openSync(mode: FileMode.append);
  try {
    final size = raf.lengthSync();
    var offset = 0;
    while (offset < size) {
      final left = size - offset;
      raf.setPositionSync(offset);
      final head = raf.readSync(left < 4 ? left : 4);
      final length = head.length < 4
          ? null
          : ByteData.sublistView(head).getUint32(0, Endian.little);
      if (length != null && length >= 8 && length <= left) {
        offset += length;
        continue;
      }
      if (length == null || length > left) {
        // A corrupt length in the middle would look the same. A real tail is
        // at most one record, so refuse to drop more than that.
        if (left > maxPlanFrameBytes ||
            (length != null && length > maxPlanFrameBytes)) {
          return;
        }
        raf.setPositionSync(offset);
        // Still encrypted. Kept in case the tail is ever needed for support.
        File('$path.tail').writeAsBytesSync(raf.readSync(left), flush: true);
        raf.truncateSync(offset);
        raf.flushSync();
      }
      return;
    }
  } finally {
    raf.closeSync();
  }
}

/// The largest record is a snapshot chunk of 64 Ki UTF-16 units.
const maxPlanFrameBytes = 256 * 1024;

/// In memory, for tests and synthetic previews.
final class MemoryBiblePlanBox implements BiblePlanBox {
  final Map<String, String> records = {};
  final Map<String, String> blobs = {};

  /// Tests: number of writes that still succeed. Null means no limit.
  int? writesLeft;
  int reopened = 0;

  void _spend() {
    final left = writesLeft;
    if (left == null) return;
    if (left == 0) throw const FileSystemException('synthetic full disk');
    writesLeft = left - 1;
  }

  @override
  Iterable<String> get keys => records.keys;
  @override
  String? read(String key) => records[key];
  @override
  Future<void> write(String key, String value) async {
    _spend();
    records[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    _spend();
    records.remove(key);
  }

  @override
  Future<String?> readBlob(String key) async => blobs[key];
  @override
  Future<void> writeBlob(String key, String value) async {
    _spend();
    blobs[key] = value;
  }

  @override
  Future<void> reopen() async => reopened++;
  @override
  Future<void> close() async {}
}
