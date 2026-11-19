import 'dart:collection';
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Warm media survives route disposal; keys include the authenticated account.
/// Disk remains the source of truth after eviction or process restart.
class ChatMediaMemory {
  static final _entries = LinkedHashMap<String, Uint8List>();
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

  static void clear() {
    _entries.clear();
    _bytes = 0;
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
