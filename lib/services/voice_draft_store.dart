import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/chat_models.dart' show parseM4aDuration;
import '../models/voice_waveform.dart';
import '../utils/m4a_join.dart';

/// A voice message that was paused and not sent yet: one playable file.
class VoiceDraft {
  const VoiceDraft({
    required this.path,
    required this.duration,
    this.waveform,
  });

  final String path;
  final Duration duration;
  final List<double>? waveform;
}

/// Paused voice messages, one per conversation, kept on this phone until
/// they are sent or deleted (also after the app closes). Separate for every
/// account, like ChatDraftStore for text.
class VoiceDraftStore {
  VoiceDraftStore._();

  static const _prefsKey = 'nexus_voice_drafts_';

  /// Conversation id → draft, for the signed-in account.
  static final drafts = ValueNotifier<Map<String, VoiceDraft>>(const {});

  static String _account = '';
  static Future<void>? _loading;

  /// Pauses, sends and deletions run one after the other.
  static Future<void>? _last;

  static Future<Directory> _folder() async {
    final documents = await getApplicationDocumentsDirectory();
    return Directory('${documents.path}/voice_drafts').create(recursive: true);
  }

  /// A new file to record into.
  static Future<String> newRecordingPath() async =>
      '${(await _folder()).path}/'
      'voice_${DateTime.now().microsecondsSinceEpoch}.m4a';

  static Future<void> ensureLoaded(String account) {
    if (account.isEmpty) return Future.value();
    if (account == _account) return _loading ?? Future.value();
    _account = account;
    return _loading = _load(account);
  }

  static Future<void> _load(String account) async {
    final found = <String, VoiceDraft>{};
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_prefsKey$account');
      if (raw != null) {
        final folder = (await _folder()).path;
        for (final MapEntry(:key, :value) in (jsonDecode(raw) as Map).entries) {
          // Only the file's name is saved: iOS moves the app's folder.
          final path = '$folder/${value['file']}';
          if (!await File(path).exists()) continue;
          found['$key'] = VoiceDraft(
            path: path,
            duration: Duration(milliseconds: value['ms'] as int),
            waveform: (value['bars'] as List?)
                ?.map((n) => (n as num).toDouble())
                .toList(),
          );
        }
      }
    } catch (e) {
      debugPrint('CHAT: voice drafts could not be read: ${e.runtimeType}');
    }
    if (account == _account) drafts.value = found;
    unawaited(_deleteLeftovers());
  }

  /// Deletes files no draft uses: a recording that was running when the app
  /// was killed cannot be played. A day old, so one in use is never touched.
  static Future<void> _deleteLeftovers() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final used = [
        for (final key in prefs.getKeys())
          if (key.startsWith(_prefsKey)) prefs.getString(key) ?? '',
      ].join();
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      await for (final file in (await _folder()).list()) {
        if (file is! File || used.contains(_nameOf(file.path))) continue;
        if ((await file.lastModified()).isBefore(yesterday)) {
          await _delete(file.path);
        }
      }
    } catch (e) {
      debugPrint('CHAT: old recordings not cleaned: ${e.runtimeType}');
    }
  }

  static String _nameOf(String path) => path.split(RegExp(r'[/\\]')).last;

  static VoiceDraft? of(String conversationId) => drafts.value[conversationId];

  static Future<T> _inTurn<T>(Future<T> Function() task) async {
    final before = _last;
    final turn = Completer<void>();
    _last = turn.future;
    try {
      await before;
      return await task();
    } finally {
      if (identical(_last, turn.future)) _last = null;
      turn.complete();
    }
  }

  /// Adds the finished recording at [path] to the conversation's draft: it
  /// becomes the draft, or continues the one already there. False when the
  /// recording holds no audio (then the draft stays as it was).
  static Future<bool> add(
    String account,
    String conversationId, {
    required String path,
    required Duration recorded,
    List<double>? waveform,
  }) => _inTurn(() async {
    await ensureLoaded(account);
    final file = File(path);
    final bytes = await _finishedFile(file);
    if (bytes == null || account.isEmpty || account != _account) {
      await _delete(path);
      return false;
    }
    final length = parseM4aDuration(bytes) ?? recorded;
    final before = of(conversationId);
    if (before == null) {
      await _put(
        account,
        conversationId,
        VoiceDraft(path: path, duration: length, waveform: waveform),
      );
      return true;
    }

    final joined = await compute(_join, (
      await File(before.path).readAsBytes(),
      bytes,
    ));
    if (joined == null) {
      await _delete(path);
      return false;
    }
    final next = await newRecordingPath();
    await File(next).writeAsBytes(joined, flush: true);
    await _put(
      account,
      conversationId,
      VoiceDraft(
        path: next,
        duration: before.duration + length,
        waveform: joinVoiceWaveforms(
          before.waveform,
          before.duration,
          waveform,
          length,
        ),
      ),
    );
    await _delete(path);
    await _delete(before.path);
    return true;
  });

  /// Forgets the conversation's draft and deletes its file.
  static Future<void> remove(String account, String conversationId) =>
      _inTurn(() async {
        await ensureLoaded(account);
        final draft = of(conversationId);
        if (draft == null || account != _account) return;
        await _put(account, conversationId, null);
        await _delete(draft.path);
      });

  /// [remove] for the signed-in account: the conversation is gone.
  static Future<void> forget(String conversationId) =>
      remove(_account, conversationId);

  static Future<void> _put(
    String account,
    String conversationId,
    VoiceDraft? draft,
  ) async {
    if (account != _account) return; // signed out meanwhile
    final next = {...drafts.value}..remove(conversationId);
    if (draft != null) next[conversationId] = draft;
    drafts.value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$_prefsKey$account',
        jsonEncode({
          for (final MapEntry(:key, :value) in next.entries)
            key: {
              'file': _nameOf(value.path),
              'ms': value.duration.inMilliseconds,
              'bars': value.waveform,
            },
        }),
      );
    } catch (e) {
      debugPrint('CHAT: voice draft could not be saved: ${e.runtimeType}');
    }
  }

  /// Some recorders finish writing the file (its header with the length) a
  /// moment after stop() returns: read it again briefly until it is.
  static Future<Uint8List?> _finishedFile(File file) async {
    Uint8List? bytes;
    for (var i = 0; i < 7; i++) {
      if (i > 0) await Future<void>.delayed(const Duration(milliseconds: 80));
      try {
        bytes = await file.readAsBytes();
      } on FileSystemException {
        continue;
      }
      if (parseM4aDuration(bytes) != null) return bytes;
    }
    return bytes == null || bytes.isEmpty ? null : bytes;
  }

  static Future<void> _delete(String path) async {
    try {
      await File(path).delete();
    } on FileSystemException {
      // Never written, or already gone.
    }
  }

  /// Forgets what is in memory; what is saved stays (see ChatDraftStore).
  static void clearMemory() {
    _account = '';
    _loading = null;
    _last = null;
    drafts.value = const {};
  }
}

Uint8List? _join((Uint8List, Uint8List) files) => joinM4a(files.$1, files.$2);
