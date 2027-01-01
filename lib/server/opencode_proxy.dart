import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

const String openCodeGoUpstream = 'https://opencode.ai/inference/go/openai/v1/chat/completions';
const int openCodeGoMaxBodyChars = 1500000;
final RegExp _sessionPattern = RegExp(r'^[A-Za-z0-9._-]{1,128}$');
final Random _random = Random.secure();

class OpenCodeProxyResponse {
  const OpenCodeProxyResponse({required this.status, required this.contentType, required this.body});

  final int status;
  final String contentType;
  final String body;
}

OpenCodeProxyResponse _jsonError(int status, String message) => OpenCodeProxyResponse(
  status: status,
  contentType: 'application/json; charset=utf-8',
  body: jsonEncode({
    'error': {'message': message},
  }),
);

String _newSessionId() {
  final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
  return 'ses_${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
}

/// Pure-Dart equivalent of the OpenCode Go relay used by Refract.
///
/// Validates the request, attaches a stable `x-opencode-session` header,
/// forwards only the whitelisted chat fields to the fixed upstream, and relays
/// the upstream status/body. API keys are forwarded per request and never stored.
Future<OpenCodeProxyResponse> proxyOpenCodeGo({
  required Map<String, dynamic> payload,
  required String? authorization,
  String? sessionHeader,
  http.Client? client,
}) async {
  final auth = authorization ?? '';
  if (!auth.startsWith('Bearer ') || auth.substring(7).trim().length < 8) {
    return _jsonError(401, 'OpenCode Go API key is missing. Add it in Refract Settings.');
  }
  final model = payload['model'];
  final messages = payload['messages'];
  if (model is! String || model.trim().isEmpty || messages is! List || messages.isEmpty) {
    return _jsonError(400, 'A model and at least one message are required.');
  }
  final forwarded = <String, dynamic>{'model': model.trim(), 'messages': messages};
  final temperature = payload['temperature'];
  if (temperature is num) forwarded['temperature'] = temperature;
  final encodedBody = jsonEncode(forwarded);
  if (encodedBody.length > openCodeGoMaxBodyChars) {
    return _jsonError(413, 'Request body is too large for the OpenCode Go proxy.');
  }

  final suppliedSession = sessionHeader ?? '';
  final session = _sessionPattern.hasMatch(suppliedSession) ? suppliedSession : _newSessionId();
  final owned = client == null;
  final httpClient = client ?? http.Client();
  try {
    final response = await httpClient
        .post(
          Uri.parse(openCodeGoUpstream),
          headers: {
            'Authorization': auth,
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'x-opencode-session': session,
          },
          body: encodedBody,
        )
        .timeout(const Duration(seconds: 90));
    return OpenCodeProxyResponse(
      status: response.statusCode,
      contentType: response.headers['content-type'] ?? 'application/json; charset=utf-8',
      body: response.body,
    );
  } on TimeoutException {
    return _jsonError(502, 'OpenCode Go is unreachable right now. Try again in a moment.');
  } catch (_) {
    return _jsonError(502, 'OpenCode Go is unreachable right now. Try again in a moment.');
  } finally {
    if (owned) httpClient.close();
  }
}
