import 'dart:math';

/// A random (version 4) UUID, the id a message keeps from this phone.
String newLocalUuid() {
  final random = Random.secure();
  final values = List<int>.generate(16, (i) => random.nextInt(256));

  // Set version to 4.
  values[6] = (values[6] & 0x0f) | 0x40;

  // Set variant to RFC 4122.
  values[8] = (values[8] & 0x3f) | 0x80;

  final hex = values.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20, 32)}';
}
