import 'package:flutter/material.dart';

import '../models/workspace_model.dart';

/// An editable attachment on the member's submission. API mapping:
/// `submission.attachments[].file_name`; sent as `{asset_id, file_type,
/// file_name, file_size}` on `PUT /submissions/{id}`.
class _MemberAttachment {
  final String fileName;
  final IconData icon;
  final Color color;

  /// True for attachments added during THIS editing session (marked "New").
  final bool isNew;

  const _MemberAttachment({
    required this.fileName,
    required this.icon,
    required this.color,
    this.isNew = false,
  });
}

/// Result returned to the Tasks list when this page pops, so the parent can
/// keep the task's submission state in sync (mark submitted / refresh status).
class MemberEditSubmissionResult {
  final bool changed;
  final String status;

  const MemberEditSubmissionResult({
    required this.changed,
    required this.status,
  });
}

/// Member "Edit Submission" page — the same edit capability an
/// Admin/Moderator has over a submission, exposed to the MEMBER for their own
/// submission, opened directly from the task card 3-dot menu.
///
/// Per the `api.yml` (Submissions) the member may, on their OWN submission:
///   - View their own submission          → GET  /tasks/{id}/submissions/me
///   - View submission details            → GET  /submissions/{id}
///   - Update / resubmit the submission   → PUT  /submissions/{id}
///         body: { attachments: [ { asset_id, file_type, file_name, file_size } ] }
///
/// The member can View / Add / Replace / Remove attachments and edit the note.
/// There is NO `DELETE /submissions/{id}` endpoint, so the member removes an
/// attachment by editing the list and re-submitting (PUT replaces the set).
/// No grading controls — grading is graddator-only.
///
/// Update rule: submission exists && status != GRADED && now < task.deadline.
/// Otherwise the page is read-only ("Locked").
///
/// This is Flutter-only (no backend): the submission is local state, matching
/// the existing member submission screen.
class MemberEditSubmissionScreen extends StatefulWidget {
  final WorkspaceModel workspace;
  final WorkspaceTask task;

  const MemberEditSubmissionScreen({
    super.key,
    required this.workspace,
    required this.task,
  });

  @override
  State<MemberEditSubmissionScreen> createState() =>
      _MemberEditSubmissionScreenState();
}

class _MemberEditSubmissionScreenState
    extends State<MemberEditSubmissionScreen> {
  final TextEditingController _noteController = TextEditingController();
  late final List<_MemberAttachment> _attachments;
  bool _saving = false;
  int _counter = 1;

  @override
  void initState() {
    super.initState();
    // Seed from the task's current submission state (mock data), mirroring the
    // existing member submission management screen.
    final seed = _seedAttachments();
    _attachments = List.of(seed);
    _counter = _attachments.length + 1;
    _noteController.text =
        widget.task.submissionStatus.toUpperCase() == 'GRADED'
            ? 'Submitted for grading.'
            : 'Added the updated solution and source files.';
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  // -------------------------------------------------------------------------
  // Derived state (same rules as the existing member flow)
  // -------------------------------------------------------------------------

  DateTime? get _deadline => widget.task.deadline;

  bool get _pastDeadline {
    final d = _deadline;
    if (d == null) return false;
    return DateTime.now().isAfter(d);
  }

  bool get _isGraded =>
      widget.task.submissionStatus.toUpperCase() == 'GRADED';

  /// May save only when at least one attachment exists and the update rule
  /// (submitted && !graded && before deadline) holds.
  bool get _canSave => _attachments.isNotEmpty && !_isGraded && !_pastDeadline;

  bool get _isLocked => _pastDeadline || _isGraded;

  String _deadlineText() => _deadline == null
      ? 'No due date'
      : (_pastDeadline
          ? 'Due ${_formatDateTime(_deadline!)} (passed)'
          : 'Due ${_formatDateTime(_deadline!)}');

  String _pointsText() => widget.task.points > 0
      ? '${widget.task.points} Points'
      : '0 Points';

  String _visibilityText() =>
      widget.task.visibility.toUpperCase() == 'PRIVATE' ? 'Private' : 'Public';

  // -------------------------------------------------------------------------
  // Attachment actions
  // -------------------------------------------------------------------------

  List<_MemberAttachment> _seedAttachments() {
    if (!widget.task.submitted &&
        widget.task.submissionStatus.toUpperCase() != 'SUBMITTED') {
      return const [];
    }
    return const [
      _MemberAttachment(
        fileName: 'solution_v1.zip',
        icon: Icons.picture_as_pdf_outlined,
        color: Color(0xFF7D0418),
      ),
      _MemberAttachment(
        fileName: 'Figma Prototype',
        icon: Icons.link_rounded,
        color: Color(0xFF2F6F8F),
      ),
    ];
  }

  /// Add a new attachment (mock). In the real API this would go through
  /// `POST /workspaces/{id}/assets/upload` → asset_id → `PUT /submissions/{id}`.
  void _addFile() {
    setState(() {
      _attachments.add(
        _MemberAttachment(
          fileName: 'solution_v$_counter.pdf',
          icon: Icons.picture_as_pdf_outlined,
          color: const Color(0xFF7D0418),
          isNew: true,
        ),
      );
      _counter++;
    });
  }

  void _removeAt(int index) {
    setState(() => _attachments.removeAt(index));
  }

  /// Replace an existing attachment with a freshly chosen one (mock). In the
  /// real flow the new file would be uploaded to assets and swapped for the
  /// old asset_id before PUT.
  void _replaceAt(int index) {
    setState(() {
      _attachments[index] = _MemberAttachment(
        fileName: 'solution_v$_counter.pdf',
        icon: Icons.picture_as_pdf_outlined,
        color: const Color(0xFF7D0418),
        isNew: true,
      );
      _counter++;
    });
  }

  // -------------------------------------------------------------------------
  // Save
  // -------------------------------------------------------------------------

  Future<void> _save() async {
    if (!_canSave || _saving) return;
    setState(() => _saving = true);

    // Simulate the PUT round-trip.
    await Future<void>.delayed(const Duration(milliseconds: 350));

    if (!mounted) return;
    _showMessage('Submission updated.');

    Navigator.pop(
      context,
      const MemberEditSubmissionResult(changed: true, status: 'SUBMITTED'),
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // -------------------------------------------------------------------------
  // UI
  // -------------------------------------------------------------------------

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
          onPressed: () => Navigator.pop(context),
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
              'Edit Submission',
              style: TextStyle(
                color: Color(0xFF1A1C1E),
                fontWeight: FontWeight.w600,
                fontSize: 16,
              ),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          _hero(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _descriptionCard(),
                const SizedBox(height: 20),
                _existingSubmissionCard(),
                const SizedBox(height: 20),
                _attachmentsEditor(),
                const SizedBox(height: 20),
                _noteSection(),
                const SizedBox(height: 20),
                if (_canSave)
                  _primaryButton(label: 'Save Changes', onPressed: _save)
                else
                  _lockedHint(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Hero header (matches reference)
  // -------------------------------------------------------------------------

  Widget _hero() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1D262E).withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 4),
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
                text: 'Delivered',
                background: const Color(0xFFE9E8EB),
                foreground: const Color(0xFF556066),
              ),
              _metaBadge(
                text: _deadlineText(),
                icon: Icons.schedule_rounded,
                background: const Color(0xFFE3E2E5),
                foreground: const Color(0xFF343D46),
              ),
              _metaBadge(
                text: _pointsText(),
                icon: Icons.star_rounded,
                background: const Color(0xFFE3E2E5),
                foreground: const Color(0xFF343D46),
              ),
              _metaBadge(
                text: _visibilityText(),
                icon: Icons.public_rounded,
                background: const Color(0xFFE3E2E5),
                foreground: const Color(0xFF343D46),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            widget.task.title,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1A1C1E),
              height: 1.15,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Update your submitted work before the deadline.',
            style: TextStyle(fontSize: 13, color: Color(0xFF838786)),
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

  // -------------------------------------------------------------------------
  // Description + existing submission info
  // -------------------------------------------------------------------------

  Widget _descriptionCard() {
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

  Widget _existingSubmissionCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE8E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Existing Submission',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: Color(0xFF1A1C1E),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'You',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1A1C1E),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Submitted ${widget.task.deliveredAt != null ? _formatDateTime(widget.task.deliveredAt!) : 'just now'}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF838786),
                      ),
                    ),
                  ],
                ),
              ),
              _statusChip(),
            ],
          ),
          if (_attachments.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              'Current files',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Color(0xFF556066),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final attach in _attachments)
                  if (!attach.isNew) _attachmentChip(attach),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _statusChip() {
    final graded = _isGraded;
    final Color bg = graded ? const Color(0xFFDCEFDD) : const Color(0xFFE9E8EB);
    final Color fg = graded ? const Color(0xFF2E7D32) : const Color(0xFF556066);
    final IconData icon =
        graded ? Icons.check_circle_outline_rounded : Icons.schedule_rounded;
    final String text = graded ? 'GRADED' : 'SUBMITTED';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 5),
          Text(
            text,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }

  Widget _attachmentChip(_MemberAttachment attachment) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F3F6),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(attachment.icon, size: 15, color: attachment.color),
          const SizedBox(width: 6),
          Text(
            attachment.fileName,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: Color(0xFF343D46),
            ),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Attachments editor (view / add / replace / remove)
  // -------------------------------------------------------------------------

  Widget _attachmentsEditor() {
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
        _uploadBox(),
        if (_attachments.isNotEmpty) ...[
          const SizedBox(height: 12),
          for (var i = 0; i < _attachments.length; i++) ...[
            _editableAttachmentTile(i),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }

  Widget _uploadBox() {
    return InkWell(
      onTap: _isLocked || _saving ? null : _addFile,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: double.infinity,
        height: 120,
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
              child: const Icon(Icons.add_rounded, size: 26, color: Colors.white),
            ),
            const SizedBox(height: 12),
            const Text(
              'Add Attachment',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: Color(0xFF1A1C1E),
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Tap to add another file to your submission.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Color(0xFF838786)),
            ),
          ],
        ),
      ),
    );
  }

  /// Editable tile showing one attachment with Replace + Remove actions.
  Widget _editableAttachmentTile(int index) {
    final attachment = _attachments[index];
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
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
            child: Icon(attachment.icon, size: 20, color: attachment.color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        attachment.fileName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF1A1C1E),
                        ),
                      ),
                    ),
                    if (attachment.isNew) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDCEFDD),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'New',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF2E7D32),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                const Text(
                  'Attachment',
                  style: TextStyle(fontSize: 12, color: Color(0xFF838786)),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Replace',
            onPressed: _isLocked || _saving ? null : () => _replaceAt(index),
            icon: const Icon(Icons.refresh_rounded,
                size: 18, color: Color(0xFF556066)),
          ),
          IconButton(
            tooltip: 'Remove',
            onPressed: _isLocked || _saving ? null : () => _removeAt(index),
            icon: const Icon(Icons.close, size: 18, color: Color(0xFFB42335)),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Note
  // -------------------------------------------------------------------------

  Widget _noteSection() {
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
          enabled: !_isLocked && !_saving,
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

  // -------------------------------------------------------------------------
  // Save / locked
  // -------------------------------------------------------------------------

  Widget _primaryButton({required String label, required VoidCallback onPressed}) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton(
        onPressed: _saving ? null : onPressed,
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
            : Text(
                label,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
      ),
    );
  }

  Widget _lockedHint() {
    final bool graded = _isGraded;
    final String title;
    final String subtitle;
    final Color bg;
    final Color fg;
    final IconData icon;

    if (graded) {
      title = 'Graded';
      subtitle = 'This submission has been graded and is now read-only.';
      bg = const Color(0xFFDCEFDD);
      fg = const Color(0xFF2E7D32);
      icon = Icons.check_circle_outline_rounded;
    } else if (_pastDeadline) {
      title = 'Locked — Deadline Passed';
      subtitle = 'The deadline has passed. This submission is now read-only.';
      bg = const Color(0xFFEEEDEF);
      fg = const Color(0xFF556066);
      icon = Icons.lock_outline_rounded;
    } else {
      title = 'Add at least one file';
      subtitle = 'You need at least one attachment before you can save.';
      bg = const Color(0xFFEEEDEF);
      fg = const Color(0xFF556066);
      icon = Icons.attach_file_rounded;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12.5, color: fg, height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _two(int n) => n.toString().padLeft(2, '0');

String _ampm(int hour) => hour >= 12 ? 'PM' : 'AM';

int _hour12(int hour) {
  final h = hour % 12;
  return h == 0 ? 12 : h;
}

String _formatDateTime(DateTime d) =>
    '${_months[d.month - 1]} ${d.day}, ${_hour12(d.hour)}:${_two(d.minute)} ${_ampm(d.hour)}';
