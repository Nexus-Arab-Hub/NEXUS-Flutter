import 'package:flutter/material.dart';

import '../models/workspace_model.dart';
import '../services/workspace_service.dart';

/// Result returned when a task's details page pops.
///
/// - [delivered]: true when a staff user delivered the task.
/// - [note]: the member's note, or null when not submitting.
class TaskDetailsResult {
  final bool delivered;
  final String? note;

  const TaskDetailsResult({this.delivered = false, this.note});
}

/// Task Details page.
///
/// Role-aware (per the Workspace Service documentation):
///   - MEMBER:
///       • views task info + description
///       • no attachment upload (asset IDs are not wired)
///       • no 3-dot menu
///   - ADMIN / MODERATOR (staff):
///       • views task info + description
///       • **Deliver Task** → POST /api/v1/tasks/{id}  (publish)
///       • no Note field, no 3-dot menu
///
/// Task body comes from GET /api/v1/workspaces/{id}/tasks (passed in).
/// There is no GET /tasks/{id} on this app.
class TaskDetailsScreen extends StatefulWidget {
  final WorkspaceModel workspace;
  final WorkspaceTask task;
  final bool isStaff;

  const TaskDetailsScreen({
    super.key,
    required this.workspace,
    required this.task,
    required this.isStaff,
  });

  @override
  State<TaskDetailsScreen> createState() => _TaskDetailsScreenState();
}

class _TaskDetailsScreenState extends State<TaskDetailsScreen> {
  final TextEditingController _noteController = TextEditingController();
  late final WorkspaceService _service;
  bool _delivering = false;
  bool _delivered = false;

  bool get _isStaff => widget.isStaff;

  @override
  void initState() {
    super.initState();
    _service = WorkspaceService();
    _delivered = widget.task.isDelivered;
  }

  @override
  void dispose() {
    _noteController.dispose();
    _service.dispose();
    super.dispose();
  }

  void _pop({bool delivered = false, String? note}) {
    Navigator.pop(
      context,
      TaskDetailsResult(delivered: delivered, note: note),
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _deliverTask() async {
    if (!_isStaff || _delivering) return;
    if (_delivered) {
      _showMessage('This task is already delivered.');
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Deliver Task'),
        content: const Text(
          'Deliver this task to all members? They will be able to submit their work.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'Deliver',
              style: TextStyle(
                color: Color(0xFF7D0418),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );

    if (ok != true || !mounted) return;

    setState(() => _delivering = true);

    try {
      await _service.publishTask(widget.task.id);
      if (!mounted) return;
      setState(() {
        _delivered = true;
        _delivering = false;
      });
      _pop(delivered: true);
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      setState(() => _delivering = false);
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _delivering = false);
      _showMessage('Could not deliver the task.');
    }
  }

  void _submitTask() {
    if (_isStaff) return;
    _pop(note: _noteController.text.trim());
  }

  String _dueText() {
    final d = widget.task.deadline?.toLocal();
    if (d == null) return 'No due date';
    final today = DateTime.now();
    final sameDay =
        d.year == today.year && d.month == today.month && d.day == today.day;
    final hour12 = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final minute = d.minute.toString().padLeft(2, '0');
    final period = d.hour >= 12 ? 'PM' : 'AM';
    if (sameDay) return 'Due Today, $hour12:$minute $period';
    return '${_months[d.month - 1]} ${d.day}, ${d.year} • $hour12:$minute $period';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAF9FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFAF9FC),
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleSpacing: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF1A1C1E)),
          onPressed: () => _pop(),
        ),
        title: Stack(
          alignment: Alignment.center,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Image.asset(
                'assets/images/logo.jpeg',
                height: 30,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
            const Text(
              'Task Details',
              style: TextStyle(
                color: Color(0xFF1A1C1E),
                fontWeight: FontWeight.w600,
                fontSize: 16,
              ),
            ),
          ],
        ),
        actions: const [
          // No 3-dot menu / management actions on the details page.
        ],
      ),
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          _header(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _detailsCard(),
                const SizedBox(height: 20),
                _attachmentsSection(),
                if (!_isStaff) ...[
                  const SizedBox(height: 20),
                  _myWorkSection(),
                ],
                const SizedBox(height: 24),
                if (!_isStaff) _noteInput(),
                if (!_isStaff) const SizedBox(height: 16),
                _primaryAction(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _header() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Color(0x141D262E),
            blurRadius: 14,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _metaBadge(
                text: _delivered ? 'Delivered' : 'Draft',
                background: _delivered
                    ? const Color(0xFFE9E8EB)
                    : const Color(0xFFE3E2E5),
                foreground: const Color(0xFF556066),
              ),
              _metaBadge(
                text: _dueText(),
                icon: Icons.schedule_rounded,
                background: const Color(0xFFE3E2E5),
                foreground: const Color(0xFF343D46),
              ),
              _metaBadge(
                text: widget.task.points > 0
                    ? '${widget.task.points} Points'
                    : '0 Points',
                icon: Icons.star_rounded,
                background: const Color(0xFFE3E2E5),
                foreground: const Color(0xFF343D46),
              ),
              _metaBadge(
                text: widget.task.visibility.toUpperCase() == 'PRIVATE'
                    ? 'Private'
                    : 'Public',
                icon: widget.task.visibility.toUpperCase() == 'PRIVATE'
                    ? Icons.lock_outline_rounded
                    : Icons.public_rounded,
                background: const Color(0xFFE3E2E5),
                foreground: const Color(0xFF343D46),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            widget.task.title,
            style: const TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1A1C1E),
              height: 1.15,
            ),
          ),
        ],
      ),
    );
  }

  Widget _metaBadge({
    required String text,
    IconData? icon,
    required Color background,
    required Color foreground,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: foreground),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }

  Widget _detailsCard() {
    final description = widget.task.description.trim().isEmpty
        ? 'No description provided for this task.'
        : widget.task.description;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F3F6),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        description,
        style: const TextStyle(
          fontSize: 14,
          height: 1.5,
          color: Color(0xFF1D262E),
        ),
      ),
    );
  }

  Widget _attachmentsSection() {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Attachments',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: Color(0xFF1A1C1E),
          ),
        ),
        SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 22),
            child: Text(
              'No attachments',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: Color(0xFF838786)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _myWorkSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'My Work',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: Color(0xFF1A1C1E),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
          decoration: BoxDecoration(
            color: const Color(0xFFF4F3F6),
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Text(
            'File upload is not available yet.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: Color(0xFF838786)),
          ),
        ),
      ],
    );
  }

  Widget _noteInput() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Note',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: Color(0xFF1A1C1E),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _noteController,
          minLines: 3,
          maxLines: 5,
          decoration: InputDecoration(
            hintText: 'Add a note for your instructor...',
            hintStyle: const TextStyle(color: Color(0xFF9AA0A6), fontSize: 14),
            filled: true,
            fillColor: const Color(0xFFF3F4F6),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          ),
        ),
      ],
    );
  }

  Widget _primaryAction() {
    if (_isStaff) {
      return SizedBox(
        width: double.infinity,
        height: 52,
        child: ElevatedButton(
          onPressed: _delivered || _delivering ? null : _deliverTask,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF7D0418),
            disabledBackgroundColor: const Color(0xFFE3C4C7),
            foregroundColor: Colors.white,
            elevation: 0,
            shape: const StadiumBorder(),
          ),
          child: _delivering
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(
                  _delivered ? 'Delivered' : 'Deliver Task',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
        ),
      );
    }

    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton(
        onPressed: _submitTask,
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF7D0418),
          foregroundColor: Colors.white,
          elevation: 0,
          shape: const StadiumBorder(),
        ),
        child: const Text(
          'Submit Task',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];
