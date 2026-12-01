/// Notification settings — which alerts the user wants.
///
/// The master switch turns all in-app alerts off. Per-type switches
/// control arrival / departure / distance / pre-departure reminders and
/// admin announcements. Alert evaluation (AlertService.evaluate) reads
/// these settings through the journey screen — a disabled type never
/// fires, even if an alert of that type exists.
///
/// `soundEnabled` is the single sound switch for alert sounds: the
/// 3D ride sound button and the settings screen both toggle this one
/// value. No ambient train audio exists yet in the app — when audio
/// playback is added, it must read this setting before playing.
class NotificationSettings {
  const NotificationSettings({
    this.alertsEnabled = true,
    this.arrivalAlerts = true,
    this.departureAlerts = true,
    this.distanceAlerts = true,
    this.preDepartureReminders = true,
    this.announcements = true,
    this.soundEnabled = true,
  });

  final bool alertsEnabled;
  final bool arrivalAlerts;
  final bool departureAlerts;
  final bool distanceAlerts;
  final bool preDepartureReminders;
  final bool announcements;
  final bool soundEnabled;

  NotificationSettings copyWith({
    bool? alertsEnabled,
    bool? arrivalAlerts,
    bool? departureAlerts,
    bool? distanceAlerts,
    bool? preDepartureReminders,
    bool? announcements,
    bool? soundEnabled,
  }) =>
      NotificationSettings(
        alertsEnabled: alertsEnabled ?? this.alertsEnabled,
        arrivalAlerts: arrivalAlerts ?? this.arrivalAlerts,
        departureAlerts: departureAlerts ?? this.departureAlerts,
        distanceAlerts: distanceAlerts ?? this.distanceAlerts,
        preDepartureReminders:
            preDepartureReminders ?? this.preDepartureReminders,
        announcements: announcements ?? this.announcements,
        soundEnabled: soundEnabled ?? this.soundEnabled,
      );

  Map<String, dynamic> toJson() => {
        'alerts_enabled': alertsEnabled,
        'arrival_alerts': arrivalAlerts,
        'departure_alerts': departureAlerts,
        'distance_alerts': distanceAlerts,
        'pre_departure_reminders': preDepartureReminders,
        'announcements': announcements,
        'sound_enabled': soundEnabled,
      };

  factory NotificationSettings.fromJson(Map<String, dynamic> json) =>
      NotificationSettings(
        alertsEnabled: json['alerts_enabled'] as bool? ?? true,
        arrivalAlerts: json['arrival_alerts'] as bool? ?? true,
        departureAlerts: json['departure_alerts'] as bool? ?? true,
        distanceAlerts: json['distance_alerts'] as bool? ?? true,
        preDepartureReminders:
            json['pre_departure_reminders'] as bool? ?? true,
        announcements: json['announcements'] as bool? ?? true,
        soundEnabled: json['sound_enabled'] as bool? ?? true,
      );
}
