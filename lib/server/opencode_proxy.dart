import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

const String openCodeGoUpstream = 'https://opencode.ai/inference/go/openai/v1/chat/completions';
const int openCodeGoMaxBodyChars = 1500000;

/// Models tried in order when the requested OpenCode Go model returns a
/// transient upstream failure. Live checks in January 2027 showed several
/// hosted models (for example `glm-5.3`, `kimi-k3.1-pro`, `deepseek-v4.1-flash`)
/// intermittently answering with `{"code":"server_error","message":"Server Error"}`,
/// while these models answered reliably with the same full-project context.
const List<String> openCodeGoFallbackModels = [
  'gpt-6-luna',
  'gpt-5.6-luna',
  'gemini-4-argon',
  'claude-haiku-5-5',
  'grok-4.7',
];
final RegExp _sessionPattern = RegExp(r'^[A-Za-z0-9._-]{1,128}$');
final Random _random = Random.secure();

class OpenCodeProxyResponse {
  const OpenCodeProxyResponse({
    required this.status,
    required this.contentType,
    required this.body,
    this.stream,
    this.model = '',
    this.requestedModel = '',
    this.fallback = false,
  });

  final int status;
  final String contentType;

  /// Buffered body for non-streaming responses (empty when [stream] is set).
  final String body;

  /// Byte stream relayed to the client for server-sent-events responses.
  final Stream<List<int>>? stream;

  /// The model that produced this response (equals [requestedModel] unless a
  /// fallback model was used).
  final String model;
  final String requestedModel;
  final bool fallback;
}

/// True when an upstream response means the model is unusable right now and
/// trying the next fallback model is worthwhile. Auth, quota, rate-limit and
/// ordinary validation failures are not retried.
bool shouldFallbackOpenCodeResponse(int status, String body) {
  if (status == 500 || status == 502 || status == 503 || status == 504) return true;
  if (status == 400 && body.contains('hosted outside Europe')) return true;
  return false;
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
/// the upstream status/body. When the requested model fails with a transient
/// upstream error, the proxy retries with [fallbackModels] and reports which
/// model answered. With `stream: true` and an SSE upstream response the bytes
/// are passed through without buffering. API keys are forwarded per request and
/// never stored.
Future<OpenCodeProxyResponse> proxyOpenCodeGo({
  required Map<String, dynamic> payload,
  required String? authorization,
  String? sessionHeader,
  http.Client? client,
  List<String> fallbackModels = openCodeGoFallbackModels,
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
  final requestedModel = model.trim();
  final wantsStream = payload['stream'] == true;
  final temperature = payload['temperature'];
  final suppliedSession = sessionHeader ?? '';
  final session = _sessionPattern.hasMatch(suppliedSession) ? suppliedSession : _newSessionId();

  final candidates = <String>[
    requestedModel,
    ...fallbackModels.where((candidate) => candidate.trim().isNotEmpty && candidate.trim() != requestedModel),
  ];
  final owned = client == null;
  final httpClient = client ?? http.Client();
  var keepClientOpen = false;
  try {
    for (var index = 0; index < candidates.length; index++) {
      final candidate = candidates[index];
      final forwarded = <String, dynamic>{
        'model': candidate,
        'messages': messages,
        if (temperature is num) 'temperature': temperature,
        if (wantsStream) 'stream': true,
      };
      final encodedBody = jsonEncode(forwarded);
      if (encodedBody.length > openCodeGoMaxBodyChars) {
        return _jsonError(413, 'Request body is too large for the OpenCode Go proxy.');
      }
      final request = http.Request('POST', Uri.parse(openCodeGoUpstream))
        ..headers.addAll({
          'Authorization': auth,
          'Content-Type': 'application/json',
          'Accept': wantsStream ? 'text/event-stream' : 'application/json',
          'x-opencode-session': session,
        })
        ..body = encodedBody;
      final response = await httpClient.send(request).timeout(const Duration(seconds: 90));
      final contentType =
          response.headers['content-type'] ??
          (wantsStream ? 'text/event-stream; charset=utf-8' : 'application/json; charset=utf-8');
      final fallback = candidate != requestedModel;
      final success = response.statusCode >= 200 && response.statusCode < 300;
      if (success && wantsStream && contentType.toLowerCase().contains('text/event-stream')) {
        if (owned) keepClientOpen = true;
        final stream = owned ? _closeAfter(response.stream, httpClient) : response.stream;
        return OpenCodeProxyResponse(
          status: response.statusCode,
          contentType: contentType,
          body: '',
          stream: stream,
          model: candidate,
          requestedModel: requestedModel,
          fallback: fallback,
        );
      }
      final body = await response.stream.bytesToString().timeout(const Duration(seconds: 90));
      if (index < candidates.length - 1 && shouldFallbackOpenCodeResponse(response.statusCode, body)) {
        continue;
      }
      return OpenCodeProxyResponse(
        status: response.statusCode,
        contentType: contentType,
        body: body,
        model: candidate,
        requestedModel: requestedModel,
        fallback: fallback,
      );
    }
    return _jsonError(502, 'OpenCode Go is unreachable right now. Try again in a moment.');
  } on TimeoutException {
    return _jsonError(502, 'OpenCode Go is unreachable right now. Try again in a moment.');
  } catch (_) {
    return _jsonError(502, 'OpenCode Go is unreachable right now. Try again in a moment.');
  } finally {
    if (owned && !keepClientOpen) httpClient.close();
  }
}

Stream<List<int>> _closeAfter(Stream<List<int>> inner, http.Client client) async* {
  try {
    yield* inner;
  } finally {
    client.close();
  }
}
