import 'bible_plan_private_storage.dart';

/// Explicitly injected in a test or a synthetic preview. The fixture owns the
/// path and key, and this fake never calls a native channel or opens a box.
final class FakeBiblePlanPrivateStorage implements BiblePlanPrivateStorage {
  const FakeBiblePlanPrivateStorage(this.access);

  final BiblePlanStorageAccess access;

  @override
  Future<BiblePlanStorageAccess> resolve() async => access;
}
