/// Announcements — notices from admins to all users.
///
/// Created in the admin panel (permission: sendAnnouncements, enforced
/// server-side). Shown as a banner on the home screen until dismissed.
/// In v1 announcements are local; the server feed is
/// GET /api/v1/announcements (docs/live-api.md §9).
///
/// ## Eid special announcements (v2.0.9, feature H)
///
/// An announcement becomes an Eid special notice when ANY of these
/// hold (checked in this order):
///
/// 1. JSON field `kind` equals `'eid'` (case-insensitive), or
/// 2. the body contains structured lines (see below), or
/// 3. JSON field `eid_trains` is a non-empty list.
///
/// ### Preferred JSON fields (server / future admin UI)
///
/// ```json
/// {
///   "kind": "eid",
///   "event_date": "2027-03-20",
///   "eid_trains": [
///     {"number": "701", "name": "Subarna Express",
///      "route": "Dhaka-Chattogram", "departure": "07:00",
///      "arrival": "12:20", "note": "Eid special"}
///   ]
/// }
/// ```
///
/// `event_date` is the announced Eid day (`yyyy-MM-dd`; a full ISO
/// timestamp is also accepted and normalised to local midnight).
/// Eid dates and trains are NEVER invented by the app: without an
/// admin announcement they stay empty and the UI says so.
///
/// ### Structured body-line fallback (works with today's PHP)
///
/// The current PHP announcement store keeps only
/// title/body/until/active/by/at, so admins can embed the same data
/// as plain lines anywhere in the body:
///
/// ```text
/// EID_DATE: 2027-03-20
/// TRAIN: 701 | Subarna Express | Dhaka-Chattogram | 07:00
/// TRAIN: 702 | Subarna Express | Chattogram-Dhaka | 15:30 | 20:50 | Return
/// ```
///
/// Format: `TRAIN: number | name | route | departure | arrival | note`
/// — trailing fields are optional (`arrival` and `note` may be
/// omitted). Prefixes are case-insensitive. Explicit JSON fields win
/// over body lines when both are present. Structured lines are
/// stripped from [Announcement.displayBody] so banners stay readable.
///
/// The PHP worker only needs to (a) accept/store/return the optional
/// `kind`, `event_date` and `eid_trains` fields for the JSON path;
/// the body-line path needs no server change at all.
library;

/// One Eid special train exactly as announced by an admin.
///
/// All fields are display text copied from the announcement — the
/// app never fills in missing times or routes.
class EidTrainInfo {
  const EidTrainInfo({
    required this.number,
    required this.name,
    this.route = '',
    this.departure,
    this.arrival,
    this.note,
  });

  /// Train number as announced, e.g. '701'. May be '' when the
  /// admin announced a name-only special (rare).
  final String number;
  final String name;

  /// Route text as announced, e.g. 'Dhaka-Chattogram'. '' if absent.
  final String route;

  /// Departure time text as announced (e.g. '07:00'), or null.
  final String? departure;

  /// Arrival time text as announced, or null.
  final String? arrival;

  /// Free-text note as announced, or null.
  final String? note;

  Map<String, dynamic> toJson() => {
        'number': number,
        'name': name,
        'route': route,
        if (departure != null) 'departure': departure,
        if (arrival != null) 'arrival': arrival,
        if (note != null) 'note': note,
      };

  factory EidTrainInfo.fromJson(Map<String, dynamic> json) {
    String? text(List<String> keys) {
      for (final key in keys) {
        final value = json[key];
        if (value != null) {
          final s = value.toString().trim();
          if (s.isNotEmpty) return s;
        }
      }
      return null;
    }

    return EidTrainInfo(
      number: text(['number', 'train_number', 'no']) ?? '',
      name: text(['name', 'train_name']) ?? '',
      route: text(['route']) ?? '',
      departure: text(['departure', 'dep', 'departure_time']),
      arrival: text(['arrival', 'arr', 'arrival_time']),
      note: text(['note']),
    );
  }

  /// Parses one `TRAIN:` body line payload (the part after the
  /// prefix): `number | name | route | departure | arrival | note`.
  /// Returns null when neither number nor name is present.
  static EidTrainInfo? parseBodyLine(String payload) {
    final parts = payload.split('|').map((p) => p.trim()).toList();
    String at(int index) => index < parts.length ? parts[index] : '';
    final number = at(0);
    final name = at(1);
    if (number.isEmpty && name.isEmpty) return null;
    String? opt(int index) {
      final value = at(index);
      return value.isEmpty ? null : value;
    }

    return EidTrainInfo(
      number: number,
      name: name,
      route: at(2),
      departure: opt(3),
      arrival: opt(4),
      note: opt(5),
    );
  }
}

/// Structured Eid data extracted from an announcement body.
class _BodyEidData {
  const _BodyEidData({this.eventDate, this.trains = const []});

  final DateTime? eventDate;
  final List<EidTrainInfo> trains;

  bool get hasData => eventDate != null || trains.isNotEmpty;
}

final RegExp _eidDateLine = RegExp(r'^\s*EID_DATE\s*:\s*(\S+)\s*$',
    caseSensitive: false);
final RegExp _trainLine =
    RegExp(r'^\s*TRAIN\s*:\s*(.+)$', caseSensitive: false);
final RegExp _dateOnly = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

/// Strictly parses a `yyyy-MM-dd` date to local midnight. Returns
/// null for malformed or impossible dates (e.g. 2027-02-30) instead
/// of silently rolling over to another day.
DateTime? parseEidDateOnly(String raw) {
  final match = _dateOnly.firstMatch(raw.trim());
  if (match == null) return null;
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final date = DateTime(year, month, day);
  if (date.year != year || date.month != month || date.day != day) {
    return null;
  }
  return date;
}

/// Parses a JSON `event_date` value: `yyyy-MM-dd` or a full ISO
/// timestamp (normalised to local midnight). Null when unparseable.
DateTime? parseEventDateValue(Object? value) {
  if (value == null) return null;
  final raw = value.toString().trim();
  if (raw.isEmpty) return null;
  final dateOnly = parseEidDateOnly(raw);
  if (dateOnly != null) return dateOnly;
  final parsed = DateTime.tryParse(raw);
  if (parsed == null) return null;
  final local = parsed.toLocal();
  return DateTime(local.year, local.month, local.day);
}

_BodyEidData _parseBodyEidData(String body) {
  DateTime? eventDate;
  final trains = <EidTrainInfo>[];
  for (final line in body.split('\n')) {
    final dateMatch = _eidDateLine.firstMatch(line);
    if (dateMatch != null) {
      eventDate ??= parseEidDateOnly(dateMatch.group(1)!);
      continue;
    }
    final trainMatch = _trainLine.firstMatch(line);
    if (trainMatch != null) {
      final train = EidTrainInfo.parseBodyLine(trainMatch.group(1)!);
      if (train != null) trains.add(train);
    }
  }
  return _BodyEidData(eventDate: eventDate, trains: trains);
}

bool _isStructuredLine(String line) =>
    _eidDateLine.hasMatch(line) || _trainLine.hasMatch(line);

String _formatDateOnly(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

class Announcement {
  const Announcement({
    required this.id,
    required this.title,
    required this.body,
    required this.createdBy,
    required this.createdAt,
    this.active = true,
    this.kind,
    this.eventDate,
    this.eidTrains = const [],
    this.until,
  });

  final String id;
  final String title;
  final String body;
  final String createdBy;
  final DateTime createdAt;
  final bool active;

  /// Announcement kind, e.g. 'eid'. Null for ordinary notices.
  /// Stored lower-cased when parsed from JSON/body.
  final String? kind;

  /// Announced Eid day (local midnight), or null when no date has
  /// been announced. Never estimated by the app.
  final DateTime? eventDate;

  /// Eid special trains exactly as announced (may be empty).
  final List<EidTrainInfo> eidTrains;

  /// Expiry from the server feed (`until`), when provided.
  final DateTime? until;

  /// True when this announcement carries Eid special data:
  /// `kind == 'eid'`, structured body lines, or announced trains.
  bool get isEid {
    if (kind?.toLowerCase() == 'eid') return true;
    if (eidTrains.isNotEmpty) return true;
    return _parseBodyEidData(body).hasData;
  }

  /// Body with structured `EID_DATE:` / `TRAIN:` lines removed, for
  /// banner/card display. Falls back to the raw body when stripping
  /// would leave nothing but the title context is preferred by the
  /// caller; here an all-structured body yields ''.
  String get displayBody {
    final kept = body
        .split('\n')
        .where((line) => !_isStructuredLine(line))
        .join('\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    return kept;
  }

  Announcement copyWith({
    bool? active,
    String? kind,
    DateTime? eventDate,
    List<EidTrainInfo>? eidTrains,
    DateTime? until,
  }) =>
      Announcement(
        id: id,
        title: title,
        body: body,
        createdBy: createdBy,
        createdAt: createdAt,
        active: active ?? this.active,
        kind: kind ?? this.kind,
        eventDate: eventDate ?? this.eventDate,
        eidTrains: eidTrains ?? this.eidTrains,
        until: until ?? this.until,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'body': body,
        'created_by': createdBy,
        'created_at': createdAt.toIso8601String(),
        'active': active,
        if (kind != null) 'kind': kind,
        if (eventDate != null) 'event_date': _formatDateOnly(eventDate!),
        if (eidTrains.isNotEmpty)
          'eid_trains': eidTrains.map((t) => t.toJson()).toList(),
        if (until != null) 'until': until!.toIso8601String(),
      };

  /// Tolerant parser accepting BOTH shapes:
  ///
  /// * Local storage: id(String)/title/body/created_by/created_at/
  ///   active (+ optional kind/event_date/eid_trains/until).
  /// * PHP feed: id(int)/title/body/until/at (+ by/active on the
  ///   admin list; optional kind/event_date/eid_trains when the
  ///   server adds them).
  ///
  /// Explicit JSON Eid fields win; structured body lines fill gaps.
  factory Announcement.fromJson(Map<String, dynamic> json) {
    final body = json['body']?.toString() ?? '';
    final bodyData = _parseBodyEidData(body);

    final kindText = json['kind']?.toString().trim().toLowerCase();
    final rawKind = (kindText == null || kindText.isEmpty) ? null : kindText;
    final jsonDate = parseEventDateValue(
      json['event_date'] ?? json['eventDate'],
    );

    final trains = <EidTrainInfo>[];
    final rawTrains = json['eid_trains'] ?? json['eidTrains'];
    if (rawTrains is List) {
      for (final entry in rawTrains) {
        if (entry is Map<String, dynamic>) {
          trains.add(EidTrainInfo.fromJson(entry));
        } else if (entry is Map) {
          trains.add(EidTrainInfo.fromJson(entry.cast<String, dynamic>()));
        }
      }
    }
    if (trains.isEmpty) trains.addAll(bodyData.trains);

    final isEid = rawKind == 'eid' || bodyData.hasData || trains.isNotEmpty;

    DateTime? parseTs(Object? value) =>
        value == null ? null : DateTime.tryParse(value.toString());

    final rawActive = json['active'];
    final active = rawActive is bool
        ? rawActive
        : rawActive is num
            ? rawActive != 0
            : true;

    return Announcement(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      body: body,
      createdBy: (json['created_by'] ?? json['by'])?.toString() ?? '',
      createdAt: parseTs(json['created_at'] ?? json['at']) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      active: active,
      kind: rawKind ?? (isEid ? 'eid' : null),
      eventDate: jsonDate ?? bodyData.eventDate,
      eidTrains: trains,
      until: parseTs(json['until']),
    );
  }
}
