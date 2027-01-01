import 'dart:convert';
import 'dart:js_interop';

import '../domain/models.dart';

typedef DownloadProgress = void Function(String stage, String detail);

class CompileOutcome {
  const CompileOutcome({required this.success, this.pdfUrl, this.bytes = 0, this.log = '', this.error = ''});

  final bool success;
  final String? pdfUrl;
  final int bytes;
  final String log;
  final String error;
}

@JS('RefractCompiler.compile')
external JSPromise<JSString> _compileRaw(JSString request, JSFunction onEvent);

@JS('RefractCompiler.reset')
external void _resetRaw();

Future<CompileOutcome> compileProject(
  Project project, {
  String engine = 'auto',
  DownloadProgress? onProgress,
}) async {
  final files = <String, Object>{};
  for (final file in project.files.values) {
    files[file.path] = file.isBinary ? {'base64': file.content} : {'text': file.content};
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
      return const CompileOutcome(success: false, error: 'The compiler returned an unreadable response.');
    }
    final map = Map<String, dynamic>.from(decoded);
    final success = map['success'] == true;
    return CompileOutcome(
      success: success,
      pdfUrl: success ? map['pdfUrl']?.toString() : null,
      bytes: (map['bytes'] as num?)?.toInt() ?? 0,
      log: (map['log'] ?? '').toString(),
      error: (map['error'] ?? '').toString(),
    );
  } catch (error) {
    return CompileOutcome(
      success: false,
      error: 'The browser compiler could not start. Check your connection, reload the page, and try again. ($error)',
    );
  }
}

void resetCompiler() => _resetRaw();
