import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../l10n/app_strings.dart';
import '../models/journey.dart';
import '../services/journey_share_helpers.dart';

/// Premium journey share card (v2.0.9 feature A) — deep green
/// (#1B4332) and gold (#C9A227), rendered off-screen inside a
/// [RepaintBoundary] and captured to PNG by JourneyShareService.
///
/// Fixed logical size 360×540; captured at ~3× for a 1080×1620
/// image. Only verified data is shown: a stop without a verified
/// time shows `stop_time_unverified`, and the fare block appears
/// only when a fare was supplied — always with its source label.
class JourneyShareCard extends StatelessWidget {
  const JourneyShareCard({
    super.key,
    required this.data,
    required this.strings,
    required this.language,
    this.clockFormat = '24',
  });

  final JourneyShareData data;
  final AppStrings strings;

  /// 'en' or 'bn'.
  final String language;

  /// User's clock preference: '12' or '24'.
  final String clockFormat;

  static const double cardWidth = 360;
  static const double cardHeight = 540;

  static const Color _green = Color(0xFF1B4332);
  static const Color _greenDark = Color(0xFF081C15);
  static const Color _gold = Color(0xFFC9A227);
  static const Color _ivory = Color(0xFFFAF6EF);

  /// Registered in pubspec (assets/fonts/NotoSansBengali-*.ttf) so
  /// Bangla glyphs render identically in the captured image on
  /// every device. Falls back to the platform font if absent.
  static const String _fontFamily = 'NotoSansBengali';

  TextStyle _style({
    required double size,
    FontWeight weight = FontWeight.normal,
    Color color = _ivory,
    double? letterSpacing,
    double? height,
  }) {
    return TextStyle(
      fontFamily: _fontFamily,
      fontSize: size,
      fontWeight: weight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
    );
  }

  @override
  Widget build(BuildContext context) {
    final fare = data.fare;
    return Container(
      width: cardWidth,
      height: cardHeight,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_green, _greenDark],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _gold, width: 1.5),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          children: [
            // Real BR photo backdrop (v2.13.2), darkened for text.
            Positioned.fill(
              child: Image.asset(
                'assets/images/photos/hero_hardinge.jpg',
                fit: BoxFit.cover,
                color: _greenDark.withValues(alpha: 0.62),
                colorBlendMode: BlendMode.darken,
              ),
            ),
            Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _header(),
            const SizedBox(height: 12),
            Text(
              data.trainNameFor(language),
              style: _style(size: 24, weight: FontWeight.w800),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Container(width: 56, height: 2, color: _gold),
                const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    height: 1,
                    color: _gold.withValues(alpha: 0.35),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _route(),
            const SizedBox(height: 14),
            Row(
              children: [
                const Icon(Icons.calendar_month, size: 18, color: _gold),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${strings.get('diary_date')}: '
                    '${formatDateShort(data.journeyDate, language)}',
                    style: _style(size: 14, weight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            if (fare != null) ...[
              const SizedBox(height: 12),
              _fareBlock(),
            ],
            const Spacer(),
            Text(
              strings.get('share_card_note'),
              style: _style(
                size: 11,
                color: _ivory.withValues(alpha: 0.65),
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text(
                  'MD. MEHEDI HASAN',
                  style: _style(
                    size: 12,
                    weight: FontWeight.w800,
                    color: _gold,
                    letterSpacing: 0.8,
                  ),
                ),
                Text(
                  ' · Mehedi364',
                  style: _style(
                    size: 12,
                    color: _ivory.withValues(alpha: 0.75),
                  ),
                ),
              ],
            ),
          ],
            ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: _gold, width: 1.2),
          ),
          child: const Icon(Icons.train, size: 20, color: _gold),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            strings.appName,
            style: _style(
              size: 15,
              weight: FontWeight.w700,
              color: _gold,
              letterSpacing: 0.6,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: _gold,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            '#${data.trainNumber}',
            style: _style(
              size: 13,
              weight: FontWeight.w800,
              color: _greenDark,
            ),
          ),
        ),
      ],
    );
  }

  Widget _route() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: const BoxDecoration(
                color: _gold,
                shape: BoxShape.circle,
              ),
            ),
            Container(
              width: 2,
              height: 68,
              color: _gold.withValues(alpha: 0.5),
            ),
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: _gold, width: 2),
              ),
            ),
          ],
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _stationBlock(
                label: strings.get('from_station'),
                stationName: data.fromStation.nameFor(language),
                timeText: _timeText(
                  strings.get('departure'),
                  data.departureTime,
                ),
              ),
              const SizedBox(height: 14),
              _stationBlock(
                label: strings.get('to_station'),
                stationName: data.toStation.nameFor(language),
                timeText: _arrivalText(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _stationBlock({
    required String label,
    required String stationName,
    required String timeText,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: _style(
            size: 10.5,
            weight: FontWeight.w700,
            color: _gold,
            letterSpacing: 1.2,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 2),
        Text(
          stationName,
          style: _style(size: 19, weight: FontWeight.w800),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 2),
        Text(
          timeText,
          style: _style(
            size: 13,
            color: _ivory.withValues(alpha: 0.85),
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  /// Bangla digits in Bangla mode (mirrors AppState.toBnDigits;
  /// the card is captured off-screen, so it formats locally).
  String _digits(String text) {
    if (language != 'bn') return text;
    const banglaDigits = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];
    return text.replaceAllMapped(
      RegExp(r'[0-9]'),
      (m) => banglaDigits[int.parse(m.group(0)!)],
    );
  }

  String _timeText(String label, String? rawTime) {
    final parsed = parseTimetableTime(rawTime);
    if (parsed == null) return strings.get('stop_time_unverified');
    final time = DateTime(2000, 1, 1).add(parsed);
    final locale = language == 'bn' ? 'bn' : 'en_US';
    final formatted = clockFormat == '24'
        ? DateFormat.Hm(locale).format(time)
        : DateFormat('h:mm a', locale).format(time);
    return '$label · $formatted';
  }

  String _arrivalText() {
    final base = _timeText(strings.get('arrival'), data.arrivalTime);
    if (data.arrivalDayOffset <= 0) return base;
    return '$base · ${strings.get('share_day_offset', {
          'n': _digits('${data.arrivalDayOffset}'),
        })}';
  }

  Widget _fareBlock() {
    final fare = data.fare!;
    final fareDate = dateOnlyLabel(fare.fareUpdatedAt);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _ivory.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _gold.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.get('class').toUpperCase(),
                      style: _style(
                        size: 10.5,
                        weight: FontWeight.w700,
                        color: _gold,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      fareClassLabel(fare.travelClass, strings),
                      style: _style(size: 16, weight: FontWeight.w700),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    strings.get('fare').toUpperCase(),
                    style: _style(
                      size: 10.5,
                      weight: FontWeight.w700,
                      color: _gold,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    // Computed fares carry "~" (approximate);
                    // published fares do not.
                    '${fare.isComputed ? '~' : ''}${strings.get('taka')}${_digits(formatFareBdt(fare.fareBdt))}',
                    style: _style(
                      size: 22,
                      weight: FontWeight.w800,
                      color: _gold,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            [
              strings.get(fareSourceKey(fare)),
              if (fareDate != null)
                strings.get('fare_updated', {'date': fareDate}),
            ].join(' · '),
            style: _style(
              size: 11,
              color: _ivory.withValues(alpha: 0.7),
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
