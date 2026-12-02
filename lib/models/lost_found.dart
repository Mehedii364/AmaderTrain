/// Lost & Found posts.
///
/// A passenger posts an item lost (or found) on a train. Posts are USER
/// CLAIMS — labelled "unverified" in the UI, never presented as confirmed
/// by the railway. The reporter must NOT put a phone number or address
/// in the post (the UI warns about this); contact happens through the
/// in-app chat instead.
///
/// Status flow: lost → found → returned. Anyone can mark their own post
/// returned; old posts (30+ days) are hidden automatically.
enum LostFoundStatus { lost, found, returned }

extension LostFoundStatusKey on LostFoundStatus {
  String get key => switch (this) {
        LostFoundStatus.lost => 'lost',
        LostFoundStatus.found => 'found',
        LostFoundStatus.returned => 'returned',
      };

  static LostFoundStatus fromKey(String key) => switch (key) {
        'found' => LostFoundStatus.found,
        'returned' => LostFoundStatus.returned,
        _ => LostFoundStatus.lost,
      };
}

class LostFoundPost {
  const LostFoundPost({
    required this.id,
    required this.trainSlug,
    required this.trainNumber,
    this.stationSlug,
    this.stationNameEn,
    this.stationNameBn,
    required this.itemName,
    this.description,
    required this.lostDate,
    required this.status,
    required this.reporterDeviceId,
    required this.createdAt,
  });

  final String id;
  final String trainSlug;
  final String trainNumber;
  final String? stationSlug;
  final String? stationNameEn;
  final String? stationNameBn;

  String? stationNameFor(String language) =>
      language == 'bn' && (stationNameBn?.isNotEmpty ?? false)
          ? stationNameBn
          : stationNameEn;
  final String itemName;
  final String? description;

  /// The date the item was lost/found (user-supplied).
  final DateTime lostDate;

  final LostFoundStatus status;
  final String reporterDeviceId;
  final DateTime createdAt;

  bool get isMine => false; // set by the service when listing

  bool isVisibleAt(DateTime now) =>
      status != LostFoundStatus.returned &&
      now.difference(createdAt) <= const Duration(days: 30);

  LostFoundPost copyWith({LostFoundStatus? status}) => LostFoundPost(
        id: id,
        trainSlug: trainSlug,
        trainNumber: trainNumber,
        stationSlug: stationSlug,
        stationNameEn: stationNameEn,
        stationNameBn: stationNameBn,
        itemName: itemName,
        description: description,
        lostDate: lostDate,
        status: status ?? this.status,
        reporterDeviceId: reporterDeviceId,
        createdAt: createdAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'train_slug': trainSlug,
        'train_number': trainNumber,
        'station_slug': stationSlug,
        'station_name_en': stationNameEn,
        'station_name_bn': stationNameBn,
        'item_name': itemName,
        'description': description,
        'lost_date': lostDate.toIso8601String(),
        'status': status.key,
        'reporter_device_id': reporterDeviceId,
        'created_at': createdAt.toIso8601String(),
      };

  factory LostFoundPost.fromJson(Map<String, dynamic> json) => LostFoundPost(
        id: json['id'] as String? ?? '',
        trainSlug: json['train_slug'] as String? ?? '',
        trainNumber: json['train_number'] as String? ?? '',
        stationSlug: json['station_slug'] as String?,
        stationNameEn: json['station_name_en'] as String?,
        stationNameBn: json['station_name_bn'] as String?,
        itemName: json['item_name'] as String? ?? '',
        description: json['description'] as String?,
        lostDate: DateTime.tryParse(json['lost_date'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        status: LostFoundStatusKey.fromKey(json['status'] as String? ?? 'lost'),
        reporterDeviceId: json['reporter_device_id'] as String? ?? '',
        createdAt: DateTime.tryParse(json['created_at'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
}
