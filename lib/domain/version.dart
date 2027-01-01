/// Current Refract release version. Keep in sync with `pubspec.yaml` and the
/// release tag (`v<version>`); `test/version_test.dart` enforces the pubspec
/// match and the server exposes the same value from `/healthz`.
const String kAppVersion = '0.1.6';
const String kAppVersionLabel = 'v$kAppVersion';
const String kAppVersionReleaseUrl = 'https://github.com/Shreemanarjun/refract/releases/tag/v$kAppVersion';
