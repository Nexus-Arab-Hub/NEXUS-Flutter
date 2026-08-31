import 'package:flutter/material.dart';

import '../models/workspace_model.dart';

/// Result returned when a task's details page pops.
///
/// - [delivered]: true when a staff user delivered the task.
/// - [note]: the member's private note (mapped to the backend's private
///   comment `is_private = true`), or null when not submitting.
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
///       • submits the task with an optional **Note** (backend = private
///         comment, `is_private: true`)
///       • NO normal comment section, NO 3-dot menu
///   - ADMIN / MODERATOR (staff):
///       • views task info + description
///       • **Deliver Task** action (POST /tasks/{id} → is_delivered: true)
///       • no Note field, no normal comment section, no 3-dot menu
///
/// This is Flutter-only (no backend): the deliver/submit actions mutate local
/// mock state and return a [TaskDetailsResult] to the Tasks list.
class TaskDetailsScreen extends StatefulWidget {
  final WorkspaceModel workspace;
  final WorkspaceTask task;
  final bool isStaff;

  /// Called when the user actually delivers the task (staff). Lets the parent
  /// decide persistence — here it just updates local mock state.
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

  WorkspaceRole get _role => widget.workspace.myRole;

  bool get _isStaff => widget.isStaff;

  bool get _isDelivered => widget.task.isDelivered;

  @override
  void dispose() {
    _noteController.dispose();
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
    if (!_isStaff) return;
    if (_isDelivered) {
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
              style: TextStyle(color: Color(0xFF7D0418), fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );

    if (ok == true && mounted) {
      _pop(delivered: true);
    }
  }

  void _submitTask() {
    if (_isStaff) return;
    _showMessage('Submission sent.');
    _pop(note: _noteController.text.trim());
  }

  String _dueText() {
    final d = widget.task.deadline;
    if (d == null) return 'No due date';
    final today = DateTime.now();
    final sameDay = d.year == today.year && d.month == today.month && d.day == today.day;
    final label =
        '${_months[d.month - 1]} ${d.day}, ${d.year} ${_two(d.hour)}:${_two(d.minute)} ${d.hour >= 12 ? 'PM' : 'AM'}';
    return sameDay ? 'Due Today, ${_two(d.hour)}:${_two(d.minute)} ${d.hour >= 12 ? 'PM' : 'AM'}' : label;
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
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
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
                if (_isMemberAction()) _noteInput(),
                const SizedBox(height: 16),
                _primaryAction(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  bool _isMemberAction() => !_isStaff;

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
          // Badges flow onto a second line when they don't fit the screen
          // width, instead of overflowing (which triggers Flutter's yellow/
          // black debug overflow stripes on the right edge).
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _metaBadge(
                text: _isDelivered ? 'Delivered' : 'Draft',
                background: _isDelivered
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
                text: widget.task.points > 0 ? '${widget.task.points} Points' : '0 Points',
                icon: Icons.star_rounded,
                background: const Color(0xFFE3E2E5),
                foreground: const Color(0xFF343D46),
              ),
              _metaBadge(
                text: widget.task.visibility.toUpperCase() == 'PRIVATE' ? 'Private' : 'Public',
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Attachments',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF1A1C1E),
                ),
              ),
            ),
            // Adding attachments is a staff (create/manage) action.
            if (_isStaff)
              OutlinedButton.icon(
                onPressed: () => _showMessage('Add Attachment — coming next'),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Add Attachment'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF7D0418),
                  side: const BorderSide(color: Color(0xFFC9CDD1)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: const StadiumBorder(),
                  textStyle:
                      const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        _attachmentTile(
          icon: Icons.picture_as_pdf_outlined,
          iconColor: const Color(0xFF7D0418),
          title: 'Rubric_ Evaluation.pdf',
          subtitle: '2.4 MB',
          showDownload: true,
          showDelete: _isStaff,
        ),
        const SizedBox(height: 8),
        _attachmentTile(
          icon: Icons.link_rounded,
          iconColor: const Color(0xFF2F6F8F),
          title: 'Reading List Week 4',
          subtitle: 'External Link',
          showDownload: false,
          showDelete: _isStaff,
        ),
      ],
    );
  }

  Widget _attachmentTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool showDownload,
    required bool showDelete,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F3F6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 20, color: iconColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1A1C1E),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(fontSize: 12, color: Color(0xFF838786)),
                ),
              ],
            ),
          ),
          if (showDownload) ...[
            InkWell(
              onTap: () => _showMessage('Download — coming next'),
              borderRadius: BorderRadius.circular(8),
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: Icon(Icons.download_outlined,
                    size: 20, color: Color(0xFF55575C)),
              ),
            ),
          ],
          if (showDelete) ...[
            InkWell(
              onTap: () => _showMessage('Delete attachment — coming next'),
              borderRadius: BorderRadius.circular(8),
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: Icon(Icons.delete_outline_rounded,
                    size: 20, color: Color(0xFFB42335)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _myWorkSection() {
    // Members see a "My Work" upload box (submission). Staff do not.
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
          height: 150,
          decoration: BoxDecoration(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: const Color(0xFFE0B4B0),
              width: 1.4,
              style: BorderStyle.solid,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: const BoxDecoration(
                  color: Color(0xFF7D0418),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.upload_file_rounded,
                    size: 22, color: Colors.white),
              ),
              const SizedBox(height: 12),
              const Text(
                'Upload Submission',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF1A1C1E),
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Drag files here or tap to\nbrowse your device.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Color(0xFF838786), height: 1.4),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _noteInput() {
    // MEMBER only: the "Note" maps to the backend private comment.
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
      // ADMIN / MODERATOR: Deliver Task (no Note field).
      return SizedBox(
        width: double.infinity,
        height: 52,
        child: ElevatedButton(
          onPressed: _isDelivered ? null : _deliverTask,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF7D0418),
            disabledBackgroundColor: const Color(0xFFE3C4C7),
            foregroundColor: Colors.white,
            elevation: 0,
            shape: const StadiumBorder(),
          ),
          child: Text(
            _isDelivered ? 'Delivered' : 'Deliver Task',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
      );
    }

    // MEMBER: Submit Task (with the Note above).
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

String _two(int n) => n.toString().padLeft(2, '0');
