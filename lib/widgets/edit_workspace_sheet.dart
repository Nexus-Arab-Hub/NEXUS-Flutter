import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/workspace_model.dart';

class EditWorkspaceResult {
  final String name;
  final String description;
  final String? coverPath;

  const EditWorkspaceResult({
    required this.name,
    required this.description,
    this.coverPath,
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

  String? _coverPath;
  bool _isPicking = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.workspace.title);
    _descriptionController =
        TextEditingController(text: widget.workspace.description);
    final existing = widget.workspace.imageUrl.trim();
    if (existing.isNotEmpty) {
      _coverPath = existing;
    }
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
      setState(() => _coverPath = picked.path);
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
        coverPath: _coverPath,
      ),
    );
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
    final nameEmpty = _nameController.text.trim().isEmpty;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Edit Workspace',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1A1C1E),
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: Color(0xFF1A1C1E)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Workspace Name',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF1A1C1E),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _nameController,
                onChanged: (_) => setState(() {}),
                decoration: _decoration(hint: 'Workspace name'),
              ),
              const SizedBox(height: 16),
              const Text(
                'Description',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF1A1C1E),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _descriptionController,
                minLines: 4,
                maxLines: 6,
                decoration: _decoration(hint: 'What is this workspace for?'),
              ),
              const SizedBox(height: 16),
              const Text(
                'Cover Image',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF1A1C1E),
                ),
              ),
              const SizedBox(height: 8),
              GestureDetector(
                onTap: _pickCover,
                child: Container(
                  width: double.infinity,
                  height: 92,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E2E6)),
                    color: const Color(0xFFFAFAFA),
                  ),
                  clipBehavior: Clip.antiAlias,
                  alignment: Alignment.center,
                  child: _isPicking
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Color(0xFF7D0418),
                          ),
                        )
                      : _coverPreview(),
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Tap to change the cover. The API stores a cover_image_id UUID, not a URL.',
                style: TextStyle(fontSize: 11, color: Color(0xFF838786)),
              ),
              const SizedBox(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(
                        color: Color(0xFF7D0418),
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: nameEmpty ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF7D0418),
                      disabledBackgroundColor: const Color(0xFFBFA0A5),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 14,
                      ),
                      shape: const StadiumBorder(),
                    ),
                    child: const Text(
                      'Save Changes',
                      style: TextStyle(fontWeight: FontWeight.w600),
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

  Widget _coverPreview() {
    final path = _coverPath;
    if (path == null || path.isEmpty) {
      return const Text(
        'Tap to upload cover',
        style: TextStyle(color: Color(0xFF838786), fontSize: 13),
      );
    }

    if (path.startsWith('http://') || path.startsWith('https://')) {
      return Image.network(path, fit: BoxFit.cover, width: double.infinity);
    }
    if (path.startsWith('assets/')) {
      return Image.asset(path, fit: BoxFit.cover, width: double.infinity);
    }
    return Image.file(File(path), fit: BoxFit.cover, width: double.infinity);
  }

  InputDecoration _decoration({required String hint}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: Color(0xFF9AA0A6), fontSize: 14),
      filled: true,
      fillColor: Colors.white,
      enabledBorder: _idleBorder,
      focusedBorder: _focusBorder,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    );
  }
}
