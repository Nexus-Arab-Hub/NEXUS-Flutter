class ApiConfig {
  ApiConfig._();

  /// Public server host (ngrok tunnel in front of the API gateway and the
  /// WebSocket gateway). Override with --dart-define=SERVER_HOST=...
  static const String serverHost = String.fromEnvironment(
    'SERVER_HOST',
    defaultValue: 'tapping-reveal-paralegal.ngrok-free.dev',
  );

  /// HTTP REST API base URL, WITHOUT /api/v1: every service appends
  /// '/api/v1/...' itself. HTTPS on the default port 443.
  static const String httpBaseUrl = String.fromEnvironment(
    'HTTP_BASE_URL',
    defaultValue: 'https://$serverHost',
  );

  /// WebSocket gateway endpoint (same host, TLS, path /ws). The access
  /// token goes in the Authorization header of the opening handshake.
  static const String wsUrl = String.fromEnvironment(
    'WS_URL',
    defaultValue: 'wss://$serverHost/ws',
  );

  /// Host that presigned storage (MinIO) URLs on an internal address such
  /// as http://minio-service:9000 are connected through, keeping the signed
  /// Host header. Kept separate from [serverHost]: the ngrok tunnel only
  /// carries the API and WebSocket on port 443, not MinIO's port, so file
  /// uploads/downloads need storage reachable on its own address.
  static const String storageBridgeHost = String.fromEnvironment(
    'STORAGE_BRIDGE_HOST',
    defaultValue: '10.101.11.177',
  );
}
