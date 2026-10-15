import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../models/workspace_model.dart';
import '../services/workspace_service.dart';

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
      helpText: 'Pick a deadline time',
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
            const SnackBar(content: Text('Could not get a download URL.')),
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
                'Downloaded to ${file.path}\n'
                'Could not open it automatically.',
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
          const SnackBar(content: Text('Could not open the file.')),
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
          const SnackBar(content: Text('Pick a deadline in the future.')),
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
          const SnackBar(content: Text('Could not upload the files.')),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final titleEmpty = _titleController.text.trim().isEmpty;
    final deadlinePast = _isDeadlinePast;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Edit Task',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF1A1C1E),
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: Color(0xFF1A1C1E)),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _label('Title'),
              const SizedBox(height: 8),
              TextField(
                controller: _titleController,
                enabled: !_saving,
                onChanged: (_) => setState(() {}),
                textInputAction: TextInputAction.next,
                decoration: _fieldDecoration('Task title'),
              ),
              const SizedBox(height: 16),
              _label('Description'),
              const SizedBox(height: 8),
              TextField(
                controller: _descriptionController,
                enabled: !_saving,
                minLines: 4,
                maxLines: 6,
                decoration: _fieldDecoration('Task description'),
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _label('Deadline'),
                        const SizedBox(height: 8),
                        InkWell(
                          onTap: _saving ? null : _pickDate,
                          child: Container(
                            height: 50,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF3F4F6),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                Text(
                                  _deadline == null
                                      ? 'mm/dd/yyyy'
                                      : _formatDeadline(_deadline!),
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: _deadline == null
                                        ? const Color(0xFF9AA0A6)
                                        : const Color(0xFF1A1C1E),
                                  ),
                                ),
                                const Spacer(),
                                const Icon(
                                  Icons.calendar_today_outlined,
                                  size: 18,
                                  color: Color(0xFF556066),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (deadlinePast) ...[
                          const SizedBox(height: 6),
                          const Text(
                            'Deadline must be in the future.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFFB42335),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 110,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _label('Points'),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 50,
                          child: TextField(
                            controller: _pointsController,
                            enabled: !_saving,
                            keyboardType: TextInputType.number,
                            onChanged: (value) {
                              setState(() {
                                _points = int.tryParse(value.trim()) ?? 0;
                              });
                            },
                            decoration: _fieldDecoration('0'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _label('Visibility'),
              const SizedBox(height: 8),
              _visibilityToggle(),
              const SizedBox(height: 16),
              _label('Attachments'),
              const SizedBox(height: 8),
              _uploadBox(),
              if (_loadingMaterials) ...[
                const SizedBox(height: 10),
                const LinearProgressIndicator(
                  minHeight: 2,
                  color: Color(0xFF7D0418),
                  backgroundColor: Color(0xFFF3F4F6),
                ),
              ],
              if (_materials.isNotEmpty || _pending.isNotEmpty) ...[
                const SizedBox(height: 10),
                for (var i = 0; i < _materials.length; i++)
                  _fileTile(
                    name: _materials[i].fileName.isEmpty
                        ? 'File ${i + 1}'
                        : _materials[i].fileName,
                    subtitle: _sizeLabel(_materials[i].sizeBytes),
                    onOpen: _saving
                        ? null
                        : () => _openMaterial(_materials[i]),
                    onRemove: _saving
                        ? null
                        : () => setState(() => _materials.removeAt(i)),
                  ),
                for (var i = 0; i < _pending.length; i++)
                  _fileTile(
                    name: _pending[i].name,
                    subtitle: 'New • ${_sizeLabel(_pending[i].size)}',
                    onRemove: _saving
                        ? null
                        : () => setState(() => _pending.removeAt(i)),
                  ),
              ],
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 50,
                      child: OutlinedButton(
                        onPressed:
                            _saving ? null : () => Navigator.pop(context),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF1A1C1E),
                          side: const BorderSide(color: Color(0xFFC9CDD1)),
                          shape: const StadiumBorder(),
                        ),
                        child: const Text('Cancel'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SizedBox(
                      height: 50,
                      child: ElevatedButton(
                        onPressed: titleEmpty || _saving || deadlinePast
                            ? null
                            : _submit,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF7D0418),
                          disabledBackgroundColor: const Color(0xFFBFA0A5),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: const StadiumBorder(),
                        ),
                        child: _saving
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text(
                                'Save Changes',
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _uploadBox() {
    return InkWell(
      onTap: _saving ? null : _pickFiles,
      borderRadius: BorderRadius.circular(12),
      child: CustomPaint(
        painter: _DashedRRectPainter(
          color: const Color(0xFFC9CDD1),
          radius: 12,
        ),
        child: SizedBox(
          width: double.infinity,
          height: 92,
          child: _isPicking
              ? const Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFF7D0418),
                    ),
                  ),
                )
              : const Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.file_upload_outlined,
                      size: 22,
                      color: Color(0xFF9AA0A6),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'Upload files',
                      style: TextStyle(
                        fontSize: 13,
                        color: Color(0xFF9AA0A6),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _fileTile({
    required String name,
    required String subtitle,
    VoidCallback? onOpen,
    VoidCallback? onRemove,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.insert_drive_file_outlined,
            size: 18,
            color: Color(0xFF7D0418),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GestureDetector(
              onTap: onOpen,
              behavior: HitTestBehavior.opaque,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1A1C1E),
                    ),
                  ),
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF838786),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (onOpen != null)
            IconButton(
              onPressed: onOpen,
              tooltip: 'Download',
              icon: const Icon(
                Icons.download_outlined,
                size: 18,
                color: Color(0xFF7D0418),
              ),
            ),
          IconButton(
            onPressed: onRemove,
            icon: const Icon(Icons.close, size: 18, color: Color(0xFF556066)),
          ),
        ],
      ),
    );
  }

  Widget _label(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: Color(0xFF1A1C1E),
      ),
    );
  }

  Widget _visibilityToggle() {
    return Container(
      height: 50,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFEEEDEF),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          _visibilityOption('Public', 'PUBLIC'),
          const SizedBox(width: 4),
          _visibilityOption('Private', 'PRIVATE'),
        ],
      ),
    );
  }

  Widget _visibilityOption(String label, String value) {
    final selected = _visibility == value;
    return Expanded(
      child: GestureDetector(
        onTap: _saving ? null : () => setState(() => _visibility = value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: const Color(0xFF1D262E).withValues(alpha: 0.08),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: selected
                  ? const Color(0xFF7D0418)
                  : const Color(0xFF556066),
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _fieldDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: Color(0xFF9AA0A6), fontSize: 14),
      filled: true,
      fillColor: const Color(0xFFF3F4F6),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  final Color color;
  final double radius;

  _DashedRRectPainter({required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    const dash = 6.0;
    const gap = 4.0;
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = distance + dash;
        canvas.drawPath(
          metric.extractPath(distance, next.clamp(0, metric.length)),
          paint,
        );
        distance = next + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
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

String _sizeLabel(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
