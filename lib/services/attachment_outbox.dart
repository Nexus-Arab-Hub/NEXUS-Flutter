import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../utils/video_details.dart';
import '../l10n/l10n.dart';
import '../local_storage/models/asset_cache_row.dart';
import '../local_storage/models/message_row.dart';
import '../models/chat_models.dart';
import '../utils/user_messages.dart';
import 'chat_media_memory.dart';
import 'chat_service.dart';
import 'workspace_service.dart';

/// Frame type (local, never sent) announcing how an attachment is doing:
/// `local_id`, `conversation_id`, `state` (a [ChatUploadState]), and either
/// `attachment` (uploaded) or `message` (failed).
const String frameTypeAttachmentState = 'ATTACHMENT_STATE';

/// Uploads and sends the attachments saved on this device, whether or not
/// their conversation is still open.
///
/// A message is stored first, as PENDING with a `local_file:` asset. From
/// then on this owns it: closing the chat does not stop it, and one cut
/// short by the app closing continues on the next connection.
class AttachmentOutbox {
  AttachmentOutbox({
    required this._service,
    required this._isDisposed,
    required this._announce,
    required this._flushMessages,
  });

  static const String localPrefix = 'local_file:';

  /// An older unfinished attachment is not sent out of the blue: it shows
  /// as not sent, for the user to decide.
  static const Duration resumeWithin = Duration(hours: 24);

  final ChatService _service;
  final bool Function() _isDisposed;
  final void Function(Map<String, dynamic> frame) _announce;
  final void Function() _flushMessages;

  final Map<String, Future<void>> _running = {};

  /// Whether [localId] is waiting its turn, uploading or being sent.
  bool isSending(String localId) => _running.containsKey(localId);

  /// What the message row does not hold: the file's own name and type.
  /// Kept under the local asset id until the upload gives it a real one.
  Future<void> saveDetails({
    required String localAssetId,
    required String fileName,
    required String mimeType,
    required int sizeBytes,
  }) => _service.assetCacheDao.upsertAssetMetadata(
    AssetCacheRow(
      assetId: localAssetId,
      fileName: fileName,
      mimeType: mimeType,
      sizeBytes: sizeBytes,
      fetchedAt: DateTime.now().toUtc().toIso8601String(),
    ),
  );

  /// Uploads then sends the stored message [localId], once [after] is done
  /// (photos picked together arrive in order). Never throws: the result is
  /// in the database and announced. Asking twice joins the running send.
  Future<void> send(String localId, {Future<void>? after}) {
    final running = _running[localId];
    if (running != null) return running;
    return _running[localId] = _run(localId, after);
  }

  Future<void> _run(String localId, Future<void>? after) async {
    var queued = false;
    try {
      if (after != null) await after;
      queued = await _uploadAndSend(localId);
    } catch (e) {
      debugPrint('CHAT: attachment send stopped: ${e.runtimeType}');
    } finally {
      _running.remove(localId);
    }
    // The socket may have come back while this was still marked as sending,
    // which kept it out of that connection's flush.
    if (queued && !_isDisposed() && _service.isConnected) _flushMessages();
  }

  /// Tries a not-sent attachment again, once [after] is done.
  Future<void> retry(String localId, {Future<void>? after}) async {
    if (!isSending(localId)) {
      await _service.messagesDao.markMessagePending(localId);
    }
    await send(localId, after: after);
  }

  /// Continues what a closed app left unfinished.
  Future<void> resume() async {
    final me = (await _service.getCurrentUserId())?.trim() ?? '';
    if (me.isEmpty || _isDisposed()) return;
    final rows = await _service.messagesDao.getPendingLocalAttachments(
      senderId: me,
    );
    final oldest = DateTime.now().toUtc().subtract(resumeWithin);
    Future<void>? previous;
    for (final row in rows) {
      if (_isDisposed()) return;
      if (isSending(row.localId)) continue;
      final created = DateTime.tryParse(row.createdAt);
      if (created == null || created.isBefore(oldest)) {
        await _fail(row, null);
        continue;
      }
      previous = send(row.localId, after: previous);
    }
  }

  /// True when the message is ready but could not leave yet: the normal
  /// message outbox sends it.
  Future<bool> _uploadAndSend(String localId) async {
    if (_isDisposed()) return false;
    final row = await _service.messagesDao.getMessageByLocalId(localId);
    // Deleted, or already sent.
    if (row == null || row.seqId != null || row.status != 'PENDING') {
      return false;
    }
    var assetId = row.assetId?.trim() ?? '';

    if (assetId.startsWith(localPrefix)) {
      final ChatAttachment uploaded;
      try {
        uploaded = await _upload(row, assetId);
      } catch (e) {
        // Signed out meanwhile: it stays pending in that account.
        if (_isDisposed()) return false;
        await _fail(
          row,
          userMessageFor(e, fallback: currentL10n().couldNotSendTheFile),
        );
        return false;
      }
      if (_isDisposed()) return false;
      assetId = uploaded.assetId;
      await _service.messagesDao.updateMessageAssetId(localId, assetId);
      // Its details now live under the real id.
      await _service.assetCacheDao.cleanupOrphanedAsset(row.assetId!.trim());
      // Deleted by the user during the upload: nothing more to send.
      if (await _service.messagesDao.getMessageByLocalId(localId) == null) {
        return false;
      }
      _announce({
        'type': frameTypeAttachmentState,
        'local_id': localId,
        'conversation_id': row.conversationId,
        'state': ChatUploadState.uploaded,
        'attachment': uploaded,
      });
    }

    try {
      await _service.sendTextMessage(
        localId: localId,
        conversationId: row.conversationId,
        text: row.text ?? '',
        assetId: assetId,
        repliedToSeqId: row.replyToSeqId,
        durationMs: row.durationMs,
        voiceWaveform: row.voiceWaveform,
        isForwarded: row.isForwarded,
      );
      return false;
    } on ChatTransportException {
      return true;
    } catch (e) {
      if (_isDisposed()) return false;
      await _fail(
        row,
        userMessageFor(e, fallback: currentL10n().couldNotSendTheFile),
      );
      return false;
    }
  }

  Future<ChatAttachment> _upload(MessageRow row, String localAssetId) async {
    final path = localAssetId.substring(localPrefix.length);
    final file = File(path);
    if (!await file.exists()) {
      throw ChatServiceException(currentL10n().localFileNoLongerExistsCannot);
    }

    final saved = await _service.assetCacheDao.getAssetCache(localAssetId);
    final savedName = saved?.fileName?.trim() ?? '';
    final fileName = savedName.isNotEmpty
        ? savedName
        : _nameFromPath(path, row.localId);
    final savedMime = saved?.mimeType?.trim() ?? '';
    final mimeType = savedMime.isNotEmpty
        ? savedMime
        : _mimeFromName(fileName);
    var duration = row.durationMs == null
        ? null
        : Duration(milliseconds: row.durationMs!);

    final size = await file.length();
    // Videos and large files are streamed, never held in memory.
    final Uint8List? bytes =
        ChatService.sendsFromFile(mimeType: mimeType, sizeBytes: size)
        ? null
        : await file.readAsBytes();
    // Sent with the upload: the others' phones show the right frame, and a
    // video's length, before downloading it.
    int? width;
    int? height;
    if (mimeType.startsWith('video/')) {
      final video = await readVideoDetails(file);
      width = video?.width;
      height = video?.height;
      duration ??= video?.duration;
    } else if (bytes != null && mimeType.startsWith('image/')) {
      final photo = await readImageDimensions(bytes);
      width = photo?.width;
      height = photo?.height;
    }
    final uploaded = bytes == null
        ? await _service.uploadConversationAssetFile(
            conversationId: row.conversationId,
            ownerId: row.senderId,
            fileName: fileName,
            mimeType: mimeType,
            file: file,
            voiceDuration: duration,
            voiceWaveform: row.voiceWaveform,
            pixelWidth: width,
            pixelHeight: height,
          )
        : await _service.uploadConversationAsset(
            conversationId: row.conversationId,
            ownerId: row.senderId,
            fileName: fileName,
            mimeType: mimeType,
            bytes: bytes,
            voiceDuration: duration,
            voiceWaveform: row.voiceWaveform,
            pixelWidth: width,
            pixelHeight: height,
          );

    final attachment = uploaded.copyWith(
      pixelWidth: width,
      pixelHeight: height,
      fileName: fileName,
      mimeType: mimeType,
      sizeBytes: size,
      duration: duration,
      uploadState: ChatUploadState.uploaded,
      uploadProgress: 1,
    );
    if (!_isDisposed()) await _keepLocalCopy(attachment, path);
    return attachment;
  }

  /// The sent file stays the local copy of the uploaded asset. Failing to
  /// record it only costs a download later.
  Future<void> _keepLocalCopy(ChatAttachment attachment, String path) async {
    try {
      final cache = _service.assetCacheDao;
      await cache.upsertAssetMetadata(
        AssetCacheRow(
          assetId: attachment.assetId,
          pixelWidth: attachment.pixelWidth,
          pixelHeight: attachment.pixelHeight,
          fileName: attachment.fileName,
          mimeType: attachment.mimeType,
          sizeBytes: attachment.sizeBytes,
          fetchedAt: DateTime.now().toUtc().toIso8601String(),
        ),
      );
      await cache.markDownloaded(attachment.assetId, path);
    } catch (e) {
      debugPrint('CHAT: could not record the sent file: ${e.runtimeType}');
    }
  }

  Future<void> _fail(MessageRow row, String? message) async {
    await _service.messagesDao.markMessageFailed(row.localId);
    _announce({
      'type': frameTypeAttachmentState,
      'local_id': row.localId,
      'conversation_id': row.conversationId,
      'state': ChatUploadState.failed,
      'message': ?message,
    });
  }

  /// Files are stored as `<localId>_<name>`.
  static String _nameFromPath(String path, String localId) {
    final base = path.split(RegExp(r'[\\/]')).last;
    final prefix = '${localId}_';
    return base.startsWith(prefix) && base.length > prefix.length
        ? base.substring(prefix.length)
        : base;
  }

  static String _mimeFromName(String name) {
    // Voice notes: AAC in an MP4 container; "audio/m4a" is refused.
    if (name.toLowerCase().endsWith('.m4a')) return 'audio/mp4';
    return WorkspaceService.mimeFor(name, null);
  }
}
