import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Live-interface building blocks (v2.13.1): pulsing live dot,
/// real-photo headers with credits, and an animated journey
/// progress track. Data honesty is unchanged: the pulse badge is
/// only ever shown for passenger-reported live data.

/// Small dot with an expanding pulse ring (live indicator).
class LivePulseDot extends StatefulWidget {
  const LivePulseDot({super.key, this.color = const Color(0xFFD32F2F), this.size = 10});

  final Color color;
  final double size;

  @override
  State<LivePulseDot> createState() => _LivePulseDotState();
}

class _LivePulseDotState extends State<LivePulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size * 2.6,
      height: widget.size * 2.6,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value;
          return Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: widget.size * (1 + t * 1.6),
                height: widget.size * (1 + t * 1.6),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color.withValues(alpha: (1 - t) * 0.35),
                ),
              ),
              Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color,
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Real Bangladesh Railway photos bundled with the app (Wikimedia
/// Commons, free licences — credits in About → Photo credits).
abstract final class BrPhotos {
  static const heroSubarna = 'assets/images/photos/hero_subarna.jpg';
  static const heroHardinge = 'assets/images/photos/hero_hardinge.jpg';
  static const heroKamalapur = 'assets/images/photos/hero_kamalapur.jpg';
  static const trainEkota = 'assets/images/photos/train_ekota.jpg';
  static const stationRajshahi = 'assets/images/photos/station_rajshahi.jpg';
  static const stationNight = 'assets/images/photos/station_night.jpg';
  static const stationRural = 'assets/images/photos/station_rural.jpg';
  static const tracksMunshiganj = 'assets/images/photos/tracks_munshiganj.jpg';

  static const heroes = [heroSubarna, heroHardinge, heroKamalapur];
  static const stations = [
    stationRajshahi,
    stationNight,
    stationRural,
    tracksMunshiganj,
  ];

  /// Photo for a train header, chosen by train type. Photos are
  /// real BR trains but symbolic for the specific service — the
  /// header caption says so.
  static String forTrainType(String? type) {
    switch ((type ?? '').toLowerCase()) {
      case 'intercity':
        return trainEkota;
      case 'mail':
      case 'local':
      case 'commuter':
        return stationRural;
      default:
        return heroSubarna;
    }
  }

  /// Stable station photo pick from a slug.
  static String forStation(String slug) {
    var hash = 0;
    for (final c in slug.codeUnits) {
      hash = (hash * 31 + c) & 0x7fffffff;
    }
    return stations[hash % stations.length];
  }
}

/// Photo header with gradient overlay, title and an honest
/// symbolic-photo caption + credit line.
class PhotoHeader extends StatelessWidget {
  const PhotoHeader({
    super.key,
    required this.imageAsset,
    required this.title,
    this.subtitle,
    this.caption,
    this.height = 190,
    this.trailing,
  });

  final String imageAsset;
  final String title;
  final String? subtitle;
  final String? caption;
  final double height;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.green900.withValues(alpha: 0.22),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          children: [
            Image.asset(
              imageAsset,
              height: height,
              width: double.infinity,
              fit: BoxFit.cover,
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      AppColors.green900.withValues(alpha: 0.05),
                      AppColors.green900.withValues(alpha: 0.72),
                    ],
                    stops: const [0.4, 1],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 18,
              right: 18,
              bottom: 14,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            shadows: [
                              Shadow(color: Colors.black54, blurRadius: 8),
                            ],
                          ),
                        ),
                        if (subtitle != null)
                          Text(
                            subtitle!,
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.white.withValues(alpha: 0.9),
                              shadows: const [
                                Shadow(color: Colors.black54, blurRadius: 6),
                              ],
                            ),
                          ),
                        if (caption != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              caption!,
                              style: TextStyle(
                                fontSize: 10.5,
                                color: Colors.white.withValues(alpha: 0.75),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (trailing != null) trailing!,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Journey progress track with a train marker that glides to the
/// current progress position; the next-stop end pulses when live.
class AnimatedProgressTrain extends StatelessWidget {
  const AnimatedProgressTrain({
    super.key,
    required this.fraction,
    required this.color,
    this.live = false,
  });

  final double fraction;
  final Color color;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final clamped = fraction.clamp(0.0, 1.0);
        return SizedBox(
          height: 34,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 14,
                child: Container(
                  height: 6,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              AnimatedPositioned(
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeOutCubic,
                left: 0,
                top: 14,
                width: (width * clamped).clamp(0.0, width),
                child: Container(
                  height: 6,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [color, AppColors.gold500],
                    ),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              AnimatedPositioned(
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeOutCubic,
                left: (width * clamped - 15).clamp(0.0, width - 30),
                top: 2,
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    gradient: AppColors.heroGradient,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.green900.withValues(alpha: 0.35),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.train,
                    size: 17,
                    color: AppColors.gold300,
                  ),
                ),
              ),
              Positioned(
                right: 0,
                top: 9,
                child: live
                    ? const LivePulseDot(color: Color(0xFF1E8E3E), size: 9)
                    : Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: scheme.surface,
                          border:
                              Border.all(color: scheme.outline, width: 2),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Crossfading real-photo carousel for the home hero.
class PhotoCarousel extends StatefulWidget {
  const PhotoCarousel({
    super.key,
    required this.images,
    required this.height,
    this.interval = const Duration(seconds: 6),
  });

  final List<String> images;
  final double height;
  final Duration interval;

  @override
  State<PhotoCarousel> createState() => _PhotoCarouselState();
}

class _PhotoCarouselState extends State<PhotoCarousel> {
  int _index = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(widget.interval, (_) {
      if (mounted) {
        setState(() => _index = (_index + 1) % widget.images.length);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 1200),
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween<double>(begin: 1.06, end: 1).animate(animation),
              child: child,
            ),
          ),
          child: Image.asset(
            widget.images[_index],
            key: ValueKey(widget.images[_index]),
            height: widget.height,
            width: double.infinity,
            fit: BoxFit.cover,
          ),
        ),
        Positioned(
          right: 14,
          bottom: 44,
          child: Row(
            children: [
              for (var i = 0; i < widget.images.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  margin: const EdgeInsets.only(left: 4),
                  width: i == _index ? 16 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: i == _index
                        ? AppColors.gold400
                        : Colors.white.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
