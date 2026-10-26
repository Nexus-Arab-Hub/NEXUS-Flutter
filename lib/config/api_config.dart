
class ApiConfig {
  ApiConfig._();

  /// Default server host IP.
  static const String serverHost = String.fromEnvironment(
    'SERVER_HOST',
    defaultValue: '10.101.11.177',
  );

  /// HTTP REST API base URL (without /api/v1: every service appends
  /// '/api/v1/...' itself). Served on the default port 80.
  static const String httpBaseUrl = String.fromEnvironment(
    'HTTP_BASE_URL',
    defaultValue: 'http://$serverHost',
  );

  /// WebSocket gateway endpoint (same host, default port 80, path /ws).
  static const String wsUrl = String.fromEnvironment(
    'WS_URL',
    defaultValue: 'ws://$serverHost/ws',
  );

  /// Physical target IP for internal MinIO socket bridging.
  static const String storageBridgeHost = String.fromEnvironment(
    'STORAGE_BRIDGE_HOST',
    defaultValue: serverHost,
  );
}

