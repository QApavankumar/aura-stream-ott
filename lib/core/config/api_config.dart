/// Backend API Configuration for Aura Stream Authentication API.
/// Override via `--dart-define=AUTH_API_URL=https://api.yourdomain.com`.
class ApiConfig {
  ApiConfig._();

  static const String authBaseUrl = String.fromEnvironment(
    'AUTH_API_URL',
    defaultValue: 'http://localhost:4000',
  );
}
