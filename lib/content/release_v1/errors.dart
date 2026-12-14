/// A Content Release V1 artifact was rejected. Nothing of it is activated;
/// the previous verified generation (or the bundle) stays in use.
class ReleaseV1Error implements Exception {
  const ReleaseV1Error(this.code, this.message);

  /// Stable machine code: `utf8`, `json`, `jcs`, `unicode`, `number`,
  /// `depth`, `type`, `schema`, `bytes`, `sha`, `limit`, `codec`, `digest`,
  /// `lookup`, `partition`, `field`, `selector`, `conflict`, `transport`,
  /// `origin`, `protected`, `incompatible`.
  final String code;
  final String message;

  @override
  String toString() => 'ReleaseV1Error($code): $message';
}
