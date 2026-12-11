/// Build-time configuration, passed with `--dart-define`.
///
/// The default points at the docker-compose stack from the Android emulator:
/// `10.0.2.2` is the emulator's alias for the host machine, and port 8080 is
/// the nginx container that proxies `/api` (and `/uploads`) to the backend.
const String apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://10.0.2.2:8080/api',
);
