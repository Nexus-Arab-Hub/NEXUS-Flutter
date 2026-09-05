import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../models/announcement_model.dart';
import '../services/workspace_service.dart';

class CreateAnnouncementResult {
  final String title;
  final String content;
  final List<AnnouncementMaterial> materials;
  final bool attachmentsChanged;

  const CreateAnnouncementResult({
    required this.title,
    required this.content,
    this.materials = const [],
    this.attachmentsChanged = false,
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

Future<CreateAnnouncementResult?> showCreateAnnouncementSheet(
  BuildContext context, {
  required String workspaceId,
  String? initialTitle,
  String? initialContent,
  List<AnnouncementMaterial> initialMaterials = const [],
  bool isEditing = false,
}) {
  return showModalBottomSheet<CreateAnnouncementResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.5),
    builder: (context) => CreateAnnouncementSheet(
      workspaceId: workspaceId,
      initialTitle: initialTitle,
      initialContent: initialContent,
      initialMaterials: initialMaterials,
      isEditing: isEditing,
    ),
  );
}

class CreateAnnouncementSheet extends StatefulWidget {
  final String workspaceId;
  final String? initialTitle;
  final String? initialContent;
  final List<AnnouncementMaterial> initialMaterials;
  final bool isEditing;

  const CreateAnnouncementSheet({
    super.key,
    required this.workspaceId,
    this.initialTitle,
    this.initialContent,
    this.initialMaterials = const [],
    this.isEditing = false,
  });

  @override
  State<CreateAnnouncementSheet> createState() =>
      _CreateAnnouncementSheetState();
}

class _CreateAnnouncementSheetState extends State<CreateAnnouncementSheet> {
  late final TextEditingController _titleController;
  late final TextEditingController _contentController;
  late final WorkspaceService _service;

  List<AnnouncementMaterial> _materials = [];
  final List<_PendingUpload> _pending = [];
  bool _saving = false;
  bool _isPicking = false;

  @override
  void initState() {
    super.initState();
    _service = WorkspaceService();
    _titleController = TextEditingController(text: widget.initialTitle ?? '');
    _contentController =
        TextEditingController(text: widget.initialContent ?? '');
    _materials = List<AnnouncementMaterial>.from(widget.initialMaterials);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    _service.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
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
      if (error != null) _showMessage(error);
    } finally {
      if (mounted) setState(() => _isPicking = false);
    }
  }

  Future<void> _submit() async {
    final title = _titleController.text.trim();
    final content = _contentController.text.trim();
    if (title.isEmpty || content.isEmpty || _saving) return;

    setState(() => _saving = true);

    final attachmentsChanged = _pending.isNotEmpty ||
        _materials.length != widget.initialMaterials.length ||
        !_sameAssets(_materials, widget.initialMaterials);

    try {
      final materials = List<AnnouncementMaterial>.from(_materials);
      for (final file in _pending) {
        final uploaded = await _service.uploadWorkspaceAsset(
          workspaceId: widget.workspaceId,
          fileName: file.name,
          mimeType: file.mime,
          bytes: file.bytes,
        );
        materials.add(
          AnnouncementMaterial(
            id: '',
            announcementId: '',
            assetId: uploaded.assetId,
            fileType: uploaded.fileType,
            fileName: uploaded.fileName,
            byteSize: uploaded.sizeBytes,
          ),
        );
      }

      if (!mounted) return;
      Navigator.pop(
        context,
        CreateAnnouncementResult(
          title: title,
          content: content,
          materials: materials,
          attachmentsChanged: attachmentsChanged || _pending.isNotEmpty,
        ),
      );
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage('Could not upload the files.');
    }
  }

  bool _sameAssets(
    List<AnnouncementMaterial> a,
    List<AnnouncementMaterial> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].assetId != b[i].assetId) return false;
    }
    return true;
  }

  InputBorder get _idleBorder => OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFE2E2E6)),
      );

  InputBorder get _focusBorder => OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF7D0418), width: 1.4),
      );

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final maxHeight = MediaQuery.of(context).size.height * 0.9;
    final canPost = _titleController.text.trim().isNotEmpty &&
        _contentController.text.trim().isNotEmpty &&
        !_saving;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFD1D5DB),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.isEditing
                                ? 'Edit Announcement'
                                : 'Create Announcement',
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF1A1C1E),
                            ),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'Admin/Moderator Access Only',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: Color(0xFF7D0418),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close, color: Color(0xFF1A1C1E)),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFE9E8EB)),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Title',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFF1A1C1E),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _titleController,
                        enabled: !_saving,
                        onChanged: (_) => setState(() {}),
                        decoration: _decoration(hint: 'Enter title...'),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Content',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFF1A1C1E),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _contentController,
                        enabled: !_saving,
                        onChanged: (_) => setState(() {}),
                        minLines: 5,
                        maxLines: 8,
                        decoration: _decoration(
                          hint: 'Write your announcement...',
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Attachments',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFF1A1C1E),
                        ),
                      ),
                      const SizedBox(height: 8),
                      InkWell(
                        onTap: _saving ? null : _pickFiles,
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: const Color(0xFFE0BFBD),
                              width: 1.4,
                            ),
                          ),
                          child: _isPicking
                              ? const SizedBox(
                                  height: 42,
                                  child: Center(
                                    child: SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Color(0xFF7D0418),
                                      ),
                                    ),
                                  ),
                                )
                              : const Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.upload_file_rounded,
                                      size: 18,
                                      color: Color(0xFF7D0418),
                                    ),
                                    SizedBox(height: 4),
                                    Text(
                                      'Add Attachment',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF7D0418),
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'PDF, images, and documents up to 50MB.',
                        style: TextStyle(
                          fontSize: 11,
                          color: Color(0xFF838786),
                        ),
                      ),
                      if (_materials.isNotEmpty || _pending.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        for (var i = 0; i < _materials.length; i++)
                          _fileTile(
                            name: _materials[i].fileName.isEmpty
                                ? 'File ${i + 1}'
                                : _materials[i].fileName,
                            subtitle: _sizeLabel(_materials[i].byteSize),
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
                    ],
                  ),
                ),
              ),
              Container(
                padding: EdgeInsets.fromLTRB(
                  20,
                  14,
                  20,
                  MediaQuery.of(context).padding.bottom + 14,
                ),
                decoration: const BoxDecoration(
                  border: Border(
                    top: BorderSide(color: Color(0xFFE9E8EB)),
                  ),
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: canPost ? _submit : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF7D0418),
                      disabledBackgroundColor: const Color(0xFFBFA0A5),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 15),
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
                            widget.isEditing
                                ? 'Save Changes'
                                : 'Post Announcement',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                          ),
                  ),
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
    VoidCallback? onRemove,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F3F6),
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

  InputDecoration _decoration({required String hint}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: Color(0xFF9AA0A6), fontSize: 14),
      filled: true,
      fillColor: const Color(0xFFF4F3F6),
      enabledBorder: _idleBorder,
      focusedBorder: _focusBorder,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    );
  }
}

String _sizeLabel(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
