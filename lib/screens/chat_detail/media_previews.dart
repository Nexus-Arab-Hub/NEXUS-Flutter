part of '../chat_detail_screen.dart';

/// Photos, video covers and voice notes shown in the bubbles, and what is
/// downloaded by itself.
extension _MediaPreviews on _ChatDetailScreenState {
  Future<List<ChatMessage>> _hydrateMessageAttachments(
    List<ChatMessage> messages, {
    required bool resolveMissingMetadata,
  }) async {
    // Order is kept. With network resolution, at most 4 lookups run at once
    // (one by one made a window of photos wait for each round trip in
    // turn); without it, every step is a local read.
    if (!resolveMissingMetadata || !messages.any((m) => m.attachment != null)) {
      final saved = resolveMissingMetadata
          ? null
          : await _service.savedAttachmentDetails(messages);
      final result = <ChatMessage>[];
      for (final message in messages) {
        result.add(
          await _hydrateMessageAttachment(
            message,
            resolveMissingMetadata: resolveMissingMetadata,
            saved: saved,
          ),
        );
      }
      return result;
    }
    return mapWithConcurrency(
      messages,
      (ChatMessage message) =>
          _hydrateMessageAttachment(message, resolveMissingMetadata: true),
    );
  }

  Future<ChatMessage> _hydrateMessageAttachment(
    ChatMessage message, {
    required bool resolveMissingMetadata,
    Map<String, AssetCacheRow>? saved,
  }) async {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return message.copyWith(
        kind: ChatMessageKind.deleted,
        isDeleted: true,
        text: '',
      );
    }

    final originalAttachment = message.attachment;
    if (originalAttachment == null) return message;

    var attachment = originalAttachment;
    final assetId = attachment.assetId.trim();

    if (assetId.isEmpty || assetId.startsWith('local_file:')) {
      return message.copyWith(
        kind: _resolvedKindForAttachment(message, attachment),
        attachment: attachment,
      );
    }

    final textFallback = (message.text ?? '').trim();
    if ((attachment.fileName.trim().isEmpty ||
            attachment.fileName.trim() == assetId) &&
        textFallback.isNotEmpty &&
        looksLikeFileName(textFallback)) {
      attachment = attachment.copyWith(fileName: textFallback);
    }

    AssetCacheRow? cached;
    try {
      cached = saved == null
          ? await _service.assetCacheDao.getAssetCache(assetId)
          : saved[assetId];
      if (cached != null) {
        attachment = _mergeCachedAssetMetadata(attachment, cached);
      }
    } catch (e) {
      debugPrint('CHAT_DIAG: attachment cache read failed: $e');
    }

    final stillMissingMetadata =
        attachment.mimeType.trim().isEmpty ||
        attachment.fileName.trim().isEmpty ||
        attachment.fileName.trim() == assetId ||
        attachment.sizeBytes <= 0;

    final metadataSeqId = message.seqId;

    if (stillMissingMetadata &&
        resolveMissingMetadata &&
        metadataSeqId != null) {
      try {
        final info = await _service.downloadConversationAsset(
          conversationId: message.conversationId,
          assetId: assetId,
          seqId: metadataSeqId,
        );

        final resolvedName = info.fileName.trim().isNotEmpty
            ? info.fileName.trim()
            : attachment.fileName;
        final resolvedMime = info.fileType.trim().isNotEmpty
            ? info.fileType.trim()
            : attachment.mimeType;
        final resolvedSize = info.sizeBytes > 0
            ? info.sizeBytes
            : attachment.sizeBytes;

        attachment = attachment.copyWith(
          fileName: resolvedName,
          mimeType: resolvedMime,
          sizeBytes: resolvedSize,
          pixelWidth: info.pixelWidth,
          pixelHeight: info.pixelHeight,
        );
        // Its length, for a video: kept, as the server is asked once.
        final length = info.duration;
        if (length != null && attachment.duration == null) {
          attachment = attachment.copyWith(duration: length);
          await _service.messagesDao.updateMessageDuration(
            message.localId,
            length.inMilliseconds,
          );
        }

        await _cacheAttachmentMetadata(attachment);
      } catch (e) {
        debugPrint('CHAT_DIAG: attachment metadata resolve failed: $e');
      }
    }

    if (attachment.duration == null &&
        (message.kind == ChatMessageKind.voice ||
            _attachmentLooksAudio(attachment))) {
      final localPath = cached?.localPath;
      if (localPath != null && localPath.trim().isNotEmpty) {
        final file = File(localPath);
        if (await file.exists() && await file.length() > 0) {
          try {
            final bytes = await file.readAsBytes();
            final computed = parseM4aDuration(bytes);
            if (computed != null) {
              attachment = attachment.copyWith(duration: computed);
              unawaited(
                _service.messagesDao.updateMessageDuration(
                  message.localId,
                  computed.inMilliseconds,
                ),
              );
            }
          } catch (e) {
            debugPrint('CHAT_DIAG: cached voice duration parse failed: $e');
          }
        }
      }
    }

    return message.copyWith(
      kind: _resolvedKindForAttachment(message, attachment),
      attachment: attachment,
    );
  }

  ChatAttachment _mergeCachedAssetMetadata(
    ChatAttachment attachment,
    AssetCacheRow cached,
  ) {
    final cachedFileName = (cached.fileName ?? '').trim();
    final cachedMime = (cached.mimeType ?? '').trim();
    final cachedSize = cached.sizeBytes ?? 0;

    return attachment.copyWith(
      fileName: cachedFileName.isNotEmpty
          ? cachedFileName
          : attachment.fileName,
      mimeType: cachedMime.isNotEmpty ? cachedMime : attachment.mimeType,
      sizeBytes: cachedSize > 0 ? cachedSize : attachment.sizeBytes,
      pixelWidth: cached.pixelWidth,
      pixelHeight: cached.pixelHeight,
    );
  }

  ChatMessageKind _resolvedKindForAttachment(
    ChatMessage message,
    ChatAttachment attachment,
  ) {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return ChatMessageKind.deleted;
    }

    if (message.kind == ChatMessageKind.voice ||
        _attachmentLooksAudio(attachment)) {
      return ChatMessageKind.voice;
    }

    return ChatMessageKind.attachment;
  }

  Future<void> _cacheAttachmentMetadata(ChatAttachment attachment) async {
    final assetId = attachment.assetId.trim();
    if (assetId.isEmpty || assetId.startsWith('local_file:')) return;

    try {
      await _service.assetCacheDao.upsertAssetMetadata(
        AssetCacheRow(
          assetId: assetId,
          pixelWidth: attachment.pixelWidth,
          pixelHeight: attachment.pixelHeight,
          fileName: attachment.fileName.trim().isEmpty
              ? null
              : attachment.fileName,
          mimeType: attachment.mimeType.trim().isEmpty
              ? null
              : attachment.mimeType,
          sizeBytes: attachment.sizeBytes > 0 ? attachment.sizeBytes : null,
          fetchedAt: DateTime.now().toUtc().toIso8601String(),
        ),
      );
    } catch (e) {
      debugPrint('CHAT_DIAG: attachment metadata cache failed: $e');
    }
  }

  Future<void> _preloadInlineImages(
    List<ChatMessage> messages, {
    required bool allowDownload,
    bool waitForTap = false,
  }) async {
    for (final message in messages) {
      if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
        continue;
      }

      final attachment = message.attachment;
      if (attachment == null || !_attachmentLooksImage(attachment)) {
        continue;
      }

      final assetId = attachment.assetId.trim();
      if (assetId.isEmpty) continue;

      if (_inlineImageBytes.containsKey(assetId)) {
        continue;
      }
      if (!_inlineImageLoading.add(assetId)) continue; // already loading

      try {
        final cached = await _service.assetCacheDao.getAssetCache(assetId);
        // A photo not uploaded yet is read from its saved file.
        final localPath = assetId.startsWith(AttachmentOutbox.localPrefix)
            ? assetId.substring(AttachmentOutbox.localPrefix.length)
            : cached?.localPath;

        if (cached?.downloadState != 'FAILED' &&
            localPath != null &&
            localPath.trim().isNotEmpty) {
          final file = File(localPath);
          if (await file.exists() && await file.length() > 0) {
            final bytes = await file.readAsBytes();
            if (!mounted) return;
            await _rememberImageDimensions(assetId, bytes);
            if (!mounted) return;
            setState(() => _keepInlineImage(assetId, bytes));
            continue;
          }
        }

        if (waitForTap && message.seqId != null) {
          // Not on this connection (Media auto-download): the photo
          // shows its size and downloads when tapped.
          if (mounted) setState(() => _inlineImageOnTap.add(assetId));
          continue;
        }
        if (!allowDownload || message.seqId == null) {
          _inlineImageFailedAt[assetId] = DateTime.now();
          continue;
        }

        final downloaded = await _downloadAttachmentFile(message);
        if (!mounted) return;
        await _rememberImageDimensions(assetId, downloaded.bytes);
        if (!mounted) return;
        setState(() => _keepInlineImage(assetId, downloaded.bytes));
      } catch (e) {
        debugPrint('CHAT_DIAG: inline image preload failed: $e');
        if (mounted) {
          setState(() => _inlineImageFailedAt[assetId] = DateTime.now());
        }
        try {
          await _service.assetCacheDao.markFailed(assetId);
        } catch (_) {}
      } finally {
        _inlineImageLoading.remove(assetId);
      }
    }
  }

  Future<void> _rememberImageDimensions(String assetId, Uint8List bytes) async {
    final dimensions = await readImageDimensions(bytes);
    if (dimensions == null) throw const FormatException('Invalid image data');
    await _service.assetCacheDao.saveDimensions(
      assetId,
      dimensions.width,
      dimensions.height,
    );
    // A photo already on screen keeps its frame; these apply on reopen.
  }

  void _keepInlineImage(String assetId, Uint8List bytes) {
    ChatMediaMemory.put(_currentUserId, assetId, bytes);
    _inlineImageFailedAt.remove(assetId);
    _inlineImageBytes[assetId] = bytes;
    _inlineImageOrder
      ..remove(assetId)
      ..add(assetId);
    while (_inlineImageOrder.length > _ChatDetailScreenState._maxInlineImagesInMemory) {
      _inlineImageBytes.remove(_inlineImageOrder.first);
      _inlineImageOrder.remove(_inlineImageOrder.first);
    }
  }

  /// Called while a message row is built: loads its inline image if it is
  /// missing (disk cache first, then one download), or marks it as recently
  /// shown so it is not the next one dropped from memory.
  void _requestInlineImage(ChatMessage message, String assetId) {
    if (assetId.isEmpty) return;
    if (assetId.startsWith(AttachmentOutbox.localPrefix) &&
        _inlineImageBytes.containsKey(message.localId)) {
      return; // just picked here: already in memory
    }
    final warm = ChatMediaMemory.get(_currentUserId, assetId);
    if (warm != null) _keepInlineImage(assetId, warm);
    if (_inlineImageBytes.containsKey(assetId)) {
      if (_inlineImageOrder.remove(assetId)) _inlineImageOrder.add(assetId);
      return;
    }
    final attachment = message.attachment;
    if (attachment == null || !_attachmentLooksImage(attachment)) return;
    if (_inlineImageLoading.contains(assetId)) return;
    if (_inlineImageOnTap.contains(assetId)) return; // waits for a tap
    if (_autoScrolls > 0) {
      // Built while the list glides to the newest message: decided when
      // the glide ends, so rows only passed on the way aren't downloaded.
      _deferredInlineImages[message.localId] = assetId;
      return;
    }
    final failedAt = _inlineImageFailedAt[assetId];
    if (failedAt != null &&
        DateTime.now().difference(failedAt) < _ChatDetailScreenState._inlineImageRetryAfter) {
      return;
    }
    // Runs after this build: the load's first step is an await.
    final auto = _mayAutoDownload(message);
    unawaited(
      _preloadInlineImages(
        [message],
        allowDownload: auto && !_searchWindow && !_isSearchActive,
        waitForTap: !auto,
      ),
    );
  }

  void _requestLocalMediaPreview(ChatMessage message) {
    if (!supportsLocalChatMediaPreview || !_canSelectMessage(message)) return;
    final attachment = message.attachment;
    if (attachment == null || attachment.assetId.trim().isEmpty) return;
    final isVideo = hasVideoMessageAttachment(message);
    if (!isVideo &&
        message.kind != ChatMessageKind.voice &&
        !_attachmentLooksAudio(attachment)) {
      return;
    }
    if (!isVideo && _cachedVoiceWaveform(message) != null) return;
    if (!_requestedMediaPreviews.add(message.localId)) return;
    unawaited(_loadCachedMediaPreview(message, isVideo: isVideo));
  }

  Future<void> _loadCachedMediaPreview(
    ChatMessage message, {
    required bool isVideo,
  }) async {
    const localPrefix = 'local_file:';
    final assetId = message.attachment!.assetId.trim();
    final path = assetId.startsWith(localPrefix)
        ? assetId.substring(localPrefix.length)
        : (await _service.getCachedAttachmentFile(assetId))?.path;
    if (mounted && path != null) {
      await _decodeLocalPreview(message, path, isVideo: isVideo);
    }
  }

  Future<void> _decodeLocalPreview(
    ChatMessage message,
    String path, {
    required bool isVideo,
  }) async {
    if (!supportsLocalChatMediaPreview || !mounted) return;
    final id = message.localId;
    if (_cachedVoiceWaveform(message) != null ||
        _videoThumbnails.containsKey(id) ||
        !_decodingMediaPreviews.add(id)) {
      return;
    }
    try {
      if (isVideo) {
        final thumbnail = await localChatVideoThumbnail(path);
        if (mounted && thumbnail != null) {
          setState(() {
            _videoThumbnails[id] = thumbnail;
            if (_videoThumbnails.length > 24) {
              final oldest = _videoThumbnails.keys.first;
              _videoThumbnails.remove(oldest);
              _requestedMediaPreviews.remove(oldest);
            }
          });
        }
      } else {
        final account = _currentUserId;
        final waveform = await ChatMediaMemory.loadWaveform(
          account,
          message.conversationId,
          id,
          path,
        );
        if (mounted && waveform != null) setState(() {});
        final stored = encodeVoiceWaveform(waveform);
        if (stored != null) {
          await _service.messagesDao.saveVoiceWaveform(
            accountId: account,
            conversationId: message.conversationId,
            localId: id,
            waveform: stored,
          );
        }
      }
    } catch (error) {
      debugPrint(
        'CHAT: Could not save the media preview: ${error.runtimeType}',
      );
    } finally {
      _decodingMediaPreviews.remove(id);
    }
  }

  /// The Media auto-download group [message] falls in, or null when it
  /// always downloads (voice notes and stickers, as on WhatsApp).
  AutoDownloadMedia? _autoDownloadKind(ChatMessage message) {
    final attachment = message.attachment;
    if (attachment == null || message.kind == ChatMessageKind.voice) {
      return null;
    }
    if (_attachmentLooksImage(attachment)) {
      return attachment.fileName.toLowerCase().startsWith('sticker_')
          ? null
          : AutoDownloadMedia.photos;
    }
    if (hasVideoMessageAttachment(message)) return AutoDownloadMedia.videos;
    if (_attachmentLooksAudio(attachment)) return AutoDownloadMedia.audio;
    return AutoDownloadMedia.documents;
  }

  bool _mayAutoDownload(ChatMessage message) {
    final kind = _autoDownloadKind(message);
    return kind == null || MediaAutoDownload.allows(kind);
  }

  /// Called while a row is built: fetches its video or document in the
  /// background when Media auto-download allows it on this connection, so
  /// a tap opens it at once. The video shows the download ring meanwhile.
  void _requestAutoDownload(ChatMessage message) {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) return;
    if (message.seqId == null) return;
    final kind = _autoDownloadKind(message);
    if (kind != AutoDownloadMedia.videos &&
        kind != AutoDownloadMedia.documents) {
      return;
    }
    final assetId = message.attachment?.assetId.trim() ?? '';
    if (assetId.isEmpty || assetId.startsWith('local_file:')) return;
    // Rows only passed while gliding or searching aren't fetched.
    if (_autoScrolls > 0 || _searchWindow || _isSearchActive) return;
    if (!MediaAutoDownload.allows(kind!)) return;
    if (_downloads.containsKey(assetId)) return;
    if (!_autoDownloadChecked.add(assetId)) return;
    unawaited(_autoDownload(message, assetId, kind));
  }

  Future<void> _autoDownload(
    ChatMessage message,
    String assetId,
    AutoDownloadMedia kind,
  ) async {
    try {
      final cached = await _service.assetCacheDao.getAssetCache(assetId);
      // One that failed before waits for a tap instead of retrying forever.
      if (cached?.downloadState == 'FAILED') return;
      final path = cached?.localPath?.trim() ?? '';
      if (path.isNotEmpty) {
        final file = File(path);
        if (await file.exists() && await file.length() > 0) return;
      }
      if (!mounted || !MediaAutoDownload.allows(kind)) return;
      final downloaded = await _downloadAttachmentFile(message);
      if (mounted && kind == AutoDownloadMedia.videos) {
        unawaited(
          _decodeLocalPreview(message, downloaded.localPath, isVideo: true),
        );
      }
    } catch (e) {
      debugPrint('CHAT_DIAG: auto-download failed: $e');
      try {
        await _service.assetCacheDao.markFailed(assetId);
      } catch (_) {}
    }
  }

  List<double>? _cachedVoiceWaveform(ChatMessage message) =>
      decodeVoiceWaveform(message.voiceWaveform) ??
      ChatMediaMemory.waveform(
        _currentUserId,
        message.conversationId,
        message.localId,
      );

  Future<void> _preloadVoiceAttachments(
    List<ChatMessage> messages, {
    required bool allowDownload,
  }) async {
    for (final message in messages) {
      if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
        continue;
      }

      // Voice notes are fetched as they arrive (as on WhatsApp), even when
      // their length is already known from the name: play then starts at
      // once instead of after a download.
      final attachment = message.attachment;
      if (attachment == null) {
        continue;
      }

      if (message.kind != ChatMessageKind.voice &&
          !_attachmentLooksAudio(attachment)) {
        continue;
      }

      final assetId = attachment.assetId.trim();
      if (assetId.isEmpty || assetId.startsWith('local_file:')) {
        continue;
      }

      if (_preloadingVoiceAssetIds.contains(assetId)) {
        continue;
      }

      _preloadingVoiceAssetIds.add(assetId);

      try {
        final cached = await _service.assetCacheDao.getAssetCache(assetId);
        final localPath = cached?.localPath;

        if (localPath != null && localPath.trim().isNotEmpty) {
          final file = File(localPath);
          if (await file.exists() && await file.length() > 0) {
            if (attachment.duration != null) continue; // nothing to do
            final bytes = await file.readAsBytes();
            final computed = parseM4aDuration(bytes);
            if (computed != null) {
              await _service.messagesDao.updateMessageDuration(
                message.localId,
                computed.inMilliseconds,
              );
              if (mounted) {
                final index = _messages.indexWhere(
                  (item) => item.localId == message.localId,
                );
                if (index != -1) {
                  final current = _messages[index];
                  final currentAttachment = current.attachment;
                  if (currentAttachment != null &&
                      currentAttachment.duration == null) {
                    setState(() {
                      final updatedMessages = List<ChatMessage>.from(_messages);
                      updatedMessages[index] = current.copyWith(
                        attachment: currentAttachment.copyWith(
                          duration: computed,
                        ),
                      );
                      _messages = _prepareMessages(updatedMessages);
                    });
                  }
                }
              }
            }
            continue;
          }
        }

        if (!allowDownload ||
            message.seqId == null ||
            !_mayAutoDownload(message)) {
          continue;
        }

        final downloaded = await _downloadAttachmentFile(message);
        if (_requestedMediaPreviews.contains(message.localId)) {
          unawaited(
            _decodeLocalPreview(message, downloaded.localPath, isVideo: false),
          );
        }
      } catch (e) {
        debugPrint('CHAT_DIAG: voice preload failed: $e');
      } finally {
        _preloadingVoiceAssetIds.remove(assetId);
      }
    }
  }

  Uint8List? _inlineImageFor(ChatMessage message) {
    final assetId = message.attachment?.assetId.trim() ?? '';
    if (assetId.isNotEmpty) {
      return _inlineImageBytes[assetId] ??
          ChatMediaMemory.get(_currentUserId, assetId) ??
          _inlineImageBytes[message.localId];
    }
    return _inlineImageBytes[message.localId];
  }
}
