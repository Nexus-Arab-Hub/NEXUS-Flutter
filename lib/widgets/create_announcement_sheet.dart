import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../models/announcement_model.dart';
import '../services/workspace_service.dart';
import 'nexus_ui/nexus_ui.dart';
import '../l10n/l10n.dart';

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
    barrierColor: Colors.black.withValues(
      alpha: NexusScope.of(context).isDark ? .5 : .22,
    ),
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
      _showMessage(context.l10n.couldNotUploadTheFiles);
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

  @override
  Widget build(BuildContext context) {
    final canPost = _titleController.text.trim().isNotEmpty &&
        _contentController.text.trim().isNotEmpty &&
        !_saving;

    return NexusSheetFrame(
      child: Builder(builder: (context) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NexusSheetHeader(
              title: widget.isEditing
                  ? context.l10n.editAnnouncement
                  : context.l10n.createAnnouncement,
              onClose: _saving ? null : () => Navigator.pop(context),
              below: Align(
                alignment: AlignmentDirectional.centerStart,
                child: NexusToneChip(
                  label: context.l10n.adminModeratorAccessOnly,
                  tone: NexusTone.maroon,
                  icon: Icons.shield_outlined,
                ),
              ),
            ),
            const SizedBox(height: 18),
            NexusField(
              label: context.l10n.title,
              child: NexusInput(
                controller: _titleController,
                hintText: context.l10n.enterTitle,
                enabled: !_saving,
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(height: 16),
            NexusField(
              label: context.l10n.content,
              child: NexusArea(
                controller: _contentController,
                hintText: context.l10n.writeYourAnnouncement,
                enabled: !_saving,
                minLines: 4,
                maxLines: 8,
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(height: 16),
            NexusField(
              label: context.l10n.attachments,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  NexusUploadBox(
                    title: context.l10n.addAttachment,
                    caption: context.l10n.pdfImagesAndDocumentsUpTo,
                    loading: _isPicking,
                    onTap: _saving ? null : _pickFiles,
                  ),
                  for (var i = 0; i < _materials.length; i++) ...[
                    const SizedBox(height: 8),
                    NexusFileTile(
                      name: _materials[i].fileName.isEmpty
                          ? 'File ${i + 1}'
                          : _materials[i].fileName,
                      caption: _sizeLabel(_materials[i].byteSize),
                      trailing: NexusSmallIconButton(
                        icon: Icons.close_rounded,
                        tooltip: context.l10n.removeFile,
                        danger: true,
                        onPressed: _saving
                            ? null
                            : () => setState(() => _materials.removeAt(i)),
                      ),
                    ),
                  ],
                  for (var i = 0; i < _pending.length; i++) ...[
                    const SizedBox(height: 8),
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
                  ],
                ],
              ),
            ),
            const SizedBox(height: 22),
            NexusButton(
              label: widget.isEditing ? context.l10n.saveChanges : context.l10n.postAnnouncement,
              leadingIcon:
                  widget.isEditing ? Icons.check_rounded : Icons.send_rounded,
              loading: _saving,
              onPressed: canPost ? _submit : null,
            ),
          ],
        );
      }),
    );
  }
}

String _sizeLabel(int bytes) => nexusFileSize(bytes);
