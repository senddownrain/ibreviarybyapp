import 'dart:convert';
import 'dart:typed_data';

import 'package:mybrev_flutter/content/release_v1/jcs.dart';

import 'diagnostic.dart';

const biblePlanMaxBytes = 2097152;
const biblePlanMaxDepth = 16;

/// Dart's JSON decoder keeps only the last occurrence of a key. Validate the
/// token stream first so the editor can accept formatted JSON without losing
/// duplicates. Limit recursion before handing the input to jsonDecode.
Object? decodeBiblePlanJson(
  Uint8List bytes, {
  int maxBytes = biblePlanMaxBytes,
}) {
  if (bytes.length > maxBytes) rejectBiblePlan('LIMIT', '');
  if (bytes.length >= 3 &&
      bytes[0] == 0xef &&
      bytes[1] == 0xbb &&
      bytes[2] == 0xbf) {
    rejectBiblePlan('UTF8', '');
  }
  final String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    rejectBiblePlan('UTF8', '');
  }
  try {
    _JsonTokens(text).check();
    return jsonDecode(text);
  } on FormatException {
    rejectBiblePlan('JSON', '');
  }
}

String biblePlanPointer(String path, String key) =>
    '$path/${key.replaceAll('~', '~0').replaceAll('/', '~1')}';

bool biblePlanBytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

final class _JsonTokens {
  _JsonTokens(this.text);

  final String text;
  int _offset = 0;

  static final _scalar = RegExp(
    r'(?:null|true|false|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)',
  );

  void check() {
    _value(0, '');
    _space();
    if (_offset != text.length) rejectBiblePlan('JSON', '');
  }

  void _value(int depth, String path) {
    if (depth > biblePlanMaxDepth) rejectBiblePlan('LIMIT', path);
    _space();
    if (_take(0x7b)) {
      final keys = <String>{};
      _space();
      if (_take(0x7d)) return;
      do {
        _space();
        final key = _readString(path);
        final child = biblePlanPointer(path, key);
        if (!keys.add(key)) rejectBiblePlan('DUPLICATE_KEY', child);
        _space();
        if (!_take(0x3a)) rejectBiblePlan('JSON', child);
        _value(depth + 1, child);
        _space();
      } while (_take(0x2c));
      if (!_take(0x7d)) rejectBiblePlan('JSON', path);
    } else if (_take(0x5b)) {
      _space();
      if (_take(0x5d)) return;
      var index = 0;
      do {
        _value(depth + 1, '$path/$index');
        index++;
        _space();
      } while (_take(0x2c));
      if (!_take(0x5d)) rejectBiblePlan('JSON', path);
    } else if (_peek == 0x22) {
      _readString(path);
    } else {
      final scalar = _scalar.matchAsPrefix(text, _offset);
      if (scalar == null) rejectBiblePlan('JSON', path);
      final literal = scalar.group(0)!;
      if (literal != 'true' &&
          literal != 'false' &&
          literal != 'null' &&
          !_isExactInteger(literal)) {
        rejectBiblePlan('NUMBER', path);
      }
      _offset = scalar.end;
    }
  }

  String _readString(String path) {
    final start = _offset;
    if (!_take(0x22)) rejectBiblePlan('JSON', path);
    while (_offset < text.length) {
      final unit = text.codeUnitAt(_offset++);
      if (unit == 0x22) {
        final value = jsonDecode(text.substring(start, _offset)) as String;
        if (!isWellFormed(value)) rejectBiblePlan('UNICODE', path);
        return value;
      }
      if (unit == 0x5c && _offset < text.length) _offset++;
    }
    rejectBiblePlan('JSON', path);
  }

  int? get _peek => _offset < text.length ? text.codeUnitAt(_offset) : null;

  bool _take(int unit) {
    if (_peek != unit) return false;
    _offset++;
    return true;
  }

  void _space() {
    while (switch (_peek) {
      0x20 || 0x09 || 0x0a || 0x0d => true,
      _ => false,
    }) {
      _offset++;
    }
  }
}

final _exponent = RegExp('[eE]');

bool _isExactInteger(String literal) {
  final value = num.parse(literal);
  if (!value.isFinite ||
      value.abs() > kMaxSafeInteger ||
      value != value.truncateToDouble()) {
    return false;
  }
  final scientific = literal.split(_exponent);
  final decimal = scientific.first.split('.');
  final fraction = decimal.length == 2 ? decimal.last : '';
  final digits = decimal.first.replaceFirst('-', '') + fraction;
  var significant = digits.length;
  while (significant > 0 && digits.codeUnitAt(significant - 1) == 0x30) {
    significant--;
  }
  if (significant == 0) return true;
  final exponent = scientific.length == 2 ? double.parse(scientific.last) : 0;
  return exponent - fraction.length + (digits.length - significant) >= 0;
}
