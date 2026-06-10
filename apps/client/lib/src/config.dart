/// Build-time configurable endpoints.
///
/// Defaults work for `flutter run -d windows` against the local stack.
/// Android emulator: pass
///   --dart-define=PROXY_URL=http://10.0.2.2:8787
///   --dart-define=HOMESERVER_URL=http://10.0.2.2:8008
class AppConfig {
  static const proxyUrl = String.fromEnvironment(
    'PROXY_URL',
    defaultValue: 'http://localhost:8787',
  );

  /// Homeserver URL override. Empty = use the one returned by the proxy at login.
  static const homeserverUrlOverride = String.fromEnvironment('HOMESERVER_URL');

  /// LiveKit URL override (e.g. ws://10.0.2.2:7880 on Android emulator).
  /// Empty = use the one returned by the proxy at login.
  static const livekitUrlOverride = String.fromEnvironment('LIVEKIT_URL');
}
