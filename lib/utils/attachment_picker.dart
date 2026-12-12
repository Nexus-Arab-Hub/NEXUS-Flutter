import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

import '../l10n/l10n.dart';
import '../widgets/nexus_ui/nexus_ui.dart';

/// Uses the phone's own photo picker (the gallery) for image_picker on
/// Android. Off by default in the plugin, which then opens the system
/// Files screen (Recent, Drive, Downloads…) even for "Gallery".
/// Call once at start-up.
void useSystemPhotoPicker() {
  final impl = ImagePickerPlatform.instance;
  if (impl is ImagePickerAndroid) impl.useAndroidPhotoPicker = true;
}

enum _Source { gallery, files }

/// The most photos / files taken from one pick.
const int maxPickedAtOnce = 30;

/// Asks "Gallery or Files" (as the chat's attach sheet does) and returns
/// the chosen files with their bytes, the same shape as
/// `FilePicker.platform.pickFiles(withData: true)`, so callers keep their
/// handling. Null when nothing was chosen.
///
/// Gallery opens the photo picker (photos and videos, no Drive); Files
/// opens the system file browser for documents.
Future<FilePickerResult?> pickFilesOrMedia(
  BuildContext context, {
  bool allowMultiple = true,
  @visibleForTesting ImagePicker? imagePicker,
  @visibleForTesting
  Future<FilePickerResult?> Function()? pickFilesOverride,
}) async {
  final l10n = context.l10n;
  final source = await showNexusActionSheet<_Source>(
    context,
    title: l10n.attachTitle,
    actions: [
      NexusSheetAction(
        value: _Source.gallery,
        icon: Icons.photo_library_outlined,
        label: l10n.attachGallery,
        caption: l10n.attachGalleryCaption,
        tone: NexusTone.blue,
      ),
      NexusSheetAction(
        value: _Source.files,
        icon: Icons.description_outlined,
        label: l10n.attachDocument,
        caption: l10n.attachDocumentCaption,
        tone: NexusTone.amber,
      ),
    ],
  );
  if (source == null) return null;

  if (source == _Source.files) {
    final result = pickFilesOverride != null
        ? await pickFilesOverride()
        : await FilePicker.platform.pickFiles(
            allowMultiple: allowMultiple,
            withData: true,
          );
    if (result == null || result.files.length <= maxPickedAtOnce) {
      return result;
    }
    return FilePickerResult(result.files.take(maxPickedAtOnce).toList());
  }

  final picker = imagePicker ?? ImagePicker();
  final List<XFile> picked;
  try {
    if (allowMultiple) {
      picked = await picker.pickMultipleMedia(limit: maxPickedAtOnce);
    } else {
      final one = await picker.pickMedia();
      picked = one == null ? const [] : [one];
    }
  } catch (e) {
    debugPrint('ATTACH: gallery failed: ${e.runtimeType}');
    return null;
  }
  if (picked.isEmpty) return null;

  final files = <PlatformFile>[];
  // The photo picker honours the limit; older pickers may not.
  for (final x in picked.take(maxPickedAtOnce)) {
    final bytes = await x.readAsBytes();
    files.add(PlatformFile(
      // Just the file name, whatever separator the platform's path uses.
      name: x.name.split(RegExp(r'[/\\]')).last,
      size: bytes.length,
      bytes: bytes,
      path: kIsWeb ? null : x.path,
    ));
  }
  return FilePickerResult(files);
}
