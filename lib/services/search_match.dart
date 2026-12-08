import '../models/station.dart';
import '../models/train.dart';

/// Spelling-tolerant search matching for Bangla + English queries.
///
/// Normalization: lowercasing, Latin diacritic stripping, Bangla
/// digit → Latin digit conversion, zero-width joiner/non-joiner
/// and nukta removal (so য় typed as য+় or য় both match), and
/// whitespace/punctuation collapsing. Matching tiers, best first:
/// exact, prefix, word-prefix, contains, then fuzzy (Levenshtein
/// distance ≤ 2 against the whole candidate or any of its words).
///
/// Used for station search (name EN/BN, station code, slug) and
/// train search (name EN/BN, train number, slug). The bundled
/// dataset carries a station `code` for only 4 of 527 stations
/// and no former-name field, so code matching helps those four
/// stations only; former names are not invented here.

/// Diacritic folding for common Latin letters.
const Map<String, String> _latinFold = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a',
  'ā': 'a', 'ă': 'a', 'ą': 'a',
  'ç': 'c', 'ć': 'c', 'ĉ': 'c', 'ċ': 'c', 'č': 'c',
  'ď': 'd', 'đ': 'd',
  'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', 'ĕ': 'e',
  'ė': 'e', 'ę': 'e', 'ě': 'e',
  'ĝ': 'g', 'ğ': 'g', 'ġ': 'g', 'ģ': 'g',
  'ĥ': 'h', 'ħ': 'h',
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ĩ': 'i', 'ī': 'i',
  'ĭ': 'i', 'į': 'i', 'ı': 'i',
  'ĵ': 'j',
  'ķ': 'k',
  'ĺ': 'l', 'ļ': 'l', 'ľ': 'l', 'ŀ': 'l', 'ł': 'l',
  'ñ': 'n', 'ń': 'n', 'ņ': 'n', 'ň': 'n',
  'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ø': 'o',
  'ō': 'o', 'ŏ': 'o', 'ő': 'o',
  'ŕ': 'r', 'ŗ': 'r', 'ř': 'r',
  'ś': 's', 'ŝ': 's', 'ş': 's', 'š': 's',
  'ţ': 't', 'ť': 't', 'ŧ': 't',
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ũ': 'u', 'ū': 'u',
  'ŭ': 'u', 'ů': 'u', 'ű': 'u', 'ų': 'u',
  'ý': 'y', 'ÿ': 'y', 'ŷ': 'y',
  'ź': 'z', 'ż': 'z', 'ž': 'z',
  'æ': 'ae', 'œ': 'oe', 'ß': 'ss',
};

const String _banglaDigits = '০১২৩৪৫৬৭৮৯';

/// Normalizes [input] for search comparison.
String normalizeForSearch(String input) {
  final buffer = StringBuffer();
  for (final rune in input.toLowerCase().runes) {
    final char = String.fromCharCode(rune);
    // Bangla digits → Latin digits (train numbers typed in Bangla).
    final digitIndex = _banglaDigits.indexOf(char);
    if (digitIndex >= 0) {
      buffer.write(digitIndex);
      continue;
    }
    // Drop combining diacritics, zero-width joiner/non-joiner and
    // the Bangla nukta (U+09BC) so য়/ড়/ঢ় typed with or without
    // the nukta still match; fold the precomposed nukta letters
    // (য় U+09DF, ড় U+09DC, ঢ় U+09DD) to their base letters.
    if ((rune >= 0x0300 && rune <= 0x036F) ||
        rune == 0x200C ||
        rune == 0x200D ||
        rune == 0x09BC) {
      continue;
    }
    if (rune == 0x09DF) {
      buffer.writeCharCode(0x09AF); // য় → য
      continue;
    }
    if (rune == 0x09DC) {
      buffer.writeCharCode(0x09A1); // ড় → ড
      continue;
    }
    if (rune == 0x09DD) {
      buffer.writeCharCode(0x09A2); // ঢ় → ঢ
      continue;
    }
    final folded = _latinFold[char];
    if (folded != null) {
      buffer.write(folded);
      continue;
    }
    // Keep letters, digits and spaces; drop other punctuation
    // (apostrophes in "Cox's Bazar", hyphens in slugs, …).
    if ((rune >= 0x61 && rune <= 0x7A) || // a-z
        (rune >= 0x30 && rune <= 0x39) || // 0-9
        (rune >= 0x0980 && rune <= 0x09FF) || // Bangla block
        rune == 0x20) {
      buffer.write(char);
    } else if (rune == 0x2D || rune == 0x5F) {
      buffer.write(' ');
    }
  }
  return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Levenshtein edit distance, capped: returns a value greater
/// than [maxDistance] as soon as the distance is known to exceed
/// it, so fuzzy checks stay cheap.
int _editDistance(String a, String b, int maxDistance) {
  if ((a.length - b.length).abs() > maxDistance) return maxDistance + 1;
  var previous = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final current = List<int>.filled(b.length + 1, 0)..[0] = i;
    var rowMin = current[0];
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      var best = previous[j] + 1;
      if (current[j - 1] + 1 < best) best = current[j - 1] + 1;
      if (previous[j - 1] + cost < best) best = previous[j - 1] + cost;
      current[j] = best;
      if (best < rowMin) rowMin = best;
    }
    if (rowMin > maxDistance) return maxDistance + 1;
    previous = current;
  }
  return previous[b.length];
}

/// Match tier of normalized [needle] against normalized
/// [candidate]: 0 exact, 1 prefix, 2 word-prefix, 3 contains,
/// 4 fuzzy (edit distance ≤ 2), or null for no match.
int? matchTier(String needle, String candidate) {
  if (needle.isEmpty || candidate.isEmpty) return null;
  if (candidate == needle) return 0;
  if (candidate.startsWith(needle)) return 1;
  final words = candidate.split(' ');
  for (final word in words) {
    if (word.startsWith(needle)) return 2;
  }
  if (candidate.contains(needle)) return 3;
  // Fuzzy: tolerate up to 2 edits against the whole candidate or
  // any single word (misspellings like "gaibanda" → "gaibandha").
  // Very short queries stay exact/prefix-only to avoid noise.
  if (needle.length >= 4) {
    if (_editDistance(needle, candidate, 2) <= 2) return 4;
    for (final word in words) {
      if (_editDistance(needle, word, 2) <= 2) return 4;
    }
  }
  return null;
}

/// Best (lowest) tier of [needle] across [candidates], or null.
int? bestTier(String needle, Iterable<String> candidates) {
  int? best;
  for (final candidate in candidates) {
    final tier = matchTier(needle, candidate);
    if (tier != null && (best == null || tier < best)) {
      best = tier;
      if (best == 0) break;
    }
  }
  return best;
}

/// Searchable fields of a station, normalized.
List<String> _stationFields(Station station) => [
      normalizeForSearch(station.nameEn),
      normalizeForSearch(station.nameBn),
      normalizeForSearch(station.slug),
      if (station.code != null) normalizeForSearch(station.code!),
    ];

/// Stations matching [query], best matches first. An empty query
/// returns [stations] unchanged.
List<Station> rankStations(List<Station> stations, String query) {
  final needle = normalizeForSearch(query);
  if (needle.isEmpty) return stations;
  final scored = <(int, Station)>[];
  for (final station in stations) {
    final tier = bestTier(needle, _stationFields(station));
    if (tier != null) scored.add((tier, station));
  }
  scored.sort((a, b) {
    final byTier = a.$1.compareTo(b.$1);
    if (byTier != 0) return byTier;
    return a.$2.nameEn.compareTo(b.$2.nameEn);
  });
  return [for (final entry in scored) entry.$2];
}

/// Trains matching [query], best matches first. An empty query
/// returns [trains] unchanged.
List<TrainSummary> rankTrains(List<TrainSummary> trains, String query) {
  final needle = normalizeForSearch(query);
  if (needle.isEmpty) return trains;
  final scored = <(int, TrainSummary)>[];
  for (final train in trains) {
    final tier = bestTier(needle, [
      normalizeForSearch(train.nameEn),
      normalizeForSearch(train.nameBn),
      normalizeForSearch(train.trainNumber),
      normalizeForSearch(train.slug),
    ]);
    if (tier != null) scored.add((tier, train));
  }
  scored.sort((a, b) {
    final byTier = a.$1.compareTo(b.$1);
    if (byTier != 0) return byTier;
    return a.$2.nameEn.compareTo(b.$2.nameEn);
  });
  return [for (final entry in scored) entry.$2];
}

/// The single best station for free-text [query] (from/to field
/// resolution), or null when nothing matches.
Station? bestStationMatch(List<Station> stations, String query) {
  final ranked = rankStations(stations, query);
  return ranked.isEmpty ? null : ranked.first;
}
