import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../models/workspace_model.dart';
import '../services/workspace_service.dart';

class NewTaskResult {
  final String title;
  final String description;
  final DateTime? deadline;
  final int points;
  final String visibility;

  /// Files uploaded inside the sheet (materials[] on POST /tasks).
  final List<WorkspaceTaskMaterial> materials;

  const NewTaskResult({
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

/// "New Task" modal (matches the provided UI/UX):
///   Title / Description / Deadline + Points / Visibility toggle /
///   Attachments (dashed upload box) / Cancel + Create.
///
/// New files are uploaded to POST /workspaces/{id}/assets/upload (the same
/// presigned flow as the user photo), then sent as `materials[]` on
/// POST /api/v1/workspaces/{id}/tasks. The task is created as a DRAFT.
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

  Future<void> _submit() async {
    final title = _titleController.text.trim();
    if (title.isEmpty || _saving) return;

    // Logic-level deadline guard: never create a task with a past deadline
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
                      'New Task',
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
              _attachmentBox(),
              if (_pending.isNotEmpty) ...[
                const SizedBox(height: 10),
                for (final p in _pending)
                  _fileTile(
                    name: p.name,
                    subtitle: _sizeLabel(p.size),
                    onRemove: _saving
                        ? null
                        : () => setState(() => _pending.remove(p)),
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
                                'Create Task',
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

  /// Dashed-border upload box — real file picker now.
  Widget _attachmentBox() {
    return InkWell(
      onTap: _saving ? null : _pickFiles,
      borderRadius: BorderRadius.circular(12),
      child: CustomPaint(
        painter: _DashedRRectPainter(
          color: const Color(0xFFE0B4B0),
          radius: 14,
        ),
        child: SizedBox(
          width: double.infinity,
          height: 110,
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
                      color: Color(0xFF6B4A4A),
                      size: 26,
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Upload files',
                      style: TextStyle(fontSize: 13, color: Color(0xFF6B4A4A)),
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
          IconButton(
            onPressed: onRemove,
            icon: const Icon(Icons.close, size: 18, color: Color(0xFF556066)),
          ),
        ],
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

/// Draws a dashed rounded rectangle border behind [child].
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
      Rect.fromLTWH(0.7, 0.7, size.width - 1.4, size.height - 1.4),
      Radius.circular(radius),
    );

    final path = Path()..addRRect(rrect);
    canvas.drawPath(_dashPath(path, 6, 4), paint);
  }

  Path _dashPath(Path source, double dash, double gap) {
    final dashed = Path();
    for (final metric in source.computeMetrics()) {
      var distance = 0.0;
      var draw = true;
      while (distance < metric.length) {
        final length = draw ? dash : gap;
        final next = distance + length;
        if (draw) {
          dashed.addPath(
            metric.extractPath(distance, next.clamp(0, metric.length)),
            Offset.zero,
          );
        }
        distance = next;
        draw = !draw;
      }
    }
    return dashed;
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.radius != radius;
  } 
}
