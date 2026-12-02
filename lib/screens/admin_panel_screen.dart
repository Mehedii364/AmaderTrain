import 'package:flutter/material.dart';

import '../widgets/error_view.dart';
import 'package:provider/provider.dart';

import '../models/admin.dart';
import '../models/crowding.dart';
import '../models/points.dart';
import '../providers/app_state.dart';
import '../services/admin_service.dart';
import '../services/local_data_service.dart';
import '../services/announcement_service.dart';
import '../services/api_service.dart';
import '../services/audit_service.dart';
import '../services/auth_service.dart';
import '../services/authz_service.dart';
import '../services/chat_service.dart';
import '../services/crowding_service.dart';
import '../services/live_report_store.dart';
import '../services/lost_found_service.dart';
import '../services/points_service.dart';
import '../services/rating_service.dart';

/// Admin panel — everything an admin needs.
///
/// Tabs: Dashboard, Users, Moderation, Verification, Data,
/// Announcements, Points rules, Audit log.
///
/// **AuthN vs AuthZ (standing rule):** Authentication is the login
/// session (AuthService). Authorization is the role → permission matrix
/// (RolePermissions). This screen only HIDES UI by role. Every action
/// goes through AdminService, which checks the permission client-side
/// AND the server re-checks it on every request (401 = not logged in,
/// 403 = logged in but not allowed). A 403 is shown distinctly, never
/// as a generic error.
///
/// In v1 (no server) actions apply LOCALLY and are marked "pending
/// server confirmation". A non-admin sees the 403 view, with a
/// clearly-labelled read-only DEMO preview so the layout can be
/// reviewed — demo actions are disabled.
class AdminPanelScreen extends StatefulWidget {
  const AdminPanelScreen({super.key});

  @override
  State<AdminPanelScreen> createState() => _AdminPanelScreenState();
}

class _AdminPanelScreenState extends State<AdminPanelScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabs;
  bool _demoPreview = false;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 8, vsync: this);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  bool get _readOnly {
    if (_demoPreview) return true;
    return !context.read<AuthZService>().canOpenPanel;
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    final authz = context.watch<AuthZService>();

    if (!authz.canOpenPanel && !_demoPreview) {
      return Scaffold(
        appBar: AppBar(title: Text(strings.get('admin_panel'))),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.lock, size: 48),
              const SizedBox(height: 16),
              Text(
                strings.get('forbidden_title'),
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                strings.get('forbidden_detail'),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                strings.get('forbidden_role_note'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 24),
              OutlinedButton(
                onPressed: () => setState(() => _demoPreview = true),
                child: Text(strings.get('admin_demo_preview')),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.get('admin_panel')),
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabs: [
            Tab(text: strings.get('admin_dashboard')),
            Tab(text: strings.get('admin_users')),
            Tab(text: strings.get('admin_moderation')),
            Tab(text: strings.get('admin_verification')),
            Tab(text: strings.get('admin_data')),
            Tab(text: strings.get('admin_announcements')),
            Tab(text: strings.get('admin_points')),
            Tab(text: strings.get('admin_audit')),
          ],
        ),
      ),
      body: Column(
        children: [
          if (_demoPreview)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              color: Colors.amber.shade100,
              child: Text(
                strings.get('admin_demo_banner'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
                _dashboardTab(context),
                _usersTab(context),
                _moderationTab(context),
                _verificationTab(context),
                _dataTab(context),
                _announcementsTab(context),
                _pointsTab(context),
                _auditTab(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _deny(BuildContext context) {
    final strings = context.read<AppState>().strings;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(strings.get('admin_demo_disabled'))),
    );
  }

  Future<void> _runAdminAction(
    BuildContext context,
    Future<void> Function() serverCall,
    Future<void> Function() localApply,
    String auditAction,
    String auditTarget,
    String auditDetails,
  ) async {
    if (_readOnly) {
      _deny(context);
      return;
    }
    final strings = context.read<AppState>().strings;
    try {
      await serverCall();
      await context.read<AuditService>().log(
            actor: context.read<AuthService>().user?.name ?? 'admin',
            action: auditAction,
            target: auditTarget,
            details: auditDetails,
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.get('admin_action_done'))),
        );
      }
    } on ApiException catch (e) {
      if (e.code == 'NETWORK_ERROR') {
        // v1, no server: apply locally and mark pending.
        await localApply();
        await context.read<AuditService>().log(
              actor: strings.get('admin_actor_you_local'),
              action: auditAction,
              target: auditTarget,
              details: '$auditDetails (${strings.get('pending_server')})',
            );
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(strings.get('admin_local_pending'))),
          );
        }
      } else if (e.code == 'UNAUTHENTICATED' || e.statusCode == 401) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(strings.get('unauthenticated_title'))),
          );
        }
      } else if (e.code == 'FORBIDDEN' || e.statusCode == 403) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(strings.get('forbidden_title'))),
          );
        }
      } else {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(localizedApiError(strings, e))),
          );
        }
      }
    }
  }

  // ---- Dashboard ----------------------------------------------------------

  Widget _dashboardTab(BuildContext context) {
    final strings = context.read<AppState>().strings;
    final live = context.watch<LiveReportStore>();
    final chat = context.watch<ChatService>();
    final lostFound = context.watch<LostFoundService>();
    final crowd = context.watch<CrowdingService>();
    final delays = live.recentDelays(limit: 50);

    final counts = <(String, String)>[
      (
        strings.get('admin_users_total'),
        '1 (${strings.get('admin_local_only')})',
      ),
      (
        strings.get('admin_live_sharers'),
        '${live.activeReports().length}',
      ),
      (
        strings.get('admin_pending_reports'),
        '${delays.length + crowd.allReports.length}',
      ),
      (
        strings.get('admin_chat_flags'),
        '${chat.reportedMessages.length}',
      ),
      (
        strings.get('admin_lost_found_posts'),
        '${lostFound.allPosts.length}',
      ),
    ];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          strings.get('admin_local_note'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            childAspectRatio: 1.8,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
          ),
          itemCount: counts.length,
          itemBuilder: (context, index) {
            final item = counts[index];
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      item.$2,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    Text(
                      item.$1,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  // ---- Users --------------------------------------------------------------

  Widget _usersTab(BuildContext context) {
    final strings = context.read<AppState>().strings;
    final auth = context.watch<AuthService>();
    final admin = context.watch<AdminService>();
    final user = auth.user;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          strings.get('admin_users_local_note'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        if (user == null)
          Text(strings.get('no_users'))
        else
          Card(
            child: ListTile(
              leading: const Icon(Icons.person),
              title: Text(user.name),
              subtitle: Text('${user.email} · ${user.role}'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: _readOnly
                        ? () => _deny(context)
                        : () async {
                            final blocked =
                                admin.isLocallyBlocked(user.id);
                            await _runAdminAction(
                              context,
                              () => context
                                  .read<AdminService>()
                                  .setUserBlocked(
                                    userId: user.id,
                                    blocked: !blocked,
                                  ),
                              () => admin.setLocalBlocked(
                                user.id,
                                !blocked,
                              ),
                              'user.block',
                              'user:${user.id}',
                              blocked ? 'unblocked' : 'blocked',
                            );
                          },
                    child: Text(
                      admin.isLocallyBlocked(user.id)
                          ? strings.get('unblock')
                          : strings.get('block'),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  // ---- Moderation ---------------------------------------------------------

  Widget _moderationTab(BuildContext context) {
    final strings = context.read<AppState>().strings;
    final chat = context.watch<ChatService>();
    final lostFound = context.watch<LostFoundService>();
    final ratings = context.watch<RatingService>();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          strings.get('admin_moderation_chat'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (chat.reportedMessages.isEmpty)
          Text(strings.get('no_reports'))
        else
          ...chat.reportedMessages.map(
            (message) => Card(
              child: ListTile(
                title: Text(message.text),
                subtitle: Text(
                  '${message.senderNickname} · '
                  '${message.reportCount} ${strings.get('reports')}',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.check),
                      tooltip: strings.get('approve'),
                      onPressed: _readOnly
                          ? () => _deny(context)
                          : () => _runAdminAction(
                                context,
                                () => context.read<AdminService>().moderate(
                                      kind: 'chat',
                                      itemId: message.id,
                                      approved: true,
                                    ),
                                () => chat.setHidden(message.id, false),
                                'moderate.chat',
                                'chat:${message.id}',
                                'approved',
                              ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: strings.get('reject'),
                      onPressed: _readOnly
                          ? () => _deny(context)
                          : () => _runAdminAction(
                                context,
                                () => context.read<AdminService>().moderate(
                                      kind: 'chat',
                                      itemId: message.id,
                                      approved: false,
                                    ),
                                () => chat.setHidden(message.id, true),
                                'moderate.chat',
                                'chat:${message.id}',
                                strings.get('admin_rejected_hidden'),
                              ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 24),
        Text(
          strings.get('admin_moderation_lost_found'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (lostFound.allPosts.isEmpty)
          Text(strings.get('no_reports'))
        else
          ...lostFound.allPosts.map(
            (post) => Card(
              child: ListTile(
                title: Text(post.itemName),
                subtitle: Text(
                  '${post.trainNumber} · '
                  '${strings.get('lost_found_unverified_short')}',
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.delete),
                  tooltip: strings.get('reject'),
                  onPressed: _readOnly
                      ? () => _deny(context)
                      : () => _runAdminAction(
                            context,
                            () => context.read<AdminService>().moderate(
                                  kind: 'lost_found',
                                  itemId: post.id,
                                  approved: false,
                                ),
                            () => lostFound.adminRemovePost(post.id),
                            'moderate.lost_found',
                            'lost_found:${post.id}',
                            'removed',
                          ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 24),
        Text(
          strings.get('admin_moderation_ratings'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (ratings.allRatings().isEmpty)
          Text(strings.get('no_reports'))
        else
          ...ratings.allRatings().map(
            (rating) => Card(
              child: ListTile(
                title: Text(rating.trainNumber),
                subtitle: Text(
                  '${strings.get('rating_punctuality')}: ${rating.punctuality} · '
                  '${strings.get('rating_crowding')}: ${rating.crowding} · '
                  '${strings.get('rating_cleanliness')}: ${rating.cleanliness}',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: Icon(
                        rating.approved ? Icons.check_circle : Icons.check,
                        color: rating.approved ? Colors.green : null,
                      ),
                      tooltip: strings.get('approve'),
                      onPressed: _readOnly
                          ? () => _deny(context)
                          : () => _runAdminAction(
                                context,
                                () => context.read<AdminService>().moderate(
                                      kind: 'rating',
                                      itemId:
                                          '${rating.trainSlug}:${rating.ratedAt.millisecondsSinceEpoch}',
                                      approved: true,
                                    ),
                                () => ratings.setApproved(rating, true),
                                'moderate.rating',
                                'rating:${rating.trainSlug}',
                                'approved',
                              ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: strings.get('reject'),
                      onPressed: _readOnly
                          ? () => _deny(context)
                          : () => _runAdminAction(
                                context,
                                () => context.read<AdminService>().moderate(
                                      kind: 'rating',
                                      itemId:
                                          '${rating.trainSlug}:${rating.ratedAt.millisecondsSinceEpoch}',
                                      approved: false,
                                    ),
                                () => ratings.setApproved(rating, false),
                                'moderate.rating',
                                'rating:${rating.trainSlug}',
                                strings.get('admin_rejected_hidden'),
                              ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  // ---- Verification -------------------------------------------------------

  Widget _verificationTab(BuildContext context) {
    final appState = context.read<AppState>();
    final strings = appState.strings;
    final live = context.watch<LiveReportStore>();
    final crowd = context.watch<CrowdingService>();
    final admin = context.watch<AdminService>();
    final delays = live.recentDelays(limit: 20);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          strings.get('admin_verification_note'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        Text(
          strings.get('delay_reports'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (delays.isEmpty)
          Text(strings.get('no_reports'))
        else
          ...delays.map(
            (d) {
              final id =
                  'delay:${d.trainSlug}:${d.stationSlug}:${d.observedAt.millisecondsSinceEpoch}';
              final verified = admin.isVerified(id);
              return Card(
                child: ListTile(
                  title: Text('${d.stationNameFor(context.read<AppState>().language)} (${d.trainNumber})'),
                  subtitle: Text(
                    d.delayMinutes == 0
                        ? strings.get('on_time')
                        : '+${strings.get('minutes_short', {'n': appState.formatNumber(d.delayMinutes)})}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (verified)
                        const Icon(Icons.verified, color: Colors.green),
                      TextButton(
                        onPressed: _readOnly
                            ? () => _deny(context)
                            : () => _runAdminAction(
                                  context,
                                  () => context
                                      .read<AdminService>()
                                      .verifyReport(
                                        reportId: id,
                                        verified: !verified,
                                      ),
                                  () =>
                                      admin.setLocalVerified(id, !verified),
                                  'report.verify',
                                  id,
                                  verified ? 'unverified' : 'verified',
                                ),
                        child: Text(
                          verified
                              ? strings.get('verified')
                              : strings.get('verify'),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        const SizedBox(height: 24),
        Text(
          strings.get('crowding'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (crowd.allReports.isEmpty)
          Text(strings.get('no_reports'))
        else
          ...crowd.allReports.map(
            (r) {
              final id =
                  'crowd:${r.trainSlug}:${r.coach}:${r.reportedAt.millisecondsSinceEpoch}';
              final verified = admin.isVerified(id);
              return Card(
                child: ListTile(
                  title: Text(
                      '${context.read<LocalDataService>().trainBySlug(r.trainSlug)?.nameFor(context.read<AppState>().language) ?? r.trainSlug} · ${r.coach}'),
                  subtitle: Text(r.level.key),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (verified)
                        const Icon(Icons.verified, color: Colors.green),
                      TextButton(
                        onPressed: _readOnly
                            ? () => _deny(context)
                            : () => _runAdminAction(
                                  context,
                                  () => context
                                      .read<AdminService>()
                                      .verifyReport(
                                        reportId: id,
                                        verified: !verified,
                                      ),
                                  () =>
                                      admin.setLocalVerified(id, !verified),
                                  'report.verify',
                                  id,
                                  verified ? 'unverified' : 'verified',
                                ),
                        child: Text(
                          verified
                              ? strings.get('verified')
                              : strings.get('verify'),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  // ---- Data ---------------------------------------------------------------

  Widget _dataTab(BuildContext context) {
    final strings = context.read<AppState>().strings;
    return _DataEditor(readOnly: _readOnly, onSave: _saveDataEdit);
  }

  Future<void> _saveDataEdit(
    BuildContext context,
    String kind,
    String id,
    Map<String, dynamic> changes,
    String summary,
  ) async {
    await _runAdminAction(
      context,
      () => context.read<AdminService>().updateData(
            kind: kind,
            id: id,
            changes: changes,
          ),
      () async {},
      'data.$kind.edit',
      '$kind:$id',
      summary,
    );
  }

  // ---- Announcements ------------------------------------------------------

  Widget _announcementsTab(BuildContext context) {
    final strings = context.read<AppState>().strings;
    final service = context.watch<AnnouncementService>();
    final titleController = TextEditingController();
    final bodyController = TextEditingController();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: titleController,
          decoration: InputDecoration(
            labelText: strings.get('announcement_title'),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: bodyController,
          maxLines: 4,
          decoration: InputDecoration(
            labelText: strings.get('announcement_body'),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _readOnly
                ? () => _deny(context)
                : () async {
                    final title = titleController.text.trim();
                    final body = bodyController.text.trim();
                    if (title.isEmpty || body.isEmpty) return;
                    await _runAdminAction(
                      context,
                      () => context.read<AdminService>().sendAnnouncement(
                            title: title,
                            body: body,
                          ),
                      () => service.add(
                        title: title,
                        body: body,
                        createdBy:
                            context.read<AuthService>().user?.name ??
                                'admin',
                      ),
                      'announcement.send',
                      'announcement:$title',
                      title,
                    );
                    titleController.clear();
                    bodyController.clear();
                  },
            child: Text(strings.get('send_announcement')),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          strings.get('admin_announcements_sent'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (service.all.isEmpty)
          Text(strings.get('no_announcements'))
        else
          ...service.all.map(
            (a) => Card(
              child: ListTile(
                title: Text(a.title),
                subtitle: Text(a.body),
                trailing: IconButton(
                  icon: const Icon(Icons.delete),
                  onPressed: _readOnly
                      ? () => _deny(context)
                      : () => service.deactivate(a.id),
                ),
              ),
            ),
          ),
      ],
    );
  }

  // ---- Points rules -------------------------------------------------------

  Widget _pointsTab(BuildContext context) {
    final strings = context.read<AppState>().strings;
    final points = context.watch<PointsService>();
    final rules = points.rules;
    final controllers = <PointType, TextEditingController>{
      PointType.shareLive:
          TextEditingController(text: '${rules.shareLive}'),
      PointType.reportDelay:
          TextEditingController(text: '${rules.reportDelay}'),
      PointType.reportCrowd:
          TextEditingController(text: '${rules.reportCrowd}'),
      PointType.vote: TextEditingController(text: '${rules.vote}'),
      PointType.rateJourney:
          TextEditingController(text: '${rules.rateJourney}'),
      PointType.chatPost: TextEditingController(text: '${rules.chatPost}'),
      PointType.lostFoundPost:
          TextEditingController(text: '${rules.lostFoundPost}'),
    };

    int parse(TextEditingController c, int fallback) =>
        int.tryParse(c.text.trim()) ?? fallback;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          strings.get('admin_points_note'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        _pointsField(
          strings.get('points_share_live'),
          controllers[PointType.shareLive]!,
        ),
        _pointsField(
          strings.get('points_report_delay'),
          controllers[PointType.reportDelay]!,
        ),
        _pointsField(
          strings.get('points_report_crowd'),
          controllers[PointType.reportCrowd]!,
        ),
        _pointsField(
          strings.get('points_vote'),
          controllers[PointType.vote]!,
        ),
        _pointsField(
          strings.get('points_rate'),
          controllers[PointType.rateJourney]!,
        ),
        _pointsField(
          strings.get('points_chat'),
          controllers[PointType.chatPost]!,
        ),
        _pointsField(
          strings.get('points_lost_found'),
          controllers[PointType.lostFoundPost]!,
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _readOnly
                ? () => _deny(context)
                : () async {
                    final newRules = PointsRules(
                      shareLive: parse(
                        controllers[PointType.shareLive]!,
                        rules.shareLive,
                      ),
                      reportDelay: parse(
                        controllers[PointType.reportDelay]!,
                        rules.reportDelay,
                      ),
                      reportCrowd: parse(
                        controllers[PointType.reportCrowd]!,
                        rules.reportCrowd,
                      ),
                      vote: parse(
                        controllers[PointType.vote]!,
                        rules.vote,
                      ),
                      rateJourney: parse(
                        controllers[PointType.rateJourney]!,
                        rules.rateJourney,
                      ),
                      chatPost: parse(
                        controllers[PointType.chatPost]!,
                        rules.chatPost,
                      ),
                      lostFoundPost: parse(
                        controllers[PointType.lostFoundPost]!,
                        rules.lostFoundPost,
                      ),
                    );
                    await _runAdminAction(
                      context,
                      () => context
                          .read<AdminService>()
                          .setPointsRules(newRules),
                      () => points.setRules(newRules),
                      'points.rules',
                      'points_rules',
                      strings.get('admin_rules_updated'),
                    );
                  },
            child: Text(strings.get('save')),
          ),
        ),
      ],
    );
  }

  Widget _pointsField(String label, TextEditingController controller) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  // ---- Audit --------------------------------------------------------------

  Widget _auditTab(BuildContext context) {
    final strings = context.read<AppState>().strings;
    final audit = context.watch<AuditService>();

    if (audit.entries.isEmpty) {
      return Center(child: Text(strings.get('no_audit_entries')));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: audit.entries.length,
      itemBuilder: (context, index) {
        final entry = audit.entries[index];
        return Card(
          child: ListTile(
            leading: const Icon(Icons.history),
            title: Text('${entry.action} · ${entry.target}'),
            subtitle: Text(
              '${entry.actor} · ${entry.details}\n'
              '${entry.at.year}-${entry.at.month.toString().padLeft(2, '0')}-'
              '${entry.at.day.toString().padLeft(2, '0')} '
              '${entry.at.hour.toString().padLeft(2, '0')}:'
              '${entry.at.minute.toString().padLeft(2, '0')}',
            ),
          ),
        );
      },
    );
  }
}

/// Data editor: edit one train's name/off-day or one station's name.
/// Changes are logged (audit) and sent to the server; in v1 the bundled
/// dataset itself is read-only, so the change is recorded as a pending
/// data change and applies when the dataset is rebuilt from new seeds.
class _DataEditor extends StatefulWidget {
  const _DataEditor({required this.readOnly, required this.onSave});

  final bool readOnly;
  final Future<void> Function(
    BuildContext context,
    String kind,
    String id,
    Map<String, dynamic> changes,
    String summary,
  ) onSave;

  @override
  State<_DataEditor> createState() => _DataEditorState();
}

class _DataEditorState extends State<_DataEditor> {
  String _kind = 'train';
  String? _trainSlug;
  String? _stationSlug;
  final _nameEnController = TextEditingController();
  final _nameBnController = TextEditingController();
  final _offDayController = TextEditingController();

  @override
  void dispose() {
    _nameEnController.dispose();
    _nameBnController.dispose();
    _offDayController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.read<AppState>().strings;
    final lang = context.read<AppState>().language;
    final api = context.read<ApiService>();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          strings.get('admin_data_note'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          value: _kind,
          decoration: InputDecoration(
            labelText: strings.get('data_kind'),
            border: const OutlineInputBorder(),
          ),
          items: [
            DropdownMenuItem(
              value: 'train',
              child: Text(strings.get('train')),
            ),
            DropdownMenuItem(
              value: 'station',
              child: Text(strings.get('stations')),
            ),
          ],
          onChanged: (value) => setState(() => _kind = value ?? 'train'),
        ),
        const SizedBox(height: 12),
        if (_kind == 'train')
          FutureBuilder(
            future: api.searchTrains(page: 1, perPage: 100),
            builder: (context, snapshot) {
              final trains = snapshot.data?.items ?? [];
              return DropdownButtonFormField<String>(
                value: _trainSlug,
                decoration: InputDecoration(
                  labelText: strings.get('train'),
                  border: const OutlineInputBorder(),
                ),
                items: trains
                    .map(
                      (t) => DropdownMenuItem<String>(
                        value: t.slug,
                        child: Text('${t.nameFor(lang)} (${t.trainNumber})'),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() => _trainSlug = value),
              );
            },
          )
        else
          FutureBuilder(
            future: api.searchStations(page: 1, perPage: 100),
            builder: (context, snapshot) {
              final stations = snapshot.data?.items ?? [];
              return DropdownButtonFormField<String>(
                value: _stationSlug,
                decoration: InputDecoration(
                  labelText: strings.get('stations'),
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
                onChanged: (value) => setState(() => _stationSlug = value),
              );
            },
          ),
        const SizedBox(height: 12),
        TextField(
          controller: _nameEnController,
          decoration: InputDecoration(
            labelText: strings.get('name_en'),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _nameBnController,
          decoration: InputDecoration(
            labelText: strings.get('name_bn'),
            border: const OutlineInputBorder(),
          ),
        ),
        if (_kind == 'train') ...[
          const SizedBox(height: 12),
          TextField(
            controller: _offDayController,
            decoration: InputDecoration(
              labelText: strings.get('off_day'),
              border: const OutlineInputBorder(),
            ),
          ),
        ],
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: widget.readOnly
                ? null
                : () async {
                    final id = _kind == 'train' ? _trainSlug : _stationSlug;
                    if (id == null) return;
                    final changes = <String, dynamic>{
                      if (_nameEnController.text.trim().isNotEmpty)
                        'name_en': _nameEnController.text.trim(),
                      if (_nameBnController.text.trim().isNotEmpty)
                        'name_bn': _nameBnController.text.trim(),
                      if (_kind == 'train' &&
                          _offDayController.text.trim().isNotEmpty)
                        'off_day': _offDayController.text.trim(),
                    };
                    if (changes.isEmpty) return;
                    await widget.onSave(
                      context,
                      _kind,
                      id,
                      changes,
                      changes.entries
                          .map((e) => '${e.key}=${e.value}')
                          .join(', '),
                    );
                  },
            child: Text(strings.get('save')),
          ),
        ),
      ],
    );
  }
}
