import 'dart:io';

/// Files whose contents or timestamps identify a client build. Any change to
/// one of them produces a new query-string version in `index.html`, so shared
/// caches (Cloudflare, browsers) cannot serve a previous deploy's assets.
const List<String> _buildIdFiles = [
  'index.html',
  'app.css',
  'landing.css',
  'main.client.dart.js',
  'compiler/bridge.js',
  'compiler/worker.js',
];

/// Computes a short stable FNV-1a hash over the build's static asset stats.
String computeBuildId(String dir) {
  final buffer = StringBuffer();
  for (final relative in _buildIdFiles) {
    final file = File('$dir/$relative');
    if (!file.existsSync()) continue;
    final stat = file.statSync();
    buffer.write('$relative:${stat.size}:${stat.modified.microsecondsSinceEpoch};');
  }
  var hash = 0x811c9dc5;
  for (final unit in buffer.toString().codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}

final RegExp _localJsOrCss = RegExp(r'''(src|href)="((?!https?:|//|#|mailto:|data:)[^"]+\.(?:js|css))"''');

/// Adds `?v=<buildId>` to local JS/CSS references and exposes the id so the
/// compiler bridge can version its worker URL too.
String versionIndexHtml(String html, String buildId) {
  if (html.contains('window.REFRACT_BUILD')) return html;
  final versioned = html.replaceAllMapped(_localJsOrCss, (match) => '${match[1]}="${match[2]}?v=$buildId"');
  const anchor = '<script defer src="compiler/bridge.js';
  final index = versioned.indexOf(anchor);
  final tag = '<script>window.REFRACT_BUILD = "$buildId";</script>\n    ';
  if (index == -1) return '$tag$versioned';
  return versioned.replaceRange(index, index, tag);
}
