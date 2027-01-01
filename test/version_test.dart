import 'dart:io';

import 'package:refract/domain/version.dart';
import 'package:test/test.dart';

void main() {
  test('app version constant matches pubspec and release link', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('version: $kAppVersion\n'));
    expect(kAppVersion, matches(RegExp(r'^\d+\.\d+\.\d+$')));
    expect(kAppVersionLabel, 'v$kAppVersion');
    expect(kAppVersionReleaseUrl, endsWith('/releases/tag/v$kAppVersion'));
  });
}
