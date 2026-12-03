import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the v2.0.9 i18n completeness work: the EN and BN maps in
/// app_strings.dart must always carry identical key sets, and every
/// key must use the same `{placeholder}` names in both languages.
/// Runs on the host, so it can read the source file directly.
void main() {
  final source = File('lib/l10n/app_strings.dart').readAsStringSync();

  Map<String, String> parseMap(String startMarker, String? endMarker) {
    final start = source.indexOf(startMarker);
    expect(start, isNonNegative, reason: 'map $startMarker not found');
    final end = endMarker == null
        ? source.length
        : source.indexOf(endMarker, start);
    final block = source.substring(start, end);
    final entries = <String, String>{};
    // Entries look like: 'key': 'value', possibly spanning lines for
    // the value (adjacent string literals are not used in this file;
    // values are single quoted strings, sometimes on the next line).
    final pattern = RegExp(
      r"""'([a-z0-9_]+)':\s*(?:'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)")""",
      dotAll: true,
    );
    for (final match in pattern.allMatches(block)) {
      final key = match.group(1)!;
      if (key == 'en' || key == 'bn') continue;
      expect(entries.containsKey(key), isFalse,
          reason: 'duplicate key $key in $startMarker map');
      entries[key] = match.group(2) ?? match.group(3) ?? '';
    }
    return entries;
  }

  Set<String> placeholders(String value) =>
      RegExp(r'\{([a-zA-Z0-9_]+)\}').allMatches(value).map((m) => m.group(1)!).toSet();

  test('EN and BN key sets are identical', () {
    final en = parseMap("'en': {", "'bn': {");
    final bn = parseMap("'bn': {", null);
    expect(en.keys.toSet(), bn.keys.toSet(),
        reason:
            'EN-only: ${en.keys.toSet().difference(bn.keys.toSet())}, '
            'BN-only: ${bn.keys.toSet().difference(en.keys.toSet())}');
  });

  test('placeholders match per key in EN and BN', () {
    final en = parseMap("'en': {", "'bn': {");
    final bn = parseMap("'bn': {", null);
    for (final key in en.keys) {
      expect(placeholders(en[key]!), placeholders(bn[key]!),
          reason: 'placeholder mismatch for $key');
    }
  });
}
