import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// Premium building blocks (v2.18.0): gradient buttons, soft
/// cards, section headers, shimmer skeletons, staggered
/// entrances, quick-action tiles — plus journey graphics
/// ([AnimatedJourneyProgress], [SpeedGauge], [EtaRangeCard],
/// [StationTimeline]) for the journey screen.
///
/// Cross-platform rules honoured everywhere here:
/// * Effects are gradients, shadows, opacity and transforms
///   only — no backdrop blur, no custom shaders — so Android
///   (Impeller/Skia) and iOS (Metal) render them equally
///   smoothly, including on mid-range phones.
/// * Text never uses letter-spacing (Bangla conjuncts stay
///   intact) and every label sits in a Flexible/FittedBox slot
///   or wraps, so large system font sizes (Dynamic Type /
///   Android font scale) cannot overflow a card or badge.
/// * Animations are short transform/opacity tweens wrapped in
///   [RepaintBoundary] where they repaint often.
/// * All user-visible text arrives as constructor parameters
///   (already localised by the caller); numbers are formatted
///   by the caller too, so Bangla digits stay correct.

/// Gentle press-scale feedback: shrinks [child] slightly while
/// pressed, then springs back. Wraps its own tap handling and
/// calls [onPressed] on tap. For widgets that already own an
/// [InkWell], prefer their built-in press handling
/// ([PremiumButton], [PremiumCard]) instead of nesting this.
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    this.onPressed,
    this.pressedScale = 0.97,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback? onPressed;

  /// Scale while pressed (0.97 = 3% shrink).
  final double pressedScale;
  final bool enabled;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _pressed = false;

  void _set(bool value) {
    if (_pressed != value && mounted) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.enabled && widget.onPressed != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: active ? (_) => _set(true) : null,
      onTapUp: active ? (_) => _set(false) : null,
      onTapCancel: active ? () => _set(false) : null,
      onTap: active
          ? () {
              HapticFeedback.selectionClick();
              widget.onPressed!();
            }
          : null,
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Primary call-to-action with the signature gradient (green, or
/// navy-teal in the premium theme; gold when [gold]), soft
/// shadow, ripple, haptic tap and a light press-scale. Shows a
/// spinner while [loading].
class PremiumButton extends StatefulWidget {
  const PremiumButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.gold = false,
    this.expand = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  final bool gold;
  final bool expand;

  @override
  State<PremiumButton> createState() => _PremiumButtonState();
}

class _PremiumButtonState extends State<PremiumButton> {
  bool _pressed = false;

  void _set(bool value) {
    if (_pressed != value && mounted) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = widget.onPressed != null && !widget.loading;
    final fg = widget.gold
        ? (AppTheme.isPremiumScheme(scheme)
            ? const Color(0xFF3A2A02)
            : AppColors.green900)
        : Colors.white;
    final gradient = widget.gold
        ? AppTheme.goldGradientFor(scheme)
        : AppTheme.heroGradientFor(scheme);
    final shadowColor = widget.gold
        ? AppColors.gold600
        : (AppTheme.isPremiumScheme(scheme)
            ? AppColors.teal700
            : AppColors.green800);
    final child = AnimatedScale(
      scale: _pressed && enabled ? 0.97 : 1,
      duration: const Duration(milliseconds: 90),
      curve: Curves.easeOut,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTapDown: enabled ? (_) => _set(true) : null,
          onTapUp: enabled ? (_) => _set(false) : null,
          onTapCancel: enabled ? () => _set(false) : null,
          onTap: enabled
              ? () {
                  HapticFeedback.lightImpact();
                  widget.onPressed!();
                }
              : null,
          child: Ink(
            decoration: BoxDecoration(
              gradient: enabled ? gradient : null,
              color: enabled ? null : scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(16),
              boxShadow: enabled
                  ? [
                      BoxShadow(
                        color: shadowColor.withValues(
                          alpha: _pressed ? 0.22 : 0.35,
                        ),
                        blurRadius: _pressed ? 8 : 14,
                        offset: Offset(0, _pressed ? 3 : 6),
                      ),
                    ]
                  : null,
            ),
            child: Container(
              constraints: const BoxConstraints(minHeight: 54),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              alignment: Alignment.center,
              child: widget.loading
                  ? SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: fg,
                      ),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (widget.icon != null) ...[
                          Icon(widget.icon, size: 20, color: fg),
                          const SizedBox(width: 10),
                        ],
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              widget.label,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: fg,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
    return widget.expand
        ? SizedBox(width: double.infinity, child: child)
        : child;
  }
}

/// Soft premium card: gradient-aware surface, hairline border,
/// gentle (premium: deeper) shadow, optional tap ripple with
/// press-scale feedback and an optional gradient header strip.
class PremiumCard extends StatefulWidget {
  const PremiumCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.margin,
    this.accentStrip = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? margin;

  /// Draws a slim brand-gradient strip across the card top.
  final bool accentStrip;

  @override
  State<PremiumCard> createState() => _PremiumCardState();
}

class _PremiumCardState extends State<PremiumCard> {
  bool _pressed = false;

  void _set(bool value) {
    if (_pressed != value && mounted) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isLight = scheme.brightness == Brightness.light;
    final premium = AppTheme.isPremiumScheme(scheme);
    final tappable = widget.onTap != null;
    final radius = BorderRadius.circular(premium ? 22 : 20);
    return AnimatedScale(
      scale: _pressed && tappable ? 0.99 : 1,
      duration: const Duration(milliseconds: 90),
      curve: Curves.easeOut,
      child: Container(
        margin: widget.margin,
        decoration: BoxDecoration(
          gradient: AppTheme.cardGradient(scheme),
          borderRadius: radius,
          border: Border.all(color: scheme.outlineVariant),
          boxShadow: [
            BoxShadow(
              color: scheme.shadow.withValues(
                alpha:
                    premium ? (isLight ? 0.14 : 0.5) : (isLight ? 0.07 : 0.3),
              ),
              blurRadius: premium ? 22 : 16,
              offset: const Offset(0, 6),
            ),
            if (premium)
              BoxShadow(
                color: scheme.shadow.withValues(alpha: isLight ? 0.06 : 0.3),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: radius,
            onTapDown: tappable ? (_) => _set(true) : null,
            onTapUp: tappable ? (_) => _set(false) : null,
            onTapCancel: tappable ? () => _set(false) : null,
            onTap: tappable
                ? () {
                    HapticFeedback.selectionClick();
                    widget.onTap!();
                  }
                : null,
            child: ClipRRect(
              borderRadius: radius,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.accentStrip)
                    Container(
                      height: 5,
                      decoration: BoxDecoration(
                        gradient: premium
                            ? const LinearGradient(
                                colors: [
                                  AppColors.teal600,
                                  AppColors.premiumGold,
                                ],
                              )
                            : const LinearGradient(
                                colors: [
                                  AppColors.green600,
                                  AppColors.gold500,
                                ],
                              ),
                      ),
                    ),
                  Padding(padding: widget.padding, child: widget.child),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Section heading with a gold accent bar and optional action.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 4,
            height: subtitle == null ? 22 : 38,
            decoration: BoxDecoration(
              gradient: AppTheme.goldGradientFor(theme.colorScheme),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleMedium),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
        ],
      ),
    );
  }
}

/// Small premium pill: optional icon + label on a tinted or
/// gradient ground. Text wraps inside the pill, so large font
/// scales grow the pill instead of overflowing its row; place
/// pills in a [Wrap] for full safety.
class InfoPill extends StatelessWidget {
  const InfoPill({
    super.key,
    required this.label,
    this.icon,
    this.backgroundColor,
    this.foregroundColor,
    this.borderColor,
    this.gradient,
  });

  final String label;
  final IconData? icon;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final Color? borderColor;
  final Gradient? gradient;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = foregroundColor ?? scheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        gradient: gradient,
        color: gradient == null
            ? (backgroundColor ?? scheme.surfaceContainerLow)
            : null,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: borderColor ?? scheme.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              softWrap: true,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shimmering placeholder block for skeleton loading states.
class ShimmerBox extends StatefulWidget {
  const ShimmerBox({
    super.key,
    this.width,
    this.height = 16,
    this.radius = 10,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  State<ShimmerBox> createState() => _ShimmerBoxState();
}

class _ShimmerBoxState extends State<ShimmerBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = scheme.surfaceContainerHigh;
    final highlight = scheme.surfaceContainerLowest;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            gradient: LinearGradient(
              begin: Alignment(-1 + 2 * t, 0),
              end: Alignment(1 + 2 * t, 0),
              colors: [base, highlight, base],
              stops: const [0.25, 0.5, 0.75],
            ),
          ),
        );
      },
    );
  }
}

/// Skeleton list shown while train data loads.
class SkeletonTrainList extends StatelessWidget {
  const SkeletonTrainList({super.key, this.count = 4});

  final int count;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: count,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (_, __) => const PremiumCard(
        child: Row(
          children: [
            ShimmerBox(width: 48, height: 48, radius: 24),
            SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ShimmerBox(height: 16, width: 180),
                  SizedBox(height: 8),
                  ShimmerBox(height: 12, width: 240),
                  SizedBox(height: 8),
                  ShimmerBox(height: 12, width: 120),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Staggered fade-and-rise entrance for list/section items.
class AnimatedEntrance extends StatefulWidget {
  const AnimatedEntrance({
    super.key,
    required this.child,
    this.index = 0,
  });

  final Widget child;
  final int index;

  @override
  State<AnimatedEntrance> createState() => _AnimatedEntranceState();
}

class _AnimatedEntranceState extends State<AnimatedEntrance> {
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(
      Duration(milliseconds: 60 * widget.index.clamp(0, 10)),
      () {
        if (mounted) setState(() => _shown = true);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: _shown ? 1 : 0,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOut,
      child: AnimatedSlide(
        offset: _shown ? Offset.zero : const Offset(0, 0.06),
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// Quick-action tile with a gradient icon chip (home grid).
class QuickActionTile extends StatelessWidget {
  const QuickActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.gold = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool gold;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return PremiumCard(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              gradient: gold
                  ? AppTheme.goldGradientFor(scheme)
                  : AppTheme.heroGradientFor(scheme),
              borderRadius: BorderRadius.circular(14),
              boxShadow: [
                BoxShadow(
                  color: (gold ? AppColors.gold600 : AppColors.green800)
                      .withValues(alpha: 0.3),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Icon(
              icon,
              size: 24,
              color: gold ? AppColors.green900 : Colors.white,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurface,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

/// Pill search entry with soft shadow and a gold search button.
class PremiumSearchField extends StatelessWidget {
  const PremiumSearchField({
    super.key,
    required this.hint,
    required this.onTap,
    this.onMicTap,
    this.micTooltip,
  });

  final String hint;
  final VoidCallback onTap;
  final VoidCallback? onMicTap;
  final String? micTooltip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        gradient: AppTheme.cardGradient(scheme),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: scheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: scheme.shadow.withValues(alpha: 0.10),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    hint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (onMicTap != null)
                  IconButton(
                    icon: const Icon(Icons.mic_none_outlined),
                    tooltip: micTooltip,
                    color: scheme.primary,
                    onPressed: onMicTap,
                  ),
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    gradient: AppTheme.goldGradientFor(scheme),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.search,
                    color: AppColors.green900,
                    size: 22,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Journey graphics (v2.18.0) — built for the journey screen.
// All text/numbers arrive pre-formatted by the caller.
// ---------------------------------------------------------------------------

/// Animated journey progress bar: gradient fill, a train marker
/// riding the progress head, and station tick marks (passed
/// stations show a check, upcoming ones a hollow ring).
///
/// ```dart
/// AnimatedJourneyProgress(
///   fraction: progress.progressFraction, // 0..1
///   stationFractions: [0.12, 0.3, 0.55, 0.8], // each stop / total
///   live: hasLive,
///   startLabel: 'উল্লাপাড়া ১৭:০৫',
///   endLabel: 'ঢাকা ১৯:৫৫',
///   centerLabel: '৩০৪.৬ / ৪৫৫.৪ কিমি',
/// )
/// ```
///
/// [stationFractions] are stop positions as fractions of the
/// whole route (distance-based when distances are verified,
/// stop-index-based otherwise — the caller decides and labels
/// the basis nearby). The bar tweens smoothly whenever
/// [fraction] changes.
class AnimatedJourneyProgress extends StatelessWidget {
  const AnimatedJourneyProgress({
    super.key,
    required this.fraction,
    this.stationFractions = const [],
    this.color,
    this.live = false,
    this.startLabel,
    this.endLabel,
    this.centerLabel,
    this.semanticLabel,
  });

  /// Journey completion, 0..1 (clamped).
  final double fraction;

  /// Station positions along the route, each 0..1.
  final List<double> stationFractions;

  /// Fill start colour; defaults to the theme primary. The
  /// fill always blends towards gold at the head.
  final Color? color;

  /// True when a live GPS report backs the position (the
  /// destination dot pulses green via a gold ring accent).
  final bool live;

  /// Small labels under the bar (origin / destination / basis).
  final String? startLabel;
  final String? endLabel;
  final String? centerLabel;

  /// Screen-reader label; defaults to a percent summary.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final target = fraction.clamp(0.0, 1.0);
    final ticks = [...stationFractions]
      ..sort()
      ..retainWhere((f) => f > 0.001 && f < 0.999);
    final fillStart = color ?? scheme.primary;
    return Semantics(
      label: semanticLabel ??
          '${(target * 100).round()}% ${centerLabel ?? ''}'.trim(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          RepaintBoundary(
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: target),
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              builder: (context, value, _) {
                return LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    final headX = (width * value).clamp(0.0, width);
                    return SizedBox(
                      height: 40,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          // Track.
                          Positioned(
                            left: 0,
                            right: 0,
                            top: 16,
                            child: Container(
                              height: 8,
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                          ),
                          // Fill.
                          Positioned(
                            left: 0,
                            top: 16,
                            width: headX,
                            child: Container(
                              height: 8,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    fillStart,
                                    AppTheme.isPremiumScheme(scheme)
                                        ? AppColors.premiumGold
                                        : AppColors.gold500,
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                          ),
                          // Station ticks.
                          for (final tick in ticks)
                            Positioned(
                              left: (width * tick - 9).clamp(0.0, width - 18),
                              top: 11,
                              child: _tick(scheme, tick <= value + 0.0001),
                            ),
                          // Destination dot.
                          Positioned(
                            right: 0,
                            top: 13,
                            child: Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: live
                                    ? AppColors.tierVerified
                                    : scheme.surface,
                                border: Border.all(
                                  color: live ? Colors.white : scheme.outline,
                                  width: 2,
                                ),
                              ),
                            ),
                          ),
                          // Train marker at the progress head.
                          Positioned(
                            left: (headX - 17).clamp(0.0, width - 34),
                            top: 3,
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                gradient: AppTheme.heroGradientFor(scheme),
                                shape: BoxShape.circle,
                                border:
                                    Border.all(color: Colors.white, width: 2),
                                boxShadow: [
                                  BoxShadow(
                                    color:
                                        scheme.shadow.withValues(alpha: 0.35),
                                    blurRadius: 8,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.train,
                                size: 19,
                                color: AppColors.gold300,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
          if (startLabel != null || endLabel != null || centerLabel != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      startLabel ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  Flexible(
                    child: Text(
                      centerLabel ?? '',
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  Flexible(
                    child: Text(
                      endLabel ?? '',
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _tick(ColorScheme scheme, bool passed) {
    return Container(
      width: 18,
      height: 18,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: passed ? scheme.primary : scheme.surface,
        border: Border.all(
          color: passed ? Colors.white : scheme.outline,
          width: 1.6,
        ),
      ),
      child: passed
          ? const Icon(Icons.check, size: 11, color: Colors.white)
          : null,
    );
  }
}

/// Speed gauge: a 240° arc with a green→gold→amber gradient,
/// tick marks, and the speed as a big centred number.
///
/// Honesty rule: pass `speedKmh: null` when the speed is
/// unknown — the gauge then shows [unknownLabel] (default "—")
/// with an empty arc instead of inventing a number. Use
/// [basisLabel] to say where the number came from (e.g.
/// "যাত্রীর GPS গতি" vs "টাইমটেবিল অনুমান") and [formatSpeed]
/// to render Bangla digits.
class SpeedGauge extends StatelessWidget {
  const SpeedGauge({
    super.key,
    required this.speedKmh,
    this.maxSpeedKmh = 120,
    this.size = 150,
    this.unitLabel = 'km/h',
    this.basisLabel,
    this.unknownLabel = '—',
    this.formatSpeed,
  });

  /// Current speed in km/h, or null when unknown.
  final double? speedKmh;

  /// Arc full-scale value.
  final double maxSpeedKmh;

  /// Gauge width; height follows the arc shape.
  final double size;

  /// Unit text under the number (localised by the caller).
  final String unitLabel;

  /// Where the speed came from (localised), shown small.
  final String? basisLabel;

  /// Shown instead of a number when [speedKmh] is null.
  final String unknownLabel;

  /// Formats the numeric speed (e.g. Bangla digits).
  final String Function(double speedKmh)? formatSpeed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final speed = speedKmh;
    final fraction =
        speed == null ? 0.0 : (speed / maxSpeedKmh).clamp(0.0, 1.0);
    final numberText = speed == null
        ? unknownLabel
        : (formatSpeed?.call(speed) ?? speed.round().toString());
    return Semantics(
      label: speed == null
          ? unknownLabel
          : '$numberText $unitLabel ${basisLabel ?? ''}'.trim(),
      child: RepaintBoundary(
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: fraction),
          duration: const Duration(milliseconds: 700),
          curve: Curves.easeOutCubic,
          builder: (context, value, _) {
            return SizedBox(
              width: size,
              height: size * 0.82,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CustomPaint(
                    size: Size(size, size * 0.82),
                    painter: _SpeedGaugePainter(
                      fraction: value,
                      trackColor: scheme.surfaceContainerHighest,
                      tickColor: scheme.outline,
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.only(top: size * 0.16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            numberText,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: size * 0.26,
                              fontWeight: FontWeight.w800,
                              color: scheme.onSurface,
                              height: 1.1,
                            ),
                          ),
                        ),
                        Text(
                          unitLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (basisLabel != null)
                          Flexible(
                            child: Text(
                              basisLabel!,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SpeedGaugePainter extends CustomPainter {
  const _SpeedGaugePainter({
    required this.fraction,
    required this.trackColor,
    required this.tickColor,
  });

  final double fraction;
  final Color trackColor;
  final Color tickColor;

  static const double _startAngle = math.pi * 0.75; // 135°
  static const double _sweep = math.pi * 1.5; // 270°

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.075;
    final rect = Rect.fromCircle(
      center: Offset(size.width / 2, size.height * 0.62),
      radius: size.width / 2 - stroke,
    );
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = trackColor;
    canvas.drawArc(rect, _startAngle, _sweep, false, trackPaint);

    if (fraction > 0) {
      final valuePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..shader = const SweepGradient(
          startAngle: _startAngle,
          endAngle: _startAngle + _sweep,
          colors: [
            AppColors.tierVerified,
            AppColors.gold500,
            Color(0xFFEF6C00),
          ],
        ).createShader(rect);
      canvas.drawArc(
        rect,
        _startAngle,
        _sweep * fraction.clamp(0.0, 1.0),
        false,
        valuePaint,
      );
    }

    // Tick marks every 1/6 of the sweep.
    final tickPaint = Paint()
      ..strokeWidth = 2
      ..color = tickColor;
    final center = rect.center;
    final outer = rect.width / 2 + stroke * 0.55;
    final inner = rect.width / 2 + stroke * 0.1;
    for (var i = 0; i <= 6; i++) {
      final angle = _startAngle + _sweep * (i / 6);
      final dir = Offset(math.cos(angle), math.sin(angle));
      canvas.drawLine(
        center + dir * inner,
        center + dir * outer,
        tickPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_SpeedGaugePainter old) =>
      old.fraction != fraction ||
      old.trackColor != trackColor ||
      old.tickColor != tickColor;
}

/// ETA range card: the next station with its arrival window in
/// large type, the scheduled time and remaining distance as
/// supporting lines, and a badge row carrying the source, age
/// and reliability of the estimate.
///
/// ```dart
/// EtaRangeCard(
///   headerLabel: strings.get('next_stop'),
///   stationName: 'শহীদ এম. মনসুর আলী',
///   etaRangeText: '১৭:২০–১৭:৩৫',
///   scheduledText: 'সময়সূচী অনুযায়ী ১৭:২৪',
///   remainingText: 'বাকি ১৮.৮ কিমি',
///   sourceBadge: SourceTierBadge(...), // from position_source_badge
///   reliabilityText: 'নির্ভরযোগ্যতা: মাঝারি',
/// )
/// ```
///
/// Pass [sourceBadge] for the full source pill, or the plain
/// [sourceText]/[ageText]/[reliabilityText] strings to render
/// simple pills. The ETA is always a range text supplied by
/// the caller — never a single invented minute.
class EtaRangeCard extends StatelessWidget {
  const EtaRangeCard({
    super.key,
    required this.stationName,
    required this.etaRangeText,
    this.headerLabel,
    this.scheduledText,
    this.remainingText,
    this.sourceBadge,
    this.sourceText,
    this.ageText,
    this.reliabilityText,
    this.onTap,
  });

  /// Next station name (localised).
  final String stationName;

  /// Arrival window, e.g. "১৭:২০–১৭:৩৫" (caller-formatted).
  final String etaRangeText;

  /// Small heading above the station, e.g. "পরের স্টেশন".
  final String? headerLabel;

  /// Timetable line, e.g. "সময়সূচী অনুযায়ী ১৭:২৪".
  final String? scheduledText;

  /// Remaining distance line, e.g. "বাকি ১৮.৮ কিমি".
  final String? remainingText;

  /// Full source badge widget (preferred when available).
  final Widget? sourceBadge;

  /// Plain-text fallbacks rendered as pills when no
  /// [sourceBadge] is given (age/reliability pills always
  /// render when their text is provided).
  final String? sourceText;
  final String? ageText;
  final String? reliabilityText;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isLight = scheme.brightness == Brightness.light;
    final etaColor = isLight ? scheme.primary : AppColors.gold400;
    return PremiumCard(
      accentStrip: true,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: AppTheme.heroGradientFor(scheme),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.schedule,
                  size: 22,
                  color: AppColors.gold300,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (headerLabel != null)
                      Text(
                        headerLabel!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    Text(
                      stationName,
                      softWrap: true,
                      style: theme.textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              etaRangeText,
              maxLines: 1,
              style: theme.textTheme.headlineMedium?.copyWith(
                color: etaColor,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (scheduledText != null || remainingText != null) ...[
            const SizedBox(height: 4),
            Wrap(
              spacing: 12,
              runSpacing: 2,
              children: [
                if (scheduledText != null)
                  Text(scheduledText!, style: theme.textTheme.bodySmall),
                if (remainingText != null)
                  Text(
                    remainingText!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
              ],
            ),
          ],
          if (sourceBadge != null ||
              sourceText != null ||
              ageText != null ||
              reliabilityText != null) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (sourceBadge != null)
                  sourceBadge!
                else if (sourceText != null)
                  InfoPill(icon: Icons.info_outline, label: sourceText!),
                if (ageText != null)
                  InfoPill(icon: Icons.history, label: ageText!),
                if (reliabilityText != null)
                  InfoPill(
                    icon: Icons.verified_user_outlined,
                    label: reliabilityText!,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Where a station sits relative to the train.
enum TimelineStationState { passed, next, upcoming }

/// One station row for [StationTimeline]. All text arrives
/// pre-formatted/localised by the caller.
class TimelineStation {
  const TimelineStation({
    required this.name,
    this.distanceText,
    this.etaText,
    this.timeText,
    this.state = TimelineStationState.upcoming,
  });

  /// Station name (localised).
  final String name;

  /// Distance from the train, e.g. "১৮.৮ কিমি".
  final String? distanceText;

  /// Expected arrival, e.g. "১৭:২৪" or a range.
  final String? etaText;

  /// Scheduled time line under the name (optional).
  final String? timeText;

  final TimelineStationState state;
}

/// Vertical timeline of upcoming (and optionally passed)
/// stations: a rail line with station dots, distance + ETA on
/// the right, passed stations muted with a check, the next
/// station highlighted. Renders as a plain [Column] so it can
/// sit inside the parent's scroll view; slice the list to the
/// stations you want to show.
///
/// ```dart
/// StationTimeline(
///   nextBadgeLabel: strings.get('next_stop'),
///   stations: [
///     TimelineStation(
///       name: 'শহীদ এম. মনসুর আলী',
///       distanceText: '১৮.৮ কিমি',
///       etaText: '১৭:২৪',
///       state: TimelineStationState.next,
///     ),
///     TimelineStation(name: 'ইব্রাহিমাবাদ', distanceText: '৩২.৪ কিমি', etaText: '১৭:৪৫'),
///   ],
/// )
/// ```
class StationTimeline extends StatelessWidget {
  const StationTimeline({
    super.key,
    required this.stations,
    this.onStationTap,
    this.nextBadgeLabel,
  });

  final List<TimelineStation> stations;

  /// Called with the tapped station index, when set.
  final ValueChanged<int>? onStationTap;

  /// Pill text on the next station row (localised).
  final String? nextBadgeLabel;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < stations.length; i++)
          _row(context, stations[i], i, i == stations.length - 1),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    TimelineStation station,
    int index,
    bool isLast,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final passed = station.state == TimelineStationState.passed;
    final next = station.state == TimelineStationState.next;
    final nameStyle =
        (next ? theme.textTheme.titleSmall : theme.textTheme.bodyMedium)
            ?.copyWith(
      color: passed ? scheme.onSurfaceVariant : scheme.onSurface,
      fontWeight: next ? FontWeight.w800 : FontWeight.w600,
    );
    final content = Container(
      decoration: next
          ? BoxDecoration(
              color: scheme.primaryContainer.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(14),
            )
          : null,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(station.name, softWrap: true, style: nameStyle),
                    if (next && nextBadgeLabel != null)
                      InfoPill(
                        icon: Icons.train,
                        label: nextBadgeLabel!,
                        gradient: AppTheme.goldGradientFor(scheme),
                        foregroundColor: AppColors.green900,
                        borderColor: Colors.transparent,
                      ),
                  ],
                ),
                if (station.timeText != null)
                  Text(
                    station.timeText!,
                    softWrap: true,
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
          ),
          if (station.distanceText != null || station.etaText != null)
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (station.etaText != null)
                    Text(
                      station.etaText!,
                      textAlign: TextAlign.end,
                      softWrap: true,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color:
                            passed ? scheme.onSurfaceVariant : scheme.primary,
                      ),
                    ),
                  if (station.distanceText != null)
                    Text(
                      station.distanceText!,
                      textAlign: TextAlign.end,
                      softWrap: true,
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 34,
            child: Column(
              children: [
                _dot(scheme, station.state),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2.5,
                      color: passed
                          ? scheme.primary.withValues(alpha: 0.55)
                          : scheme.outlineVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: onStationTap == null
                  ? content
                  : Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          onStationTap!(index);
                        },
                        child: content,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dot(ColorScheme scheme, TimelineStationState state) {
    return switch (state) {
      TimelineStationState.passed => Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: scheme.primary.withValues(alpha: 0.75),
          ),
          child: const Icon(Icons.check, size: 15, color: Colors.white),
        ),
      TimelineStationState.next => Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: AppTheme.heroGradientFor(scheme),
            border: Border.all(color: AppColors.gold400, width: 2.5),
            boxShadow: [
              BoxShadow(
                color: scheme.shadow.withValues(alpha: 0.3),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: const Icon(Icons.train, size: 16, color: AppColors.gold300),
        ),
      TimelineStationState.upcoming => Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: scheme.surface,
            border: Border.all(color: scheme.outline, width: 2),
          ),
        ),
    };
  }
}
