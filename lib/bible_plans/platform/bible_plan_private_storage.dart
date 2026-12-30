import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/services/mobile_environment.dart';

abstract interface class BiblePlanPrivateStorage {
  Future<BiblePlanStorageAccess> resolve();
}

sealed class BiblePlanStorageAccess {
  const BiblePlanStorageAccess();
}

final class BiblePlanStorageReady extends BiblePlanStorageAccess {
  BiblePlanStorageReady({required this.path, required List<int> hiveKey})
    : encryptionCipher = HiveAesCipher(List<int>.of(hiveKey));

  /// Pass this explicitly to Hive when opening a dedicated Bible Plans box.
  final String path;
  final HiveCipher encryptionCipher;
}

enum BiblePlanStorageFailure { unsupportedPlatform, protectionUnavailable }

final class BiblePlanStorageUnavailable extends BiblePlanStorageAccess {
  const BiblePlanStorageUnavailable(this.reason);

  final BiblePlanStorageFailure reason;
}

/// Resolves the private directory and its encryption key as one capability.
/// Callers must fail closed if either resolution or the encrypted Hive open
/// fails. Open with crashRecovery disabled to preserve unreadable files.
final class NativeBiblePlanPrivateStorage implements BiblePlanPrivateStorage {
  const NativeBiblePlanPrivateStorage();

  static const _channel = MethodChannel('mybrev/bible-plans-private');

  /// Upgrade probe only. Never creates a directory, key or box.
  static Future<bool> hasRecords() async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return false;
    }
    return await _channel.invokeMethod<bool>('hasRecords', {
          'environment': devMobile ? 'dev' : 'default',
        }) ??
        false;
  }

  @override
  Future<BiblePlanStorageAccess> resolve() async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return const BiblePlanStorageUnavailable(
        BiblePlanStorageFailure.unsupportedPlatform,
      );
    }

    const unavailable = BiblePlanStorageUnavailable(
      BiblePlanStorageFailure.protectionUnavailable,
    );
    try {
      final result = await _channel.invokeMapMethod<String, Object?>(
        'resolve',
        {'environment': devMobile ? 'dev' : 'default'},
      );
      final path = result?['path'];
      final key = result?['key'];
      if (path is! String ||
          !path.startsWith('/') ||
          !path.endsWith('/${projectPrefix}bible-plans-private-v1') ||
          path.contains('\u0000') ||
          key is! Uint8List ||
          key.length != 32) {
        return unavailable;
      }
      return BiblePlanStorageReady(path: path, hiveKey: key);
    } on PlatformException {
      return unavailable;
    } on MissingPluginException {
      return unavailable;
    } on TypeError {
      return unavailable;
    }
  }
}
