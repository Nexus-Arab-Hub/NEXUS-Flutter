import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'nexus_ui/nexus_ui.dart';
import '../l10n/l10n.dart';
import '../models/workspace_model.dart';
import '../utils/user_messages.dart';
import '../core/theme/app_typography.dart';

class CreateWorkspaceResult {
  final String name;
  final String description;
  final XFile? coverFile;

  const CreateWorkspaceResult({
    required this.name,
    required this.description,
    this.coverFile,
  });
}

/// What the create sheet closes with when it created the workspace itself.
class CreatedWorkspace {
  const CreatedWorkspace(this.workspace, this.form);
  final WorkspaceModel workspace;
  final CreateWorkspaceResult form;
}

class CreateWorkspaceSheet extends StatefulWidget {
  const CreateWorkspaceSheet({super.key, this.onCreate});

  /// Creates the workspace. The sheet stays open while it runs, keeps the
  /// name, description and cover on failure and shows the reason inline;
  /// on success it closes with the created workspace and the form. It
  /// used to close first and report a failure later, with the form lost.
  final Future<WorkspaceModel> Function(CreateWorkspaceResult form)? onCreate;

  @override
  State<CreateWorkspaceSheet> createState() => _CreateWorkspaceSheetState();
}

class _CreateWorkspaceSheetState extends State<CreateWorkspaceSheet> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final ImagePicker _picker = ImagePicker();

  XFile? _coverFile;
  bool _isPicking = false;
  bool _creating = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _pickCover() async {
    if (_isPicking) return;

    setState(() {
      _isPicking = true;
    });

    try {
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
      );

      if (picked == null || !mounted) return;

      setState(() {
        _coverFile = picked;
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.couldNotOpenTheCoverImage)),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isPicking = false;
        });
      }
    }
  }

  Future<void> _submit() async {
    final name = _nameController.text.trim();
    if (name.isEmpty || _creating) {
      return;
    }

    final form = CreateWorkspaceResult(
      name: name,
      description: _descriptionController.text.trim(),
      coverFile: _coverFile,
    );
    final onCreate = widget.onCreate;
    if (onCreate == null) {
      Navigator.pop(context, form);
      return;
    }

    setState(() {
      _creating = true;
      _error = null;
    });
    try {
      final created = await onCreate(form);
      if (mounted) {
        Navigator.pop(context, CreatedWorkspace(created, form));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _error = userMessageFor(e, l10n: context.l10n);
      });
    }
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.l10n.createWorkspace,
                        style: AppTypography.asSerif(TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.44,
                          color: p.ink,
                        )),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        context.l10n.aSpaceForYourCourseClub,
                        style: NexusText.small(p),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                NexusCloseButton(onPressed: () => Navigator.pop(context)),
              ],
            ),
            const SizedBox(height: 18),
            NexusFieldLabel(context.l10n.workspaceName),
            const SizedBox(height: 8),
            NexusTextArea(
              controller: _nameController,
              hintText: context.l10n.eGAdvancedPhysics101,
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
              maxLines: 4,
            ),
            const SizedBox(height: 16),
            NexusFieldLabel(context.l10n.coverImage),
            const SizedBox(height: 8),
            PressScale(
              pressedScale: .98,
              child: GestureDetector(
                onTap: _pickCover,
                child: CustomPaint(
                  painter: _DashedRRectPainter(
                    color: p.accent.withValues(alpha: .45),
                    radius: 20,
                  ),
                  child: Container(
                    width: double.infinity,
                    height: 112,
                    decoration: BoxDecoration(
                      color: p.isDark
                          ? Colors.white.withValues(alpha: .04)
                          : Colors.white.withValues(alpha: .5),
                      borderRadius: BorderRadius.circular(NexusRadius.lg),
                    ),
                    alignment: Alignment.center,
                    child: _coverFile == null
                        ? Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _isPicking
                                  ? SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: p.primary,
                                      ),
                                    )
                                  : NexusIconTile(
                                      icon: Icons.file_upload_outlined,
                                      background: p.soft,
                                      foreground: p.softInk,
                                      size: 40,
                                      radius: 13,
                                    ),
                              const SizedBox(height: 10),
                              Text(
                                context.l10n.tapToUploadCover,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: p.accent,
                                ),
                              ),
                            ],
                          )
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(NexusRadius.lg),
                            child: Image.file(
                              File(_coverFile!.path),
                              width: double.infinity,
                              height: 112,
                              fit: BoxFit.cover,
                            ),
                          ),
                  ),
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  key: const ValueKey('create-error'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.danger,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 20),
            NexusButton(
              label: context.l10n.createWorkspace,
              leadingIcon: Icons.add_rounded,
              loading: _creating,
              onPressed: nameEmpty || _creating ? null : _submit,
            ),
          ],
        );
      }),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  final Color color;
  final double radius;

  _DashedRRectPainter({
    required this.color,
    required this.radius,
  });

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
