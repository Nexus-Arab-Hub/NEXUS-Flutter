import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/workspace_model.dart';
import 'nexus_ui/nexus_ui.dart';
import 'workspace_cover_image.dart';
import '../l10n/l10n.dart';
import '../core/theme/app_typography.dart';

class EditWorkspaceResult {
  final String name;
  final String description;
  final XFile? coverFile;

  const EditWorkspaceResult({
    required this.name,
    required this.description,
    this.coverFile,
  });
}

class EditWorkspaceSheet extends StatefulWidget {
  final WorkspaceModel workspace;

  const EditWorkspaceSheet({
    super.key,
    required this.workspace,
  });

  @override
  State<EditWorkspaceSheet> createState() => _EditWorkspaceSheetState();
}

class _EditWorkspaceSheetState extends State<EditWorkspaceSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _descriptionController;
  final ImagePicker _picker = ImagePicker();

  XFile? _coverFile;
  bool _isPicking = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.workspace.title);
    _descriptionController =
        TextEditingController(text: widget.workspace.description);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _pickCover() async {
    if (_isPicking) return;

    setState(() => _isPicking = true);

    try {
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
      );
      if (picked == null || !mounted) return;
      setState(() => _coverFile = picked);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.couldNotOpenTheCoverImage)),
        );
      }
    } finally {
      if (mounted) setState(() => _isPicking = false);
    }
  }

  void _submit() {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;

    Navigator.pop(
      context,
      EditWorkspaceResult(
        name: name,
        description: _descriptionController.text.trim(),
        coverFile: _coverFile,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final nameEmpty = _nameController.text.trim().isEmpty;

    return NexusSheetFrame(
      child: Builder(builder: (context) {
        final p = NexusScope.of(context);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    context.l10n.editWorkspace,
                    style: AppTypography.asSerif(TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.44,
                      color: p.ink,
                    )),
                  ),
                ),
                NexusCloseButton(onPressed: () => Navigator.pop(context)),
              ],
            ),
            const SizedBox(height: 18),
            NexusFieldLabel(context.l10n.workspaceName),
            const SizedBox(height: 8),
            NexusTextArea(
              controller: _nameController,
              hintText: context.l10n.workspaceName,
              minLines: 1,
              maxLines: 1,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),
            NexusFieldLabel(context.l10n.description),
            const SizedBox(height: 8),
            NexusTextArea(
              controller: _descriptionController,
              hintText: context.l10n.whatIsThisWorkspaceFor,
              minLines: 3,
              maxLines: 6,
            ),
            const SizedBox(height: 16),
            NexusFieldLabel(context.l10n.coverImage),
            const SizedBox(height: 8),
            PressScale(
              pressedScale: .98,
              child: GestureDetector(
                onTap: _pickCover,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: SizedBox(
                    height: 112,
                    width: double.infinity,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _coverPreview(),
                        Center(
                          child: _isPicking
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: .8),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.image_outlined,
                                          size: 14, color: Color(0xFF1B1D22)),
                                      SizedBox(width: 6),
                                      Text(
                                        context.l10n.tapToChangeTheCover,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF1B1D22),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: NexusButton(
                    label: context.l10n.cancel,
                    tone: NexusButtonTone.soft,
                    onPressed: () => Navigator.pop(context),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: NexusButton(
                    label: context.l10n.saveChanges,
                    leadingIcon: Icons.check_rounded,
                    onPressed: nameEmpty ? null : _submit,
                  ),
                ),
              ],
            ),
          ],
        );
      }),
    );
  }

  Widget _coverPreview() {
    final accent = nexusAccentFor(widget.workspace.id);
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(accent, Colors.white, .12)!, accent],
        ),
      ),
    );
    final file = _coverFile;
    if (file != null) {
      return Image.file(
        File(file.path),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      );
    }
    return WorkspaceCoverImage(workspace: widget.workspace, fallback: fallback);
  }
}
