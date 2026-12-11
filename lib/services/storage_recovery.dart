import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

/// Hive refused to read the box's frames: the file itself is damaged (a
/// frame with a valid checksum but undecodable content). Checksum failures
/// are already repaired by Hive's own crash recovery; I/O errors, locks and
/// a full disk are not corruption and are never "repaired" by a reset.
bool isConfirmedHiveCorruption(Object error) {
  if (error is! HiveError) return false;
  final message = error.message;
  return message.contains('unknown typeId') ||
      message.contains('corrupted') ||
      message.contains('Wrong checksum');
}

/// [Hive.openBox] from disk. Hive also fails an internal copy of the
/// opening future that nobody listens to; inside its own error zone that
/// copy cannot surface as an unhandled error once the caller has handled
/// the failure.
Future<Box> _openFromDisk(String name) {
  final result = Completer<Box>();
  runZonedGuarded(
    () async {
      try {
        result.complete(await Hive.openBox(name));
      } catch (error, stack) {
        result.completeError(error, stack);
      }
    },
    (error, _) {
      debugPrint('[Storage] $name: ${error.runtimeType} (already handled)');
    },
  );
  return result.future;
}

/// Opens [name]. A box that cannot be opened is replaced, for this session
/// only, by an empty in-memory box of the same name: the file on disk is
/// left exactly as it is, and nothing is ever written to it. [onVolatile]
/// reports the replacement.
Future<Box> openBoxOrVolatile(
  String name, {
  required void Function(Object error) onVolatile,
}) async {
  if (Hive.isBoxOpen(name)) return Hive.box(name);
  try {
    return await _openFromDisk(name);
  } catch (error) {
    debugPrint('[Storage] $name unavailable (${error.runtimeType})');
    onVolatile(error);
    return Hive.openBox(name, bytes: Uint8List(0));
  }
}

/// Outcome of opening a box that may be rebuilt.
enum RecoverableBoxState {
  /// Opened from disk as usual.
  opened,

  /// The damaged file was set aside (`<name>.hive.corrupt`) and the box was
  /// created again, empty.
  recreated,

  /// Not available on disk this session (in-memory, nothing persisted).
  volatile,
}

/// Opens a box whose whole content can be produced again (the `meta`
/// bookkeeping). Only a confirmed corruption of its own file leads to one
/// rebuild: the damaged file is kept beside it for diagnostics, no other box
/// is touched, and a second failure ends in the volatile mode — never a loop.
Future<(Box, RecoverableBoxState)> openRecoverableBox(
  String name, {
  required String? directory,
}) async {
  try {
    return (await _openFromDisk(name), RecoverableBoxState.opened);
  } catch (error) {
    debugPrint('[Storage] $name unavailable (${error.runtimeType})');
    if (!kIsWeb && directory != null && isConfirmedHiveCorruption(error)) {
      try {
        await _setAside(directory, name.toLowerCase());
        return (await _openFromDisk(name), RecoverableBoxState.recreated);
      } catch (retryError) {
        debugPrint(
          '[Storage] $name rebuild failed (${retryError.runtimeType})',
        );
      }
    }
    return (
      await Hive.openBox(name, bytes: Uint8List(0)),
      RecoverableBoxState.volatile,
    );
  }
}

/// `<name>.hive` → `<name>.hive.corrupt` (one copy: an older one is
/// replaced, so repeated failures never fill the disk).
Future<void> _setAside(String directory, String name) async {
  final file = File('$directory${Platform.pathSeparator}$name.hive');
  if (!await file.exists()) throw StateError('No $name.hive to set aside');
  final target = File('${file.path}.corrupt');
  if (await target.exists()) await target.delete();
  await file.rename(target.path);
}
