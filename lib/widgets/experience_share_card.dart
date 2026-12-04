import 'package:flutter/material.dart';

import '../models/experience.dart';
import '../services/journey_share_service.dart';
import '../theme/app_theme.dart';
import 'live_widgets.dart';
import 'social_share.dart';

/// Premium share card for one journey experience (v2.13.3):
/// photo backdrop (experience photo or a real BR photo), title,
/// story excerpt, star rating, passenger-opinion label and the
/// creator credits. Rendered to PNG via RepaintBoundary.
class ExperienceShareCard extends StatelessWidget {
  const ExperienceShareCard({super.key, required this.experience});

  final JourneyExperience experience;

  @override
  Widget build(BuildContext context) {
    final e = experience;
    return Container(
      width: 360,
      height: 540,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(color: Colors.black38, blurRadius: 18, offset: Offset(0, 8)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (e.photoUrl != null)
              Image.network(
                e.photoUrl!,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Image.asset(
                  BrPhotos.heroHardinge,
                  fit: BoxFit.cover,
                ),
              )
            else
              Image.asset(BrPhotos.heroHardinge, fit: BoxFit.cover),
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xCC081C15),
                    Color(0x66081C15),
                    Color(0xE6081C15),
                  ],
                  stops: [0, 0.45, 1],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: const BoxDecoration(
                          gradient: AppColors.goldGradient,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.train,
                          color: AppColors.green900,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'আমাদের ট্রেন · Amader Train',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.gold500,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'যাত্রীর অভিজ্ঞতা',
                      style: TextStyle(
                        color: AppColors.green900,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    e.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    e.body,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xE6FFFFFF),
                      fontSize: 14,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 12),
                  StarRating(rating: e.rating, size: 22),
                  const SizedBox(height: 8),
                  Text(
                    [
                      e.userName,
                      if (e.trainNumber.isNotEmpty) 'ট্রেন ${e.trainNumber}',
                      if (e.stationName.isNotEmpty) e.stationName,
                    ].join(' · '),
                    style: const TextStyle(
                      color: AppColors.gold300,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Divider(color: Color(0x55FFFFFF), height: 1),
                  const SizedBox(height: 10),
                  const Text(
                    'MD. MEHEDI HASAN · Mehedi364 · WAFA ZONE',
                    style: TextStyle(
                      color: Color(0xCCFFFFFF),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Captures [cardKey]'s RepaintBoundary to a PNG and shares it
/// with branded text. Returns false when capture fails (caller
/// falls back to text sharing).
Future<bool> shareExperienceCard(
  GlobalKey cardKey,
  JourneyExperience experience,
) async {
  final outcome = await const JourneyShareService().shareJourneyCard(
    boundaryKey: cardKey,
    fileName: 'experience-${experience.id}.png',
    text: SocialShare.brandedText(
      '${experience.title}\n${experience.body}',
    ),
  );
  return outcome != JourneyShareOutcome.failed;
}
