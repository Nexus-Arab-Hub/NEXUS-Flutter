import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('nexus/phone');

/// Whether the phone is ringing or in a call (a normal one or in another
/// app, such as WhatsApp). Android only, without any permission; iOS tells
/// the recorder itself.
Future<bool> phoneCallActive() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
  try {
    return await _channel.invokeMethod<bool>('callActive') ?? false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}
