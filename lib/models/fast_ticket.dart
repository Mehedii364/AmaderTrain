/// Fast Ticket (দ্রুত টিকিট) models — v2.16.0.
///
/// Privacy contract: [PassengerProfile] data (name, NID, mobile,
/// date of birth) lives ONLY in on-device storage
/// (SharedPreferences, app-private). It is never sent to the
/// Amader Train server, never logged, and never included in
/// backups/exports. The user copies values into the official
/// Bangladesh Railway eTicket site themselves; the app never
/// stores eTicket passwords, OTPs or payment PINs.
library;

/// Seat classes offered by the official BR eTicket system, with
/// the class codes the official search accepts.
enum TicketClass {
  shovan('SHOVAN', 'শোভন', 'Shovan'),
  shulov('SHULOV', 'শুলভ', 'Shulov'),
  shovanChair('S_CHAIR', 'শোভন চেয়ার', 'Shovan Chair'),
  firstChair('F_CHAIR', 'প্রথম শ্রেণি চেয়ার', 'First Class Chair'),
  firstSeat('F_SEAT', 'প্রথম শ্রেণি সিট', 'First Class Seat'),
  firstBerth('F_BERTH', 'প্রথম শ্রেণি বার্থ', 'First Class Berth'),
  snigdha('SNIGDHA', 'স্নিগ্ধা', 'Snigdha (AC Chair)'),
  acSeat('AC_S', 'এসি সিট', 'AC Seat'),
  acBerth('AC_B', 'এসি বার্থ', 'AC Berth');

  const TicketClass(this.code, this.nameBn, this.nameEn);

  /// Official eTicket class code (used in the search link).
  final String code;
  final String nameBn;
  final String nameEn;

  String nameFor(String language) => language == 'bn' ? nameBn : nameEn;

  static TicketClass fromCode(String? code) {
    for (final value in values) {
      if (value.code == code) return value;
    }
    return TicketClass.shovanChair;
  }
}

/// A saved passenger, stored on this device only.
class PassengerProfile {
  const PassengerProfile({
    required this.id,
    required this.nameEn,
    required this.nid,
    required this.mobile,
    this.dateOfBirth,
    this.isSelf = false,
  });

  final String id;

  /// Name in English, exactly as printed on the NID (the official
  /// site asks for the English name).
  final String nameEn;

  /// National ID number (10, 13 or 17 digits). On-device only.
  final String nid;

  /// 11-digit mobile number (01XXXXXXXXX) — the eTicket login
  /// number for the account holder.
  final String mobile;

  /// Optional date of birth, 'yyyy-MM-dd'.
  final String? dateOfBirth;

  /// True for the account holder's own profile.
  final bool isSelf;

  /// NID with all but the last 4 digits hidden, for display.
  String get nidMasked {
    if (nid.length <= 4) return nid;
    return '${'•' * (nid.length - 4)}${nid.substring(nid.length - 4)}';
  }

  PassengerProfile copyWith({
    String? nameEn,
    String? nid,
    String? mobile,
    String? dateOfBirth,
    bool? isSelf,
    bool clearDob = false,
  }) {
    return PassengerProfile(
      id: id,
      nameEn: nameEn ?? this.nameEn,
      nid: nid ?? this.nid,
      mobile: mobile ?? this.mobile,
      dateOfBirth: clearDob ? null : (dateOfBirth ?? this.dateOfBirth),
      isSelf: isSelf ?? this.isSelf,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name_en': nameEn,
        'nid': nid,
        'mobile': mobile,
        if (dateOfBirth != null) 'dob': dateOfBirth,
        'is_self': isSelf,
      };

  factory PassengerProfile.fromJson(Map<String, dynamic> json) {
    return PassengerProfile(
      id: json['id'] as String? ?? '',
      nameEn: json['name_en'] as String? ?? '',
      nid: json['nid'] as String? ?? '',
      mobile: json['mobile'] as String? ?? '',
      dateOfBirth: json['dob'] as String?,
      isSelf: json['is_self'] as bool? ?? false,
    );
  }

  /// 10-digit smart NID, or 13/17-digit old NID.
  static bool isValidNid(String value) {
    final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    return digits.length == 10 || digits.length == 13 || digits.length == 17;
  }

  /// Bangladeshi mobile: 11 digits starting with 01.
  static bool isValidMobile(String value) {
    final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    return RegExp(r'^01[3-9][0-9]{8}$').hasMatch(digits);
  }
}

/// A saved route preset ("আমার রুট") for one-tap ticket launch.
class RoutePreset {
  const RoutePreset({
    required this.id,
    required this.fromStationId,
    required this.fromNameEn,
    required this.fromNameBn,
    required this.toStationId,
    required this.toNameEn,
    required this.toNameBn,
    this.trainSlug,
    this.trainLabel,
    this.ticketClass = TicketClass.shovanChair,
    this.coachPreference = '',
    this.windowSeat = true,
    this.passengerCount = 1,
    this.profileId,
    this.journeyDate,
    this.alertsEnabled = true,
  });

  final String id;
  final int fromStationId;
  final String fromNameEn;
  final String fromNameBn;
  final int toStationId;
  final String toNameEn;
  final String toNameBn;

  /// Preferred train (optional), by dataset slug.
  final String? trainSlug;

  /// Display label for the preferred train, e.g. "807 পাবনা গোধূলি".
  final String? trainLabel;

  final TicketClass ticketClass;

  /// Free-text coach preference, e.g. "চ" or "SCHA".
  final String coachPreference;

  final bool windowSeat;

  /// 1–4 (Bangladesh Railway allows at most 4 seats per purchase).
  final int passengerCount;

  /// Passenger profile to use in the copy-helper.
  final String? profileId;

  /// Target journey date 'yyyy-MM-dd' (drives release alerts).
  final String? journeyDate;

  final bool alertsEnabled;

  String fromNameFor(String language) =>
      language == 'bn' && fromNameBn.isNotEmpty ? fromNameBn : fromNameEn;

  String toNameFor(String language) =>
      language == 'bn' && toNameBn.isNotEmpty ? toNameBn : toNameEn;

  DateTime? get journeyDateTime =>
      journeyDate == null ? null : DateTime.tryParse(journeyDate!);

  RoutePreset copyWith({
    int? fromStationId,
    String? fromNameEn,
    String? fromNameBn,
    int? toStationId,
    String? toNameEn,
    String? toNameBn,
    String? trainSlug,
    String? trainLabel,
    bool clearTrain = false,
    TicketClass? ticketClass,
    String? coachPreference,
    bool? windowSeat,
    int? passengerCount,
    String? profileId,
    bool clearProfile = false,
    String? journeyDate,
    bool clearJourneyDate = false,
    bool? alertsEnabled,
  }) {
    return RoutePreset(
      id: id,
      fromStationId: fromStationId ?? this.fromStationId,
      fromNameEn: fromNameEn ?? this.fromNameEn,
      fromNameBn: fromNameBn ?? this.fromNameBn,
      toStationId: toStationId ?? this.toStationId,
      toNameEn: toNameEn ?? this.toNameEn,
      toNameBn: toNameBn ?? this.toNameBn,
      trainSlug: clearTrain ? null : (trainSlug ?? this.trainSlug),
      trainLabel: clearTrain ? null : (trainLabel ?? this.trainLabel),
      ticketClass: ticketClass ?? this.ticketClass,
      coachPreference: coachPreference ?? this.coachPreference,
      windowSeat: windowSeat ?? this.windowSeat,
      passengerCount: passengerCount ?? this.passengerCount,
      profileId: clearProfile ? null : (profileId ?? this.profileId),
      journeyDate:
          clearJourneyDate ? null : (journeyDate ?? this.journeyDate),
      alertsEnabled: alertsEnabled ?? this.alertsEnabled,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'from_id': fromStationId,
        'from_en': fromNameEn,
        'from_bn': fromNameBn,
        'to_id': toStationId,
        'to_en': toNameEn,
        'to_bn': toNameBn,
        if (trainSlug != null) 'train_slug': trainSlug,
        if (trainLabel != null) 'train_label': trainLabel,
        'class': ticketClass.code,
        'coach_pref': coachPreference,
        'window': windowSeat,
        'pax': passengerCount,
        if (profileId != null) 'profile_id': profileId,
        if (journeyDate != null) 'journey_date': journeyDate,
        'alerts': alertsEnabled,
      };

  factory RoutePreset.fromJson(Map<String, dynamic> json) {
    return RoutePreset(
      id: json['id'] as String? ?? '',
      fromStationId: (json['from_id'] as num?)?.toInt() ?? 0,
      fromNameEn: json['from_en'] as String? ?? '',
      fromNameBn: json['from_bn'] as String? ?? '',
      toStationId: (json['to_id'] as num?)?.toInt() ?? 0,
      toNameEn: json['to_en'] as String? ?? '',
      toNameBn: json['to_bn'] as String? ?? '',
      trainSlug: json['train_slug'] as String?,
      trainLabel: json['train_label'] as String?,
      ticketClass: TicketClass.fromCode(json['class'] as String?),
      coachPreference: json['coach_pref'] as String? ?? '',
      windowSeat: json['window'] as bool? ?? true,
      passengerCount: (json['pax'] as num?)?.toInt() ?? 1,
      profileId: json['profile_id'] as String?,
      journeyDate: json['journey_date'] as String?,
      alertsEnabled: json['alerts'] as bool? ?? true,
    );
  }
}

/// Ticket-sale status for a journey date, per the official rule:
/// "Tickets can be bought online ten days in advance"
/// (eticket.railway.gov.bd). Daily sales normally open at 08:00
/// Asia/Dhaka; during Eid, eastern-zone trains may open at 14:00
/// instead — the UI labels the 08:00 time "সাধারণত" (usually).
enum SaleStatus { notYetOpen, open, journeyPassed }

class SaleWindow {
  const SaleWindow({
    required this.journeyDate,
    required this.releaseAt,
    required this.status,
  });

  final DateTime journeyDate;

  /// When sales open (device-local fields; treat as Asia/Dhaka
  /// wall-clock — Bangladesh devices run in Asia/Dhaka).
  final DateTime releaseAt;
  final SaleStatus status;

  static const int advanceDays = 10;
  static const int releaseHour = 8;

  static SaleWindow forJourney(DateTime journey, {DateTime? now}) {
    final day = DateTime(journey.year, journey.month, journey.day);
    final release = DateTime(
        day.year, day.month, day.day - advanceDays, releaseHour);
    final current = now ?? DateTime.now();
    final status = current.isAfter(day.add(const Duration(days: 1)))
        ? SaleStatus.journeyPassed
        : (current.isBefore(release)
            ? SaleStatus.notYetOpen
            : SaleStatus.open);
    return SaleWindow(journeyDate: day, releaseAt: release, status: status);
  }
}
