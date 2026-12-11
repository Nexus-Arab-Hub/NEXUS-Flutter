import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../models/workspace_model.dart';
import '../services/workspace_service.dart';
import 'nexus_ui/nexus_ui.dart';
import '../l10n/l10n.dart';

class NewTaskResult {
  final String title;
  final String description;
  final DateTime? deadline;
  final int points;
  final String visibility;

  /// Files uploaded inside the sheet (materials[] on POST /tasks).
  final List<WorkspaceTaskMaterial> materials;

  /// Publish it to members straight away; false keeps it a staff-only draft.
  final bool publish;

  const NewTaskResult({
    required this.title,
    required this.description,
    this.deadline,
    required this.points,
    required this.visibility,
    this.materials = const [],
    this.publish = false,
  });
}

class _PendingUpload {
  final String name;
  final String mime;
  final Uint8List bytes;

  const _PendingUpload({
    required this.name,
    required this.mime,
    required this.bytes,
  });

  int get size => bytes.length;
}

/// "New Task" modal (matches the provided UI/UX):
///   Title / Description / Deadline + Points / Visibility toggle /
///   Attachments (dashed upload box) / Save as draft + Publish.
///
/// New files are uploaded to POST /workspaces/{id}/assets/upload (the same
/// presigned flow as the user photo), then sent as `materials[]` on
/// POST /api/v1/workspaces/{id}/tasks. The backend always creates a DRAFT;
/// "Publish" asks the caller to publish it right after, "Save as draft" not.
///
/// Deadline: must be strictly in the future. The picker now captures BOTH a
/// date and a time (a date-only pick would be midnight — already "past" today),
/// and the Create button + `_submit` both refuse an invalid/past deadline.
class NewTaskSheet extends StatefulWidget {
  final String workspaceId;

  const NewTaskSheet({
    super.key,
    required this.workspaceId,
  });

  @override
  State<NewTaskSheet> createState() => _NewTaskSheetState();
}

class _NewTaskSheetState extends State<NewTaskSheet> {
  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _pointsController;
  late final WorkspaceService _service;

  DateTime? _deadline;
  int _points = 0;
  String _visibility = 'PUBLIC';
  final List<_PendingUpload> _pending = [];
  bool _isPicking = false;
  bool _saving = false;
  bool _publishing = false;

  @override
  void initState() {
    super.initState();
    _service = WorkspaceService();
    _titleController = TextEditingController();
    _descriptionController = TextEditingController();
    _pointsController = TextEditingController(text: '0');
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _pointsController.dispose();
    _service.dispose();
    super.dispose();
  }

  /// TRUE when the chosen deadline is NOT strictly in the future (i.e. it is
  /// now or earlier). Enforced in logic — the picker alone is not enough.
  bool get _isDeadlinePast =>
      _deadline != null && !_deadline!.isAfter(DateTime.now());

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final base = _deadline ?? now;

    final picked = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;

    // Also capture a TIME, so "today at 5:00 PM" is stored in the future
    // (a date-only pick would collapse to midnight, already past today).
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
      helpText: context.l10n.pickADeadlineTime,
    );
    if (pickedTime == null || !mounted) return;

    setState(() {
      _deadline = DateTime(
        picked.year,
        picked.month,
        picked.day,
        pickedTime.hour,
        pickedTime.minute,
      );
    });
  }

  Future<void> _pickFiles() async {
    if (_isPicking || _saving) return;
    setState(() => _isPicking = true);

    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        withData: true,
      );
      if (result == null || !mounted) return;

      const maxBytes = 50 * 1024 * 1024;
      final added = <_PendingUpload>[];
      String? error;

      for (final file in result.files) {
        final bytes = file.bytes;
        if (bytes == null || bytes.isEmpty) {
          error = 'Could not read ${file.name}.';
          continue;
        }
        if (bytes.length > maxBytes) {
          error = '${file.name} is larger than 50MB.';
          continue;
        }
        added.add(
          _PendingUpload(
            name: file.name,
            mime: WorkspaceService.mimeFor(file.name, file.extension),
            bytes: bytes,
          ),
        );
      }

      if (!mounted) return;
      if (added.isNotEmpty) {
        setState(() => _pending.addAll(added));
      }
      if (error != null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(error)));
      }
    } finally {
      if (mounted) setState(() => _isPicking = false);
    }
  }

  Future<void> _submit({required bool publish}) async {
    final title = _titleController.text.trim();
    if (title.isEmpty || _saving) return;

    // Logic-level deadline guard: never create a task with a past deadline
    // (including a "today" deadline whose time is earlier than now).
    if (_isDeadlinePast) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.l10n.pickADeadlineInTheFuture)),
        );
      return;
    }

    setState(() {
      _saving = true;
      _publishing = publish;
    });

    try {
      // Upload picked files first (presigned flow, same as the photo),
      // then return them as materials for POST /workspaces/{id}/tasks.
      final materials = <WorkspaceTaskMaterial>[];
      for (final file in _pending) {
        final uploaded = await _service.uploadWorkspaceAsset(
          workspaceId: widget.workspaceId,
          fileName: file.name,
          mimeType: file.mime,
          bytes: file.bytes,
        );
        materials.add(uploaded);
      }

      if (!mounted) return;
      Navigator.pop(
        context,
        NewTaskResult(
          title: title,
          description: _descriptionController.text.trim(),
          deadline: _deadline,
          points: _points,
          visibility: _visibility,
          materials: materials,
          publish: publish,
        ),
      );
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.l10n.couldNotUploadTheFiles)),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final titleEmpty = _titleController.text.trim().isEmpty;
    final deadlinePast = _isDeadlinePast;

    return NexusSheetFrame(
      child: Builder(builder: (context) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NexusSheetHeader(
              title: context.l10n.newTask,
              onClose: _saving ? null : () => Navigator.pop(context),
            ),
            const SizedBox(height: 18),
            NexusField(
              label: context.l10n.title,
              child: NexusInput(
                controller: _titleController,
                hintText: context.l10n.taskTitle,
                enabled: !_saving,
                textInputAction: TextInputAction.next,
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(height: 16),
            NexusField(
              label: context.l10n.description,
              child: NexusArea(
                controller: _descriptionController,
                hintText: context.l10n.taskDescription,
                enabled: !_saving,
                minLines: 3,
                maxLines: 6,
              ),
            ),
            const SizedBox(height: 16),
            NexusField(
              label: context.l10n.deadline,
              helper: context.l10n.deadlineMustBeInTheFuture,
              error: deadlinePast ? context.l10n.deadlineMustBeInTheFuture : null,
              child: NexusPickerField(
                text: _deadline == null
                    ? 'mm/dd/yyyy'
                    : _formatDeadline(_deadline!),
                placeholder: _deadline == null,
                error: deadlinePast,
                onTap: _saving ? null : _pickDate,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: NexusField(
                    label: context.l10n.points,
                    child: NexusStepper(
                      controller: _pointsController,
                      enabled: !_saving,
                      onChanged: (value) => setState(() => _points = value),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: NexusField(
                    label: context.l10n.visibility,
                    child: NexusSegmentedTabs(
                      labels: [context.l10n.visibilityPublic, context.l10n.visibilityPrivate],
                      selected: _visibility == 'PRIVATE' ? 1 : 0,
                      onChanged: (i) {
                        if (_saving) return;
                        setState(() => _visibility = i == 1 ? 'PRIVATE' : 'PUBLIC');
                      },
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            NexusField(
              label: context.l10n.attachments,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  NexusUploadBox(
                    title: context.l10n.uploadFiles,
                    caption: context.l10n.pdfImagesAndDocumentsUpTo2,
                    loading: _isPicking,
                    onTap: _saving ? null : _pickFiles,
                  ),
                  for (final p in _pending) ...[
                    const SizedBox(height: 8),
                    RiseIn(
                      offsetY: 8,
                      child: NexusFileTile(
                        name: p.name,
                        caption: 'New • ${_sizeLabel(p.size)}',
                        trailing: NexusSmallIconButton(
                          icon: Icons.close_rounded,
                          tooltip: context.l10n.removeFile,
                          danger: true,
                          onPressed: _saving
                              ? null
                              : () => setState(() => _pending.remove(p)),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 22),
            Text(
              context.l10n.newTaskPublishHint,
              style: NexusText.small(NexusScope.of(context)),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: NexusButton(
                    label: context.l10n.saveAsDraft,
                    tone: NexusButtonTone.soft,
                    loading: _saving && !_publishing,
                    onPressed: titleEmpty || _saving || deadlinePast
                        ? null
                        : () => _submit(publish: false),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: NexusButton(
                    label: context.l10n.publishTask,
                    leadingIcon: Icons.send_rounded,
                    loading: _saving && _publishing,
                    onPressed: titleEmpty || _saving || deadlinePast
                        ? null
                        : () => _submit(publish: true),
                  ),
                ),
              ],
            ),
          ],
        );
      }),
    );
  }
}

String _formatDate(DateTime d) =>
    '${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}/${d.year}';

String _formatDeadline(DateTime d) {
  final local = d.toLocal();
  final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final period = local.hour >= 12 ? 'PM' : 'AM';
  return '${_formatDate(local)} • $hour12:$minute $period';
}

String _sizeLabel(int bytes) => nexusFileSize(bytes);
