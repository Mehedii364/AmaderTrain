import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_strings.dart';
import '../models/crowding.dart';
import '../models/passenger_photo_report.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/crowding_service.dart';
import '../services/passenger_photo_report_service.dart';

/// Passenger photo reports card for one train.
///
/// Shows moderator-approved photos (passenger-submitted, with the
/// report time — never live status), this device's own reports
/// with their upload/moderation status, and a report button whose
/// dialog collects kind (crowding / cleanliness), coach, level or
/// 1–5 score and a photo. Uploading needs sign-in; guests and
/// offline users keep the report queued on the phone, and the card
/// says so honestly with a retry.
class PhotoReportCard extends StatefulWidget {
  const PhotoReportCard({
    super.key,
    required this.trainSlug,
    required this.trainNumber,
  });

  final String trainSlug;
  final String trainNumber;

  @override
  State<PhotoReportCard> createState() => _PhotoReportCardState();
}

class _PhotoReportCardState extends State<PhotoReportCard> {
  PassengerPhotoReportService? _service;
  bool _ownsService = false;
  bool _loading = true;
  bool _initFailed = false;

  @override
  void initState() {
    super.initState();
    _initService();
  }

  Future<void> _initService() async {
    try {
      PassengerPhotoReportService service;
      try {
        service = context.read<PassengerPhotoReportService>();
      } catch (_) {
        // Not registered as a provider (yet): own a local instance so
        // the card works without app-level wiring.
        final prefs = await SharedPreferences.getInstance();
        ApiService? api;
        try {
          api = context.read<ApiService>();
        } catch (_) {
          api = null;
        }
        service = PassengerPhotoReportService(prefs: prefs, api: api);
        _ownsService = true;
      }
      if (!mounted) {
        if (_ownsService) service.dispose();
        return;
      }
      setState(() {
        _service = service;
        _initFailed = false;
        _loading = true;
      });
      await service.load();
      await service.fetchApproved(widget.trainSlug);
      await service.syncMyReports();
      await service.retryPendingUploads();
      if (mounted) setState(() => _loading = false);
    } catch (_) {
      // Storage/plugin failure: show an honest retry state instead
      // of spinning forever.
      if (mounted) {
        setState(() {
          _loading = false;
          _initFailed = _service == null;
        });
      }
    }
  }

  @override
  void dispose() {
    if (_ownsService) _service?.dispose();
    super.dispose();
  }

  String _coachLabel(String? coach, AppStrings strings) {
    if (coach == null || coach.isEmpty || coach == 'all') {
      return strings.get('whole_train');
    }
    return '${strings.get('coach')} $coach';
  }

  String _timeLabel(DateTime at, AppState appState) {
    final date = DateFormat('yyyy-MM-dd').format(at);
    return '$date ${appState.formatTimeOfDay(at)}';
  }

  String _detailLabel(
    PassengerPhotoReport report,
    AppStrings strings,
    AppState appState,
  ) {
    final kind = strings.get(report.kind.labelKey);
    final detail = switch (report.kind) {
      PassengerPhotoKind.crowding => report.level == null
          ? ''
          : ' · ${strings.get(report.level!.labelKey)}',
      PassengerPhotoKind.cleanliness => report.cleanlinessScore == null
          ? ''
          : ' · ${strings.get('photo_cleanliness_value', {
                  'score': appState.formatNumber(report.cleanlinessScore!),
                })}',
    };
    return '$kind$detail · ${_coachLabel(report.coach, strings)}';
  }

  String _uploadReasonKey(String? code) => switch (code) {
        'UNAUTHENTICATED' => 'photo_upload_reason_sign_in',
        'NETWORK_ERROR' => 'photo_upload_reason_offline',
        'PHOTO_FILE_MISSING' => 'photo_upload_reason_missing',
        _ => 'photo_upload_reason_failed',
      };

  String _submitMessageKey(PassengerPhotoReport report) {
    if (report.status == PassengerPhotoStatus.pending) {
      return 'photo_report_submitted_pending';
    }
    return switch (report.uploadErrorCode) {
      'UNAUTHENTICATED' => 'photo_report_queued_sign_in',
      'NETWORK_ERROR' => 'photo_report_queued_offline',
      _ => 'photo_report_failed',
    };
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final service = _service;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.photo_camera_outlined, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.get('photo_reports_title'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              strings.get('photo_reports_subtitle'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (_initFailed && service == null)
              Row(
                children: [
                  Expanded(
                    child: Text(strings.get('photo_reports_load_failed')),
                  ),
                  TextButton(
                    onPressed: _initService,
                    child: Text(strings.get('retry')),
                  ),
                ],
              )
            else if (service == null || _loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              ListenableBuilder(
                listenable: service,
                builder: (context, _) => _buildBody(
                  context,
                  service,
                  strings,
                  appState,
                ),
              ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: service == null
                    ? null
                    : () => _showReportDialog(context, service, strings),
                icon: const Icon(Icons.add_a_photo_outlined),
                label: Text(strings.get('photo_report_button')),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    PassengerPhotoReportService service,
    AppStrings strings,
    AppState appState,
  ) {
    final approved = service.approvedFor(widget.trainSlug);
    final mine = service.myReportsFor(widget.trainSlug);
    final fetchFailed = service.fetchFailedFor(widget.trainSlug);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (fetchFailed) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.get('photo_reports_load_failed'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              TextButton(
                onPressed: () => service.fetchApproved(widget.trainSlug),
                child: Text(strings.get('retry')),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        if (approved.isEmpty)
          Text(strings.get('photo_reports_empty'))
        else
          SizedBox(
            height: 168,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: approved.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) => _approvedTile(
                context,
                approved[index],
                strings,
                appState,
              ),
            ),
          ),
        if (mine.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            strings.get('photo_my_reports'),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          ...mine.map(
            (report) => _myReportRow(context, service, report, strings, appState),
          ),
        ],
      ],
    );
  }

  Widget _approvedTile(
    BuildContext context,
    PassengerPhotoReport report,
    AppStrings strings,
    AppState appState,
  ) {
    return SizedBox(
      width: 150,
      child: InkWell(
        onTap: () => _showPhotoDetail(context, report, strings, appState),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 150,
                height: 96,
                child: _photoImage(report, fit: BoxFit.cover),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _detailLabel(report, strings, appState),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            Text(
              '${strings.get('photo_passenger_submitted')} · '
              '${_timeLabel(report.reportedAt, appState)}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _myReportRow(
    BuildContext context,
    PassengerPhotoReportService service,
    PassengerPhotoReport report,
    AppStrings strings,
    AppState appState,
  ) {
    final uploading = service.isUploading(report.id);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                width: 64,
                height: 64,
                child: _photoImage(report, fit: BoxFit.cover),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _detailLabel(report, strings, appState),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    '${strings.get('reported_at')}: '
                    '${_timeLabel(report.reportedAt, appState)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 4),
                  Chip(
                    label: Text(strings.get(report.status.labelKey)),
                    visualDensity: VisualDensity.compact,
                  ),
                  if (report.status ==
                          PassengerPhotoStatus.pendingUpload &&
                      report.uploadErrorCode != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      strings.get(_uploadReasonKey(report.uploadErrorCode)),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  if (report.status == PassengerPhotoStatus.pendingUpload)
                    Row(
                      children: [
                        TextButton.icon(
                          onPressed: uploading
                              ? null
                              : () async {
                                  final ok =
                                      await service.attemptUpload(report.id);
                                  if (!context.mounted) return;
                                  PassengerPhotoReport? updated;
                                  for (final r in service
                                      .myReportsFor(widget.trainSlug)) {
                                    if (r.id == report.id) updated = r;
                                  }
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        strings.get(
                                          ok
                                              ? 'photo_report_submitted_pending'
                                              : _submitMessageKey(
                                                  updated ?? report),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                          icon: uploading
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.upload_outlined, size: 18),
                          label: Text(strings.get('photo_retry_upload')),
                        ),
                        TextButton.icon(
                          onPressed: uploading
                              ? null
                              : () => service.deleteQueuedReport(report.id),
                          icon: const Icon(Icons.delete_outline, size: 18),
                          label: Text(strings.get('photo_delete_local')),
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

  Widget _photoImage(PassengerPhotoReport report, {required BoxFit fit}) {
    final localPath = report.localPhotoPath;
    if (localPath != null && localPath.isNotEmpty) {
      return Image.file(
        File(localPath),
        fit: fit,
        errorBuilder: (_, __, ___) => _photoPlaceholder(),
      );
    }
    final url = report.photoUrl;
    if (url != null && url.isNotEmpty) {
      return Image.network(
        url,
        fit: fit,
        loadingBuilder: (_, child, progress) => progress == null
            ? child
            : const Center(child: CircularProgressIndicator()),
        errorBuilder: (_, __, ___) => _photoPlaceholder(),
      );
    }
    return _photoPlaceholder();
  }

  Widget _photoPlaceholder() {
    return Container(
      color: Colors.grey.shade200,
      alignment: Alignment.center,
      child: Icon(Icons.image_not_supported_outlined,
          color: Colors.grey.shade600),
    );
  }

  Future<void> _showPhotoDetail(
    BuildContext context,
    PassengerPhotoReport report,
    AppStrings strings,
    AppState appState,
  ) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.get(report.kind.labelKey)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: double.infinity,
                height: 220,
                child: _photoImage(report, fit: BoxFit.cover),
              ),
            ),
            const SizedBox(height: 12),
            Text(_detailLabel(report, strings, appState)),
            const SizedBox(height: 4),
            Text(
              '${strings.get('photo_passenger_submitted')} · '
              '${strings.get('reported_at')}: '
              '${_timeLabel(report.reportedAt, appState)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(strings.get('close')),
          ),
        ],
      ),
    );
  }

  Future<void> _showReportDialog(
    BuildContext context,
    PassengerPhotoReportService service,
    AppStrings strings,
  ) async {
    final appState = context.read<AppState>();
    PassengerPhotoKind kind = PassengerPhotoKind.crowding;
    String coach = CrowdingService.wholeTrain;
    CrowdLevel? level;
    int? score;
    String? photoPath;
    String? errorKey;
    var busy = false;

    final submitted = await showDialog<PassengerPhotoReport>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            Future<void> pick(ImageSource source) async {
              setDialogState(() {
                busy = true;
                errorKey = null;
              });
              try {
                final path = await service.pickPhoto(source);
                if (!dialogContext.mounted) return;
                setDialogState(() {
                  busy = false;
                  if (path != null) photoPath = path;
                });
              } catch (_) {
                if (!dialogContext.mounted) return;
                setDialogState(() {
                  busy = false;
                  errorKey = 'photo_failed';
                });
              }
            }

            return AlertDialog(
              title: Text(strings.get('photo_report_title')),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SegmentedButton<PassengerPhotoKind>(
                      segments: [
                        ButtonSegment(
                          value: PassengerPhotoKind.crowding,
                          label: Text(strings.get('photo_kind_crowding')),
                        ),
                        ButtonSegment(
                          value: PassengerPhotoKind.cleanliness,
                          label: Text(strings.get('photo_kind_cleanliness')),
                        ),
                      ],
                      selected: {kind},
                      onSelectionChanged: busy
                          ? null
                          : (selected) =>
                              setDialogState(() => kind = selected.first),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: coach,
                      decoration: InputDecoration(
                        labelText: strings.get('coach'),
                        border: const OutlineInputBorder(),
                      ),
                      items: [
                        DropdownMenuItem<String>(
                          value: CrowdingService.wholeTrain,
                          child: Text(strings.get('whole_train')),
                        ),
                        ...CrowdingService.coachLetters.map(
                          (letter) => DropdownMenuItem<String>(
                            value: letter,
                            child: Text('${strings.get('coach')} $letter'),
                          ),
                        ),
                      ],
                      onChanged: busy
                          ? null
                          : (value) => setDialogState(
                                () => coach =
                                    value ?? CrowdingService.wholeTrain,
                              ),
                    ),
                    const SizedBox(height: 12),
                    if (kind == PassengerPhotoKind.crowding) ...[
                      Text(strings.get('report_crowding')),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: CrowdLevel.values.map((value) {
                          return ChoiceChip(
                            label: Text(strings.get(value.labelKey)),
                            selected: level == value,
                            onSelected: busy
                                ? null
                                : (_) => setDialogState(() => level = value),
                          );
                        }).toList(),
                      ),
                    ] else ...[
                      Text(strings.get('photo_cleanliness_score')),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [1, 2, 3, 4, 5].map((value) {
                          return ChoiceChip(
                            label: Text(appState.formatNumber(value)),
                            selected: score == value,
                            onSelected: busy
                                ? null
                                : (_) => setDialogState(() => score = value),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            strings.get('photo_cleanliness_dirty'),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          Text(
                            strings.get('photo_cleanliness_clean'),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    if (photoPath != null) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          width: double.infinity,
                          height: 160,
                          child: Image.file(
                            File(photoPath!),
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => _photoPlaceholder(),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed:
                                busy ? null : () => pick(ImageSource.camera),
                            icon: const Icon(Icons.photo_camera_outlined),
                            label: Text(strings.get('photo_take_photo')),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed:
                                busy ? null : () => pick(ImageSource.gallery),
                            icon: const Icon(Icons.photo_library_outlined),
                            label: Text(strings.get('photo_choose_gallery')),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      strings.get('photo_privacy_note'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      strings.get('photo_moderation_note'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      strings.get('photo_sign_in_note'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (errorKey != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        strings.get(errorKey!),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed:
                      busy ? null : () => Navigator.pop(dialogContext),
                  child: Text(strings.get('cancel')),
                ),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          if (photoPath == null) {
                            setDialogState(() => errorKey = 'photo_need_photo');
                            return;
                          }
                          if (kind == PassengerPhotoKind.crowding &&
                              level == null) {
                            setDialogState(() => errorKey = 'photo_need_level');
                            return;
                          }
                          if (kind == PassengerPhotoKind.cleanliness &&
                              score == null) {
                            setDialogState(() => errorKey = 'photo_need_score');
                            return;
                          }
                          setDialogState(() {
                            busy = true;
                            errorKey = null;
                          });
                          try {
                            final report = await service.submit(
                              trainSlug: widget.trainSlug,
                              trainNumber: widget.trainNumber,
                              kind: kind,
                              coach: coach,
                              level: level,
                              cleanlinessScore: score,
                              photoPath: photoPath!,
                            );
                            if (dialogContext.mounted) {
                              Navigator.pop(dialogContext, report);
                            }
                          } catch (_) {
                            if (!dialogContext.mounted) return;
                            setDialogState(() {
                              busy = false;
                              errorKey = 'photo_report_failed';
                            });
                          }
                        },
                  child: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(strings.get('photo_submit_report')),
                ),
              ],
            );
          },
        );
      },
    );

    if (submitted != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.get(_submitMessageKey(submitted)))),
      );
    }
  }
}
