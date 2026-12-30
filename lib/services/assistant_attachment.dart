import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mime/mime.dart';

enum AssistantSource { gallery, file, mention }

class AssistantAttachment {
  const AssistantAttachment(this.name, this.mime, this.parts);
  final String name;
  final String mime;
  final List<Uint8List> parts;
  bool get video => mime.startsWith('video/');
  bool get image => mime.startsWith('image/');
  int get size => parts.fold(0, (sum, p) => sum + p.length);
  static const maxBytes = 8 * 1024 * 1024;

  Iterable<Map<String, String>> get files sync* {
    for (final bytes in parts) {
      final type = video
          ? 'image/jpeg'
          : switch (mime) {
              'application/json' ||
              'application/xml' ||
              'text/csv' => 'text/plain',
              _ => mime,
            };
      yield {'type': type, 'data': base64Encode(bytes)};
    }
  }

  static const _media = MethodChannel('nexus/chat_media');

  static Future<bool> videoSupported() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _media.invokeMethod<bool>('assistantVideoSupported') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  static Future<List<AssistantAttachment>> pick(
    AssistantSource source, {
    required bool allowVideo,
  }) async {
    final picker = ImagePicker();
    final files = switch (source) {
      AssistantSource.gallery when allowVideo => await picker.pickMultipleMedia(
        limit: 8,
        maxWidth: 1400,
        maxHeight: 1400,
        imageQuality: 85,
      ),
      AssistantSource.gallery => await picker.pickMultiImage(
        limit: 8,
        maxWidth: 1400,
        maxHeight: 1400,
        imageQuality: 85,
      ),
      AssistantSource.file =>
        (await FilePicker.platform.pickFiles(
              type: allowVideo ? FileType.any : FileType.custom,
              allowedExtensions: allowVideo
                  ? null
                  : const [
                      'jpg',
                      'jpeg',
                      'png',
                      'webp',
                      'pdf',
                      'txt',
                      'md',
                      'csv',
                      'json',
                      'xml',
                    ],
              allowMultiple: true,
              withData: false,
            ))?.xFiles ??
            <XFile>[],
      AssistantSource.mention => <XFile>[],
    };
    if (files.length > 8) throw const FormatException();
    final result = <AssistantAttachment>[];
    var remaining = maxBytes;
    for (final file in files) {
      final name = file.name.split(RegExp(r'[/\\]')).last;
      final mime = name.toLowerCase().endsWith('.md')
          ? 'text/markdown'
          : lookupMimeType(name) ?? file.mimeType ?? '';
      final List<Uint8List> parts;
      if (mime.startsWith('video/')) {
        if (!allowVideo) throw const FormatException();
        parts =
            await _media.invokeListMethod<Uint8List>('assistantFrames', {
              'path': file.path,
            }) ??
            [];
        if (parts.isEmpty) throw const FormatException();
      } else {
        if (await file.length() > remaining ||
            !const [
              'image/jpeg',
              'image/png',
              'image/webp',
              'application/pdf',
              'text/plain',
              'text/markdown',
              'text/csv',
              'application/json',
              'application/xml',
            ].contains(mime)) {
          throw const FormatException();
        }
        parts = [await file.readAsBytes()];
      }
      final attachment = AssistantAttachment(name, mime, parts);
      remaining -= attachment.size;
      if (remaining < 0 || attachment.size == 0) throw const FormatException();
      result.add(attachment);
    }
    return result;
  }
}
