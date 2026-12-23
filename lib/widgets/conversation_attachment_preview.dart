import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/chat_media_preview.dart';
import 'nexus_ui/nexus_ui.dart';
import '../l10n/l10n.dart';
import '../utils/text_direction.dart';

Future<bool> confirmConversationAttachment(
  BuildContext context, {
  required String name,
  required String mimeType,
  required int size,
  File? source,
  Uint8List? bytes,
}) async {
  final palette = NexusScope.of(context);
  final image = mimeType.startsWith('image/');
  final video = mimeType.startsWith('video/');
  final thumbnail = video && source != null
      ? localChatVideoThumbnail(source.path)
      : null;
  ImageProvider? imageProvider;
  if (image && source != null) {
    imageProvider = FileImage(source);
  } else if (image && bytes != null) {
    imageProvider = MemoryImage(bytes);
  }

  var closing = false;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) {
      void close(bool send) {
        if (closing || ModalRoute.of(context)?.isCurrent != true) return;
        closing = true;
        Navigator.of(context).pop(send);
      }

      return AlertDialog(
        backgroundColor: palette.ground,
        scrollable: true,
        title: Text(context.l10n.sendAttachment),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (imageProvider != null || thumbnail != null)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * .38,
                  maxWidth: 420,
                ),
                child: imageProvider != null
                    ? Image(
                        image: ResizeImage(
                          imageProvider,
                          width: 800,
                          height: 800,
                          policy: ResizeImagePolicy.fit,
                        ),
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const Icon(
                          Icons.image_not_supported_outlined,
                          size: 48,
                        ),
                      )
                    : FutureBuilder<Uint8List?>(
                        future: thumbnail,
                        builder: (context, snapshot) {
                          final frame = snapshot.data;
                          return frame == null
                              ? const Icon(Icons.videocam_outlined, size: 48)
                              : Image.memory(frame, fit: BoxFit.contain);
                        },
                      ),
              )
            else
              Icon(
                video
                    ? Icons.videocam_outlined
                    : Icons.insert_drive_file_outlined,
                size: 48,
              ),
            const SizedBox(height: 12),
            ContentText(name, style: NexusText.strong(palette)),
            const SizedBox(height: 4),
            Text(
              '${mimeType == 'application/octet-stream' ? context.l10n.file : mimeType} · ${sizeForDisplay(context, _sizeLabel(size))}',
              style: NexusText.small(palette),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => close(false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(onPressed: () => close(true), child: Text(context.l10n.send)),
        ],
      );
    },
  );
  return confirmed == true;
}

String _sizeLabel(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
