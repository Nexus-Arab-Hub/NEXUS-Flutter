import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../models/workspace_model.dart';
import '../services/workspace_service.dart';
import 'nexus_ui/nexus_ui.dart';
import '../l10n/l10n.dart';

/// Result of a task edit. Maps to `PUT /api/v1/tasks/{taskId}`
/// (title, description, deadline, points, visibility, materials).
/// Delivery status is NOT part of this result.
class EditTaskResult {
  final String title;
  final String description;
  final DateTime? deadline;
  final int points;
  final String visibility;
  final List<WorkspaceTaskMaterial> materials;

  const EditTaskResult({
    required this.title,
    required this.description,
    this.deadline,
    required this.points,
    required this.visibility,
    this.materials = const [],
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

/// "Edit Task" modal for ADMIN / MODERATOR.
///
/// Same fields as New Task, including attachments. New files are uploaded
/// to `POST /workspaces/{id}/assets/upload` (the same presigned flow as the
/// user photo) then sent as `materials[]` on `PUT /tasks/{id}`.
/// Editing never delivers or un-delivers a task.
///
/// Deadline: must be strictly in the future (captures date + time). A task
/// with no deadline is always editable; a past deadline is refused in `_submit`
/// and the Save button is disabled while the chosen deadline is invalid.
class EditTaskSheet extends StatefulWidget {
  final WorkspaceTask task;
  final String workspaceId;

  const EditTaskSheet({
    super.key,
    required this.task,
    required this.workspaceId,
  });

  @override
  State<EditTaskSheet> createState() => _EditTaskSheetState();
}

class _EditTaskSheetState extends State<EditTaskSheet> {
  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _pointsController;
  late final WorkspaceService _service;

  DateTime? _deadline;
  int _points = 0;
  String _visibility = 'PUBLIC';
  List<WorkspaceTaskMaterial> _materials = [];
  final List<_PendingUpload> _pending = [];
  bool _saving = false;
  bool _loadingMaterials = false;
  bool _isPicking = false;

  String get _workspaceId {
    final fromProp = widget.workspaceId.trim();
    if (fromProp.isNotEmpty) return fromProp;
    return widget.task.workspaceId.trim();
  }

  /// TRUE when the edited deadline is NOT strictly in the future. Enforced in
  /// logic (the picker alone is not enough) and in the Save button.
  bool get _isDeadlinePast =>
      _deadline != null && !_deadline!.isAfter(DateTime.now());

  @override
  void initState() {
    super.initState();
    _service = WorkspaceService();
    _titleController = TextEditingController(text: widget.task.title);
    _descriptionController =
        TextEditingController(text: widget.task.description);
    _deadline = widget.task.deadline ??
        WorkspaceTask.getCachedDeadline(widget.task.id);
    _points = widget.task.points;
    _visibility = widget.task.visibility.toUpperCase() == 'PRIVATE'
        ? 'PRIVATE'
        : 'PUBLIC';
    _pointsController = TextEditingController(text: '$_points');
    _materials = List<WorkspaceTaskMaterial>.from(widget.task.materials);
    _loadMaterials();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _pointsController.dispose();
    _service.dispose();
    super.dispose();
  }

  Future<void> _loadMaterials() async {
    if (widget.task.id.isEmpty) return;
    setState(() => _loadingMaterials = true);
    try {
      final fresh = await _service.getTask(widget.task.id);
      if (!mounted) return;
      setState(() {
        _materials = List<WorkspaceTaskMaterial>.from(fresh.materials);
        if (_deadline == null && fresh.deadline != null) {
          _deadline = fresh.deadline;
        }
        _loadingMaterials = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMaterials = false);
    }
  }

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

    // Also capture a TIME (a date-only pick would be midnight — already past
    // for "today"), so the edited deadline keeps its real clock time.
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
    if (_saving || _isPicking) return;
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

  Future<void> _openMaterial(WorkspaceTaskMaterial material) async {
    if (material.assetId.trim().isEmpty) return;
    try {
      final info = await _service.getWorkspaceAssetDownload(
        workspaceId: _workspaceId,
        assetId: material.assetId,
      );
      if (!mounted) return;
      if (info == null || info.url.isEmpty) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(context.l10n.couldNotGetADownloadUrl)),
          );
        return;
      }
      final bytes = await _service.fetchPresignedBytes(info.url);
      if (!mounted) return;

      var name = info.fileName.trim().isEmpty
          ? (material.fileName.trim().isEmpty
              ? material.assetId
              : material.fileName.trim())
          : info.fileName.trim();
      name = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final file = File('${Directory.systemTemp.path}/$name');
      await file.writeAsBytes(bytes, flush: true);
      if (!mounted) return;

      final result = await OpenFilex.open(file.path);
      if (mounted && result.type != ResultType.done) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                '${context.l10n.savedToPath(file.path)}\n'
                '${context.l10n.couldNotOpenAutomatically}',
              ),
            ),
          );
      }
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.l10n.couldNotOpenTheFile)),
        );
    }
  }

  Future<void> _submit() async {
    final title = _titleController.text.trim();
    if (title.isEmpty || _saving) return;

    // Logic-level deadline guard: never save an edit with a past deadline
    // (including a "today" deadline whose time is earlier than now).
    if (_isDeadlinePast) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.l10n.pickADeadlineInTheFuture)),
        );
      return;
    }

    setState(() => _saving = true);

    try {
      final materials = List<WorkspaceTaskMaterial>.from(_materials);
      for (final file in _pending) {
        final uploaded = await _service.uploadWorkspaceAsset(
          workspaceId: _workspaceId,
          fileName: file.name,
          mimeType: file.mime,
          bytes: file.bytes,
        );
        materials.add(uploaded);
      }

      if (!mounted) return;
      Navigator.pop(
        context,
        EditTaskResult(
          title: title,
          description: _descriptionController.text.trim(),
          deadline: _deadline,
          points: _points,
          visibility: _visibility,
          materials: materials,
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
              title: context.l10n.editTask,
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
                  if (_loadingMaterials) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        minHeight: 2,
                        color: NexusScope.of(context).primary,
                        backgroundColor: Colors.transparent,
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  for (var i = 0; i < _materials.length; i++) ...[
                    NexusFileTile(
                      name: _materials[i].fileName.isEmpty
                          ? 'File ${i + 1}'
                          : _materials[i].fileName,
                      caption: _sizeLabel(_materials[i].sizeBytes).isEmpty
                          ? context.l10n.uploadedTapToOpen
                          : '${_sizeLabel(_materials[i].sizeBytes)} · Tap to open',
                      onTap: _saving ? null : () => _openMaterial(_materials[i]),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          NexusSmallIconButton(
                            icon: Icons.download_rounded,
                            tooltip: context.l10n.downloadFile,
                            onPressed: _saving
                                ? null
                                : () => _openMaterial(_materials[i]),
                          ),
                          const SizedBox(width: 6),
                          NexusSmallIconButton(
                            icon: Icons.close_rounded,
                            tooltip: context.l10n.removeFile,
                            danger: true,
                            onPressed: _saving
                                ? null
                                : () => setState(() => _materials.removeAt(i)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  for (var i = 0; i < _pending.length; i++) ...[
                    RiseIn(
                      offsetY: 8,
                      child: NexusFileTile(
                        name: _pending[i].name,
                        caption: 'New • ${_sizeLabel(_pending[i].size)}',
                        trailing: NexusSmallIconButton(
                          icon: Icons.close_rounded,
                          tooltip: context.l10n.removeFile,
                          danger: true,
                          onPressed: _saving
                              ? null
                              : () => setState(() => _pending.removeAt(i)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  NexusUploadBox(
                    title: context.l10n.uploadFiles,
                    caption: context.l10n.pdfImagesAndDocumentsUpTo2,
                    compact: true,
                    loading: _isPicking,
                    onTap: _saving ? null : _pickFiles,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            Row(
              children: [
                Expanded(
                  child: NexusButton(
                    label: context.l10n.cancel,
                    tone: NexusButtonTone.soft,
                    onPressed: _saving ? null : () => Navigator.pop(context),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: NexusButton(
                    label: context.l10n.saveChanges,
                    leadingIcon: Icons.check_rounded,
                    loading: _saving,
                    onPressed: titleEmpty || _saving || deadlinePast
                        ? null
                        : _submit,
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
