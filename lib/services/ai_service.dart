import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/ai_providers.dart';
import '../domain/models.dart';

class AiServiceException implements Exception {
  const AiServiceException(this.message);

  final String message;

  @override
  String toString() => message;
}

class AiHttpRequest {
  const AiHttpRequest({required this.uri, required this.headers, required this.body, required this.provider});

  final Uri uri;
  final Map<String, String> headers;
  final Map<String, dynamic> body;
  final AiProviderPreset provider;
}

String _trimSlash(String value) {
  var base = value.trim();
  while (base.endsWith('/')) {
    base = base.substring(0, base.length - 1);
  }
  return base;
}

Uri aiEndpoint(String baseUrl, AiProviderPreset provider) {
  final base = _trimSlash(baseUrl);
  switch (provider.protocol) {
    case AiProtocol.openaiChat:
      if (base.endsWith('/chat/completions')) return Uri.parse(base);
      return Uri.parse('$base/chat/completions');
    case AiProtocol.anthropicMessages:
      if (base.endsWith('/messages')) return Uri.parse(base);
      if (base.endsWith('/v1')) return Uri.parse('$base/messages');
      return Uri.parse('$base/v1/messages');
    case AiProtocol.opencodeGoProxy:
      return Uri.parse(base);
  }
}

String openCodeSessionHeader(String sessionId) {
  final trimmed = sessionId.trim();
  if (trimmed.startsWith('ses_')) return trimmed;
  return 'ses_$trimmed';
}

AiHttpRequest buildAiHttpRequest({
  required AppSettings settings,
  required List<Map<String, String>> messages,
  required String sessionId,
  String proxyOrigin = '',
}) {
  final provider = settings.provider;
  final model = settings.aiModel.trim().isEmpty ? provider.defaultModel : settings.aiModel.trim();
  final key = settings.aiApiKey.trim();
  switch (provider.protocol) {
    case AiProtocol.openaiChat:
      return AiHttpRequest(
        uri: aiEndpoint(settings.aiBaseUrl, provider),
        headers: {
          'Authorization': 'Bearer $key',
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: {
          'model': model,
          'messages': messages,
        },
        provider: provider,
      );
    case AiProtocol.anthropicMessages:
      final systemParts = <String>[];
      final conversation = <Map<String, String>>[];
      for (final message in messages) {
        final role = message['role'] ?? 'user';
        final content = message['content'] ?? '';
        if (role == 'system') {
          systemParts.add(content);
        } else {
          conversation.add({'role': role == 'assistant' ? 'assistant' : 'user', 'content': content});
        }
      }
      return AiHttpRequest(
        uri: aiEndpoint(settings.aiBaseUrl, provider),
        headers: {
          'x-api-key': key,
          'anthropic-version': '2026-10-21',
          'anthropic-dangerous-direct-browser-access': 'true',
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: {
          'model': model,
          'max_tokens': 4096,
          if (systemParts.isNotEmpty) 'system': systemParts.join('\n\n'),
          'messages': conversation,
        },
        provider: provider,
      );
    case AiProtocol.opencodeGoProxy:
      final origin = _trimSlash(proxyOrigin);
      return AiHttpRequest(
        uri: Uri.parse('$origin/api/ai/opencode-go'),
        headers: {
          'Authorization': 'Bearer $key',
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          'x-opencode-session': openCodeSessionHeader(sessionId),
        },
        body: {
          'model': model,
          'messages': messages,
          'session': openCodeSessionHeader(sessionId),
        },
        provider: provider,
      );
  }
}

String extractAiResponseContent(AiProviderPreset provider, Map<String, dynamic> body) {
  if (provider.protocol == AiProtocol.anthropicMessages) {
    final content = body['content'];
    if (content is List) {
      final buffer = StringBuffer();
      for (final block in content) {
        if (block is Map && block['type'] == 'text' && block['text'] is String) {
          buffer.write(block['text']);
        }
      }
      final text = buffer.toString();
      if (text.trim().isNotEmpty) return text;
    }
    throw const AiServiceException('Claude returned no text. Try again or pick another model in Settings.');
  }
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

String _providerError(AiProviderPreset provider, int status, String bodyText) {
  String detail = '';
  try {
    final decoded = jsonDecode(bodyText);
    if (decoded is Map) {
      final error = decoded['error'];
      if (error is Map && error['message'] != null) {
        detail = error['message'].toString();
      } else if (error is String) {
        detail = error;
      } else if (decoded['message'] != null) {
        detail = decoded['message'].toString();
      }
    }
  } catch (_) {
    detail = bodyText.replaceAll(RegExp(r'<[^>]*>'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  }
  if (detail.length > 220) detail = '${detail.substring(0, 220)}…';
  final suffix = detail.isEmpty ? '' : ': $detail';

  if (provider.id == 'opencode-go') {
    if (status == 404) {
      return 'OpenCode Go proxy was not found (404). Use the bundled Refract server (/api/ai/opencode-go) or pick ChatGPT or Claude in Settings.';
    }
    if (status == 401) return 'OpenCode Go rejected the API key (401). Check it in Settings.';
    if (status == 402 || status == 403) {
      return 'OpenCode Go refused the request ($status). Check that your Go subscription is active in the OpenCode Console$suffix';
    }
    if (status == 429) return 'OpenCode Go is rate-limiting requests (429). Try again in a moment.';
    if (status >= 500) {
      return 'OpenCode Go had a server error ($status)$suffix. This is usually temporary — click Retry, or try another model in Settings.';
    }
    return 'OpenCode Go request failed ($status)$suffix';
  }

  switch (status) {
    case 401:
    case 403:
      return '${provider.label} rejected the API key ($status). Check it in Settings.';
    case 404:
      return '${provider.label} could not find that model or endpoint (404). Check the model name and base URL in Settings.$suffix';
    case 429:
      return '${provider.label} is rate-limiting requests (429). Try again in a moment.$suffix';
    default:
      return '${provider.label} request failed ($status)$suffix';
  }
}

Future<String> requestAiCompletion({
  required AppSettings settings,
  required List<Map<String, String>> messages,
  String sessionId = 'ses_refract',
  String proxyOrigin = '',
  http.Client? client,
  void Function(String model, bool fallback)? onModel,
}) async {
  if (!settings.isAiConfigured) {
    throw const AiServiceException('Add an API key in Settings to use a hosted AI model.');
  }
  final request = buildAiHttpRequest(
    settings: settings,
    messages: messages,
    sessionId: sessionId,
    proxyOrigin: proxyOrigin,
  );
  if (!request.uri.hasScheme || request.uri.host.isEmpty) {
    throw AiServiceException(
      'The ${request.provider.label} endpoint URL is not valid. Check the base URL in Settings.',
    );
  }
  final owned = client == null;
  final httpClient = client ?? http.Client();
  try {
    final response = await httpClient
        .post(request.uri, headers: request.headers, body: jsonEncode(request.body))
        .timeout(const Duration(seconds: 100));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AiServiceException(_providerError(request.provider, response.statusCode, response.body));
    }
    final routedModel = (response.headers['x-refract-model'] ?? response.headers['X-Refract-Model'] ?? '').trim();
    final usedFallback =
        response.headers['x-refract-fallback'] == 'true' || response.headers['X-Refract-Fallback'] == 'true';
    if (routedModel.isNotEmpty) onModel?.call(routedModel, usedFallback);
    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      throw AiServiceException('${request.provider.label} returned a response that was not JSON.');
    }
    if (decoded is! Map) throw AiServiceException('${request.provider.label} returned an unexpected response.');
    return extractAiResponseContent(request.provider, Map<String, dynamic>.from(decoded));
  } on AiServiceException {
    rethrow;
  } on TimeoutException {
    throw AiServiceException(
      'The ${request.provider.label} request timed out. Try a shorter request or check the provider status.',
    );
  } catch (_) {
    throw AiServiceException(
      'Could not reach ${request.provider.label}. Check your connection${request.provider.protocol == AiProtocol.opencodeGoProxy ? ', the /api/ai/opencode-go proxy,' : ' and base URL in Settings,'} and try again.',
    );
  } finally {
    if (owned) httpClient.close();
  }
}

// ---------------------------------------------------------------------------
// Model listing
// ---------------------------------------------------------------------------

class ModelListRequest {
  const ModelListRequest({required this.uri, required this.headers, required this.provider});

  final Uri uri;
  final Map<String, String> headers;
  final AiProviderPreset provider;
}

Uri aiModelsEndpoint(String baseUrl, AiProviderPreset provider) {
  if (provider.protocol == AiProtocol.opencodeGoProxy) {
    return Uri.parse('https://opencode.ai/inference/go/v1/models');
  }
  var base = _trimSlash(baseUrl);
  if (provider.protocol == AiProtocol.openaiChat) {
    if (base.endsWith('/chat/completions')) base = base.substring(0, base.length - '/chat/completions'.length);
    final uri = Uri.parse('$base/models');
    return uri;
  }
  if (base.endsWith('/messages')) base = base.substring(0, base.length - '/messages'.length);
  final path = base.endsWith('/v1') ? '$base/models' : '$base/v1/models';
  return Uri.parse(path).replace(queryParameters: {'limit': '100'});
}

ModelListRequest buildModelListRequest({required AppSettings settings}) {
  final provider = settings.provider;
  final key = settings.aiApiKey.trim();
  if (key.isEmpty && provider.protocol != AiProtocol.opencodeGoProxy) {
    throw AiServiceException('Add an API key first to fetch models from ${provider.label}.');
  }
  switch (provider.protocol) {
    case AiProtocol.openaiChat:
      return ModelListRequest(
        uri: aiModelsEndpoint(settings.aiBaseUrl, provider),
        headers: {
          'Authorization': 'Bearer $key',
          'Accept': 'application/json',
        },
        provider: provider,
      );
    case AiProtocol.anthropicMessages:
      return ModelListRequest(
        uri: aiModelsEndpoint(settings.aiBaseUrl, provider),
        headers: {
          'x-api-key': key,
          'anthropic-version': '2026-10-21',
          'anthropic-dangerous-direct-browser-access': 'true',
          'Accept': 'application/json',
        },
        provider: provider,
      );
    case AiProtocol.opencodeGoProxy:
      return ModelListRequest(
        uri: aiModelsEndpoint(settings.aiBaseUrl, provider),
        headers: {
          if (key.isNotEmpty) 'Authorization': 'Bearer $key',
          'Accept': 'application/json',
        },
        provider: provider,
      );
  }
}

List<String> parseModelList(AiProviderPreset provider, Map<String, dynamic> body) {
  final data = body['data'];
  if (data is! List) {
    final error = body['error'];
    if (error is Map && error['message'] != null) throw AiServiceException(error['message'].toString());
    throw AiServiceException('${provider.label} returned an unexpected model list.');
  }
  final seen = <String>{};
  final ids = <String>[];
  final excluded = RegExp(
    r'embedding|moderation|whisper|tts|dall-e|audio|realtime|transcribe|image|sora|computer-use|codex',
    caseSensitive: false,
  );
  for (final raw in data) {
    if (raw is! Map) continue;
    final id = (raw['id'] ?? '').toString().trim();
    if (id.isEmpty) continue;
    if (provider.id == 'opencode-go') {
      final type = (raw['type'] ?? '').toString().toLowerCase();
      if (type.isNotEmpty && type != 'chat') continue;
    }
    if (provider.id == 'chatgpt' && excluded.hasMatch(id)) continue;
    if (seen.add(id)) ids.add(id);
    if (ids.length >= 200) break;
  }
  if (ids.isEmpty && provider.id == 'chatgpt') {
    // If OpenAI introduces a new chat family, fall back to every ID rather than hiding the catalog.
    for (final raw in data) {
      if (raw is! Map) continue;
      final id = (raw['id'] ?? '').toString().trim();
      if (id.isNotEmpty && seen.add(id)) ids.add(id);
      if (ids.length >= 200) break;
    }
  }
  if (ids.isEmpty) throw AiServiceException('${provider.label} returned no usable chat models.');
  return ids;
}

Future<List<String>> listAiModels({required AppSettings settings, http.Client? client}) async {
  final request = buildModelListRequest(settings: settings);
  final owned = client == null;
  final httpClient = client ?? http.Client();
  try {
    final response = await httpClient.get(request.uri, headers: request.headers).timeout(const Duration(seconds: 30));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = _providerError(request.provider, response.statusCode, response.body);
      throw AiServiceException('Could not fetch models: $message');
    }
    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      throw AiServiceException('${request.provider.label} returned a model list that was not JSON.');
    }
    if (decoded is! Map) throw AiServiceException('${request.provider.label} returned an unexpected model list.');
    return parseModelList(request.provider, Map<String, dynamic>.from(decoded));
  } on AiServiceException {
    rethrow;
  } on TimeoutException {
    throw AiServiceException('Fetching models from ${request.provider.label} timed out. Try again.');
  } catch (_) {
    throw AiServiceException(
      'Could not fetch models from ${request.provider.label}. Check your connection and API key${request.provider.protocol == AiProtocol.openaiChat || request.provider.protocol == AiProtocol.anthropicMessages ? '; if your browser blocks a custom gateway, enter the model ID manually' : ''}.',
    );
  } finally {
    if (owned) httpClient.close();
  }
}
