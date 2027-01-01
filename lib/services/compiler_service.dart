import 'dart:convert';
import 'dart:js_interop';

import '../domain/latex_compat.dart';
import '../domain/models.dart';

typedef DownloadProgress = void Function(String stage, String detail);

class CompileOutcome {
  const CompileOutcome({
    required this.success,
    this.pdfUrl,
    this.bytes = 0,
    this.log = '',
    this.error = '',
    this.warning = '',
    this.engineUsed = '',
  });

  final bool success;
  final String? pdfUrl;
  final int bytes;
  final String log;
  final String error;

  /// Non-fatal notice, e.g. a pdfLaTeX compatibility fallback was used.
  final String warning;
  final String engineUsed;

  CompileOutcome withWarning(String message, {String? engine}) => CompileOutcome(
    success: success,
    pdfUrl: pdfUrl,
    bytes: bytes,
    log: log,
    error: error,
    warning: message,
    engineUsed: engine ?? engineUsed,
  );
}

@JS('RefractCompiler.compile')
external JSPromise<JSString> _compileRaw(JSString request, JSFunction onEvent);

@JS('RefractCompiler.reset')
external void _resetRaw();

Future<CompileOutcome> _invokeCompiler(
  Project project, {
  required String engine,
  String? overrideMainContent,
  DownloadProgress? onProgress,
}) async {
  final files = <String, Object>{};
  for (final file in project.files.values) {
    if (file.path == project.mainFile && overrideMainContent != null) {
      files[file.path] = {'text': overrideMainContent};
    } else {
      files[file.path] = file.isBinary ? {'base64': file.content} : {'text': file.content};
    }
  }
  final request = jsonEncode({'mainFile': project.mainFile, 'engine': engine, 'files': files});
  final handler = ((JSString raw) {
    try {
      final event = jsonDecode(raw.toDart);
      if (event is Map && event['type'] == 'progress') {
        final stage = (event['stage'] ?? '').toString();
        final detail = (event['detail'] ?? '').toString();
        if (detail.isNotEmpty) onProgress?.call(stage, detail);
      }
    } catch (_) {
      // Ignore malformed progress notifications; the compile result still arrives.
    }
  }).toJS;
  try {
    final response = await _compileRaw(request.toJS, handler).toDart;
    final decoded = jsonDecode(response.toDart);
    if (decoded is! Map) {
      return CompileOutcome(success: false, error: 'The compiler returned an unreadable response.', engineUsed: engine);
    }
    final map = Map<String, dynamic>.from(decoded);
    final success = map['success'] == true;
    return CompileOutcome(
      success: success,
      pdfUrl: success ? map['pdfUrl']?.toString() : null,
      bytes: (map['bytes'] as num?)?.toInt() ?? 0,
      log: (map['log'] ?? '').toString(),
      error: (map['error'] ?? '').toString(),
      engineUsed: engine,
    );
  } catch (error) {
    return CompileOutcome(
      success: false,
      error: 'The browser compiler could not start. Check your connection, reload the page, and try again. ($error)',
      engineUsed: engine,
    );
  }
}

/// Compiles a project with the best available engine.
///
/// - `auto` uses pdfLaTeX (best compatibility). Documents that rely on
///   XeLaTeX-only font setup are converted with a pdfLaTeX compatibility shim.
/// - `pdflatex` compiles as-is.
/// - `xelatex` tries XeLaTeX first. The Siglum browser build currently fails to
///   initialize XeTeX's font database; in that case Refract automatically
///   retries with pdfLaTeX (plus the compatibility shim when needed).
Future<CompileOutcome> compileProject(
  Project project, {
  String engine = 'auto',
  DownloadProgress? onProgress,
}) async {
  final main = project.files[project.mainFile];
  if (main == null || main.isBinary) {
    return CompileOutcome(
      success: false,
      error: 'Main file "${project.mainFile}" is missing or is not a text file.',
      engineUsed: engine,
    );
  }

  if (engine == 'auto') {
    if (!needsXelatexCompatibility(main.content)) {
      return _invokeCompiler(project, engine: 'pdflatex', onProgress: onProgress);
    }
    final compat = makePdfLatexCompatible(main.content);
    if (!compat.changed) {
      return _invokeCompiler(project, engine: 'pdflatex', onProgress: onProgress);
    }
    onProgress?.call('compat', 'Adapting XeLaTeX font setup for pdfLaTeX');
    final outcome = await _invokeCompiler(
      project,
      engine: 'pdflatex',
      overrideMainContent: compat.source,
      onProgress: onProgress,
    );
    if (outcome.success) {
      return outcome.withWarning(
        'Compiled with pdfLaTeX. XeLaTeX font setup was adapted automatically (${compat.summary}).',
        engine: 'pdflatex-compat',
      );
    }
    return CompileOutcome(
      success: false,
      log: outcome.log,
      error:
          'This document uses XeLaTeX-only features that pdfLaTeX compatibility mode could not reproduce (${compat.summary}).\n'
          '${outcome.error.trim().isEmpty ? 'pdfLaTeX reported an unknown error.' : outcome.error.trim()}',
      engineUsed: 'pdflatex-compat',
    );
  }

  if (engine == 'xelatex') {
    final xeOutcome = await _invokeCompiler(project, engine: 'xelatex', onProgress: onProgress);
    if (xeOutcome.success) return xeOutcome;
    if (!isXelatexEngineFailure(error: xeOutcome.error, log: xeOutcome.log)) return xeOutcome;

    // XeTeX could not start (font database failure in the browser build). Adapt and retry.
    final compat = makePdfLatexCompatible(main.content);
    onProgress?.call('compat', 'XeLaTeX font engine failed — compiling with pdfLaTeX');
    final fallback = await _invokeCompiler(
      project,
      engine: 'pdflatex',
      overrideMainContent: compat.changed ? compat.source : null,
      onProgress: onProgress,
    );
    if (fallback.success) {
      return fallback.withWarning(
        'XeLaTeX could not start in this browser build, so Refract compiled with pdfLaTeX'
        '${compat.changed ? ' after adapting XeLaTeX font setup (${compat.summary})' : ''}.',
        engine: 'pdflatex-fallback',
      );
    }
    return CompileOutcome(
      success: false,
      log: fallback.log.isNotEmpty ? fallback.log : xeOutcome.log,
      error:
          'XeLaTeX could not start in this browser build (its font database is unavailable), and the pdfLaTeX fallback also failed.\n'
          '${fallback.error.trim().isEmpty ? 'pdfLaTeX reported an unknown error.' : fallback.error.trim()}',
      engineUsed: 'pdflatex-fallback',
    );
  }

  return _invokeCompiler(project, engine: 'pdflatex', onProgress: onProgress);
}

void resetCompiler() => _resetRaw();
