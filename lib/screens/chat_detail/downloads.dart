part of '../chat_detail_screen.dart';

/// Fetching attachments to the phone and opening them.
extension _Downloads on _ChatDetailScreenState {
  Future<_DownloadedAttachmentFile> _downloadAttachmentFile(
    ChatMessage message,
  ) {
    final key = message.attachment?.assetId.trim() ?? '';
    if (key.isEmpty) return _fetchAttachmentFile(message);
    final running = _downloads[key];
    if (running != null) return running;
    final future = _fetchAttachmentFile(message);
    _downloads[key] = future;
    future.whenComplete(() => _downloads.remove(key)).ignore();
    return future;
  }

  Future<_DownloadedAttachmentFile> _fetchAttachmentFile(
    ChatMessage message,
  ) async {
    final attachment = message.attachment;

    if (attachment == null) {
      throw ChatServiceException(currentL10n().couldNotDownloadTheFile);
    }

    final assetId = attachment.assetId.trim();

    if (assetId.isEmpty || assetId.startsWith('local_file:')) {
      throw ChatServiceException(currentL10n().couldNotDownloadTheFile);
    }

    final downloadSeqId = message.seqId;

    if (downloadSeqId == null) {
      throw ChatServiceException(currentL10n().couldNotDownloadTheFile);
    }

    await _cacheAttachmentMetadata(attachment);

    try {
      await _service.assetCacheDao.markDownloading(assetId);
    } catch (_) {}

    final info = await _service.downloadConversationAsset(
      conversationId: message.conversationId,
      assetId: assetId,
      seqId: downloadSeqId,
    );

    final fileName = info.fileName.trim().isNotEmpty
        ? info.fileName.trim()
        : attachment.fileName.trim().isNotEmpty
        ? attachment.fileName.trim()
        : assetId;

    final mimeType = info.fileType.trim().isNotEmpty
        ? info.fileType.trim()
        : attachment.mimeType.trim();

    // Videos and large files stream straight to disk (no full copy in
    // memory, size-aware timeout). Their bytes are not needed here: only
    // images (inline preview) and audio (duration) use them.
    if (ChatService.sendsFromFile(
      mimeType: mimeType,
      sizeBytes: info.sizeBytes > 0 ? info.sizeBytes : attachment.sizeBytes,
    )) {
      final localPath = await _downloadAssetFileToCache(
        assetId: assetId,
        fileName: fileName,
        mimeType: mimeType,
        url: info.url,
        expectedBytes: info.sizeBytes > 0
            ? info.sizeBytes
            : attachment.sizeBytes,
      );
      return _DownloadedAttachmentFile(
        info: WorkspaceAssetDownload(
          assetId: assetId,
          url: info.url,
          fileName: fileName,
          fileType: mimeType,
          sizeBytes: await File(localPath).length(),
        ),
        bytes: Uint8List(0),
        localPath: localPath,
      );
    }

    final bytes = await _service.fetchPresignedBytes(info.url);

    if (bytes.isEmpty) {
      throw ChatServiceException(currentL10n().couldNotDownloadTheFile);
    }

    final sizeBytes = info.sizeBytes > 0 ? info.sizeBytes : bytes.length;

    final localPath = await _writeAssetBytesToCache(
      assetId: assetId,
      fileName: fileName,
      mimeType: mimeType,
      sizeBytes: sizeBytes,
      bytes: bytes,
    );

    // Lazy duration policy (see parseM4aDuration's doc comment in
    // chat_models.dart): the backend contract carries no audio duration
    // field, so a voice attachment whose duration is still unknown gets
    // it computed here, the first moment its bytes are actually local —
    // this is what turns a permanent 0:00 on another user's voice note
    // into a real duration once it has been opened/downloaded at least
    // once, and persists it so future reloads show it immediately.
    if (attachment.duration == null &&
        (message.kind == ChatMessageKind.voice ||
            _metadataLooksAudio(mimeType, fileName))) {
      Duration? computedDuration;

      try {
        computedDuration = parseM4aDuration(bytes);
      } catch (e) {
        debugPrint('CHAT_DIAG: local duration parse failed: $e');
      }

      if (computedDuration != null) {
        try {
          await _service.messagesDao.updateMessageDuration(
            message.localId,
            computedDuration.inMilliseconds,
          );
        } catch (e) {
          debugPrint('CHAT_DIAG: persisting computed duration failed: $e');
        }

        if (mounted) {
          final index = _messages.indexWhere(
            (item) => item.localId == message.localId,
          );

          if (index != -1) {
            final current = _messages[index];
            final currentAttachment = current.attachment;

            if (currentAttachment != null) {
              setState(() {
                final updatedMessages = List<ChatMessage>.from(_messages);
                updatedMessages[index] = current.copyWith(
                  attachment: currentAttachment.copyWith(
                    duration: computedDuration,
                  ),
                );
                _messages = _prepareMessages(updatedMessages);
              });
            }
          }
        }
      }
    }

    return _DownloadedAttachmentFile(
      info: WorkspaceAssetDownload(
        assetId: assetId,
        url: info.url,
        fileName: fileName,
        fileType: mimeType,
        sizeBytes: sizeBytes,
      ),
      bytes: bytes,
      localPath: localPath,
    );
  }

  Future<String> _writeAssetBytesToCache({
    required String assetId,
    required String fileName,
    required String mimeType,
    required int sizeBytes,
    required List<int> bytes,
  }) async {
    final dir = await getApplicationDocumentsDirectory();
    final assetDir = Directory('${dir.path}/chat_assets');

    if (!await assetDir.exists()) {
      await assetDir.create(recursive: true);
    }

    final safeName = _safeStoredFileName(
      assetId: assetId,
      fileName: fileName,
      mimeType: mimeType,
    );

    final file = File('${assetDir.path}/$safeName');
    await file.writeAsBytes(bytes, flush: true);

    await _service.assetCacheDao.upsertAssetMetadata(
      AssetCacheRow(
        assetId: assetId,
        fileName: fileName.trim().isEmpty ? null : fileName.trim(),
        mimeType: mimeType.trim().isEmpty ? null : mimeType.trim(),
        sizeBytes: sizeBytes > 0 ? sizeBytes : bytes.length,
        fetchedAt: DateTime.now().toUtc().toIso8601String(),
      ),
    );

    await _service.assetCacheDao.markDownloaded(assetId, file.path);

    return file.path;
  }

  /// Streams a presigned download into the chat_assets cache and records it.
  Future<String> _downloadAssetFileToCache({
    required String assetId,
    required String fileName,
    required String mimeType,
    required String url,
    required int expectedBytes,
  }) async {
    final dir = await getApplicationDocumentsDirectory();
    final assetDir = Directory('${dir.path}/chat_assets');
    if (!await assetDir.exists()) {
      await assetDir.create(recursive: true);
    }
    final file = File(
      '${assetDir.path}/${_safeStoredFileName(assetId: assetId, fileName: fileName, mimeType: mimeType)}',
    );
    final int written;
    try {
      written = await _service.downloadPresignedToFile(
        url: url,
        target: file,
        expectedBytes: expectedBytes,
        onProgress: (received, total) {
          if (mounted) _downloadProgress.update(assetId, received, total);
        },
      );
    } on WorkspaceServiceException catch (e) {
      throw ChatServiceException(e.message);
    } finally {
      if (mounted) _downloadProgress.finish(assetId);
    }
    return _registerCachedAssetFile(
      assetId: assetId,
      fileName: fileName,
      mimeType: mimeType,
      sizeBytes: expectedBytes > 0 ? expectedBytes : written,
      path: file.path,
    );
  }

  /// Records an already-written local file (the sender's own copy of a
  /// streamed upload) as the cached file of [assetId], instead of writing a
  /// second copy of a possibly large file.
  Future<String> _registerCachedAssetFile({
    required String assetId,
    required String fileName,
    required String mimeType,
    required int sizeBytes,
    required String path,
  }) async {
    await _service.assetCacheDao.upsertAssetMetadata(
      AssetCacheRow(
        assetId: assetId,
        fileName: fileName.trim().isEmpty ? null : fileName.trim(),
        mimeType: mimeType.trim().isEmpty ? null : mimeType.trim(),
        sizeBytes: sizeBytes,
        fetchedAt: DateTime.now().toUtc().toIso8601String(),
      ),
    );
    await _service.assetCacheDao.markDownloaded(assetId, path);
    return path;
  }

  String _safeStoredFileName({
    required String assetId,
    required String fileName,
    required String mimeType,
  }) {
    final cleanAssetId = assetId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');

    var cleanName = fileName.trim();
    if (cleanName.isEmpty || cleanName == assetId) {
      cleanName = cleanAssetId;
    }

    cleanName = cleanName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');

    final hasExtension =
        cleanName.contains('.') && !cleanName.trim().endsWith('.');

    if (!hasExtension) {
      final ext = _extensionForMime(mimeType);
      if (ext.isNotEmpty) {
        cleanName = '$cleanName.$ext';
      }
    }

    if (cleanName.startsWith(cleanAssetId)) {
      return cleanName;
    }

    return '${cleanAssetId}_$cleanName';
  }

  String _extensionForMime(String mimeType) {
    final mime = mimeType.toLowerCase().trim();

    switch (mime) {
      case 'image/jpeg':
        return 'jpg';
      case 'image/png':
        return 'png';
      case 'image/gif':
        return 'gif';
      case 'image/webp':
        return 'webp';
      case 'application/pdf':
        return 'pdf';
      case 'audio/mp4':
      case 'audio/m4a':
      case 'audio/x-m4a':
        return 'm4a';
      case 'audio/mpeg':
        return 'mp3';
      case 'audio/wav':
      case 'audio/x-wav':
        return 'wav';
      case 'audio/ogg':
        return 'ogg';
      case 'audio/opus':
        return 'opus';
      case 'audio/aac':
        return 'aac';
      case 'audio/flac':
        return 'flac';
      default:
        return '';
    }
  }

  /// Finds a local copy of a photo or video: the file it was sent from, the
  /// asset cache, or the existing conversation download flow (no new API
  /// calls). Returns null when it cannot be had.
  Future<File?> _resolveMediaFile(ChatMessage message) async {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return null;
    }
    final attachment = message.attachment;
    if (attachment == null) return null;
    final assetId = attachment.assetId.trim();

    Future<File?> usable(String? path) async {
      if (path == null || path.trim().isEmpty) return null;
      final f = File(path.trim());
      return await f.exists() && await f.length() > 0 ? f : null;
    }

    try {
      if (assetId.startsWith('local_file:')) {
        return await usable(assetId.replaceFirst('local_file:', ''));
      }
      if (assetId.isEmpty) return null;

      final cached = await _service.assetCacheDao.getAssetCache(assetId);
      final cachedFile = await usable(cached?.localPath);
      if (cachedFile != null) return cachedFile;

      final downloaded = await _downloadAttachmentFile(message);
      if (_attachmentLooksImage(attachment) && mounted) {
        await _rememberImageDimensions(assetId, downloaded.bytes);
        if (mounted) {
          setState(() => _keepInlineImage(assetId, downloaded.bytes));
        }
      } else if (hasVideoMessageAttachment(message)) {
        unawaited(
          _decodeLocalPreview(message, downloaded.localPath, isVideo: true),
        );
      }
      return await usable(downloaded.localPath);
    } catch (_) {
      try {
        if (assetId.isNotEmpty && !assetId.startsWith('local_file:')) {
          await _service.assetCacheDao.markFailed(assetId);
        }
      } catch (_) {}
      return null;
    }
  }

  /// Opens photos and videos inside the chat, WhatsApp style: swipe through
  /// every photo and video of this conversation, zoom, save to the phone.
  Future<void> _openMediaViewer(ChatMessage message) async {
    if (!isViewableChatMedia(message)) return;
    final items = [
      for (final m in _messages)
        if (isViewableChatMedia(m)) m,
    ];
    await openChatMediaViewer(
      context,
      items: items,
      initial: message,
      isGroup: _chat.isGroup,
      downloadProgress: _downloadProgress,
      resolveFile: _resolveMediaFile,
      previewBytes: _inlineImageFor,
      actions: ChatMediaActions(
        onEdit: (m, file) => unawaited(_editAndSendPhoto(m, file)),
        onForward: (m) => unawaited(_forwardMessages([m])),
        onDelete: _confirmMediaDeletion,
      ),
    );
  }

  /// WhatsApp's "Info": who received and read one of your messages, from
  /// the receipts the chat already stores (no new server calls).
  Future<void> _openMessageInfo(ChatMessage message) async {
    final seqId = message.seqId;
    if (!message.isMe || seqId == null || message.isDeleted) return;
    _messageFocusNode.unfocus();
    final conversationId = _chat.id;
    final others = [
      for (final m in _chat.members)
        if (m.userId.trim().isNotEmpty && m.userId != _currentUserId) m,
    ];
    final assetId = message.attachment?.assetId.trim() ?? '';
    final themeColors = chatBubbleThemeColors(ChatThemeStore.selected.value);
    final voice = !message.isDeleted &&
        (message.kind == ChatMessageKind.voice ||
            (message.attachment?.isVoice ?? false));
    await Navigator.of(context).push(
      ChatRoute(
        builder: (_) => MessageInfoScreen(
          message: message,
          isGroup: _chat.isGroup,
          members: others,
          photos: Map.of(_senderPhotos),
          readReceiptsEnabled: PrivacySettingsStore.readReceiptsEnabled,
          loadReceipts: () =>
              _service.getMessageReceipts(conversationId, seqId),
          changes: _service.frames
              .where((f) {
                final type = '${f['type'] ?? ''}'.toUpperCase();
                return (type == 'MESSAGE_READ' ||
                        type == 'MESSAGE_DELIVERED' ||
                        type == 'CONVERSATION_SYNCED') &&
                    '${f['conversation_id'] ?? f['conversationId'] ?? ''}' ==
                        conversationId;
              })
              .map((_) {}),
          previewPlays: voice,
          preview: ValueListenableBuilder(
            valueListenable: _voiceState,
            builder: (context, playing, _) => ConversationMessageBubble(
            message: message,
            isHighlighted: false,
            searchQuery: '',
            onRetry: () {},
            readReceiptsEnabled: PrivacySettingsStore.readReceiptsEnabled,
            isGroup: _chat.isGroup,
            inlineImageBytes: _inlineImageFor(message),
            inlineImageFailed: _inlineImageFailedAt.containsKey(assetId),
            inlineImageWaitsForTap: _inlineImageOnTap.contains(assetId),
            themeColors: themeColors,
            voiceWaveform: _cachedVoiceWaveform(message),
            videoThumbnail: _videoThumbnails[message.localId],
            currentUserId: _currentUserId,
            // Plays as in the chat; a long press opens nothing here.
            onSelect: () {},
            onPlayVoice: voice ? _toggleVoicePlayback : null,
            isPlayingVoice: playing.$1 == message.localId && playing.$2,
            isVoicePaused: playing.$1 == message.localId && !playing.$2,
            voicePositionNotifier: playing.$1 == message.localId
                ? _voicePositionNotifier
                : null,
            onSeekVoice: playing.$1 == message.localId ? _seekVoice : null,
            voiceSpeed: playing.$3,
            onVoiceSpeed: playing.$1 == message.localId
                ? _cycleVoiceSpeed
                : null,
          ),
          ),
        ),
      ),
    );
  }

  /// The viewer's pen: edit a copy of the photo, then send it here as a new
  /// photo (the original message stays as it was).
  Future<void> _editAndSendPhoto(ChatMessage message, File file) async {
    final edited = await openChatImageEditor(context, file);
    if (edited == null || !mounted) return;
    final changed = edited.path != file.path;
    final original = message.attachment?.fileName.trim() ?? '';
    final base = original.contains('.')
        ? original.substring(0, original.lastIndexOf('.'))
        : (original.isEmpty ? 'photo' : original);
    final mimeType = changed
        ? 'image/jpeg'
        : (message.attachment?.mimeType.trim().isNotEmpty ?? false)
        ? message.attachment!.mimeType.trim()
        : 'image/jpeg';
    final fileName = changed
        ? '$base.jpg'
        : (original.isEmpty ? 'photo.jpg' : original);
    try {
      final size = await edited.length();
      List<int>? bytes;
      if (!ChatService.sendsFromFile(mimeType: mimeType, sizeBytes: size)) {
        bytes = await edited.readAsBytes();
      }
      if (!mounted) return;
      await _sendAssetMessage(
        bytes: bytes,
        sourceFile: bytes == null ? edited : null,
        fileName: fileName,
        mimeType: mimeType,
        kind: ChatMessageKind.attachment,
        localPreviewPath: edited.path,
        reply: null,
      );
    } catch (_) {
      if (mounted) _showSnackBar(context.l10n.couldNotReadFile);
    }
  }

  /// The viewer's bin: same choices as a long-press delete in the chat.
  void _confirmMediaDeletion(
    BuildContext viewerContext,
    ChatMessage message,
    VoidCallback close,
  ) {
    if (message.canDeleteUnsentMessage) {
      close();
      unawaited(_deleteUnsentMessage(message));
      return;
    }
    if (message.seqId == null) {
      _showSnackBar(context.l10n.messageStillSending);
      return;
    }
    showConversationDeleteChoice(
      viewerContext,
      onDeleteForMe: () {
        close();
        unawaited(_deleteMessageForMe(message));
      },
      onDeleteForEveryone: _canDeleteForEveryone(message)
          ? () {
              close();
              unawaited(_deleteMessage(message));
            }
          : null,
    );
  }

  Future<void> _playVideo(ChatMessage message) => _openMediaViewer(message);

  Future<void> _openFile(String path) async {
    final problem = await openFileOrExplain(path);
    if (problem != null) _showSnackBar(problem);
  }

  Future<void> _downloadAttachment(ChatMessage message) async {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return;
    }

    final attachment = message.attachment;
    if (attachment == null) return;

    // A photo waiting for a tap (Media auto-download) downloads in place,
    // as on WhatsApp; the next tap opens it.
    final waitingId = attachment.assetId.trim();
    if (_inlineImageOnTap.contains(waitingId)) {
      setState(() => _inlineImageOnTap.remove(waitingId));
      await _preloadInlineImages([message], allowDownload: true);
      return;
    }

    if (isViewableChatMedia(message)) {
      await _openMediaViewer(message);
      return;
    }

    final assetId = attachment.assetId.trim();

    if (assetId.startsWith('local_file:')) {
      final path = assetId.replaceFirst('local_file:', '');
      if (path.trim().isNotEmpty) {
        await _openFile(path);
      }
      return;
    }

    if (assetId.isEmpty) return;

    try {
      final cachedAsset = await _service.assetCacheDao.getAssetCache(assetId);

      if (cachedAsset != null &&
          cachedAsset.localPath != null &&
          cachedAsset.downloadState == 'DOWNLOADED') {
        final localFile = File(cachedAsset.localPath!);

        if (await localFile.exists() && await localFile.length() > 0) {
          if (_attachmentLooksImage(attachment) &&
              !_inlineImageBytes.containsKey(assetId)) {
            final bytes = await localFile.readAsBytes();
            if (mounted) {
              await _rememberImageDimensions(assetId, bytes);
              if (!mounted) return;
              setState(() => _keepInlineImage(assetId, bytes));
            }
          }

          await _openFile(localFile.path);
          return;
        }
      }

      final downloaded = await _downloadAttachmentFile(message);

      if (_attachmentLooksImage(attachment) && mounted) {
        await _rememberImageDimensions(assetId, downloaded.bytes);
        if (!mounted) return;
        setState(() => _keepInlineImage(assetId, downloaded.bytes));
      }

      await _openFile(downloaded.localPath);
    } catch (e) {
      try {
        await _service.assetCacheDao.markFailed(assetId);
      } catch (_) {}

      _showSnackBar(
        userMessageFor(e, fallback: currentL10n().couldNotOpenTheFile),
      );
    }
  }
}
