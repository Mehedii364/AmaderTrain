/// A public Passenger Diary post (v2.15.0) — a passenger's story
/// or opinion, never official data.
class DiaryPost {
  const DiaryPost({
    required this.id,
    required this.name,
    this.nickname = '',
    this.identity = '',
    this.facebookUrl = '',
    required this.story,
    this.createdAt = '',
    this.label = '',
  });

  final int id;
  final String name;
  final String nickname;
  final String identity;
  final String facebookUrl;
  final String story;
  final String createdAt;
  final String label;

  factory DiaryPost.fromJson(Map<String, dynamic> j) => DiaryPost(
        id: (j['id'] as num?)?.toInt() ?? 0,
        name: j['name'] as String? ?? '',
        nickname: j['nickname'] as String? ?? '',
        identity: j['identity'] as String? ?? '',
        facebookUrl: j['facebook_url'] as String? ?? '',
        story: j['story'] as String? ?? '',
        createdAt: j['created_at'] as String? ?? '',
        label: j['label'] as String? ?? '',
      );
}

class DiaryCaptcha {
  const DiaryCaptcha(
      {required this.question, required this.token, required this.expires});

  final String question;
  final String token;
  final int expires;

  factory DiaryCaptcha.fromJson(Map<String, dynamic> j) => DiaryCaptcha(
        question: j['question'] as String? ?? '',
        token: j['token'] as String? ?? '',
        expires: (j['expires'] as num?)?.toInt() ?? 0,
      );
}

class ServerLeaderboardEntry {
  const ServerLeaderboardEntry({required this.name, required this.points});

  final String name;
  final int points;

  factory ServerLeaderboardEntry.fromJson(Map<String, dynamic> j) =>
      ServerLeaderboardEntry(
        name: j['name'] as String? ?? '',
        points: (j['points'] as num?)?.toInt() ?? 0,
      );
}

/// Crowding forecast from passenger reports (v2.15.0) — an
/// estimate, labelled as such; null average means no data yet.
class CrowdingForecast {
  const CrowdingForecast({
    required this.samples,
    this.averageLevel,
    this.byHour = const {},
  });

  final int samples;
  final double? averageLevel;
  final Map<int, double> byHour;

  factory CrowdingForecast.fromJson(Map<String, dynamic> j) {
    final hours = <int, double>{};
    final raw = j['by_hour'];
    if (raw is Map) {
      raw.forEach((k, v) {
        final h = int.tryParse(k.toString());
        final val = (v as num?)?.toDouble();
        if (h != null && val != null) hours[h] = val;
      });
    }
    return CrowdingForecast(
      samples: (j['samples'] as num?)?.toInt() ?? 0,
      averageLevel: (j['average_level'] as num?)?.toDouble(),
      byHour: hours,
    );
  }
}

/// Real visitor counts from the server (v2.14.1).
class VisitorStats {
  const VisitorStats({this.total = 0, this.today = 0, this.online = 0});

  final int total;
  final int today;
  final int online;

  factory VisitorStats.fromJson(Map<String, dynamic> j) => VisitorStats(
        total: (j['total'] as num?)?.toInt() ?? 0,
        today: (j['today'] as num?)?.toInt() ?? 0,
        online: (j['online'] as num?)?.toInt() ?? 0,
      );
}

/// A passenger's journey experience (v2.13.3).
///
/// Experiences are passenger opinions with a 1–5 rating and an
/// optional photo. They start PENDING on the server and become
/// public only after moderator approval — never official data.
class JourneyExperience {
  const JourneyExperience({
    required this.id,
    required this.userName,
    required this.title,
    required this.body,
    required this.rating,
    required this.createdAt,
    this.trainNumber = '',
    this.trainSlug = '',
    this.stationSlug = '',
    this.stationName = '',
    this.photoUrl,
    this.status = 'pending',
  });

  final int id;
  final String userName;
  final String trainNumber;
  final String trainSlug;
  final String stationSlug;
  final String stationName;
  final String title;
  final String body;
  final int rating;
  final String? photoUrl;

  /// pending | approved | rejected (server moderation state).
  final String status;
  final DateTime createdAt;

  bool get isApproved => status == 'approved';

  factory JourneyExperience.fromServerJson(
    Map<String, dynamic> json, {
    required String baseUrl,
  }) {
    final rawPhoto = json['photo_url'] as String?;
    return JourneyExperience(
      id: (json['id'] as num?)?.toInt() ?? 0,
      userName: json['user_name'] as String? ?? 'যাত্রী',
      trainNumber: json['train_number'] as String? ?? '',
      trainSlug: json['train_slug'] as String? ?? '',
      stationSlug: json['station_slug'] as String? ?? '',
      stationName: json['station_name'] as String? ?? '',
      title: json['title'] as String? ?? '',
      body: json['body'] as String? ?? '',
      rating: (json['rating'] as num?)?.toInt() ?? 0,
      photoUrl: (rawPhoto == null || rawPhoto.isEmpty)
          ? null
          : (rawPhoto.startsWith('http') ? rawPhoto : '$baseUrl/$rawPhoto'),
      status: json['status'] as String? ?? 'pending',
      createdAt:
          DateTime.tryParse(json['created_at'] as String? ?? '') ??
              DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

/// Official social + store links (admin-set on the server; empty
/// values hide their buttons in the app).
class SocialLinks {
  const SocialLinks({
    this.facebookUrl = '',
    this.whatsappUrl = '',
    this.apkpureUrl = '',
    this.uptodownUrl = '',
    this.messengerUrl = '',
    this.contactEmail = '',
  });

  final String facebookUrl;
  final String whatsappUrl;
  final String apkpureUrl;
  final String uptodownUrl;
  final String messengerUrl;
  final String contactEmail;

  bool get hasStores => apkpureUrl.isNotEmpty || uptodownUrl.isNotEmpty;
  bool get hasSocial => facebookUrl.isNotEmpty || whatsappUrl.isNotEmpty;
  bool get hasContact =>
      messengerUrl.isNotEmpty || whatsappUrl.isNotEmpty || contactEmail.isNotEmpty;

  factory SocialLinks.fromJson(Map<String, dynamic> json) => SocialLinks(
        facebookUrl: json['facebook_url'] as String? ?? '',
        whatsappUrl: json['whatsapp_url'] as String? ?? '',
        apkpureUrl: json['apkpure_url'] as String? ?? '',
        uptodownUrl: json['uptodown_url'] as String? ?? '',
        messengerUrl: json['messenger_url'] as String? ?? '',
        contactEmail: json['contact_email'] as String? ?? '',
      );
}
