import 'dart:io';

import 'package:refract/server/static_site.dart';
import 'package:test/test.dart';

void main() {
  test('versionIndexHtml versions local JS/CSS and leaves external assets alone', () {
    const html = '''<!DOCTYPE html>
<html><head>
<link rel="stylesheet" href="app.css" />
<link rel="stylesheet" href="landing.css" />
<link href="https://fonts.googleapis.com/css2?family=Inter" rel="stylesheet" />
<link rel="icon" href="favicon.svg" />
</head><body>
<script defer src="compiler/bridge.js"></script>
<script defer src="main.client.dart.js"></script>
</body></html>''';
    final versioned = versionIndexHtml(html, 'abc12345');
    expect(versioned, contains('href="app.css?v=abc12345"'));
    expect(versioned, contains('href="landing.css?v=abc12345"'));
    expect(versioned, contains('src="compiler/bridge.js?v=abc12345"'));
    expect(versioned, contains('src="main.client.dart.js?v=abc12345"'));
    expect(versioned, contains('href="https://fonts.googleapis.com/css2?family=Inter"'));
    expect(versioned, isNot(contains('favicon.svg?v=')));
    expect(versioned, contains('<script>window.REFRACT_BUILD = "abc12345";</script>'));
    expect(versioned.indexOf('window.REFRACT_BUILD'), lessThan(versioned.indexOf('compiler/bridge.js')));
    expect(versionIndexHtml(versioned, 'different'), versioned, reason: 'already versioned');
  });

  test('versionIndexHtml handles HTML without the bridge script', () {
    final versioned = versionIndexHtml('<link rel="stylesheet" href="app.css">', 'v1');
    expect(versioned, contains('app.css?v=v1'));
    expect(versioned, startsWith('<script>window.REFRACT_BUILD = "v1";</script>'));
  });

  test('computeBuildId changes when asset size or timestamp changes', () {
    final dir = Directory.systemTemp.createTempSync('refract-build-id-');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/app.css').writeAsStringSync('a');
    File('${dir.path}/main.client.dart.js').writeAsStringSync('code');
    final first = computeBuildId(dir.path);
    expect(first, matches(RegExp(r'^[0-9a-f]{8}$')));
    expect(computeBuildId(dir.path), first);
    File('${dir.path}/app.css').writeAsStringSync('ab');
    final second = computeBuildId(dir.path);
    expect(second, isNot(first));
    final file = File('${dir.path}/main.client.dart.js');
    file.setLastModifiedSync(DateTime.fromMillisecondsSinceEpoch(1700000000000));
    expect(computeBuildId(dir.path), isNot(second));
  });
}
