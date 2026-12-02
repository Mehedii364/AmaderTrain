import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';
import '../services/diary_service.dart';

/// Travel diary — "যাত্রীর ডায়েরি".
///
/// List of saved journeys (premium cards), add/edit form with
/// optional photo, detail view and delete. Stored on-device only.
class DiaryScreen extends StatelessWidget {
  const DiaryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final diary = context.watch<DiaryService>();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('diary_title'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => const DiaryEditScreen(),
          ),
        ),
        icon: const Icon(Icons.add),
        label: Text(strings.get('diary_add')),
      ),
      body: diary.entries.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.auto_stories_outlined,
                      size: 56,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      strings.get('diary_empty'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge,
                    ),
                  ],
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: diary.entries.length,
              itemBuilder: (context, index) {
                final entry = diary.entries[index];
                return Card(
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => DiaryDetailScreen(entryId: entry.id),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (entry.photoPath != null &&
                            File(entry.photoPath!).existsSync())
                          Image.file(
                            File(entry.photoPath!),
                            height: 160,
                            width: double.infinity,
                            fit: BoxFit.cover,
                          ),
                        Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entry.trainLabel,
                                style: theme.textTheme.titleMedium,
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  const Icon(Icons.route, size: 16),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      '${entry.fromLabel} → ${entry.toLabel}',
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  const Icon(Icons.calendar_month, size: 16),
                                  const SizedBox(width: 6),
                                  Text(entry.dateIso),
                                ],
                              ),
                              if (entry.notes.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  entry.notes,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class DiaryDetailScreen extends StatelessWidget {
  const DiaryDetailScreen({super.key, required this.entryId});

  final String entryId;

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    final diary = context.watch<DiaryService>();
    final entry = diary.byId(entryId);
    final theme = Theme.of(context);

    if (entry == null) {
      return Scaffold(
        appBar: AppBar(title: Text(strings.get('diary_title'))),
        body: Center(child: Text(strings.get('diary_empty'))),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(entry.trainLabel),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: strings.get('diary_edit'),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => DiaryEditScreen(existing: entry),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: strings.get('diary_delete'),
            onPressed: () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  title: Text(strings.get('diary_delete')),
                  content: Text(strings.get('diary_delete_confirm')),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: Text(strings.get('cancel')),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      child: Text(strings.get('diary_delete')),
                    ),
                  ],
                ),
              );
              if (confirmed == true) {
                await diary.delete(entry.id);
                if (context.mounted) Navigator.pop(context);
              }
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (entry.photoPath != null &&
              File(entry.photoPath!).existsSync())
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.file(
                File(entry.photoPath!),
                height: 220,
                width: double.infinity,
                fit: BoxFit.cover,
              ),
            ),
          const SizedBox(height: 16),
          Text(entry.trainLabel, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.route),
            title: Text('${entry.fromLabel} → ${entry.toLabel}'),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.calendar_month),
            title: Text(entry.dateIso),
          ),
          if (entry.notes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              strings.get('diary_notes'),
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            Text(entry.notes),
          ],
        ],
      ),
    );
  }
}

class DiaryEditScreen extends StatefulWidget {
  const DiaryEditScreen({
    super.key,
    this.existing,
    this.prefillTrainSlug,
    this.prefillTrainLabel,
    this.prefillFrom,
    this.prefillTo,
  });

  final DiaryEntry? existing;
  final String? prefillTrainSlug;
  final String? prefillTrainLabel;
  final String? prefillFrom;
  final String? prefillTo;

  @override
  State<DiaryEditScreen> createState() => _DiaryEditScreenState();
}

class _DiaryEditScreenState extends State<DiaryEditScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _trainController;
  late final TextEditingController _fromController;
  late final TextEditingController _toController;
  late final TextEditingController _notesController;
  late DateTime _date;
  String? _photoPath;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _trainController = TextEditingController(
      text: existing?.trainLabel ?? widget.prefillTrainLabel ?? '',
    );
    _fromController = TextEditingController(
      text: existing?.fromLabel ?? widget.prefillFrom ?? '',
    );
    _toController = TextEditingController(
      text: existing?.toLabel ?? widget.prefillTo ?? '',
    );
    _notesController = TextEditingController(text: existing?.notes ?? '');
    _date = existing != null
        ? (DateTime.tryParse(existing.dateIso) ?? DateTime.now())
        : DateTime.now();
    _photoPath = existing?.photoPath;
  }

  @override
  void dispose() {
    _trainController.dispose();
    _fromController.dispose();
    _toController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  String get _dateIso =>
      '${_date.year}-${_date.month.toString().padLeft(2, '0')}-'
      '${_date.day.toString().padLeft(2, '0')}';

  Future<void> _pickPhoto() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
    );
    if (picked != null && mounted) {
      setState(() => _photoPath = picked.path);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final diary = context.read<DiaryService>();
    final strings = context.read<AppState>().strings;
    final id = widget.existing?.id ??
        'diary-${DateTime.now().millisecondsSinceEpoch}';

    String? storedPhoto = _photoPath;
    if (_photoPath != null && _photoPath != widget.existing?.photoPath) {
      storedPhoto = await diary.copyPhoto(_photoPath!, id) ?? _photoPath;
    }

    final entry = DiaryEntry(
      id: id,
      trainSlug: widget.existing?.trainSlug ?? widget.prefillTrainSlug,
      trainLabel: _trainController.text.trim(),
      dateIso: _dateIso,
      fromLabel: _fromController.text.trim(),
      toLabel: _toController.text.trim(),
      notes: _notesController.text.trim(),
      photoPath: storedPhoto,
      createdAt: widget.existing?.createdAt ?? DateTime.now(),
    );
    await diary.save(entry);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(strings.get('diary_saved'))),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.existing == null
              ? strings.get('diary_add')
              : strings.get('diary_edit'),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _trainController,
              decoration: InputDecoration(
                labelText: strings.get('diary_train'),
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.train_outlined),
              ),
              validator: (value) => (value == null || value.trim().isEmpty)
                  ? strings.get('diary_required')
                  : null,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _fromController,
                    decoration: InputDecoration(
                      labelText: strings.get('diary_from'),
                      border: const OutlineInputBorder(),
                    ),
                    validator: (value) =>
                        (value == null || value.trim().isEmpty)
                            ? strings.get('diary_required')
                            : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _toController,
                    decoration: InputDecoration(
                      labelText: strings.get('diary_to'),
                      border: const OutlineInputBorder(),
                    ),
                    validator: (value) =>
                        (value == null || value.trim().isEmpty)
                            ? strings.get('diary_required')
                            : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.calendar_month),
              title: Text(strings.get('diary_date')),
              subtitle: Text(_dateIso),
              trailing: const Icon(Icons.edit_calendar_outlined),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                );
                if (picked != null) setState(() => _date = picked);
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _notesController,
              decoration: InputDecoration(
                labelText: strings.get('diary_notes'),
                border: const OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
              maxLines: 4,
            ),
            const SizedBox(height: 16),
            if (_photoPath != null && File(_photoPath!).existsSync())
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.file(
                  File(_photoPath!),
                  height: 180,
                  width: double.infinity,
                  fit: BoxFit.cover,
                ),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _pickPhoto,
              icon: const Icon(Icons.photo_library_outlined),
              label: Text(strings.get('diary_add_photo')),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.save_outlined),
              label: Text(strings.get('diary_save')),
            ),
          ],
        ),
      ),
    );
  }
}
