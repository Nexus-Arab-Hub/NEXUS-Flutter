import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'nexus_ui/nexus_ui.dart';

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

class CreateWorkspaceSheet extends StatefulWidget {
  const CreateWorkspaceSheet({super.key});

  @override
  State<CreateWorkspaceSheet> createState() => _CreateWorkspaceSheetState();
}

class _CreateWorkspaceSheetState extends State<CreateWorkspaceSheet> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final ImagePicker _picker = ImagePicker();

  XFile? _coverFile;
  bool _isPicking = false;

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
          const SnackBar(content: Text('Could not open the cover image.')),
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

  void _submit() {
    final name = _nameController.text.trim();

    if (name.isEmpty) {
      return;
    }

    Navigator.pop(
      context,
      CreateWorkspaceResult(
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Create workspace',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.44,
                          color: p.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'A space for your course, club, or study group.',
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
            const NexusFieldLabel('Workspace name'),
            const SizedBox(height: 8),
            NexusTextArea(
              controller: _nameController,
              hintText: 'e.g. Advanced Physics 101',
              minLines: 1,
              maxLines: 1,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),
            const NexusFieldLabel('Description'),
            const SizedBox(height: 8),
            NexusTextArea(
              controller: _descriptionController,
              hintText: 'What is this workspace for?',
              minLines: 3,
              maxLines: 4,
            ),
            const SizedBox(height: 16),
            const NexusFieldLabel('Cover image'),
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
                      borderRadius: BorderRadius.circular(20),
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
                                'Tap to upload cover',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: p.accent,
                                ),
                              ),
                            ],
                          )
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(18),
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
            const SizedBox(height: 20),
            NexusButton(
              label: 'Create workspace',
              leadingIcon: Icons.add_rounded,
              onPressed: nameEmpty ? null : _submit,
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
