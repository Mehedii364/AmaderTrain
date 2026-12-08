import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/user_profile.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/crowding_service.dart';
import '../services/favourites_service.dart';
import '../services/history_service.dart';
import '../services/live_report_store.dart';
import '../services/points_service.dart';
import '../services/profile_service.dart';
import '../services/rating_service.dart';
import '../services/vote_service.dart';

/// User profile screen.
///
/// Shows display name, optional phone/email (private), home station,
/// profile photo, favourite trains/stations, personal stats (trips
/// tracked, reports sent, votes, ratings, points) and links to
/// search/trip history, my reports, my ratings and the leaderboard.
///
/// Guests see a sign-in prompt: the profile needs an account.
/// Search, schedules and the live map stay usable without sign-in.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final auth = context.watch<AuthService>();
    final profileService = context.watch<ProfileService>();
    final profile = profileService.profile;

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.get('profile')),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit),
            tooltip: strings.get('edit_profile'),
            onPressed: () => _showEditProfile(context),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!auth.isLoggedIn) ...[
            Card(
              color: Colors.amber.shade50,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.get('sign_in_required'),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(strings.get('profile_guest_note')),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () =>
                          Navigator.pushNamed(context, '/login'),
                      child: Text(strings.get('login')),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          Center(
            child: Stack(
              children: [
                CircleAvatar(
                  radius: 48,
                  backgroundImage: profile?.photoPath != null
                      ? FileImage(File(profile!.photoPath!))
                      : null,
                  child: profile?.photoPath == null
                      ? const Icon(Icons.person, size: 48)
                      : null,
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: CircleAvatar(
                    radius: 16,
                    child: IconButton(
                      icon: const Icon(Icons.camera_alt, size: 16),
                      tooltip: strings.get('change_photo'),
                      onPressed: () async {
                        final path =
                            await profileService.pickPhoto();
                        if (path == null && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(strings.get('photo_failed')),
                            ),
                          );
                        }
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: Text(
              profile?.displayName.isNotEmpty == true
                  ? profile!.displayName
                  : (auth.user?.name ?? strings.get('guest')),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          if (profile?.homeStationNameEn != null) ...[
            const SizedBox(height: 4),
            Center(
              child: Text(
                '${strings.get('home_station')}: '
                '${profile!.homeStationNameEn}',
              ),
            ),
          ],
          const SizedBox(height: 16),
          _statsGrid(context),
          const SizedBox(height: 16),
          _linkTile(
            context,
            Icons.history,
            strings.get('search_history'),
            () => Navigator.pushNamed(context, '/history'),
          ),
          _linkTile(
            context,
            Icons.assignment,
            strings.get('my_reports'),
            () => Navigator.pushNamed(context, '/my-reports'),
          ),
          _linkTile(
            context,
            Icons.star,
            strings.get('my_ratings'),
            () => Navigator.pushNamed(context, '/my-ratings'),
          ),
          _linkTile(
            context,
            Icons.leaderboard,
            strings.get('leaderboard'),
            () => Navigator.pushNamed(context, '/leaderboard'),
          ),
          _linkTile(
            context,
            Icons.favorite,
            strings.get('favourites'),
            () => Navigator.pushNamed(context, '/favourites'),
          ),
          _linkTile(
            context,
            Icons.help,
            strings.get('help_faq'),
            () => Navigator.pushNamed(context, '/help'),
          ),
          _linkTile(
            context,
            Icons.feedback,
            strings.get('feedback'),
            () => Navigator.pushNamed(context, '/feedback'),
          ),
          _linkTile(
            context,
            Icons.verified_user_outlined,
            strings.get('trust_link_tile'),
            () => Navigator.pushNamed(context, '/trust'),
          ),
          if (auth.isLoggedIn)
            _linkTile(
              context,
              Icons.delete_forever_outlined,
              strings.get('delete_account'),
              () => Navigator.pushNamed(context, '/settings'),
            ),
          const SizedBox(height: 16),
          Text(
            strings.get('developed_by'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _statsGrid(BuildContext context) {
    final strings = context.read<AppState>().strings;
    final trips = context.watch<HistoryService>().trips.length;
    final shares =
        context.watch<LiveReportStore>().myShareEvents.length;
    final votes = context.watch<VoteService>().myVotes.length;
    final crowd = context.watch<CrowdingService>().myReports.length;
    final ratings = context.watch<RatingService>().myRatings().length;
    final pointsService = context.watch<PointsService>();
    final points = pointsService.totalPoints;
    final favourites = context.watch<FavouritesService>();

    final stats = <(String, String)>[
      (strings.get('trips_tracked'), '$trips'),
      (strings.get('reports_sent'), '${shares + crowd}'),
      (strings.get('votes_cast'), '$votes'),
      (strings.get('ratings_given'), '$ratings'),
      (strings.get('favourite_trains'), '${favourites.trainSlugs.length}'),
      (
        strings.get('points'),
        // Admins: unlimited points (∞ / অফুরন্ত), server-issued.
        pointsService.unlimited
            ? '∞ ${strings.get('points_unlimited')}'
            : '$points',
      ),
    ];
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        childAspectRatio: 1.4,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
      ),
      itemCount: stats.length,
      itemBuilder: (context, index) {
        final stat = stats[index];
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  stat.$2,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Text(
                  stat.$1,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _linkTile(
    BuildContext context,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) {
    return Card(
      child: ListTile(
        leading: Icon(icon),
        title: Text(label),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }

  Future<void> _showEditProfile(BuildContext context) async {
    final strings = context.read<AppState>().strings;
    final lang = context.read<AppState>().language;
    final service = context.read<ProfileService>();
    final auth = context.read<AuthService>();
    final profile = service.profile;
    final nameController =
        TextEditingController(text: profile?.displayName ?? auth.user?.name ?? '');
    final phoneController = TextEditingController(text: profile?.phone ?? '');
    final emailController =
        TextEditingController(text: profile?.email ?? auth.user?.email ?? '');
    String? homeSlug = profile?.homeStationSlug;
    String? homeName = profile?.homeStationNameEn;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(strings.get('edit_profile')),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameController,
                      decoration: InputDecoration(
                        labelText: strings.get('display_name'),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: phoneController,
                      keyboardType: TextInputType.phone,
                      decoration: InputDecoration(
                        labelText: strings.get('phone_optional'),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: emailController,
                      keyboardType: TextInputType.emailAddress,
                      decoration: InputDecoration(
                        labelText: strings.get('email_optional'),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    FutureBuilder(
                      future: dialogContext
                          .read<ApiService>()
                          .searchStations(page: 1, perPage: 100),
                      builder: (context, snapshot) {
                        final stations = snapshot.data?.items ?? [];
                        return DropdownButtonFormField<String>(
                          value: homeSlug,
                          decoration: InputDecoration(
                            labelText: strings.get('home_station'),
                            border: const OutlineInputBorder(),
                          ),
                          items: stations
                              .map(
                                (s) => DropdownMenuItem<String>(
                                  value: s.slug,
                                  child: Text(s.nameFor(lang)),
                                ),
                              )
                              .toList(),
                          onChanged: (value) => setDialogState(() {
                            homeSlug = value;
                            homeName = stations
                                .firstWhere((s) => s.slug == value)
                                .nameEn;
                          }),
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    Text(
                      strings.get('profile_private_note'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: Text(strings.get('cancel')),
                ),
                FilledButton(
                  onPressed: () async {
                    final name = nameController.text.trim();
                    if (name.isEmpty) return;
                    await service.save(
                      UserProfile(
                        displayName: name,
                        phone: phoneController.text.trim().isEmpty
                            ? null
                            : phoneController.text.trim(),
                        email: emailController.text.trim().isEmpty
                            ? null
                            : emailController.text.trim(),
                        homeStationSlug: homeSlug,
                        homeStationNameEn: homeName,
                        photoPath: profile?.photoPath,
                        createdAt:
                            profile?.createdAt ?? DateTime.now(),
                      ),
                    );
                    if (dialogContext.mounted) {
                      Navigator.pop(dialogContext);
                    }
                  },
                  child: Text(strings.get('save')),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
