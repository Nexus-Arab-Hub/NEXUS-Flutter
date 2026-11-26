import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/services/avatar_service.dart';

void main() {
  test('only internal storage hosts go through the storage bridge', () {
    for (final host in [
      'minio-service',
      'minio',
      'localhost',
      '127.0.0.1',
      'host.docker.internal',
    ]) {
      expect(AvatarService.needsStorageBridge(host), isTrue, reason: host);
    }
  });

  test('a public presigned upload URL is sent to its own host', () {
    // Bridging every URL sent profile photo uploads to an unreachable LAN
    // address ("Could not upload the image.").
    final url = Uri.parse(
      'https://tapping-reveal-paralegal.ngrok-free.dev/media-uploads/abc'
      '?X-Amz-Signature=x',
    );
    expect(AvatarService.needsStorageBridge(url.host), isFalse);
  });
}
