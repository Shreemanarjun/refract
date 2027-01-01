import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:refract/domain/latex_compat.dart';
import 'package:refract/domain/models.dart';
import 'package:refract/domain/workspace_codec.dart';
import 'package:refract/server/opencode_proxy.dart';
import 'package:test/test.dart';

void main() {
  group('pdfLaTeX compatibility', () {
    test('detects XeLaTeX-only setup', () {
      expect(needsXelatexCompatibility(r'\usepackage{fontspec}'), isTrue);
      expect(needsXelatexCompatibility(r'\usepackage{amsmath,unicode-math}'), isTrue);
      expect(needsXelatexCompatibility(r'\setmainfont{Inter}'), isTrue);
      expect(needsXelatexCompatibility(r'\newfontfamily\heading{Inter}'), isTrue);
      expect(needsXelatexCompatibility(r'\usepackage{amsmath}\begin{document}Hi\end{document}'), isFalse);
    });

    test('removes fontspec/unicode-math entries and font setup commands while preserving body text', () {
      const source = r'''\documentclass{article}
\usepackage{amsmath, fontspec}
\usepackage{unicode-math}
\setmainfont[Ligatures=TeX]{TeX Gyre Pagella}
\setsansfont{TeX Gyre Heros}
\setmathfont{Latin Modern Math}
\newfontfamily\headingfont{Inter}
\defaultfontfeatures{Ligatures=TeX}
\begin{document}
The value is ``quoted'' and caf\'e.
\section{Method}
Body stays identical.
\end{document}
''';
      final result = makePdfLatexCompatible(source);
      expect(result.changed, isTrue);
      expect(result.removedPackages, containsAll(['fontspec', 'unicode-math']));
      expect(result.removedCommands, 5);
      expect(result.source, contains(r'\usepackage{amsmath}'));
      expect(result.source, isNot(contains('fontspec')));
      expect(result.source, isNot(contains('setmainfont')));
      expect(result.source, isNot(contains('newfontfamily')));
      expect(result.source, isNot(contains('defaultfontfeatures')));
      expect(result.source, contains(r'\begin{document}'));
      expect(result.source, contains('Body stays identical.'));
      expect(result.source, contains(r'\section{Method}'));
      expect(result.summary, contains('fontspec'));
    });

    test('drops empty usepackage commands left after filtering', () {
      final result = makePdfLatexCompatible(r'\documentclass{article}' '\n' r'\usepackage{fontspec}' '\n' r'\begin{document}x\end{document}');
      expect(result.source, isNot(contains('usepackage')));
      expect(result.source, contains(r'\documentclass{article}'));
    });

    test('maps Unicode Greek, math symbols and typography for pdfLaTeX', () {
      const source = 'α + β ≤ γ → ∞ — “quote” …';
      final result = makePdfLatexCompatible(source);
      expect(result.unicodeReplacements, greaterThanOrEqualTo(8));
      expect(result.source, contains(r'\ensuremath{\alpha}'));
      expect(result.source, contains(r'\ensuremath{\leq}'));
      expect(result.source, contains(r'\ensuremath{\rightarrow}'));
      expect(result.source, contains(r'\ensuremath{\infty}'));
      expect(result.source, contains('---'));
      expect(result.source, contains('``quote\'\''));
      expect(result.source, contains(r'\ldots{}'));
    });

    test('leaves plain pdfLaTeX documents untouched', () {
      const source = r'\documentclass{article}\begin{document}Plain $x^2$\end{document}';
      final result = makePdfLatexCompatible(source);
      expect(result.changed, isFalse);
      expect(result.source, source);
    });

    test('handles nested braces inside font commands', () {
      final result = makePdfLatexCompatible(r'\setmainfont{Family \textbf{Bold}}' '\n' 'Body');
      expect(result.source.trim(), 'Body');
    });

    test('recognises the known browser XeLaTeX font-database failure only', () {
      expect(
        isXelatexEngineFailure(
          error: 'TeX compilation failed for /main.tex (exit code 3)',
          log: 'This is XeTeX ...\n[TeX ERR] internal error; cannot read font names',
        ),
        isTrue,
      );
      expect(isXelatexEngineFailure(error: 'TeX compilation failed for /main.tex (exit code 1)', log: 'This is pdfTeX'), isFalse);
      expect(isXelatexEngineFailure(error: '/main.tex:3: Undefined control sequence.', log: 'This is XeTeX'), isFalse);
      expect(explainXelatexFailure(error: 'exit code 3', log: 'This is XeTeX; cannot read font names'), contains('pdfLaTeX compatibility mode'));
    });
  });

  group('Encrypted workspace codec', () {
    Future<String> fakeEncrypt(String projectId, List<ChatThread> threads) async => 'ENC:${base64Url.encode(utf8.encode('$projectId|${jsonEncode(threads.map((t) => t.toJson()).toList())}'))}';
    Future<List<ChatThread>> fakeDecrypt(String projectId, String ciphertext) async {
      final decoded = utf8.decode(base64Url.decode(ciphertext.substring(4)));
      final parts = decoded.split('|');
      expect(parts.first, projectId);
      return [for (final raw in jsonDecode(parts.sublist(1).join('|')) as List) ChatThread.fromJson(Map<String, dynamic>.from(raw))];
    }

    ProjectWithThreads make() {
      final now = DateTime.utc(2027, 3, 3);
      final project = Project(
        id: 'prj_secret',
        name: 'Encrypted',
        createdAt: now,
        updatedAt: now,
        mainFile: 'main.tex',
        files: {'main.tex': const ProjectFile(path: 'main.tex', content: 'main')},
        threads: [
          ChatThread(
            id: 'chat_1',
            title: 'Private draft',
            createdAt: now,
            messages: [ChatMessage(id: 'm1', role: 'user', text: 'Secret research question', createdAt: now)],
          ),
        ],
      );
      return (project, const AppSettings(aiApiKey: 'sk-secret'));
    }

    test('never writes plaintext chat titles or messages, but round-trips them', () async {
      final (project, settings) = make();
      final encoded = await encodeWorkspaceEncrypted(WorkspaceSnapshot(projects: [project], settings: settings), fakeEncrypt);
      expect(encoded, isNot(contains('Secret research question')));
      expect(encoded, isNot(contains('Private draft')));
      expect(encoded, contains('encryptedThreads'));
      expect(encoded, contains('"chatEncryption":"AES-256-GCM"'));
      expect(encoded, isNot(contains('"threads"')));
      final decoded = (await decodeWorkspaceEncrypted(encoded, fakeDecrypt))!;
      expect(decoded.projects.single.threads.single.title, 'Private draft');
      expect(decoded.projects.single.threads.single.messages.single.text, 'Secret research question');
      expect(decoded.settings.aiApiKey, 'sk-secret');
    });

    test('projects without chats omit the encrypted field', () async {
      final project = Project(
        id: 'prj_empty',
        name: 'No chats',
        createdAt: DateTime.utc(2027),
        updatedAt: DateTime.utc(2027),
        mainFile: 'main.tex',
        files: {'main.tex': const ProjectFile(path: 'main.tex', content: 'x')},
      );
      final encoded = await encodeWorkspaceEncrypted(WorkspaceSnapshot(projects: [project], settings: const AppSettings()), fakeEncrypt);
      expect(encoded, isNot(contains('encryptedThreads')));
    });

    test('decrypt failure keeps files and settings while dropping unreadable chats', () async {
      final (project, settings) = make();
      final encoded = await encodeWorkspaceEncrypted(WorkspaceSnapshot(projects: [project], settings: settings), fakeEncrypt);
      final decoded = (await decodeWorkspaceEncrypted(encoded, (id, ct) async => throw StateError('wrong key')))!;
      expect(decoded.projects.single.files['main.tex']!.content, 'main');
      expect(decoded.projects.single.threads, isEmpty);
      expect(decoded.settings.aiApiKey, 'sk-secret');
    });

    test('legacy plaintext threads are still readable for migration', () async {
      final (project, settings) = make();
      final legacy = encodeWorkspace(WorkspaceSnapshot(projects: [project], settings: settings));
      final decoded = (await decodeWorkspaceEncrypted(legacy, fakeDecrypt))!;
      expect(decoded.projects.single.threads.single.messages.single.text, 'Secret research question');
      final encrypted = await encodeWorkspaceEncrypted(decoded, fakeEncrypt);
      expect(encrypted, isNot(contains('Secret research question')));
    });
  });

  group('OpenCode Go Dart proxy', () {
    test('requires a bearer key before calling upstream', () async {
      var called = false;
      final client = MockClient((_) async {
        called = true;
        return http.Response('{}', 200);
      });
      final result = await proxyOpenCodeGo(
        payload: {'model': 'glm-5.3', 'messages': [{'role': 'user', 'content': 'Hi'}]},
        authorization: 'Bearer short',
        client: client,
      );
      expect(result.status, 401);
      expect(result.body, contains('API key is missing'));
      expect(called, isFalse);
    });

    test('validates model and messages', () async {
      final client = MockClient((_) async => http.Response('{}', 200));
      final noMessages = await proxyOpenCodeGo(payload: {'model': 'glm-5.3', 'messages': []}, authorization: 'Bearer oc_test_key_123456', client: client);
      expect(noMessages.status, 400);
      final noModel = await proxyOpenCodeGo(payload: {'model': '', 'messages': [{'role': 'user', 'content': 'Hi'}]}, authorization: 'Bearer oc_test_key_123456', client: client);
      expect(noModel.status, 400);
    });

    test('forwards whitelisted fields with a stable session header and relays upstream response', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response('{"choices":[{"message":{"content":"ok"}}]}', 200, headers: {'content-type': 'application/json'});
      });
      final result = await proxyOpenCodeGo(
        payload: {
          'model': 'glm-5.3',
          'messages': [
            {'role': 'user', 'content': 'Hi'},
          ],
          'session': 'ignored-body-session',
          'extra': 'not-forwarded',
        },
        authorization: 'Bearer oc_test_key_123456',
        sessionHeader: 'ses_thread_abc',
        client: client,
      );
      expect(result.status, 200);
      expect(result.contentType, 'application/json');
      expect(result.body, contains('"content":"ok"'));
      expect(captured.url.toString(), 'https://opencode.ai/inference/go/openai/v1/chat/completions');
      expect(captured.headers['authorization'], 'Bearer oc_test_key_123456');
      expect(captured.headers['x-opencode-session'], 'ses_thread_abc');
      final forwarded = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(forwarded['model'], 'glm-5.3');
      expect(forwarded['messages'], hasLength(1));
      expect(forwarded.containsKey('session'), isFalse);
      expect(forwarded.containsKey('extra'), isFalse);
    });

    test('generates a session when omitted or invalid and relays provider errors', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response('{"error":{"message":"Invalid credential"}}', 401, headers: {'content-type': 'application/json'});
      });
      final result = await proxyOpenCodeGo(
        payload: {'model': 'glm-5.3', 'messages': [{'role': 'user', 'content': 'Hi'}]},
        authorization: 'Bearer oc_test_key_123456',
        sessionHeader: 'bad session with spaces',
        client: client,
      );
      expect(RegExp(r'^ses_[a-f0-9]{32}$').hasMatch(captured.headers['x-opencode-session']!), isTrue);
      expect(result.status, 401);
      expect(result.body, contains('Invalid credential'));
    });

    test('maps network failures to 502', () async {
      final client = MockClient((_) async => throw http.ClientException('offline'));
      final result = await proxyOpenCodeGo(
        payload: {'model': 'glm-5.3', 'messages': [{'role': 'user', 'content': 'Hi'}]},
        authorization: 'Bearer oc_test_key_123456',
        client: client,
      );
      expect(result.status, 502);
      expect(result.body, contains('unreachable'));
    });

    test('rejects oversized payloads', () async {
      final client = MockClient((_) async => http.Response('{}', 200));
      final result = await proxyOpenCodeGo(
        payload: {
          'model': 'glm-5.3',
          'messages': [
            {'role': 'user', 'content': 'x' * (openCodeGoMaxBodyChars + 10)},
          ],
        },
        authorization: 'Bearer oc_test_key_123456',
        client: client,
      );
      expect(result.status, 413);
    });
  });
}

typedef ProjectWithThreads = (Project, AppSettings);
