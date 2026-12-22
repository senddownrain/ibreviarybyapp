/// Shape of a retired code (mybrev/src/utils/priestCode.mjs). It no longer
/// activates anything; this only lets the app explain why.
/// Validate ASCII before uppercasing; Unicode lookalikes never normalize.
String? normalizePriestCode(String value) {
  if (!RegExp(r'^[A-Za-z2-9\- \t\r\n]*$').hasMatch(value)) return null;
  final code = value
      .replaceAll(RegExp(r'^[ \t\r\n]+|[ \t\r\n]+$'), '')
      .toUpperCase();
  if (!RegExp(r'^[ABCDEFGHJKLMNPQRSTUVWXYZ2-9-]+$').hasMatch(code) ||
      code.startsWith('-') ||
      code.endsWith('-') ||
      code.contains('--')) {
    return null;
  }
  final normalized = code.replaceAll('-', '');
  return normalized.length >= 24 && normalized.length <= 64 ? normalized : null;
}
