import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/workspace_model.dart';
import '../services/workspace_service.dart';

class WorkspaceCoverImage extends StatefulWidget {
  const WorkspaceCoverImage({
    super.key,
    required this.workspace,
    required this.fallback,
  });

  final WorkspaceModel workspace;
  final Widget fallback;

  @override
  State<WorkspaceCoverImage> createState() => _WorkspaceCoverImageState();
}

class _WorkspaceCoverImageState extends State<WorkspaceCoverImage> {
  WorkspaceService? _service;
  Future<Uint8List?>? _cover;

  @override
  void initState() {
    super.initState();
    _loadCover();
  }

  @override
  void didUpdateWidget(covariant WorkspaceCoverImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.workspace.id != widget.workspace.id ||
        oldWidget.workspace.imageUrl != widget.workspace.imageUrl) {
      _loadCover();
    }
  }

  void _loadCover() {
    final workspace = widget.workspace;
    _cover = workspace.hasAssetCover
        ? _fetchCover(_service ??= WorkspaceService(), workspace)
        : null;
  }

  Future<Uint8List?> _fetchCover(
    WorkspaceService service,
    WorkspaceModel workspace,
  ) async {
    final url = await service.getWorkspaceAssetDownloadUrl(
      workspaceId: workspace.id,
      assetId: workspace.imageUrl.trim(),
    );
    return url == null || url.isEmpty ? null : service.fetchPresignedBytes(url);
  }

  @override
  void dispose() {
    _service?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget onError(BuildContext context, Object error, StackTrace? stack) =>
        widget.fallback;
    final reference = widget.workspace.imageUrl.trim();
    if (reference.isEmpty) return widget.fallback;
    if (widget.workspace.hasAssetCover) {
      return FutureBuilder<Uint8List?>(
        key: ValueKey((widget.workspace.id, reference)),
        future: _cover,
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes == null) return widget.fallback;
          return Image.memory(bytes, fit: BoxFit.cover, errorBuilder: onError);
        },
      );
    }
    if (reference.startsWith('https://') || reference.startsWith('http://')) {
      return Image.network(reference, fit: BoxFit.cover, errorBuilder: onError);
    }
    if (reference.startsWith('assets/')) {
      return Image.asset(reference, fit: BoxFit.cover, errorBuilder: onError);
    }
    return Image.file(File(reference), fit: BoxFit.cover, errorBuilder: onError);
  }
}
