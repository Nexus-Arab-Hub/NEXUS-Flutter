import 'dart:typed_data';
import 'dart:ui' as ui;

import 'chat_media_preview.dart';

/// Warm media survives route disposal; keys include the authenticated account.
/// Disk remains the source of truth after eviction or process restart.
class ChatMediaMemory {
  static final _entries = <String, Uint8List>{};
  static int _bytes = 0;
  static const _limit = 24 * 1024 * 1024;

  static Uint8List? get(String account, String asset) {
    final key = '$account/$asset';
    final value = _entries.remove(key);
    if (value != null) _entries[key] = value;
    return value;
  }

  static void put(String account, String asset, Uint8List value) {
    if (account.isEmpty || value.length > _limit) return;
    final key = '$account/$asset';
    _bytes -= _entries.remove(key)?.length ?? 0;
    _entries[key] = value;
    _bytes += value.length;
    while (_bytes > _limit) {
      _bytes -= _entries.remove(_entries.keys.first)!.length;
    }
  }

  static final _waveforms = <(String, String, String), List<double>>{};
  static final _waveformLoads =
      <(String, String, String), Future<List<double>?>>{};
  static int _waveformGeneration = 0;
  static const _waveformLimit = 256;

  static List<double>? waveform(
    String account,
    String conversation,
    String message,
  ) {
    final key = (account, conversation, message);
    final samples = _waveforms.remove(key);
    if (samples != null) _waveforms[key] = samples;
    return samples;
  }

  static Future<List<double>?> loadWaveform(
    String account,
    String conversation,
    String message,
    String path,
  ) async {
    if (account.isEmpty) return null;
    final cached = waveform(account, conversation, message);
    if (cached != null) return cached;
    final key = (account, conversation, message);
    return _waveformLoads[key] ??= _decodeWaveform(key, path);
  }

  static Future<List<double>?> _decodeWaveform(
    (String, String, String) key,
    String path,
  ) async {
    final generation = _waveformGeneration;
    try {
      final samples = await localChatVoiceWaveform(path);
      if (generation != _waveformGeneration ||
          samples == null ||
          samples.isEmpty) {
        return null;
      }
      _waveforms[key] = List.unmodifiable(samples);
      if (_waveforms.length > _waveformLimit) {
        _waveforms.remove(_waveforms.keys.first);
      }
      return _waveforms[key];
    } finally {
      if (generation == _waveformGeneration) _waveformLoads.remove(key);
    }
  }

  static void clear() {
    _entries.clear();
    _bytes = 0;
    _waveformGeneration++;
    _waveforms.clear();
    _waveformLoads.clear();
  }
}

/// Reads the encoded header without decoding a full-resolution bitmap.
Future<({int width, int height})?> readImageDimensions(Uint8List bytes) async {
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    return (width: descriptor.width, height: descriptor.height);
  } catch (_) {
    return null;
  } finally {
    descriptor?.dispose();
    buffer?.dispose();
  }
}
