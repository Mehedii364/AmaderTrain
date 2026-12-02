/// Search history + trip history.
///
/// Search history: the last 20 search queries (train / station /
/// from–to). Trip history: trains the user followed (journey screen) or
/// shared live on, with the date. Both are stored on-device only and
/// can be cleared from the profile screen.
class SearchHistoryEntry {
  const SearchHistoryEntry({
    required this.query,
    this.from,
    this.to,
    required this.at,
  });

  final String query;
  final String? from;
  final String? to;
  final DateTime at;

  String get label {
    if (from != null && from!.isNotEmpty || to != null && to!.isNotEmpty) {
      return '${from ?? '—'} → ${to ?? '—'}';
    }
    return query;
  }

  Map<String, dynamic> toJson() => {
        'query': query,
        'from': from,
        'to': to,
        'at': at.toIso8601String(),
      };

  factory SearchHistoryEntry.fromJson(Map<String, dynamic> json) =>
      SearchHistoryEntry(
        query: json['query'] as String? ?? '',
        from: json['from'] as String?,
        to: json['to'] as String?,
        at: DateTime.tryParse(json['at'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
}

class TripHistoryEntry {
  const TripHistoryEntry({
    required this.trainSlug,
    required this.trainNumber,
    required this.trainNameEn,
    this.trainNameBn,
    required this.at,
    this.sharedLive = false,
  });

  final String trainSlug;
  final String trainNumber;
  final String trainNameEn;
  final String? trainNameBn;
  final DateTime at;

  String trainNameFor(String language) =>
      language == 'bn' && (trainNameBn?.isNotEmpty ?? false)
          ? trainNameBn!
          : trainNameEn;
  final bool sharedLive;

  Map<String, dynamic> toJson() => {
        'train_slug': trainSlug,
        'train_number': trainNumber,
        'train_name_en': trainNameEn,
        'train_name_bn': trainNameBn,
        'at': at.toIso8601String(),
        'shared_live': sharedLive,
      };

  factory TripHistoryEntry.fromJson(Map<String, dynamic> json) =>
      TripHistoryEntry(
        trainSlug: json['train_slug'] as String? ?? '',
        trainNumber: json['train_number'] as String? ?? '',
        trainNameEn: json['train_name_en'] as String? ?? '',
        trainNameBn: json['train_name_bn'] as String?,
        at: DateTime.tryParse(json['at'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        sharedLive: json['shared_live'] as bool? ?? false,
      );
}
