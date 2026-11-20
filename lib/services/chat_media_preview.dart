import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('nexus/chat_media');

bool get supportsLocalChatMediaPreview =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

Future<Uint8List?> localChatVideoThumbnail(String path) async {
  if (!supportsLocalChatMediaPreview) return null;
  try {
    return await _channel.invokeMethod<Uint8List>('videoThumbnail', {'path': path});
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
}

Future<List<double>?> localChatVoiceWaveform(String path) async {
  if (!supportsLocalChatMediaPreview) return null;
  try {
    return await _channel.invokeListMethod<double>('waveform', {'path': path});
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
}
