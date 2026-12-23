part of '../chat_detail_screen.dart';

/// Choosing and sending photos, files and stickers.
extension _Attachments on _ChatDetailScreenState {
  /// Sticker panel → sends the chosen sticker as an image attachment named
  /// `sticker_<time>.png` through the normal upload flow (no API change).
  Future<void> _openStickers() async {
    if (_isRecording) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final item = await showStickerPicker(
      context,
      composer: _messageController,
      onSendText: _sendTextMessage,
    );
    if (item == null || !mounted) return;
    await _sendSticker(item);
  }

  Future<void> _sendSticker(StickerItem item) async {
    try {
      final bytes = await item.loadBytes();
      if (bytes.isEmpty) throw StateError('empty sticker');
      await _sendAssetMessage(
        bytes: bytes,
        reply: _replyingTo,
        fileName: newStickerFileName(),
        mimeType: 'image/png',
        kind: ChatMessageKind.attachment,
      );
    } catch (e) {
      debugPrint('STICKERS: send failed: $e');
      _showSnackBar(currentL10n().couldNotSendTheSticker);
    }
  }

  /// "Make sticker" on a photo message: opens the editor with that photo.
  Future<void> _makeStickerFrom(ChatMessage message) async {
    final bytes = _inlineImageFor(message);
    if (bytes == null || bytes.isEmpty) {
      _showSnackBar(context.l10n.openThePhotoFirstThenTry);
      return;
    }
    final result = await StickerCreatorScreen.open(
      context,
      initialImage: bytes,
    );
    if (result == null || !mounted) return;
    if (result.send) {
      await _sendSticker(result.item);
    } else {
      _showSnackBar(context.l10n.savedToMyStickers);
    }
  }

  /// "Add to favourites" on a sticker message: keeps a copy of that sticker
  /// in the picker's Favourites tab (on this device only).
  Future<void> _toggleFavouriteSticker(ChatMessage message) async {
    final assetId = message.attachment?.assetId.trim() ?? '';
    final bytes =
        (assetId.isNotEmpty ? _inlineImageBytes[assetId] : null) ??
        _inlineImageBytes[message.localId];
    if (bytes == null || bytes.isEmpty) {
      _showSnackBar(context.l10n.theStickerIsStillLoadingTry);
      return;
    }
    try {
      final added = await StickerStore.instance.toggleFavouriteBytes(bytes);
      if (!mounted) return;
      _showSnackBar(
        added
            ? context.l10n.addedToFavourites
            : context.l10n.removedFromFavourites,
      );
    } catch (e) {
      debugPrint('STICKERS: favourite failed: $e');
      _showSnackBar(context.l10n.couldNotUpdateFavourites);
    }
  }

  Future<void> _pickAndSendAttachment() async {
    if (_isRecording || _pickingAttachment) return;
    _pickingAttachment = true;

    PlatformFile? picked;
    File? source;
    List<int>? bytes;
    ChatReplyPreview? reply;
    late String mimeType;
    List<PlatformFile> many = const [];
    var caption = '';
    try {
      // Camera, Gallery or Document first (the paperclip used to open the
      // system file picker straight away, with no camera or gallery).
      final choice = await _chooseAttachmentSource();
      if (!mounted || choice == null) return;
      final pickedList = await _pickAttachment(choice);
      if (!mounted || pickedList.isEmpty) return;
      if (pickedList.length > 1) {
        many = pickedList;
        return; // sent below, after the finally
      }
      picked = pickedList.first;
      mimeType = _mimeForChatFile(picked);
      final path = kIsWeb ? null : picked.path;
      source = path == null || path.isEmpty ? null : File(path);
      final size = source == null
          ? picked.bytes?.length ?? 0
          : await source.length();
      if (!mounted) return;
      if (size <= 0) {
        _showSnackBar(context.l10n.couldNotReadFile);
        return;
      }
      FocusManager.instance.primaryFocus?.unfocus();
      final editable =
          source != null &&
          mimeType.startsWith('image/') &&
          mimeType != 'image/gif';
      if (editable) {
        // Photos get the WhatsApp-style editor (crop, rotate, draw, text);
        // its send button is the confirmation.
        final captionBox = TextEditingController();
        final File? edited;
        try {
          edited = await openChatImageEditor(
            context,
            source,
            caption: captionBox,
          );
          caption = captionBox.text.trim();
        } finally {
          captionBox.dispose();
        }
        if (!mounted || edited == null || _isRecording) return;
        if (edited.path != source.path) {
          source = edited;
          mimeType = 'image/jpeg';
          final base = picked.name.contains('.')
              ? picked.name.substring(0, picked.name.lastIndexOf('.'))
              : picked.name;
          picked = PlatformFile(
            name: '$base.jpg',
            path: edited.path,
            size: await edited.length(),
          );
          if (!mounted) return;
        }
      } else {
        final confirmed = await confirmConversationAttachment(
          context,
          name: picked.name,
          mimeType: mimeType,
          size: size,
          source: source,
          bytes: picked.bytes,
        );
        if (!mounted || !confirmed || _isRecording) return;
      }
      // Confirmed: from here on, leaving the chat must not drop it.
      reply = _replyingTo;
      final sendSize = source == null ? size : await source.length();
      if (source == null ||
          !ChatService.sendsFromFile(mimeType: mimeType, sizeBytes: sendSize)) {
        bytes = picked.bytes ?? await source!.readAsBytes();
      }
    } catch (error) {
      debugPrint('CHAT: Could not prepare attachment: ${error.runtimeType}');
      if (mounted) _showSnackBar(context.l10n.couldNotReadFile);
      return;
    } finally {
      _pickingAttachment = false;
      if (many.isNotEmpty && mounted) unawaited(_sendManyAttachments(many));
    }

    await _sendAssetMessage(
      bytes: bytes,
      sourceFile: bytes == null ? source : null,
      fileName: picked.name,
      mimeType: mimeType,
      kind: _metadataLooksAudio(mimeType, picked.name)
          ? ChatMessageKind.voice
          : ChatMessageKind.attachment,
      localPreviewPath: source?.path,
      reply: reply,
      caption: caption,
    );
  }

  Future<AttachmentSource?> _chooseAttachmentSource() {
    final l10n = context.l10n;
    return showNexusActionSheet<AttachmentSource>(
      context,
      title: l10n.attachTitle,
      actions: [
        NexusSheetAction(
          value: AttachmentSource.camera,
          icon: Icons.photo_camera_outlined,
          label: l10n.attachCamera,
          caption: l10n.attachCameraCaption,
          tone: NexusTone.maroon,
        ),
        NexusSheetAction(
          value: AttachmentSource.gallery,
          icon: Icons.photo_library_outlined,
          label: l10n.attachGallery,
          caption: l10n.attachGalleryCaption,
          tone: NexusTone.blue,
        ),
        NexusSheetAction(
          value: AttachmentSource.document,
          icon: Icons.description_outlined,
          label: l10n.attachDocument,
          caption: l10n.attachDocumentCaption,
          tone: NexusTone.amber,
        ),
      ],
    );
  }

  /// The chosen files as [PlatformFile]s (path + name + size), so every
  /// source goes through the same confirm-and-send flow. The gallery takes
  /// up to [maxPickedAtOnce] photos and videos at once.
  Future<List<PlatformFile>> _pickAttachment(AttachmentSource source) async {
    switch (source) {
      case AttachmentSource.document:
        final result = await FilePicker.platform.pickFiles(withData: kIsWeb);
        if (result == null || result.files.isEmpty) return const [];
        return [result.files.first];
      case AttachmentSource.camera:
      case AttachmentSource.gallery:
        final picker = ImagePicker();
        final List<XFile> files;
        try {
          if (source == AttachmentSource.camera) {
            final shot = await picker.pickImage(
              source: ImageSource.camera,
              imageQuality: 85,
            );
            files = shot == null ? const [] : [shot];
          } else {
            files = await picker.pickMultipleMedia(
              imageQuality: 85,
              limit: maxPickedAtOnce,
            );
          }
        } catch (e) {
          debugPrint('CHAT: picker failed: ${e.runtimeType}');
          if (mounted) {
            _showSnackBar(
              source == AttachmentSource.camera
                  ? context.l10n.couldNotOpenCamera
                  : context.l10n.couldNotReadFile,
            );
          }
          return const [];
        }
        if (files.length > maxPickedAtOnce && mounted) {
          _showSnackBar(context.l10n.keptFirstN(maxPickedAtOnce));
        }
        return [
          for (final file in files.take(maxPickedAtOnce))
            PlatformFile(
              path: file.path,
              name: file.name,
              size: await file.length(),
            ),
        ];
    }
  }

  /// Several photos / videos from the gallery: the review screen, then each
  /// is sent in the order shown (the reply, if any, goes with the first).
  Future<void> _sendManyAttachments(List<PlatformFile> files) async {
    FocusManager.instance.primaryFocus?.unfocus();
    // Review first (as WhatsApp does): swipe through them, edit any photo
    // with the same editor as a single photo, drop some, then send all.
    final reviewed = await openChatPhotoReview(context, files);
    if (reviewed == null || reviewed.isEmpty || !mounted || _isRecording) {
      return;
    }
    final captions = [for (final r in reviewed) r.caption];
    files = [for (final r in reviewed) r.file];
    final reply = _replyingTo;
    var first = true;
    Future<void>? previous;
    // Every photo is saved as its own message before this returns, open
    // chat or not: leaving must not drop the ones still waiting.
    for (var i = 0; i < files.length; i++) {
      final file = files[i];
      try {
        final mimeType = _mimeForChatFile(file);
        final path = kIsWeb ? null : file.path;
        final source = path == null || path.isEmpty ? null : File(path);
        final size = source == null
            ? file.bytes?.length ?? 0
            : await source.length();
        if (size <= 0) continue;
        List<int>? bytes;
        if (source == null ||
            !ChatService.sendsFromFile(mimeType: mimeType, sizeBytes: size)) {
          bytes = file.bytes ?? await source!.readAsBytes();
        }
        final sending = await _sendAssetMessage(
          bytes: bytes,
          sourceFile: bytes == null ? source : null,
          fileName: file.name,
          mimeType: mimeType,
          kind: ChatMessageKind.attachment,
          localPreviewPath: source?.path,
          reply: first ? reply : null,
          caption: captions[i],
          after: previous,
        );
        if (sending == null) continue;
        previous = sending.done;
        first = false;
      } catch (error) {
        debugPrint(
          'CHAT: Could not send one of the picked files: '
          '${error.runtimeType}',
        );
        if (mounted) _showSnackBar(context.l10n.couldNotReadFile);
      }
    }
  }

  String _mimeForChatFile(PlatformFile file) {
    final fromWorkspace = WorkspaceService.mimeFor(file.name, file.extension);

    if (fromWorkspace != 'application/octet-stream') {
      return fromWorkspace;
    }

    final ext =
        (file.extension ??
                (file.name.contains('.') ? file.name.split('.').last : ''))
            .toLowerCase()
            .trim();

    switch (ext) {
      case 'm4a':
        return 'audio/mp4';
      case 'mp3':
        return 'audio/mpeg';
      case 'wav':
        return 'audio/wav';
      case 'aac':
        return 'audio/aac';
      case 'ogg':
        return 'audio/ogg';
      case 'opus':
        return 'audio/opus';
      case 'flac':
        return 'audio/flac';
      default:
        return fromWorkspace;
    }
  }

  /// Sends an attachment from [bytes] (images, audio, small files) or from
  /// [sourceFile] (videos and large files: copied and streamed, never held
  /// in memory). Exactly one of the two is given.
  ///
  /// Returns once the message is saved and shown; [AttachmentOutbox] then
  /// uploads and sends it, once [after] is done, even if this chat closes.
  /// `done` ends with that send. Null when the file could not be read.
  Future<({Future<void> done})?> _sendAssetMessage({
    List<int>? bytes,
    File? sourceFile,
    required String fileName,
    required String mimeType,
    required ChatMessageKind kind,
    required ChatReplyPreview? reply,
    Duration? duration,
    Uint8List? voiceWaveform,
    String? localPreviewPath,
    String caption = '',
    Future<void>? after,
  }) async {
    assert((bytes == null) != (sourceFile == null));
    final localId = newLocalUuid();

    final mime = mimeType.trim().isEmpty
        ? 'application/octet-stream'
        : mimeType.trim();

    final resolvedKind =
        kind == ChatMessageKind.voice || _metadataLooksAudio(mime, fileName)
        ? ChatMessageKind.voice
        : ChatMessageKind.attachment;

    final int sizeBytes;
    try {
      sizeBytes = bytes?.length ?? await sourceFile!.length();
    } on FileSystemException {
      _showSnackBar(currentL10n().couldNotReadTheFile);
      return null;
    }
    if (sizeBytes <= 0) {
      _showSnackBar(currentL10n().couldNotReadTheFile);
      return null;
    }

    // Persist file into app documents storage before upload
    final appDir = await getApplicationDocumentsDirectory();
    final mediaDir = Directory('${appDir.path}/chat_assets');
    if (!await mediaDir.exists()) {
      await mediaDir.create(recursive: true);
    }

    final safeFileName = _safeStoredFileName(
      assetId: localId,
      fileName: fileName,
      mimeType: mime,
    );
    final persistentFile = File('${mediaDir.path}/$safeFileName');

    if (localPreviewPath != null &&
        localPreviewPath.trim().isNotEmpty &&
        File(localPreviewPath.trim()).existsSync() &&
        persistentFile.path == localPreviewPath.trim()) {
      // Already at target persistent path
    } else if (bytes != null) {
      await persistentFile.writeAsBytes(bytes, flush: true);
    } else {
      // Disk-to-disk copy: the picked file is kept for retries and as the
      // sender's local copy, without passing through memory.
      try {
        await sourceFile!.copy(persistentFile.path);
      } on FileSystemException {
        _showSnackBar(currentL10n().couldNotReadTheFile);
        return null;
      }
    }

    final localMarker = 'local_file:${persistentFile.path}';
    // A photo's caption is the message text (the backend treats an asset
    // message's text as its caption); with none, the file name as before.
    final textContent = caption.trim().isNotEmpty
        ? caption.trim()
        : fileName.trim().isNotEmpty
        ? fileName.trim()
        : currentL10n().attachment;

    // A video's length shows on its card at once.
    final length =
        duration ??
        (mime.startsWith('video/')
            ? (await readVideoDetails(persistentFile))?.duration
            : null);

    // Persist to SQLite as PENDING before upload
    final pendingRow = MessageRow(
      localId: localId,
      conversationId: _chat.id,
      senderId: _currentUserId,
      text: textContent,
      assetId: localMarker,
      replyToSeqId: reply?.seqId,
      durationMs: length?.inMilliseconds,
      voiceWaveform: voiceWaveform,
      status: 'PENDING',
      createdAt: DateTime.now().toUtc().toIso8601String(),
      updatedAt: DateTime.now().toUtc().toIso8601String(),
    );
    await _service.attachments.saveDetails(
      localAssetId: localMarker,
      fileName: fileName,
      mimeType: mime,
      sizeBytes: sizeBytes,
    );
    await _service.messagesDao.insertPendingMessage(pendingRow);

    final imageDimensions = mime.startsWith('image/')
        ? await readImageDimensions(
            bytes != null
                ? Uint8List.fromList(bytes)
                : await persistentFile.readAsBytes(),
          )
        : null;
    if (!mounted) {
      return (done: _service.attachments.send(localId, after: after));
    }
    final pendingAttachment = ChatAttachment(
      pixelWidth: imageDimensions?.width,
      pixelHeight: imageDimensions?.height,
      assetId: localMarker,
      fileName: fileName,
      mimeType: mime,
      sizeBytes: sizeBytes,
      uploadProgress: 0,
      uploadState: ChatUploadState.uploading,
      duration: length,
    );

    if (bytes != null && _attachmentLooksImage(pendingAttachment)) {
      _inlineImageBytes[localId] = Uint8List.fromList(bytes);
    }

    final pending = ChatMessage(
      localId: localId,
      clientLabel: _newClientLabel(
        resolvedKind == ChatMessageKind.voice ? 'voice_' : 'file_',
      ),
      conversationId: _chat.id,
      senderId: _currentUserId,
      senderName: _currentDisplayName,
      senderUsername: _currentUsername,
      senderAvatar: '',
      isMe: true,
      kind: resolvedKind,
      text: textContent,
      attachment: pendingAttachment,
      voiceWaveform: voiceWaveform,
      replyTo: reply,
      status: ChatMessageStatus.pending,
      seqId: null,
      createdAt: DateTime.now(),
    );

    _entering.add(localId);
    setState(() {
      _messages = _prepareMessages([..._messages, pending]);
      if (identical(_replyingTo, reply)) _replyingTo = null;
    });
    _rescheduleRetryTimer();

    _scrollAfterSend();
    if (resolvedKind == ChatMessageKind.voice) {
      unawaited(
        _decodeLocalPreview(pending, persistentFile.path, isVideo: false),
      );
    }

    return (done: _service.attachments.send(localId, after: after));
  }
}
