/// Build-time configuration, passed with `--dart-define`.
///
/// The default points at the docker-compose stack from the Android emulator:
/// `10.0.2.2` is the emulator's alias for the host machine, and port 8080 is
/// the nginx container that proxies `/api` (and `/uploads`) to the backend.
const String apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://10.0.2.2:8080/api',
);

/// Turns an image path from the API (`/uploads/x.webp`, `/demo/x.svg`) into
/// a full URL on the same server as the API. Absolute URLs pass through.
String mediaUrl(String path, {String base = apiBaseUrl}) =>
    Uri.parse(base).resolve(path).toString();
