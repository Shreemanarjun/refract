/// Parsing helpers for streamed AI responses.
///
/// Refract asks models for a strict `{reply, edits}` JSON object. Providers can
/// stream that JSON token by token; [streamingReplyText] extracts just the
/// human-readable `reply` string as it arrives so the chat bubble shows prose
/// instead of raw JSON. Once the stream completes the full payload is parsed by
/// `parseAiResponse` as usual.
library;

/// Decodes an OpenAI-compatible SSE `chat.completion.chunk` event into text.
String openAiStreamDelta(Map<String, dynamic> event) {
  final choices = event['choices'];
  if (choices is! List || choices.isEmpty) return '';
  final first = choices.first;
  if (first is! Map) return '';
  final delta = first['delta'];
  if (delta is Map) {
    final text = _contentText(delta['content']);
    if (text.isNotEmpty) return text;
  }
  final message = first['message'];
  if (message is Map) return _contentText(message['content']);
  return '';
}

/// Decodes an Anthropic Messages SSE event into text.
String claudeStreamDelta(Map<String, dynamic> event) {
  final type = event['type'];
  if (type == 'content_block_delta') {
    final delta = event['delta'];
    if (delta is Map && delta['type'] == 'text_delta' && delta['text'] is String) {
      return delta['text'] as String;
    }
  }
  if (type == 'content_block_start') {
    final block = event['content_block'];
    if (block is Map && block['type'] == 'text' && block['text'] is String) {
      return block['text'] as String;
    }
  }
  return '';
}

String _contentText(Object? content) {
  if (content is String) return content;
  if (content is List) {
    final buffer = StringBuffer();
    for (final part in content) {
      if (part is Map && part['text'] is String) buffer.write(part['text']);
    }
    return buffer.toString();
  }
  return '';
}

/// Returns an error message embedded in a streamed event, if any.
String? streamErrorMessage(Map<String, dynamic> event) {
  final error = event['error'];
  if (error is Map && error['message'] != null) return error['message'].toString();
  if (error is String && error.isNotEmpty) return error;
  if (event['type'] == 'error' && event['message'] != null) return event['message'].toString();
  return null;
}

/// Incrementally decodes server-sent-events text into `data:` payloads.
class SseDecoder {
  final List<String> _data = [];

  /// Feeds one line. Returns the joined data payload when a blank line ends an
  /// event (or null while the event is still open).
  String? addLine(String line) {
    if (line.isEmpty) return flush();
    if (line.startsWith(':')) return null;
    if (line.startsWith('data:')) {
      var value = line.substring(5);
      if (value.startsWith(' ')) value = value.substring(1);
      _data.add(value);
    }
    return null;
  }

  /// Completes any pending event at the end of a stream.
  String? flush() {
    if (_data.isEmpty) return null;
    final payload = _data.join('\n');
    _data.clear();
    return payload;
  }
}

/// Extracts the visible `reply` text from a partial (or complete) model output.
///
/// Falls back to showing plain text when the model is not emitting JSON.
String streamingReplyText(String raw) {
  final trimmedLeft = raw.replaceFirst(RegExp(r'^\s+'), '');
  if (trimmedLeft.isEmpty) return '';
  var body = trimmedLeft;
  if (body.startsWith('```')) {
    final newline = body.indexOf('\n');
    if (newline == -1) return '';
    body = body.substring(newline + 1);
    if (!body.replaceFirst(RegExp(r'^\s+'), '').startsWith('{')) {
      return raw.trimLeft();
    }
  }
  if (!body.startsWith('{')) return raw.trimLeft();

  final key = RegExp(r'"reply"\s*:\s*"').firstMatch(body);
  if (key == null) return '';
  return _decodeJsonStringPrefix(body, key.end);
}

String _decodeJsonStringPrefix(String source, int start) {
  final buffer = StringBuffer();
  var i = start;
  final length = source.length;
  while (i < length) {
    final unit = source.codeUnitAt(i);
    if (unit == 0x22) break; // closing quote
    if (unit != 0x5c) {
      buffer.writeCharCode(unit);
      i += 1;
      continue;
    }
    if (i + 1 >= length) break; // incomplete escape
    final escape = source.codeUnitAt(i + 1);
    switch (escape) {
      case 0x22:
      case 0x5c:
      case 0x2f:
        buffer.writeCharCode(escape);
        i += 2;
      case 0x62:
        buffer.writeCharCode(0x08);
        i += 2;
      case 0x66:
        buffer.writeCharCode(0x0c);
        i += 2;
      case 0x6e:
        buffer.writeCharCode(0x0a);
        i += 2;
      case 0x72:
        buffer.writeCharCode(0x0d);
        i += 2;
      case 0x74:
        buffer.writeCharCode(0x09);
        i += 2;
      case 0x75:
        if (i + 5 >= length) return buffer.toString(); // incomplete \uXXXX
        final code = int.tryParse(source.substring(i + 2, i + 6), radix: 16);
        if (code == null) {
          i += 2;
          continue;
        }
        if (code >= 0xD800 && code <= 0xDBFF) {
          // High surrogate: need the following low surrogate to decode.
          if (i + 11 >= length) return buffer.toString();
          if (source.codeUnitAt(i + 6) == 0x5c && source.codeUnitAt(i + 7) == 0x75) {
            final low = int.tryParse(source.substring(i + 8, i + 12), radix: 16);
            if (low != null && low >= 0xDC00 && low <= 0xDFFF) {
              buffer.writeCharCode(0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00));
              i += 12;
              continue;
            }
          }
          buffer.writeCharCode(0xFFFD);
          i += 6;
          continue;
        }
        if (code >= 0xDC00 && code <= 0xDFFF) {
          buffer.writeCharCode(0xFFFD);
        } else {
          buffer.writeCharCode(code);
        }
        i += 6;
      default:
        buffer.writeCharCode(escape);
        i += 2;
    }
  }
  return buffer.toString();
}
