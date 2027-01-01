import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:refract/domain/ai_stream.dart';
import 'package:refract/domain/models.dart';
import 'package:refract/services/ai_service.dart';
import 'package:test/test.dart';

const List<Map<String, String>> messages = [
  {'role': 'user', 'content': 'Hi'},
];

http.StreamedResponse sseResponse(
  String body, {
  Map<String, String> headers = const {},
  List<List<int>>? chunks,
}) {
  final bytes = chunks ?? [utf8.encode(body)];
  return http.StreamedResponse(
    Stream<List<int>>.fromIterable(bytes),
    200,
    headers: {
      'content-type': 'text/event-stream',
      ...headers,
    },
  );
}

void main() {
  group('Streaming reply extraction', () {
    test('shows plain prose while streaming and ignores trailing JSON keys', () {
      expect(streamingReplyText(''), '');
      expect(streamingReplyText('  '), '');
      expect(streamingReplyText('{"reply": "Hel'), 'Hel');
      expect(streamingReplyText('{"reply":"Hello world","edits":[]}'), 'Hello world');
      expect(streamingReplyText('{"reply":""}'), '');
      expect(streamingReplyText('Plain streamed text'), 'Plain streamed text');
      expect(streamingReplyText('```json\n{"reply":"Fenced reply","edits":[]}\n```'), 'Fenced reply');
      expect(streamingReplyText('```json\n{"reply":"Fenc'), 'Fenc');
    });

    test('decodes JSON escapes, unicode and surrogate pairs incrementally', () {
      expect(
        streamingReplyText(r'{"reply":"Line 1\nLine 2\t\"quoted\" \\ slash"'),
        'Line 1\nLine 2\t"quoted" \\ slash',
      );
      expect(streamingReplyText(r'{"reply":"caf\u00e9 \u2264 3"'), 'café ≤ 3');
      expect(streamingReplyText(r'{"reply":"emoji \uD83D\uDE00!"}'), 'emoji 😀!');
      expect(streamingReplyText(r'{"reply":"split \uD83D'), 'split ');
      expect(streamingReplyText(r'{"reply":"incomplete \u00'), 'incomplete ');
      expect(streamingReplyText('{"reply":"trailing backslash \\'), 'trailing backslash ');
      expect(streamingReplyText('{"edits":[],"reply":"After edits"}'), 'After edits');
      expect(streamingReplyText('{"edits":[{"path":"main.tex"'), '');
    });

    test('extracts OpenAI-compatible deltas and ignores role-only chunks', () {
      expect(openAiStreamDelta({'choices': []}), '');
      expect(
        openAiStreamDelta({
          'choices': [
            {
              'delta': {'role': 'assistant'},
            },
          ],
        }),
        '',
      );
      expect(
        openAiStreamDelta({
          'choices': [
            {
              'delta': {'content': 'Hel'},
            },
          ],
        }),
        'Hel',
      );
      expect(
        openAiStreamDelta({
          'choices': [
            {
              'delta': {
                'content': [
                  {'type': 'text', 'text': 'A'},
                  {'type': 'text', 'text': 'B'},
                ],
              },
            },
          ],
        }),
        'AB',
      );
      expect(
        openAiStreamDelta({
          'choices': [
            {
              'message': {'content': 'fallback'},
            },
          ],
        }),
        'fallback',
      );
      expect(
        openAiStreamDelta({
          'choices': [
            {
              'delta': {'reasoning_content': 'hidden'},
            },
          ],
        }),
        '',
      );
      expect(
        openAiStreamDelta({
          'error': {'message': 'bad'},
        }),
        '',
      );
    });

    test('extracts Claude text deltas and errors', () {
      expect(
        claudeStreamDelta({
          'type': 'content_block_delta',
          'delta': {'type': 'text_delta', 'text': 'Hi'},
        }),
        'Hi',
      );
      expect(
        claudeStreamDelta({
          'type': 'content_block_start',
          'content_block': {'type': 'text', 'text': 'Start'},
        }),
        'Start',
      );
      expect(
        claudeStreamDelta({
          'type': 'message_delta',
          'delta': {'stop_reason': 'end_turn'},
        }),
        '',
      );
      expect(
        claudeStreamDelta({
          'type': 'content_block_delta',
          'delta': {'type': 'input_json_delta', 'partial_json': '{}'},
        }),
        '',
      );
      expect(
        streamErrorMessage({
          'type': 'error',
          'error': {'type': 'overloaded_error', 'message': 'Overloaded'},
        }),
        'Overloaded',
      );
      expect(streamErrorMessage({'type': 'message_stop'}), isNull);
    });

    test('SseDecoder joins multi-line data events and flushes at the end', () {
      final decoder = SseDecoder();
      expect(decoder.addLine(': keepalive'), isNull);
      expect(decoder.addLine('event: message'), isNull);
      expect(decoder.addLine('data: first'), isNull);
      expect(decoder.addLine('data: second'), isNull);
      expect(decoder.addLine(''), 'first\nsecond');
      expect(decoder.addLine(''), isNull);
      expect(decoder.addLine('data: tail'), isNull);
      expect(decoder.flush(), 'tail');
      expect(decoder.flush(), isNull);
    });
  });

  group('buildAiHttpRequest streaming', () {
    test('adds stream flag and SSE Accept header for every provider', () {
      const cases = [
        ('opencode-go', 'https://refract.example', 'glm-5.3'),
        ('chatgpt', 'https://api.openai.com/v1', 'gpt-6.2-sol'),
        ('claude', 'https://api.anthropic.com/v1', 'claude-sonnet-5-6'),
      ];
      for (final (provider, base, model) in cases) {
        final settings = AppSettings(
          aiProvider: provider,
          aiBaseUrl: base,
          aiModel: model,
          aiApiKey: 'secret-key-123',
        );
        final streaming = buildAiHttpRequest(
          settings: settings,
          messages: messages,
          sessionId: 'chat_1',
          proxyOrigin: 'https://refract.example',
          stream: true,
        );
        final plain = buildAiHttpRequest(
          settings: settings,
          messages: messages,
          sessionId: 'chat_1',
          proxyOrigin: 'https://refract.example',
        );
        expect(streaming.body['stream'], isTrue, reason: '$provider sends stream');
        expect(streaming.headers['Accept'], 'text/event-stream');
        expect(plain.body.containsKey('stream'), isFalse, reason: '$provider defaults to non-streaming');
        expect(plain.headers['Accept'], 'application/json');
      }
    });
  });

  group('requestAiCompletionDetailed streaming', () {
    test('streams OpenAI SSE deltas and reports the final content', () async {
      final sse = [
        'data: {"choices":[{"delta":{"role":"assistant"}}]}',
        '',
        'data: {"choices":[{"delta":{"content":"{\\"reply\\":\\"Hel"}}]}',
        '',
        'data: {"choices":[{"delta":{"content":"lo!\\",\\"edits\\":[]}"}}]}',
        '',
        'data: [DONE]',
        '',
        '',
      ].join('\n');
      // Split inside a line to exercise the line splitter across chunks.
      final splitAt = sse.indexOf('Hel') + 1;
      final client = MockClient.streaming((request, bodyStream) async {
        final body = jsonDecode(await bodyStream.bytesToString()) as Map<String, dynamic>;
        expect(body['stream'], isTrue);
        expect(request.headers['accept'], 'text/event-stream');
        return sseResponse(sse, chunks: [utf8.encode(sse.substring(0, splitAt)), utf8.encode(sse.substring(splitAt))]);
      });
      final deltas = <String>[];
      final result = await requestAiCompletionDetailed(
        settings: const AppSettings(aiProvider: 'chatgpt', aiModel: 'gpt-6.2-sol', aiApiKey: 'sk-test'),
        messages: messages,
        client: client,
        stream: true,
        onDelta: deltas.add,
      );
      expect(result.streamed, isTrue);
      expect(result.content, '{"reply":"Hello!","edits":[]}');
      expect(deltas.join(), result.content);
      expect(deltas.length, 2);
      final accumulated = deltas.fold<String>('', (all, d) => all + d);
      expect(streamingReplyText(accumulated), 'Hello!');
    });

    test('streams Claude content_block_delta events and stops on message_stop', () async {
      final sse = [
        'event: message_start',
        'data: {"type":"message_start","message":{"id":"msg_1"}}',
        '',
        'event: content_block_start',
        'data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}',
        '',
        'event: content_block_delta',
        'data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"{\\"reply\\":\\"Hi "}}',
        '',
        'event: content_block_delta',
        'data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"there\\",\\"edits\\":[]}"}}',
        '',
        'event: message_stop',
        'data: {"type":"message_stop"}',
        '',
      ].join('\n');
      final client = MockClient.streaming((request, bodyStream) async {
        final body = jsonDecode(await bodyStream.bytesToString()) as Map<String, dynamic>;
        expect(body['stream'], isTrue);
        return sseResponse(sse, headers: {'x-refract-model': 'claude-haiku-5-5'});
      });
      final deltas = <String>[];
      String? routedModel;
      var routedFallback = true;
      final result = await requestAiCompletionDetailed(
        settings: const AppSettings(aiProvider: 'claude', aiModel: 'claude-sonnet-5-6', aiApiKey: 'sk-ant-test'),
        messages: messages,
        client: client,
        stream: true,
        onDelta: deltas.add,
        onModel: (model, fallback) {
          routedModel = model;
          routedFallback = fallback;
        },
      );
      expect(result.streamed, isTrue);
      expect(result.content, '{"reply":"Hi there","edits":[]}');
      expect(deltas, ['{"reply":"Hi ', 'there","edits":[]}']);
      expect(routedModel, 'claude-haiku-5-5');
      expect(routedFallback, isFalse);
    });

    test('throws when an SSE event carries an error', () async {
      final sse = [
        'event: error',
        'data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}',
        '',
      ].join('\n');
      final client = MockClient.streaming((_, _) async => sseResponse(sse));
      await expectLater(
        requestAiCompletionDetailed(
          settings: const AppSettings(aiProvider: 'claude', aiModel: 'claude-sonnet-5-6', aiApiKey: 'sk-ant-test'),
          messages: messages,
          client: client,
          stream: true,
        ),
        throwsA(predicate((e) => '$e'.contains('Overloaded'))),
      );
    });

    test('falls back to JSON parsing when a provider ignores stream: true', () async {
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['stream'], isTrue);
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {'content': '{"reply":"Whole answer","edits":[]}'},
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final deltas = <String>[];
      final result = await requestAiCompletionDetailed(
        settings: const AppSettings(aiProvider: 'chatgpt', aiModel: 'gpt-6.2-sol', aiApiKey: 'sk-test'),
        messages: messages,
        client: client,
        stream: true,
        onDelta: deltas.add,
      );
      expect(result.streamed, isFalse);
      expect(result.content, '{"reply":"Whole answer","edits":[]}');
      expect(deltas, isEmpty);
    });

    test('reads error bodies before throwing and reports model route headers', () async {
      final errorClient = MockClient.streaming((_, _) async {
        return http.StreamedResponse(
          Stream.value(utf8.encode('{"code":"server_error","message":"Server Error"}')),
          500,
          headers: {'content-type': 'application/json'},
        );
      });
      await expectLater(
        requestAiCompletionDetailed(
          settings: const AppSettings(aiProvider: 'opencode-go', aiModel: 'glm-5.3', aiApiKey: 'oc_key_123456'),
          messages: messages,
          proxyOrigin: 'https://refract.example',
          client: errorClient,
          stream: true,
        ),
        throwsA(predicate((e) => '$e'.contains('OpenCode Go had a server error (500)'))),
      );

      final routedClient = MockClient.streaming((_, _) async {
        return http.StreamedResponse(
          Stream.value(
            utf8.encode(
              'data: {"choices":[{"delta":{"content":"{\\"reply\\":\\"ok\\",\\"edits\\":[]}"}}]}\n\ndata: [DONE]\n\n',
            ),
          ),
          200,
          headers: {
            'content-type': 'text/event-stream',
            'x-refract-model': 'gpt-6-luna',
            'x-refract-fallback': 'true',
          },
        );
      });
      String? model;
      var fallback = false;
      final result = await requestAiCompletionDetailed(
        settings: const AppSettings(aiProvider: 'opencode-go', aiModel: 'glm-5.3', aiApiKey: 'oc_key_123456'),
        messages: messages,
        proxyOrigin: 'https://refract.example',
        client: routedClient,
        stream: true,
        onModel: (m, f) {
          model = m;
          fallback = f;
        },
      );
      expect(model, 'gpt-6-luna');
      expect(fallback, isTrue);
      expect(result.model, 'gpt-6-luna');
      expect(result.fallback, isTrue);
      expect(result.content, '{"reply":"ok","edits":[]}');
    });
  });
}
