
class ApiConfig {
  ApiConfig._();

  /// Default server host IP.
  static const String serverHost = String.fromEnvironment(
    'SERVER_HOST',
    defaultValue: '10.101.0.30',
  );

  /// HTTP REST API base URL (without /api/v1).
  static const String httpBaseUrl = String.fromEnvironment(
    'HTTP_BASE_URL',
    defaultValue: 'http://$serverHost:8080',
  );

  /// WebSocket gateway endpoint.
  static const String wsUrl = String.fromEnvironment(
    'WS_URL',
    defaultValue: 'ws://$serverHost:8081/ws',
  );

  /// Physical target IP for internal MinIO socket bridging.
  static const String storageBridgeHost = String.fromEnvironment(
    'STORAGE_BRIDGE_HOST',
    defaultValue: serverHost,
  );
}
