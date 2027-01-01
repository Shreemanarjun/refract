import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:refract/domain/ai_providers.dart';
import 'package:refract/domain/models.dart';
import 'package:refract/domain/share_code.dart';
import 'package:refract/domain/templates.dart';
import 'package:refract/domain/file_utils.dart';
import 'package:refract/services/ai_service.dart';
import 'package:test/test.dart';

Project makeProject() {
  final now = DateTime.utc(2027, 1, 1);
  return Project(
    id: 'prj_source',
    name: 'My Paper — v2',
    createdAt: now,
    updatedAt: now,
    mainFile: 'main.tex',
    templateId: 'research',
    files: {
      'main.tex': const ProjectFile(
        path: 'main.tex',
        content: '\\documentclass{article}\n\\begin{document}\nHello\n\\end{document}\n',
      ),
      'sections/method.tex': const ProjectFile(path: 'sections/method.tex', content: 'Method text'),
      'figures/plot.png': const ProjectFile(path: 'figures/plot.png', content: 'iVBORw0KGgo=', isBinary: true),
      'refs.bib': const ProjectFile(path: 'refs.bib', content: '@article{k, title={T}}'),
    },
  );
}

void main() {
  group('Share codes', () {
    test('round-trip name, main file and all files including binary assets', () {
      final project = makeProject();
      final code = encodeShareCode(project);
      expect(code, isNot(contains('=')));
      expect(RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(code), isTrue);
      final snapshot = decodeShareCode(code);
      expect(snapshot.name, 'My Paper — v2');
      expect(snapshot.mainFile, 'main.tex');
      expect(snapshot.files.length, 4);
      expect(snapshot.files['figures/plot.png']!.isBinary, isTrue);
      expect(snapshot.files['figures/plot.png']!.content, 'iVBORw0KGgo=');
      expect(snapshot.files['sections/method.tex']!.content, 'Method text');

      final imported = snapshot.toImportedProject(now: DateTime.utc(2027, 2, 2));
      expect(imported.id, isNot(project.id));
      expect(imported.id, startsWith('prj_'));
      expect(imported.name, project.name);
      expect(imported.templateId, 'shared');
      expect(imported.threads, isEmpty);
      expect(imported.versions, isEmpty);
      expect(imported.files.keys.toSet(), project.files.keys.toSet());
    });

    test('compresses repetitive content to a short link', () {
      final big = '\\section{Same heading}\n' * 200;
      final project = Project(
        id: 'p',
        name: 'Big',
        createdAt: DateTime.utc(2027),
        updatedAt: DateTime.utc(2027),
        mainFile: 'main.tex',
        files: {'main.tex': ProjectFile(path: 'main.tex', content: big)},
      );
      final code = encodeShareCode(project);
      expect(code.length, lessThan(big.length ~/ 4));
      expect(decodeShareCode(code).files['main.tex']!.content, big);
    });

    test('rejects empty, malformed, truncated and garbage codes with clear errors', () {
      expect(() => decodeShareCode(''), throwsA(isA<FormatException>()));
      expect(() => decodeShareCode('not a code!'), throwsA(isA<FormatException>()));
      expect(() => decodeShareCode('abc'), throwsA(isA<FormatException>()));
      final valid = encodeShareCode(makeProject());
      expect(() => decodeShareCode(valid.substring(0, valid.length ~/ 2)), throwsA(isA<FormatException>()));
      expect(() => decodeShareCode('A' * (maxShareCodeLength + 1)), throwsA(isA<FormatException>()));
      // Valid base64 that is not gzip.
      expect(
        () => decodeShareCode(base64Url.encode(utf8.encode('plain text')).replaceAll('=', '')),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects gzip payloads without files or without a tex file', () {
      String encodePayload(Map<String, dynamic> payload) =>
          base64Url.encode(const GZipEncoder().encodeBytes(utf8.encode(jsonEncode(payload)))).replaceAll('=', '');
      expect(() => decodeShareCode(encodePayload({'v': 1, 'name': 'x', 'files': []})), throwsA(isA<FormatException>()));
      expect(
        () => decodeShareCode(
          encodePayload({
            'v': 1,
            'name': 'x',
            'files': [
              {'path': 'README.md', 'content': 'hi'},
            ],
          }),
        ),
        throwsA(isA<FormatException>()),
      );
      expect(() => decodeShareCode(encodePayload({'v': 2, 'files': []})), throwsA(isA<FormatException>()));
    });
  });

  group('Project files and ZIP', () {
    test('ProjectFileFactory keeps text as UTF-8 and binary as base64', () {
      final text = ProjectFileFactory.fromBytes('notes/readme.md', utf8.encode('héllo'));
      expect(text.isBinary, isFalse);
      expect(text.content, 'héllo');
      final png = ProjectFileFactory.fromBytes('figures/a.png', [0, 1, 2, 255]);
      expect(png.isBinary, isTrue);
      expect(ProjectFileFactory.bytesOf(png), [0, 1, 2, 255]);
      final invalidUtf8 = ProjectFileFactory.fromBytes('mystery.bin', [0xff, 0xfe, 0xfd]);
      expect(invalidUtf8.isBinary, isTrue);
      expect(ProjectFileFactory.bytesOf(invalidUtf8), [0xff, 0xfe, 0xfd]);
    });

    test('findMainFile prefers root main.tex, then documentclass roots, then any', () {
      Map<String, ProjectFile> files(Map<String, String> paths) => {
        for (final e in paths.entries) e.key: ProjectFile(path: e.key, content: e.value),
      };
      expect(findMainFile(files({'chapters/a.tex': '', 'main.tex': ''})), 'main.tex');
      expect(findMainFile(files({'a.tex': 'text', 'paper.tex': r'\documentclass{article}'})), 'paper.tex');
      expect(
        findMainFile(files({'chapters/ch1.tex': r'\documentclass{book}', 'chapters/ch2.tex': ''})),
        'chapters/ch1.tex',
      );
      expect(findMainFile(files({'z.tex': 'x', 'a.tex': 'y'})), 'a.tex');
      expect(findMainFile(files({'README.md': 'x', 'img.png': ''})), isNull);
    });

    test('export then import round-trips text and binary files', () {
      final project = makeProject();
      final zip = exportProjectZip(project);
      final data = importProjectZip(archiveName: 'My Paper — v2.zip', bytes: zip);
      expect(data.name, 'My Paper — v2');
      expect(data.mainFile, 'main.tex');
      expect(data.files.keys.toSet(), project.files.keys.toSet());
      for (final path in project.files.keys) {
        expect(data.files[path]!.isBinary, project.files[path]!.isBinary, reason: path);
        expect(data.files[path]!.content, project.files[path]!.content, reason: path);
      }
      final imported = projectFromImport(data);
      expect(imported.templateId, 'imported');
    });

    test('strips a common top-level folder and skips macOS metadata', () {
      final archive = Archive()
        ..add(ArchiveFile.string('MyProject/main.tex', r'\documentclass{article}'))
        ..add(ArchiveFile.string('MyProject/sections/intro.tex', 'Intro'))
        ..add(ArchiveFile.string('MyProject/__MACOSX/._main.tex', 'junk'))
        ..add(ArchiveFile.string('MyProject/.DS_Store', 'junk'));
      final bytes = ZipEncoder().encodeBytes(archive);
      final data = importProjectZip(archiveName: 'upload.zip', bytes: bytes);
      expect(data.name, 'upload');
      expect(data.mainFile, 'main.tex');
      expect(data.files.keys.toSet(), {'main.tex', 'sections/intro.tex'});
    });

    test('rejects invalid zips, empty zips, zips without tex and oversized entries', () {
      expect(() => importProjectZip(archiveName: 'bad.zip', bytes: [1, 2, 3, 4]), throwsA(isA<FormatException>()));
      final empty = ZipEncoder().encodeBytes(Archive());
      expect(() => importProjectZip(archiveName: 'empty.zip', bytes: empty), throwsA(isA<FormatException>()));
      final noTex = ZipEncoder().encodeBytes(Archive()..add(ArchiveFile.string('readme.md', 'hi')));
      expect(() => importProjectZip(archiveName: 'notex.zip', bytes: noTex), throwsA(isA<FormatException>()));
      final tooBig = ZipEncoder().encodeBytes(
        Archive()
          ..add(ArchiveFile.string('main.tex', 'x'))
          ..add(ArchiveFile.bytes('big.png', Uint8List(maxFileBytes + 1))),
      );
      expect(() => importProjectZip(archiveName: 'big.zip', bytes: tooBig), throwsA(isA<FormatException>()));
    });

    test('skips unsafe paths while importing valid files', () {
      final archive = Archive()
        ..add(ArchiveFile.string('main.tex', r'\documentclass{article}'))
        ..add(ArchiveFile.string('../escape.tex', 'bad'))
        ..add(ArchiveFile.string('/absolute.tex', 'bad'))
        ..add(ArchiveFile.string('bad\$name.tex', 'bad'));
      final data = importProjectZip(archiveName: 'mixed.zip', bytes: ZipEncoder().encodeBytes(archive));
      expect(data.files.keys.toList(), ['main.tex', 'absolute.tex']);
    });
  });

  group('Templates and seed', () {
    test('ship six gallery templates plus the demo seed', () {
      expect(projectTemplates.map((t) => t.id), ['blank', 'research', 'two-column', 'letter', 'problemset', 'resume']);
      expect(templateById('sample')!.id, 'sample');
      expect(templateById('nope'), isNull);
      for (final template in [...projectTemplates, samplePaperTemplate]) {
        final files = template.buildFiles();
        expect(files.containsKey(template.mainFile), isTrue, reason: template.id);
        expect(template.mainFile.isTexFile, isTrue, reason: template.id);
        expect(files[template.mainFile]!.content, contains(r'\documentclass'), reason: template.id);
        expect(files[template.mainFile]!.content, contains(r'\begin{document}'), reason: template.id);
        expect(files[template.mainFile]!.content, contains(r'\end{document}'), reason: template.id);
        for (final path in files.keys) {
          expect(validateFilePath(path), isNull, reason: '${template.id}: $path');
        }
        if (template.includeFigure) {
          expect(files['figures/result.png']!.isBinary, isTrue, reason: template.id);
          expect(
            template.textFiles[template.mainFile]!,
            contains(r'\includegraphics[width=0.86\linewidth]{figures/result.png}'),
            reason: template.id,
          );
        } else {
          expect(files.containsKey('figures/result.png'), isFalse, reason: template.id);
        }
      }
    });

    test('createProject clones fresh files and applies name and timestamps', () {
      final now = DateTime.utc(2027, 4, 4);
      final template = templateById('research')!;
      final first = template.createProject(name: 'First', now: now);
      final second = template.createProject(now: now);
      expect(first.id, isNot(second.id));
      expect(first.name, 'First');
      expect(second.name, 'Research paper');
      expect(identical(first.files, second.files), isFalse);
      expect(first.templateId, 'research');
      expect(first.createdAt, now);
    });

    test('seed demo is a multi-file paper with citations, figure and a proofreading opportunity', () {
      final seed = createSeedProject(now: DateTime.utc(2027, 1, 1));
      expect(seed.name, contains('Demo Paper'));
      expect(seed.mainFile, 'main.tex');
      expect(
        seed.files.keys,
        containsAll(['main.tex', 'sections/approach.tex', 'references.bib', 'figures/result.png']),
      );
      expect(seed.files['main.tex']!.content, contains(r'\input{sections/approach}'));
      expect(seed.files['main.tex']!.content, contains(r'\bibliography{references}'));
    });
  });

  group('AI provider requests', () {
    const messages = [
      {'role': 'system', 'content': 'You are Refract. Reply in JSON.'},
      {'role': 'user', 'content': 'Proofread my abstract.'},
      {'role': 'assistant', 'content': '{"reply":"Looks good","edits":[]}'},
      {'role': 'user', 'content': 'Tighten the second sentence.'},
    ];

    test('ChatGPT uses /chat/completions with bearer auth and no sampling params', () {
      const settings = AppSettings(aiProvider: 'chatgpt', aiModel: 'gpt-6.3-astra', aiApiKey: 'sk-test-key');
      final request = buildAiHttpRequest(settings: settings, messages: messages, sessionId: 'chat_1');
      expect(request.uri.toString(), 'https://api.openai.com/v1/chat/completions');
      expect(request.headers['Authorization'], 'Bearer sk-test-key');
      expect(request.headers['x-api-key'], isNull);
      expect(request.body['model'], 'gpt-6.3-astra');
      expect(request.body['messages'], messages);
      expect(request.body.containsKey('temperature'), isFalse);
      expect(request.body.containsKey('max_tokens'), isFalse);
    });

    test('OpenCode Go goes through the same-origin proxy with a stable session header', () {
      const settings = AppSettings(aiProvider: 'opencode-go', aiModel: 'glm-5.3', aiApiKey: 'oc_test_key');
      final request = buildAiHttpRequest(
        settings: settings,
        messages: messages,
        sessionId: 'chat_abc123',
        proxyOrigin: 'https://refract.example/',
      );
      expect(request.uri.toString(), 'https://refract.example/api/ai/opencode-go');
      expect(request.headers['Authorization'], 'Bearer oc_test_key');
      expect(request.headers['x-opencode-session'], 'ses_chat_abc123');
      expect(request.body['session'], 'ses_chat_abc123');
      expect(request.body['model'], 'glm-5.3');
      expect(request.body['messages'], messages);
      final again = buildAiHttpRequest(
        settings: settings,
        messages: messages,
        sessionId: 'ses_chat_abc123',
        proxyOrigin: 'https://refract.example',
      );
      expect(again.headers['x-opencode-session'], 'ses_chat_abc123');
    });

    test('Claude uses the Anthropic Messages API with the browser header', () {
      const settings = AppSettings(
        aiProvider: 'claude',
        aiBaseUrl: 'https://api.anthropic.com/v1',
        aiModel: 'claude-sonnet-5-6',
        aiApiKey: 'sk-ant-test',
      );
      final request = buildAiHttpRequest(settings: settings, messages: messages, sessionId: 'chat_1');
      expect(request.uri.toString(), 'https://api.anthropic.com/v1/messages');
      expect(request.headers['x-api-key'], 'sk-ant-test');
      expect(request.headers['anthropic-version'], '2026-10-21');
      expect(request.headers['anthropic-dangerous-direct-browser-access'], 'true');
      expect(request.headers.containsKey('Authorization'), isFalse);
      expect(request.body['model'], 'claude-sonnet-5-6');
      expect(request.body['max_tokens'], 4096);
      expect(request.body['system'], 'You are Refract. Reply in JSON.');
      expect(request.body.containsKey('messages'), isTrue);
      final sent = request.body['messages'] as List;
      expect(sent.length, 3);
      expect(sent.every((m) => m['role'] != 'system'), isTrue);
      expect(sent.first['role'], 'user');
      expect(request.body.containsKey('temperature'), isFalse);
    });

    test('endpoint builder handles trailing slashes and full endpoints', () {
      final claude = aiProviderById('claude');
      expect(aiEndpoint('https://api.anthropic.com', claude).toString(), 'https://api.anthropic.com/v1/messages');
      expect(aiEndpoint('https://api.anthropic.com/v1/', claude).toString(), 'https://api.anthropic.com/v1/messages');
      expect(aiEndpoint('https://proxy.test/v1/messages', claude).toString(), 'https://proxy.test/v1/messages');
      final openAi = aiProviderById('chatgpt');
      expect(aiEndpoint('https://api.openai.com/v1/', openAi).toString(), 'https://api.openai.com/v1/chat/completions');
      expect(
        aiEndpoint('https://proxy.test/v1/chat/completions', openAi).toString(),
        'https://proxy.test/v1/chat/completions',
      );
    });

    test('response content extraction handles OpenAI strings, content arrays and Claude blocks', () {
      final chatGpt = aiProviderById('chatgpt');
      expect(
        extractAiResponseContent(chatGpt, {
          'choices': [
            {
              'message': {'content': 'Hello'},
            },
          ],
        }),
        'Hello',
      );
      expect(
        extractAiResponseContent(chatGpt, {
          'choices': [
            {
              'message': {
                'content': [
                  {'type': 'text', 'text': 'Part A '},
                  {'type': 'text', 'text': 'Part B'},
                ],
              },
            },
          ],
        }),
        'Part A Part B',
      );
      final claude = aiProviderById('claude');
      expect(
        extractAiResponseContent(claude, {
          'content': [
            {'type': 'thinking', 'thinking': 'hidden'},
            {'type': 'text', 'text': '{"reply":"Hi"}'},
          ],
        }),
        '{"reply":"Hi"}',
      );
      expect(() => extractAiResponseContent(claude, {'content': []}), throwsA(isA<AiServiceException>()));
      expect(() => extractAiResponseContent(chatGpt, {'choices': []}), throwsA(isA<AiServiceException>()));
    });

    test('requestAiCompletion sends the right HTTP request and parses the answer', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {'content': 'ok'},
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      const settings = AppSettings(aiProvider: 'opencode-go', aiModel: 'kimi-k3.1-pro', aiApiKey: 'oc_key_123');
      String? routedModel;
      var routedFallback = false;
      final content = await requestAiCompletion(
        settings: settings,
        messages: messages,
        sessionId: 'chat_xyz',
        proxyOrigin: 'https://refract.example',
        client: client,
        onModel: (model, fallback) {
          routedModel = model;
          routedFallback = fallback;
        },
      );
      expect(content, 'ok');
      expect(routedModel, isNull, reason: 'plain responses without proxy headers keep the configured model');
      expect(routedFallback, isFalse);
      expect(captured.url.toString(), 'https://refract.example/api/ai/opencode-go');
      expect(captured.headers['x-opencode-session'], 'ses_chat_xyz');
      expect(captured.headers['authorization'], 'Bearer oc_key_123');
      final sent = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(sent['model'], 'kimi-k3.1-pro');
      expect((sent['messages'] as List).length, 4);
    });

    test('requestAiCompletion reports proxy fallback model headers', () async {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {'content': 'fallback answer'},
              },
            ],
          }),
          200,
          headers: {
            'content-type': 'application/json',
            'x-refract-model': 'gpt-6-luna',
            'x-refract-fallback': 'true',
          },
        ),
      );
      String? routedModel;
      var routedFallback = false;
      final content = await requestAiCompletion(
        settings: const AppSettings(aiProvider: 'opencode-go', aiModel: 'glm-5.3', aiApiKey: 'oc_key_123456'),
        messages: messages,
        proxyOrigin: 'https://refract.example',
        client: client,
        onModel: (model, fallback) {
          routedModel = model;
          routedFallback = fallback;
        },
      );
      expect(content, 'fallback answer');
      expect(routedModel, 'gpt-6-luna');
      expect(routedFallback, isTrue);
    });

    test('requestAiCompletion surfaces provider-specific errors', () async {
      Future<String> run(int status, String body, {String provider = 'chatgpt', String key = 'k'}) {
        final client = MockClient(
          (_) async => http.Response(body, status, headers: {'content-type': 'application/json'}),
        );
        return requestAiCompletion(
          settings: AppSettings(aiProvider: provider, aiApiKey: key),
          messages: messages,
          proxyOrigin: 'https://refract.example',
          client: client,
        );
      }

      await expectLater(
        run(401, '{"error":{"message":"bad key"}}'),
        throwsA(predicate((e) => '$e'.contains('rejected the API key'))),
      );
      await expectLater(
        run(429, '{"error":{"message":"slow down"}}'),
        throwsA(predicate((e) => '$e'.contains('rate-limiting'))),
      );
      await expectLater(
        run(404, '{"error":{"message":"no model"}}', provider: 'claude', key: 'x'),
        throwsA(predicate((e) => '$e'.contains('could not find that model'))),
      );
      await expectLater(
        run(404, '<html>Not Found</html>', provider: 'opencode-go'),
        throwsA(predicate((e) => '$e'.contains('proxy was not found'))),
      );
      await expectLater(
        run(401, '{"error":{"message":"Invalid credential"}}', provider: 'opencode-go'),
        throwsA(predicate((e) => '$e'.contains('OpenCode Go rejected'))),
      );
      await expectLater(
        run(403, '{"error":{"message":"subscription"}}', provider: 'opencode-go'),
        throwsA(predicate((e) => '$e'.contains('Go subscription'))),
      );
      await expectLater(
        run(500, '{"code":"server_error","message":"Server Error"}', provider: 'opencode-go'),
        throwsA(
          predicate((e) => '$e'.contains('OpenCode Go had a server error (500)') && '$e'.contains('click Retry')),
        ),
      );
      await expectLater(
        run(503, 'temporarily unavailable', provider: 'opencode-go'),
        throwsA(
          predicate((e) => '$e'.contains('OpenCode Go had a server error (503)') && '$e'.contains('try another model')),
        ),
      );
      await expectLater(run(500, 'server exploded'), throwsA(predicate((e) => '$e'.contains('request failed (500)'))));
      await expectLater(run(200, 'not json'), throwsA(predicate((e) => '$e'.contains('not JSON'))));
      await expectLater(
        requestAiCompletion(
          settings: const AppSettings(),
          messages: messages,
          client: MockClient((_) async => http.Response('{}', 200)),
        ),
        throwsA(predicate((e) => '$e'.contains('Add an API key'))),
      );
    });
  });

  group('AI model listing', () {
    test('ChatGPT lists from /models with bearer auth and filters non-chat families', () {
      const settings = AppSettings(aiProvider: 'chatgpt', aiBaseUrl: 'https://api.openai.com/v1', aiApiKey: 'sk-key');
      final request = buildModelListRequest(settings: settings);
      expect(request.uri.toString(), 'https://api.openai.com/v1/models');
      expect(request.headers['Authorization'], 'Bearer sk-key');
      final models = parseModelList(aiProviderById('chatgpt'), {
        'data': [
          {'id': 'gpt-6.3-astra'},
          {'id': 'gpt-6.2-sol'},
          {'id': 'text-embedding-3-large'},
          {'id': 'whisper-1'},
          {'id': 'gpt-6.2-sol'},
          {'id': ''},
        ],
      });
      expect(models, ['gpt-6.3-astra', 'gpt-6.2-sol']);
    });

    test('Claude lists from /v1/models with Anthropic headers and limit', () {
      const settings = AppSettings(
        aiProvider: 'claude',
        aiBaseUrl: 'https://api.anthropic.com/v1',
        aiApiKey: 'sk-ant-key',
      );
      final request = buildModelListRequest(settings: settings);
      expect(request.uri.toString(), 'https://api.anthropic.com/v1/models?limit=100');
      expect(request.headers['x-api-key'], 'sk-ant-key');
      expect(request.headers['anthropic-version'], '2026-10-21');
      expect(request.headers['anthropic-dangerous-direct-browser-access'], 'true');
      expect(request.headers.containsKey('Authorization'), isFalse);
      final models = parseModelList(aiProviderById('claude'), {
        'data': [
          {'id': 'claude-sonnet-5-6', 'display_name': 'Claude Sonnet 5.6'},
          {'id': 'claude-opus-5-6', 'display_name': 'Claude Opus 5.6'},
        ],
        'has_more': false,
      });
      expect(models, ['claude-sonnet-5-6', 'claude-opus-5-6']);
    });

    test('OpenCode Go lists chat models from the public endpoint and drops decision/embedding models', () {
      const settings = AppSettings(aiProvider: 'opencode-go', aiApiKey: 'oc_key_123');
      final request = buildModelListRequest(settings: settings);
      expect(request.uri.toString(), 'https://opencode.ai/inference/go/v1/models');
      expect(request.headers['Authorization'], 'Bearer oc_key_123');
      final models = parseModelList(aiProviderById('opencode-go'), {
        'object': 'list',
        'data': [
          {'id': 'deepseek-v4.1-flash', 'type': 'chat'},
          {'id': 'glm-5.3', 'type': 'chat'},
          {'id': 'text-embedding-3-small', 'type': 'embedding'},
          {'id': 'gemini-decision-1', 'type': 'decision'},
          {'id': 'kimi-k3.1-pro'},
        ],
      });
      expect(models, ['deepseek-v4.1-flash', 'glm-5.3', 'kimi-k3.1-pro']);
    });

    test('model listing without a key is allowed for OpenCode Go and rejected for direct providers', () {
      final go = buildModelListRequest(settings: const AppSettings(aiProvider: 'opencode-go'));
      expect(go.uri.toString(), 'https://opencode.ai/inference/go/v1/models');
      expect(go.headers.containsKey('Authorization'), isFalse);
      expect(
        () => buildModelListRequest(settings: const AppSettings(aiProvider: 'chatgpt')),
        throwsA(predicate((e) => '$e'.contains('Add an API key'))),
      );
      expect(
        () => buildModelListRequest(settings: const AppSettings(aiProvider: 'claude')),
        throwsA(predicate((e) => '$e'.contains('Add an API key'))),
      );
    });

    test('endpoint builder handles trailing slashes, full chat/messages paths and custom gateways', () {
      final claude = aiProviderById('claude');
      expect(
        aiModelsEndpoint('https://api.anthropic.com', claude).toString(),
        'https://api.anthropic.com/v1/models?limit=100',
      );
      expect(
        aiModelsEndpoint('https://api.anthropic.com/v1/', claude).toString(),
        'https://api.anthropic.com/v1/models?limit=100',
      );
      expect(
        aiModelsEndpoint('https://proxy.test/v1/messages', claude).toString(),
        'https://proxy.test/v1/models?limit=100',
      );
      final openAi = aiProviderById('chatgpt');
      expect(aiModelsEndpoint('https://api.openai.com/v1/', openAi).toString(), 'https://api.openai.com/v1/models');
      expect(
        aiModelsEndpoint('https://proxy.test/v1/chat/completions', openAi).toString(),
        'https://proxy.test/v1/models',
      );
    });

    test('parseModelList rejects malformed payloads and falls back when ChatGPT introduces new families', () {
      expect(() => parseModelList(aiProviderById('chatgpt'), {'data': []}), throwsA(isA<AiServiceException>()));
      expect(() => parseModelList(aiProviderById('claude'), {'nope': true}), throwsA(isA<AiServiceException>()));
      expect(
        parseModelList(aiProviderById('chatgpt'), {
          'data': [
            {'id': 'future-chat-model'},
          ],
        }),
        ['future-chat-model'],
      );
    });

    test('listAiModels sends the request and parses the response', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'data': [
              {'id': 'glm-5.3', 'type': 'chat'},
              {'id': 'kimi-k3.1-pro', 'type': 'chat'},
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final models = await listAiModels(
        settings: const AppSettings(aiProvider: 'opencode-go', aiApiKey: 'oc_key_123'),
        client: client,
      );
      expect(models, ['glm-5.3', 'kimi-k3.1-pro']);
      expect(captured.url.toString(), 'https://opencode.ai/inference/go/v1/models');
      expect(captured.headers['authorization'], 'Bearer oc_key_123');
    });

    test('listAiModels maps provider errors to readable messages', () async {
      Future<List<String>> run(int status, String body, {String provider = 'chatgpt', String key = 'k'}) {
        final client = MockClient(
          (_) async => http.Response(body, status, headers: {'content-type': 'application/json'}),
        );
        return listAiModels(
          settings: AppSettings(aiProvider: provider, aiApiKey: key),
          client: client,
        );
      }

      await expectLater(
        run(401, '{"error":{"message":"bad key"}}'),
        throwsA(predicate((e) => '$e'.contains('Could not fetch models') && '$e'.contains('rejected the API key'))),
      );
      await expectLater(
        run(401, '{"error":{"message":"Invalid credential"}}', provider: 'opencode-go'),
        throwsA(predicate((e) => '$e'.contains('OpenCode Go rejected'))),
      );
      await expectLater(
        run(500, 'oops'),
        throwsA(predicate((e) => '$e'.contains('Could not fetch models') && '$e'.contains('500'))),
      );
      await expectLater(run(200, 'not json'), throwsA(predicate((e) => '$e'.contains('not JSON'))));
    });
  });
}
