part of '../chat_detail_screen.dart';

/// Recording voice messages and playing them.
extension _Voice on _ChatDetailScreenState {
  // Pausing finishes the file and keeps it as the chat's voice draft
  // (VoiceDraftStore); continuing records another part, joined to it at the
  // next pause. So a paused message can always be played, and is still there
  // after leaving the chat, a call, or closing the app.

  Future<void> _configureAudioPlayback() async {
    try {
      await _audioPlayer.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            isSpeakerphoneOn: true,
            audioMode: AndroidAudioMode.normal,
            stayAwake: true,
            contentType: AndroidContentType.music,
            usageType: AndroidUsageType.media,
            audioFocus: AndroidAudioFocus.gain,
          ),
        ),
      );
      await _audioPlayer.setReleaseMode(ReleaseMode.stop);
      await _audioPlayer.setVolume(1.0);
      debugPrint(
        'CHAT_DIAG: audio playback configured with AudioContextAndroid (media/speaker)',
      );
    } catch (e) {
      debugPrint('CHAT_DIAG: audio playback configuration failed: $e');
    }
  }

  Future<void> _startRecording() async {
    if (_isRecording ||
        _startingRecording ||
        _finishingRecording ||
        _sendingVoice ||
        _selectedMessageIds.isNotEmpty) {
      return;
    }

    _startingRecording = true;
    _panelOpen.value = false;
    try {
      final status = await Permission.microphone.request();
      if (!mounted) return;
      if (!status.isGranted) {
        _showSnackBar(context.l10n.microphonePermissionIsRequiredToRecord);
        return;
      }

      if (await phoneCallActive()) {
        if (mounted) _showSnackBar(context.l10n.cannotRecordDuringCall);
        return;
      }

      // A playing note (or the preview) would be recorded too.
      await _stopVoicePlayback();
      final path = await VoiceDraftStore.newRecordingPath();
      if (!mounted) return;

      await _audioRecorder.start(
        RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 128000,
          sampleRate: 44100,
          // The default (pause) asks for audio focus and silently pauses
          // the recorder when another app starts playing (e.g. a song from
          // the notification shade), while our timer kept counting: the
          // sent message stopped at that point. Media playback must not
          // end a voice message; calls are watched below. On iOS only a
          // call (or an alarm) interrupts, and the recorder reports it.
          audioInterruption: defaultTargetPlatform == TargetPlatform.iOS
              ? AudioInterruptionMode.pause
              : AudioInterruptionMode.none,
        ),
        path: path,
      );
      if (!mounted) return;

      final capture = VoiceWaveformCapture();
      _recordingWaveform = capture;
      _recordingLevels.value = const [];
      _recordingAmplitude = _audioRecorder
          .onAmplitudeChanged(const Duration(milliseconds: 70))
          .listen(
            (amplitude) {
              if (!mounted || !identical(_recordingWaveform, capture)) return;
              final levels = capture.addDecibels(amplitude.current);
              if (levels != null) _recordingLevels.value = levels;
            },
            onError: (Object error) {
              debugPrint(
                'CHAT: Microphone levels unavailable: ${error.runtimeType}',
              );
            },
          );

      unawaited(_recordingState?.cancel());
      _recordingState = _audioRecorder.onStateChanged().listen((state) {
        if (!mounted ||
            !identical(_recordingWaveform, capture) ||
            !isRecordingInterruption(
              state,
              recording: _isRecording,
              finishing: _finishingRecording,
            )) {
          return;
        }
        debugPrint('CHAT: Voice recording interrupted ($state)');
        unawaited(_pauseVoiceRecording(byItself: true));
      });

      _recordingTimer?.cancel();
      setState(() {
        _recordingPath = path;
        _recordingDuration = Duration.zero;
        _pausedByItself = false;
        _isRecording = true;
      });

      _recordingClock
        ..reset()
        ..start();
      _recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _recordingDuration += const Duration(seconds: 1));
        unawaited(_pauseForCall());
      });
      // Left while the microphone was starting.
      final state = WidgetsBinding.instance.lifecycleState;
      if (!_screenOnTop ||
          state == AppLifecycleState.hidden ||
          state == AppLifecycleState.paused) {
        _pauseForLeaving();
      }
    } catch (e) {
      debugPrint('CHAT_DIAG: start recording failed: $e');
      _showSnackBar(context.l10n.couldNotStartVoiceRecording);
    } finally {
      _startingRecording = false;
    }
  }

  VoiceDraft? get _voiceDraft => VoiceDraftStore.of(_chat.id);

  /// Ends the running recording and adds it to the draft. Uses nothing of
  /// the screen after its first await: it also runs when the chat closes.
  Future<bool> _keepRecording() async {
    _recordingClock.stop();
    _recordingTimer?.cancel();
    final counted = _recordingClock.elapsed;
    final recorded = counted > _recordingDuration
        ? counted
        : _recordingDuration;
    final capture = _recordingWaveform;
    _recordingWaveform = null;
    unawaited(_recordingAmplitude?.cancel());
    unawaited(_recordingState?.cancel());
    final started = _recordingPath;
    final conversationId = _chat.id;
    final service = _service;

    final path = await _audioRecorder.stop() ?? started;
    if (path == null) return false;
    final waveform =
        decodeVoiceWaveform(capture?.finish()) ??
        await localChatVoiceWaveform(path) ??
        decodeVoiceWaveform(capture?.finish(minimumSamples: 1));
    return VoiceDraftStore.add(
      await service.getCurrentUserId() ?? '',
      conversationId,
      path: path,
      recorded: recorded,
      waveform: waveform,
    );
  }

  /// False when nothing was recording, or the part could not be kept.
  Future<bool> _pauseVoiceRecording({bool byItself = false}) async {
    if (!_isRecording || _finishingRecording) return false;
    _finishingRecording = true;
    var kept = false;
    var failure = currentL10n().theVoiceRecordingIsEmptyIf;
    try {
      kept = await _keepRecording();
    } catch (error) {
      debugPrint('CHAT: Could not stop the recorder: ${error.runtimeType}');
      failure = currentL10n().couldNotFinishVoiceRecording;
    } finally {
      _finishingRecording = false;
      _recordingEnded();
    }
    if (mounted) {
      setState(() => _pausedByItself = byItself);
      if (!kept) _showSnackBar(failure);
    }
    return kept;
  }

  void _recordingEnded() {
    _recordingAmplitude = null;
    _recordingState = null;
    _recordingPath = null;
    if (!mounted) return;
    setState(() {
      _isRecording = false;
      _recordingDuration = Duration.zero;
    });
  }

  /// The chat is no longer on screen: another page, tab or app.
  void _pauseForLeaving() =>
      unawaited(_pauseVoiceRecording(byItself: true));

  Future<void> _pauseForCall() async {
    if (await phoneCallActive()) await _pauseVoiceRecording(byItself: true);
  }

  /// Deletes the whole voice message: what is being recorded and the draft.
  Future<void> _cancelVoiceRecording() async {
    if (_finishingRecording || _sendingVoice) return;
    if (_isRecording) {
      _finishingRecording = true;
      _recordingClock.stop();
      _recordingTimer?.cancel();
      _recordingWaveform = null;
      unawaited(_recordingAmplitude?.cancel());
      unawaited(_recordingState?.cancel());
      try {
        await _audioRecorder.cancel(); // also deletes the file
      } catch (error) {
        debugPrint('CHAT: Could not cancel recording: ${error.runtimeType}');
      } finally {
        _finishingRecording = false;
        _recordingEnded();
      }
    }
    if (_playingVoiceMessageLocalId == _ChatDetailScreenState._voiceDraftPlayId) {
      await _stopVoicePlayback();
    }
    await VoiceDraftStore.forget(_chat.id);
    if (mounted) _showSnackBar(context.l10n.voiceRecordingDiscarded);
  }

  Future<void> _sendVoiceRecording() async {
    if (_sendingVoice) return;
    final reply = _replyingTo;
    setState(() => _sendingVoice = true);
    try {
      if (_isRecording && !await _pauseVoiceRecording()) return;
      if (_playingVoiceMessageLocalId == _ChatDetailScreenState._voiceDraftPlayId) {
        await _stopVoicePlayback();
      }
      final draft = _voiceDraft;
      if (draft == null || !mounted) return;

      final bytes = await File(draft.path).readAsBytes();
      final duration = voiceNoteDuration(
        fromFile: parseM4aDuration(bytes),
        recorded: draft.duration,
      );
      final waveform = encodeVoiceWaveform(draft.waveform);
      final sent = await _sendAssetMessage(
        bytes: bytes,
        reply: reply,
        // The length travels in the name: the other phone shows it at once.
        fileName: voiceNoteFileName(
          DateTime.now(),
          duration,
          waveform: waveform,
        ),
        mimeType: 'audio/mp4',
        kind: ChatMessageKind.voice,
        duration: duration,
        voiceWaveform: waveform,
      );
      // It is a message now, with its own copy of the file.
      if (sent != null) await VoiceDraftStore.forget(_chat.id);
    } catch (e) {
      _showSnackBar(
        userMessageFor(e, fallback: currentL10n().couldNotSendTheVoiceMessage),
      );
    } finally {
      _sendingVoice = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _stopVoicePlayback() async {
    if (_playingVoiceMessageLocalId == null) return;
    await _audioPlayer.stop();
    if (!mounted) return;
    _voicePositionNotifier.value = Duration.zero;
    setState(() {
      _playingVoiceMessageLocalId = null;
      _isVoicePlaying = false;
    });
  }

  /// Listening to the draft before sending it.
  Future<void> _toggleVoiceDraft() async {
    final draft = _voiceDraft;
    if (draft == null) return;
    final started = _playingVoiceMessageLocalId == _ChatDetailScreenState._voiceDraftPlayId;
    final play = !(started && _isVoicePlaying);
    try {
      if (!started) await _stopVoicePlayback();
      if (!mounted) return;
      setState(() {
        _playingVoiceMessageLocalId = _ChatDetailScreenState._voiceDraftPlayId;
        _isVoicePlaying = play;
      });
      if (!play) {
        await _audioPlayer.pause();
      } else if (started) {
        await _audioPlayer.resume();
      } else {
        await _audioPlayer.play(DeviceFileSource(draft.path));
        // The preview has no speed button.
        if (_audioPlayer.playbackRate != 1) {
          await _audioPlayer.setPlaybackRate(1);
        }
      }
    } catch (e) {
      _showVoicePlaybackFailure(e);
      if (mounted) await _stopVoicePlayback();
    }
  }

  Future<void> _toggleVoicePlayback(ChatMessage message) async {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return;
    }

    final attachment = message.attachment;

    if (attachment == null) return;

    debugPrint(
      'CHAT_DIAG: voice playback toggle: localId=${message.localId} assetId=${attachment.assetId}',
    );

    if (_playingVoiceMessageLocalId == message.localId) {
      if (_isVoicePlaying) {
        await _audioPlayer.pause();
        if (mounted) {
          setState(() => _isVoicePlaying = false);
        }
      } else {
        await _audioPlayer.resume();
        // Keep the chosen speed after a pause (WhatsApp keeps it too).
        await _applyVoiceSpeed();
        if (mounted) {
          setState(() => _isVoicePlaying = true);
        }
      }
      return;
    }

    await _audioPlayer.stop();
    _voicePositionNotifier.value = Duration.zero;

    if (!mounted) return;

    setState(() {
      _playingVoiceMessageLocalId = message.localId;
      _isVoicePlaying = true;
    });

    final assetId = attachment.assetId.trim();

    if (assetId.startsWith('local_file:')) {
      final path = assetId.replaceFirst('local_file:', '');

      try {
        await _playDeviceAudioFile(message, path);
      } catch (e) {
        _showVoicePlaybackFailure(e);
        if (mounted) {
          _voicePositionNotifier.value = Duration.zero;
          setState(() {
            _playingVoiceMessageLocalId = null;
            _isVoicePlaying = false;
          });
        }
      }
      return;
    }

    if (assetId.isEmpty) {
      _voicePositionNotifier.value = Duration.zero;
      setState(() {
        _playingVoiceMessageLocalId = null;
        _isVoicePlaying = false;
      });
      _showSnackBar(context.l10n.voiceMessageIsStillPreparing);
      return;
    }

    try {
      final cached = await _service.assetCacheDao.getAssetCache(assetId);
      final cachedPath = cached?.localPath;

      if (cachedPath != null && cachedPath.trim().isNotEmpty) {
        final file = File(cachedPath);

        if (await file.exists() && await file.length() > 0) {
          if (attachment.duration == null) {
            try {
              final bytes = await file.readAsBytes();
              final computed = parseM4aDuration(bytes);
              if (computed != null) {
                unawaited(
                  _service.messagesDao.updateMessageDuration(
                    message.localId,
                    computed.inMilliseconds,
                  ),
                );
                if (mounted) {
                  final index = _messages.indexWhere(
                    (item) => item.localId == message.localId,
                  );
                  if (index != -1) {
                    final current = _messages[index];
                    final currentAttachment = current.attachment;
                    if (currentAttachment != null) {
                      setState(() {
                        final updatedMessages = List<ChatMessage>.from(
                          _messages,
                        );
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
            } catch (e) {
              debugPrint('CHAT_DIAG: playback duration parse failed: $e');
            }
          }

          await _playDeviceAudioFile(message, file.path);
          return;
        }
      }

      final downloaded = await _downloadAttachmentFile(message);
      await _playDeviceAudioFile(message, downloaded.localPath);
    } catch (e) {
      _showVoicePlaybackFailure(e);
      if (mounted) {
        _voicePositionNotifier.value = Duration.zero;
        setState(() {
          _playingVoiceMessageLocalId = null;
          _isVoicePlaying = false;
        });
      }
    }
  }

  Future<void> _seekVoice(Duration position) async {
    if (_playingVoiceMessageLocalId == null) return;
    _voicePositionNotifier.value = position;
    await _audioPlayer.seek(position);
  }

  Future<void> _playDeviceAudioFile(ChatMessage message, String path) async {
    unawaited(_decodeLocalPreview(message, path, isVideo: false));
    final file = File(path);

    if (!await file.exists()) {
      throw FileSystemException('Voice file does not exist.', path);
    }

    final length = await file.length();

    if (length <= 0) {
      throw FileSystemException('Voice file is empty.', path);
    }

    debugPrint('CHAT_DIAG: voice playback started: path=$path length=$length');
    await _audioPlayer.setVolume(1.0);
    await _audioPlayer.play(DeviceFileSource(file.path));
    await _applyVoiceSpeed();
  }

  /// Applies [_voiceSpeed] to the playing note. Only while it plays: on
  /// some Android versions setting the rate of a paused player starts it.
  Future<void> _applyVoiceSpeed() async {
    if (_voiceSpeed == 1.0 && _audioPlayer.playbackRate == 1.0) return;
    try {
      await _audioPlayer.setPlaybackRate(_voiceSpeed);
    } catch (_) {}
  }

  /// WhatsApp speeds: 1x → 1.5x → 2x → 1x. Kept for the next notes too.
  /// While paused it is only remembered, and applied on resume.
  void _cycleVoiceSpeed() {
    final next = _voiceSpeed == 1.0
        ? 1.5
        : _voiceSpeed == 1.5
        ? 2.0
        : 1.0;
    setState(() => _voiceSpeed = next);
    if (_isVoicePlaying) unawaited(_applyVoiceSpeed());
  }

  void _showVoicePlaybackFailure(Object error) {
    debugPrint('CHAT_DIAG: voice playback failed: $error');

    _showSnackBar(context.l10n.couldNotPlayVoiceMessageIf);
  }
}
