import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/models.dart';

class AiServiceException implements Exception {
  const AiServiceException(this.message);

  final String message;

  @override
  String toString() => message;
}

String chatCompletionsUrl(String baseUrl) {
  var base = baseUrl.trim();
  while (base.endsWith('/')) {
    base = base.substring(0, base.length - 1);
  }
  if (base.endsWith('/chat/completions')) return base;
  return '$base/chat/completions';
}

String _extractContent(Map<String, dynamic> body) {
  final choices = body['choices'];
  if (choices is! List || choices.isEmpty) {
    final error = body['error'];
    if (error is Map && error['message'] != null) throw AiServiceException(error['message'].toString());
    throw const AiServiceException('The AI provider returned no choices.');
  }
  final first = choices.first;
  if (first is! Map) throw const AiServiceException('The AI provider returned an unexpected response.');
  final message = first['message'];
  if (message is! Map) throw const AiServiceException('The AI provider returned no message.');
  final content = message['content'];
  if (content is String) return content;
  if (content is List) {
    final buffer = StringBuffer();
    for (final part in content) {
      if (part is Map && part['text'] is String) buffer.write(part['text']);
    }
    return buffer.toString();
  }
  throw const AiServiceException('The AI provider returned an empty message.');
}

String _errorForStatus(int status, String bodyText) {
  String detail = '';
  try {
    final decoded = jsonDecode(bodyText);
    if (decoded is Map) {
      final error = decoded['error'];
      if (error is Map && error['message'] != null) {
        detail = error['message'].toString();
      } else if (decoded['message'] != null) {
        detail = decoded['message'].toString();
      }
    }
  } catch (_) {
    detail = bodyText.trim();
  }
  if (detail.length > 220) detail = '${detail.substring(0, 220)}…';
  switch (status) {
    case 401:
    case 403:
      return 'The API key was rejected ($status). Check it in Settings.';
    case 404:
      return 'The model or endpoint was not found (404). Check the model name and base URL in Settings.';
    case 429:
      return 'The AI provider is rate-limiting requests (429). Try again in a moment.';
    default:
      return 'AI request failed ($status)${detail.isEmpty ? '' : ': $detail'}';
  }
}

Future<String> requestAiCompletion({
  required AppSettings settings,
  required List<Map<String, String>> messages,
  http.Client? client,
}) async {
  if (!settings.isAiConfigured) {
    throw const AiServiceException('Add an API key in Settings to use a hosted AI model.');
  }
  final uri = Uri.tryParse(chatCompletionsUrl(settings.aiBaseUrl));
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
    throw const AiServiceException('The AI base URL is not valid. Use a URL such as https://api.openai.com/v1.');
  }
  final owned = client == null;
  final httpClient = client ?? http.Client();
  try {
    final response = await httpClient
        .post(
          uri,
          headers: {
            'Authorization': 'Bearer ${settings.aiApiKey.trim()}',
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode({
            'model': settings.aiModel.trim(),
            'messages': messages,
            'temperature': 0.2,
          }),
        )
        .timeout(const Duration(seconds: 100));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AiServiceException(_errorForStatus(response.statusCode, response.body));
    }
    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      throw const AiServiceException('The AI provider returned a response that was not JSON.');
    }
    if (decoded is! Map) throw const AiServiceException('The AI provider returned an unexpected response.');
    return _extractContent(Map<String, dynamic>.from(decoded));
  } on AiServiceException {
    rethrow;
  } on TimeoutException {
    throw const AiServiceException('The AI request timed out. Try a shorter request or check the provider status.');
  } catch (_) {
    throw const AiServiceException('Could not reach the AI provider. Check your connection and base URL in Settings.');
  } finally {
    if (owned) httpClient.close();
  }
}
