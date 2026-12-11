import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:mybrev_flutter/content/release_v1/errors.dart';

/// RFC 8785 (JCS) with the publisher's I-JSON profile, byte-for-byte equal
/// to MyBrev `scripts/content/publisher/canonical.mjs`:
///
/// * object keys sorted by UTF-16 code units, arrays in order;
/// * numbers as ECMAScript `Number::toString`, integers only in the safe
///   range, no NaN/Infinity;
/// * strings as `JSON.stringify` of a well-formed string (lone surrogates
///   rejected), no Unicode normalization;
/// * nesting at most 32 levels below the root.
const kJcsMaxDepth = 32;

/// 2^53 − 1: integers beyond it are not portable to JavaScript.
const kMaxSafeInteger = 9007199254740991;

String jcsEncode(Object? value) {
  final buffer = StringBuffer();
  _write(buffer, value, 0);
  return buffer.toString();
}

Uint8List jcsBytes(Object? value) =>
    Uint8List.fromList(utf8.encode(jcsEncode(value)));

/// Full lowercase hex SHA-256.
String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

/// SHA-256 of the canonical bytes of [value] (`digest` in C1).
String jcsDigest(Object? value) => sha256Hex(jcsBytes(value));

/// Strict UTF-8 (no BOM, no overlongs, no encoded surrogates) → JSON →
/// exact canonical round trip. Duplicate keys, whitespace, escapes in a
/// non-canonical form, `1.0`, `1e2` and a trailing newline all fail the
/// round trip.
Object? parseCanonical(Uint8List bytes) {
  final String text;
  try {
    text = const Utf8Decoder(allowMalformed: false).convert(bytes);
  } on FormatException {
    throw const ReleaseV1Error('utf8', 'Expected valid UTF-8 JSON');
  }
  final Object? value;
  try {
    value = jsonDecode(text);
  } on FormatException {
    throw const ReleaseV1Error('json', 'Expected valid UTF-8 JSON');
  }
  final Uint8List again;
  try {
    again = jcsBytes(value);
  } on ReleaseV1Error {
    throw const ReleaseV1Error('jcs', 'Expected canonical JCS bytes');
  }
  if (!_sameBytes(again, bytes)) {
    throw const ReleaseV1Error('jcs', 'Expected canonical JCS bytes');
  }
  return value;
}

bool _sameBytes(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

void _write(StringBuffer out, Object? value, int depth) {
  if (depth > kJcsMaxDepth) {
    throw const ReleaseV1Error('depth', 'JSON exceeds the nesting budget');
  }
  if (value == null) {
    out.write('null');
  } else if (value is bool) {
    out.write(value ? 'true' : 'false');
  } else if (value is String) {
    writeJsonString(out, value);
  } else if (value is num) {
    out.write(jsNumber(value));
  } else if (value is List) {
    out.write('[');
    for (var i = 0; i < value.length; i++) {
      if (i > 0) out.write(',');
      _write(out, value[i], depth + 1);
    }
    out.write(']');
  } else if (value is Map) {
    final keys = <String>[];
    for (final key in value.keys) {
      if (key is! String) {
        throw const ReleaseV1Error('type', 'Expected a JSON value');
      }
      keys.add(key);
    }
    keys.sort();
    out.write('{');
    for (var i = 0; i < keys.length; i++) {
      if (i > 0) out.write(',');
      writeJsonString(out, keys[i]);
      out.write(':');
      _write(out, value[keys[i]], depth + 1);
    }
    out.write('}');
  } else {
    throw const ReleaseV1Error('type', 'Expected a JSON value');
  }
}

/// True when [value] has no lone surrogate (`String.isWellFormed`).
bool isWellFormed(String value) {
  for (var i = 0; i < value.length; i++) {
    final unit = value.codeUnitAt(i);
    if (unit >= 0xD800 && unit <= 0xDBFF) {
      if (i + 1 >= value.length) return false;
      final next = value.codeUnitAt(i + 1);
      if (next < 0xDC00 || next > 0xDFFF) return false;
      i++;
    } else if (unit >= 0xDC00 && unit <= 0xDFFF) {
      return false;
    }
  }
  return true;
}

const _hex = '0123456789abcdef';

/// `JSON.stringify` of a well-formed string.
void writeJsonString(StringBuffer out, String value) {
  if (!isWellFormed(value)) {
    throw const ReleaseV1Error('unicode', 'Invalid Unicode in JSON');
  }
  out.write('"');
  var start = 0;
  for (var i = 0; i < value.length; i++) {
    final unit = value.codeUnitAt(i);
    String? escape;
    if (unit == 0x22) {
      escape = r'\"';
    } else if (unit == 0x5C) {
      escape = r'\\';
    } else if (unit < 0x20) {
      escape = switch (unit) {
        0x08 => r'\b',
        0x09 => r'\t',
        0x0A => r'\n',
        0x0C => r'\f',
        0x0D => r'\r',
        _ => '\\u00${_hex[unit >> 4]}${_hex[unit & 15]}',
      };
    }
    if (escape != null) {
      out
        ..write(value.substring(start, i))
        ..write(escape);
      start = i + 1;
    }
  }
  out
    ..write(value.substring(start))
    ..write('"');
}

/// ECMAScript `Number::toString(10)` within the publisher profile:
/// non-finite numbers and integers outside the safe range are rejected.
String jsNumber(num value) {
  if (!value.isFinite) {
    throw const ReleaseV1Error('number', 'Number is outside the JSON profile');
  }
  if (value is int || value == value.truncateToDouble()) {
    // An integral double (also every int on the Web) prints as an integer
    // in JavaScript; it must be a safe integer.
    if (value.abs() > kMaxSafeInteger) {
      throw const ReleaseV1Error(
        'number',
        'Number is outside the JSON profile',
      );
    }
    return value.toInt().toString();
  }
  final negative = value < 0;
  final digits = _shortestDigits(value.abs().toDouble());
  final s = digits.$1;
  final n = digits.$2;
  final k = s.length;
  final String body;
  if (k <= n && n <= 21) {
    body = s + '0' * (n - k);
  } else if (0 < n && n <= 21) {
    body = '${s.substring(0, n)}.${s.substring(n)}';
  } else if (-6 < n && n <= 0) {
    body = '0.${'0' * -n}$s';
  } else {
    final e = n - 1;
    final exponent = e < 0 ? '-${-e}' : '+$e';
    body = k == 1 ? '${s}e$exponent' : '${s[0]}.${s.substring(1)}e$exponent';
  }
  return negative ? '-$body' : body;
}

/// Shortest round-trip decimal digits of a positive finite double and the
/// position n of the decimal point (value = 0.digits × 10^n), taken from
/// Dart's own shortest representation (VM and Web both print shortest).
(String, int) _shortestDigits(double value) {
  final text = value.toString();
  final parts = text.split(RegExp('[eE]'));
  final exponent = parts.length > 1 ? int.parse(parts[1]) : 0;
  final mantissa = parts[0].split('.');
  final integer = mantissa[0];
  final fraction = mantissa.length > 1 ? mantissa[1] : '';
  var digits = integer + fraction;
  var point = integer.length + exponent;
  var lead = 0;
  while (lead < digits.length - 1 && digits[lead] == '0') {
    lead++;
  }
  digits = digits.substring(lead);
  point -= lead;
  var end = digits.length;
  while (end > 1 && digits[end - 1] == '0') {
    end--;
  }
  return (digits.substring(0, end), point);
}
