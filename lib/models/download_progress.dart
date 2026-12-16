import 'package:flutter/foundation.dart';

/// How much of one file has arrived so far.
@immutable
class DownloadProgress {
  const DownloadProgress({required this.received, required this.total});

  final int received;

  /// The file's full size, or 0 when the server did not say.
  final int total;

  /// 0..1, or null when the full size is unknown.
  double? get fraction =>
      total > 0 ? (received / total).clamp(0.0, 1.0).toDouble() : null;

  /// "3.1 / 12.4 MB" (or "3.1 MB" without a known size), as WhatsApp shows
  /// it on a video that is still downloading.
  String get label {
    if (total <= 0) return readableBytes(received);
    final unit = _unitFor(total);
    return '${_inUnit(received, unit)} / ${_inUnit(total, unit)} ${unit.label}';
  }
}

/// The chat's running downloads, by asset id, so a video's bubble and the
/// full-screen viewer show the same progress. Listeners are told at most
/// once per whole percent (or per 256 KB when the size is unknown), not on
/// every network chunk.
class ChatDownloadProgress extends ChangeNotifier {
  final Map<String, DownloadProgress> _items = {};

  DownloadProgress? of(String assetId) => _items[assetId.trim()];

  void update(String assetId, int received, int total) {
    final key = assetId.trim();
    if (key.isEmpty) return;
    final next = DownloadProgress(received: received, total: total);
    final previous = _items[key];
    _items[key] = next;
    if (previous == null || _step(previous) != _step(next)) notifyListeners();
  }

  void finish(String assetId) {
    if (_items.remove(assetId.trim()) != null) notifyListeners();
  }

  static int _step(DownloadProgress p) => p.total > 0
      ? (p.received * 100 ~/ p.total)
      : p.received ~/ (256 * 1024);
}

enum _Unit {
  b('B'),
  kb('KB'),
  mb('MB'),
  gb('GB');

  const _Unit(this.label);
  final String label;
}

_Unit _unitFor(int bytes) {
  if (bytes >= 1024 * 1024 * 1024) return _Unit.gb;
  if (bytes >= 1024 * 1024) return _Unit.mb;
  if (bytes >= 1024) return _Unit.kb;
  return _Unit.b;
}

String _inUnit(int bytes, _Unit unit) {
  if (unit == _Unit.b) return '$bytes';
  final divisor = switch (unit) {
    _Unit.kb => 1024,
    _Unit.mb => 1024 * 1024,
    _ => 1024 * 1024 * 1024,
  };
  return (bytes / divisor).toStringAsFixed(1);
}

/// "12.4 MB", in the same steps as [ChatAttachment.readableSize].
String readableBytes(int bytes) {
  if (bytes <= 0) return '';
  final unit = _unitFor(bytes);
  return '${_inUnit(bytes, unit)} ${unit.label}';
}
