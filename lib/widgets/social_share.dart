import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_config.dart';
import '../l10n/app_strings.dart';
import '../theme/app_theme.dart';
import 'premium.dart';

/// Social sharing helpers (v2.13.3): one-tap WhatsApp / Facebook
/// sharing plus the system share sheet. Every shared text carries
/// the app branding and creator credits.
class SocialShare {
  SocialShare._();

  static String get appLink => AppConfig.apiBaseUrl;

  static String brandedText(String body) =>
      '$body\n\n🚆 আমাদের ট্রেন · Amader Train\n$appLink\nMD. MEHEDI HASAN · Mehedi364 · WAFA ZONE';

  static Future<void> shareViaSheet(String text) async {
    await SharePlus.instance.share(ShareParams(text: brandedText(text)));
  }

  static Future<bool> shareToWhatsApp(String text) async {
    final uri = Uri.parse(
      'https://wa.me/?text=${Uri.encodeComponent(brandedText(text))}',
    );
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static Future<bool> shareToFacebook(String text) async {
    final uri = Uri.parse(
      'https://www.facebook.com/sharer/sharer.php'
      '?u=${Uri.encodeComponent(appLink)}'
      '&quote=${Uri.encodeComponent(brandedText(text))}',
    );
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static Future<bool> openLink(String url) async {
    if (url.isEmpty) return false;
    return launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }
}

/// Row of share buttons: WhatsApp, Facebook, and the system sheet.
class SocialShareRow extends StatelessWidget {
  const SocialShareRow({
    super.key,
    required this.text,
    required this.strings,
  });

  /// Unbranded body text; branding is appended by [SocialShare].
  final String text;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: PremiumButton(
            label: 'WhatsApp',
            icon: Icons.chat_bubble_outline,
            onPressed: () => SocialShare.shareToWhatsApp(text),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: PremiumButton(
            label: 'Facebook',
            icon: Icons.thumb_up_alt_outlined,
            gold: true,
            onPressed: () => SocialShare.shareToFacebook(text),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filledTonal(
          tooltip: strings.get('share'),
          onPressed: () => SocialShare.shareViaSheet(text),
          icon: const Icon(Icons.share_outlined),
        ),
      ],
    );
  }
}

/// Five-star rating input/display in brand gold.
class StarRating extends StatelessWidget {
  const StarRating({
    super.key,
    required this.rating,
    this.onChanged,
    this.size = 30,
  });

  final int rating;
  final ValueChanged<int>? onChanged;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(5, (i) {
        final filled = i < rating;
        final icon = Icon(
          filled ? Icons.star_rounded : Icons.star_border_rounded,
          size: size,
          color: filled ? AppColors.gold500 : AppColors.gold300,
        );
        if (onChanged == null) return icon;
        return GestureDetector(
          onTap: () => onChanged!(i + 1),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: icon,
          ),
        );
      }),
    );
  }
}
