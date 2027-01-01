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
      final result = makePdfLatexCompatible(
        r'\documentclass{article}'
        '\n'
        r'\usepackage{fontspec}'
        '\n'
        r'\begin{document}x\end{document}',
      );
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
      final result = makePdfLatexCompatible(
        r'\setmainfont{Family \textbf{Bold}}'
        '\n'
        'Body',
      );
      expect(result.source.trim(), 'Body');
    });

    test('sanitizes babel XeLaTeX options and strips babel font/language setup', () {
      const source = r'''\documentclass{article}
\usepackage[english, bidi=basic, provide=*]{babel}
\babelprovide[import, onchar=ids fonts]{english}
\babelfont{rm}{Noto Sans}
\begin{document}Hello\end{document}''';
      final result = makePdfLatexCompatible(source);
      expect(result.source, contains(r'\usepackage[english, provide=*]{babel}'));
      expect(result.source, isNot(contains('bidi=basic')));
      expect(result.source, isNot(contains(r'\babelprovide')));
      expect(result.source, isNot(contains(r'\babelfont')));
      expect(result.removedOptions, ['bidi=basic']);
      expect(result.removedCommands, 2);
      expect(result.summary, contains('babel bidi=basic'));
      expect(needsXelatexCompatibility(r'\usepackage[english, bidi=basic]{babel}'), isTrue);
      expect(needsXelatexCompatibility(r'\babelprovide[import]{english}'), isTrue);
      expect(needsXelatexCompatibility(r'\babelfont{rm}{Noto Sans}'), isTrue);
      expect(needsXelatexCompatibility(r'\usepackage[english]{babel}'), isFalse);
    });

    test('maps default itemize bullets to math symbols and is idempotent', () {
      const itemize = r'''\documentclass{article}
\begin{document}
\begin{itemize}\item One\end{itemize}
\end{document}''';
      final result = makePdfLatexCompatible(itemize);
      expect(result.patchedItemize, isTrue);
      expect(result.changed, isTrue);
      expect(result.source, contains(r'\renewcommand{\labelitemi}{\ensuremath{\bullet}}'));
      expect(result.source, contains(r'\renewcommand{\labelitemii}{\ensuremath{\circ}}'));
      expect(result.source, contains(r'\renewcommand{\labelitemiii}{\ensuremath{\ast}}'));
      expect(result.source, contains(r'\renewcommand{\labelitemiv}{\ensuremath{\cdot}}'));
      expect(result.source, contains(r'\begin{itemize}'));
      expect(result.summary, contains('itemize'));
      expect(
        result.source.indexOf(r'\renewcommand{\labelitemi}'),
        lessThan(result.source.indexOf(r'\begin{document}')),
      );
      final again = makePdfLatexCompatible(result.source);
      expect(again.patchedItemize, isFalse);
      expect(again.changed, isFalse);
      expect(
        makePdfLatexCompatible(r'\documentclass{article}\begin{document}No lists\end{document}').patchedItemize,
        isFalse,
      );
    });

    test('transforms a resume-style XeLaTeX document into a pdfLaTeX-compilable source', () {
      const resume = r'''\documentclass[11pt, a4paper]{article}
\usepackage[a4paper, margin=1.6cm]{geometry}
\usepackage{fontspec}
\usepackage[english, bidi=basic, provide=*]{babel}
\babelprovide[import, onchar=ids fonts]{english}
\babelfont{rm}{Noto Sans}
\usepackage{enumitem}
\usepackage{xcolor}
\usepackage[hidelinks]{hyperref}
\begin{document}
\begin{itemize}[leftmargin=0em, label={}, itemsep=2pt]
\item \textbf{Languages:} Java
\end{itemize}
\begin{itemize}
\item One
\end{itemize}
\end{document}''';
      final result = makePdfLatexCompatible(resume);
      expect(result.removedPackages, ['fontspec']);
      expect(result.removedOptions, ['bidi=basic']);
      expect(result.patchedItemize, isTrue);
      expect(result.source, isNot(contains('fontspec')));
      expect(result.source, isNot(contains('bidi=basic')));
      expect(result.source, isNot(contains('babelprovide')));
      expect(result.source, isNot(contains('babelfont')));
      expect(result.source, contains(r'\usepackage[english, provide=*]{babel}'));
      expect(result.source, contains(r'\usepackage{enumitem}'));
      expect(result.source, contains(r'\labelitemi}{\ensuremath{\bullet}}'));
      expect(result.source, contains(r'\begin{document}'));
      expect(result.changed, isTrue);
    });

    test('adapts the XeLaTeX babel and enumitem preamble regression', () {
      const source = r'''\documentclass{article}
\usepackage{fontspec}
\usepackage[english, bidi=basic, provide=*]{babel}
\babelprovide[import, onchar=ids fonts]{english}
\babelfont{rm}{Noto Sans}
\usepackage{enumitem}
\setlist[itemize]{leftmargin=1.4em, itemsep=2.5pt, topsep=3pt, parsep=0pt}
\begin{document}
\begin{itemize}
\item First point
\item Second point
\end{itemize}
\end{document}''';
      final result = makePdfLatexCompatible(source);
      expect(needsXelatexCompatibility(source), isTrue);
      expect(result.removedPackages, ['fontspec']);
      expect(result.removedOptions, ['bidi=basic']);
      expect(result.removedCommands, 2);
      expect(result.patchedItemize, isTrue);
      expect(result.source, contains(r'\usepackage[english, provide=*]{babel}'));
      expect(result.source, contains(r'\usepackage{enumitem}'));
      expect(
        result.source,
        contains(r'\setlist[itemize]{leftmargin=1.4em, itemsep=2.5pt, topsep=3pt, parsep=0pt}'),
      );
      expect(result.source, isNot(contains(r'\babelprovide')));
      expect(result.source, isNot(contains(r'\babelfont')));
      expect(result.source, isNot(contains('bidi=basic')));
      expect(result.source, contains(r'\begin{itemize}'));
      expect(
        result.summary,
        'removed fontspec, removed babel bidi=basic, 2 font/language commands, mapped itemize bullets to math symbols',
      );
      expect(makePdfLatexCompatible(result.source).changed, isFalse);
    });

    test('injects Latin Modern for T1 fontenc, textcomp and elsarticle without duplicating it', () {
      const t1 =
          r'\documentclass{article}\usepackage[T1]{fontenc}\begin{document}caf\'
          'e\end{document}';
      final a = makePdfLatexCompatible(t1);
      expect(a.injectedLatinModern, isTrue);
      expect(a.summary, contains('switched to Latin Modern'));
      expect(a.source, contains(r'\usepackage{lmodern}'));
      expect(a.source.indexOf(r'\usepackage{lmodern}'), lessThan(a.source.indexOf(r'\begin{document}')));
      final again = makePdfLatexCompatible(a.source);
      expect(again.injectedLatinModern, isFalse);
      expect(again.changed, isFalse);

      final textcomp = makePdfLatexCompatible(
        r'\documentclass{article}\usepackage{textcomp}\begin{document}\textdegree\end{document}',
      );
      expect(textcomp.injectedLatinModern, isTrue);
      expect(textcomp.source, contains(r'\usepackage{lmodern}'));

      final withLmodern = makePdfLatexCompatible(
        r'\documentclass{article}\usepackage[T1]{fontenc}\usepackage{lmodern}\begin{document}x\end{document}',
      );
      expect(withLmodern.injectedLatinModern, isFalse);
      expect(withLmodern.changed, isFalse);

      final els = makePdfLatexCompatible(r'\documentclass{elsarticle}\begin{document}Hello\end{document}');
      expect(els.injectedLatinModern, isTrue);
      expect(els.source, contains(r'\usepackage{lmodern}'));
      expect(
        makePdfLatexCompatible(r'\documentclass{article}\begin{document}Plain\end{document}').injectedLatinModern,
        isFalse,
      );
    });

    test('drops unsupported font packages and switches to Latin Modern', () {
      const unsupported = [
        'mathptmx',
        'mathptm',
        'mathpazo',
        'times',
        'helvet',
        'newtxtext',
        'newtxmath',
        'newpxtext',
        'newpxmath',
        'txfonts',
        'pxfonts',
        'XCharter',
        'xcharter',
        'charter',
        'fourier',
        'fouriernc',
        'utopia',
        'bookman',
        'newcent',
        'cmbright',
        'arev',
        'kerkis',
        'sourcesanspro',
        'roboto',
        'noto',
        'opensans',
        'fira',
        'lato',
        'raleway',
        'cochineal',
        'crimson',
        'gentium',
        'mathdesign',
      ];
      for (final pkg in unsupported) {
        final source = '\\documentclass{article}\n\\usepackage[sc]{$pkg}\n\\begin{document}Hi\end{document}';
        final result = makePdfLatexCompatible(source);
        expect(result.removedPackages, [pkg], reason: pkg);
        expect(result.source, isNot(contains('$pkg}')), reason: '$pkg was not stripped');
        expect(result.source, isNot(contains('$pkg,')), reason: '$pkg was not stripped');
        expect(result.injectedLatinModern, isTrue, reason: '$pkg should trigger Latin Modern');
        expect(result.source, contains(r'\usepackage{lmodern}'), reason: pkg);
        expect(result.summary, contains('switched to Latin Modern'), reason: pkg);
      }
      // Multi-package line keeps working packages.
      final mixed = makePdfLatexCompatible(
        r'\documentclass{article}\usepackage{amsmath, mathptmx, xcolor}\begin{document}Hi\end{document}',
      );
      expect(mixed.removedPackages, ['mathptmx']);
      expect(mixed.source, contains(r'\usepackage{amsmath,xcolor}'));
      expect(mixed.injectedLatinModern, isTrue);
    });

    test('keeps bundled font packages that compile in the browser bundle', () {
      const supported = [
        'lmodern',
        'libertine',
        'libertinus',
        'ebgaramond',
        'kpfonts',
        'stix2',
        'mlmodern',
        'courier',
        'tgtermes',
        'tgheros',
        'tgpagella',
        'tgbonum',
        'tgschola',
        'tgadventor',
        'fontawesome5',
        'pifont',
      ];
      for (final pkg in supported) {
        final source = '\\documentclass{article}\n\\usepackage{$pkg}\n\\begin{document}Hi\end{document}';
        final result = makePdfLatexCompatible(source);
        expect(result.removedPackages, isEmpty, reason: pkg);
        expect(result.source, contains('\\usepackage{$pkg}'), reason: pkg);
        expect(result.injectedLatinModern, isFalse, reason: pkg);
        expect(result.changed, isFalse, reason: pkg);
      }
    });

    test('needsPdfLatexCompatRetry recognises repairable font and fontenc failures', () {
      expect(
        needsPdfLatexCompatRetry(
          error: '/main.tex: pdfTeX error: /bin/busytex (file ecrm1000): Font ecrm1000 at 600 not found',
          log: '',
        ),
        isTrue,
      );
      expect(
        needsPdfLatexCompatRetry(
          error: '/main.tex:3: Font OT1/ptm/m/n/10=ptmr7t at 10.0pt not loadable: Metric (TFM) file not found.',
          log: '',
        ),
        isTrue,
      );
      expect(
        needsPdfLatexCompatRetry(
          error: '/main.tex: pdfTeX error: /bin/busytex (file putr8a.pfb): cannot open Type 1 font file for reading',
          log: '',
        ),
        isTrue,
      );
      expect(
        needsPdfLatexCompatRetry(
          error: '/main.tex: pdfTeX error: /bin/busytex (file tcrm1095): Font tcrm1095 at 600 not found',
          log: '',
        ),
        isTrue,
      );
      expect(
        needsPdfLatexCompatRetry(
          error: '/main.tex:12: Undefined control sequence.',
          log: '! Undefined control sequence.',
        ),
        isFalse,
      );
    });

    test('recognises missing Text Companion font failures used by default itemize labels', () {
      expect(
        isMissingTextCompanionFontFailure(
          error: '/main.tex: pdfTeX error: /bin/busytex (file tcrm1095): Font tcrm1095 at 600 not found',
          log: '',
        ),
        isTrue,
      );
      expect(isMissingTextCompanionFontFailure(error: 'Font tcrm1000 at 600 not found', log: ''), isTrue);
      expect(isMissingTextCompanionFontFailure(error: 'Undefined control sequence', log: 'This is pdfTeX'), isFalse);
    });

    test('recognises the known browser XeLaTeX font-database failure only', () {
      expect(
        isXelatexEngineFailure(
          error: 'TeX compilation failed for /main.tex (exit code 3)',
          log: 'This is XeTeX ...\n[TeX ERR] internal error; cannot read font names',
        ),
        isTrue,
      );
      expect(
        isXelatexEngineFailure(error: 'TeX compilation failed for /main.tex (exit code 1)', log: 'This is pdfTeX'),
        isFalse,
      );
      expect(isXelatexEngineFailure(error: '/main.tex:3: Undefined control sequence.', log: 'This is XeTeX'), isFalse);
      expect(
        explainXelatexFailure(error: 'exit code 3', log: 'This is XeTeX; cannot read font names'),
        contains('pdfLaTeX compatibility mode'),
      );
    });
  });

  group('Encrypted workspace codec', () {
    Future<String> fakeEncrypt(String projectId, List<ChatThread> threads) async =>
        'ENC:${base64Url.encode(utf8.encode('$projectId|${jsonEncode(threads.map((t) => t.toJson()).toList())}'))}';
    Future<List<ChatThread>> fakeDecrypt(String projectId, String ciphertext) async {
      final decoded = utf8.decode(base64Url.decode(ciphertext.substring(4)));
      final parts = decoded.split('|');
      expect(parts.first, projectId);
      return [
        for (final raw in jsonDecode(parts.sublist(1).join('|')) as List)
          ChatThread.fromJson(Map<String, dynamic>.from(raw)),
      ];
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
      final encoded = await encodeWorkspaceEncrypted(
        WorkspaceSnapshot(projects: [project], settings: settings),
        fakeEncrypt,
      );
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
      final encoded = await encodeWorkspaceEncrypted(
        WorkspaceSnapshot(projects: [project], settings: const AppSettings()),
        fakeEncrypt,
      );
      expect(encoded, isNot(contains('encryptedThreads')));
    });

    test('decrypt failure keeps files and settings while dropping unreadable chats', () async {
      final (project, settings) = make();
      final encoded = await encodeWorkspaceEncrypted(
        WorkspaceSnapshot(projects: [project], settings: settings),
        fakeEncrypt,
      );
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
        payload: {
          'model': 'glm-5.3',
          'messages': [
            {'role': 'user', 'content': 'Hi'},
          ],
        },
        authorization: 'Bearer short',
        client: client,
      );
      expect(result.status, 401);
      expect(result.body, contains('API key is missing'));
      expect(called, isFalse);
    });

    test('validates model and messages', () async {
      final client = MockClient((_) async => http.Response('{}', 200));
      final noMessages = await proxyOpenCodeGo(
        payload: {'model': 'glm-5.3', 'messages': []},
        authorization: 'Bearer oc_test_key_123456',
        client: client,
      );
      expect(noMessages.status, 400);
      final noModel = await proxyOpenCodeGo(
        payload: {
          'model': '',
          'messages': [
            {'role': 'user', 'content': 'Hi'},
          ],
        },
        authorization: 'Bearer oc_test_key_123456',
        client: client,
      );
      expect(noModel.status, 400);
    });

    test('forwards whitelisted fields with a stable session header and relays upstream response', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          '{"choices":[{"message":{"content":"ok"}}]}',
          200,
          headers: {'content-type': 'application/json'},
        );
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
        return http.Response(
          '{"error":{"message":"Invalid credential"}}',
          401,
          headers: {'content-type': 'application/json'},
        );
      });
      final result = await proxyOpenCodeGo(
        payload: {
          'model': 'glm-5.3',
          'messages': [
            {'role': 'user', 'content': 'Hi'},
          ],
        },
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
        payload: {
          'model': 'glm-5.3',
          'messages': [
            {'role': 'user', 'content': 'Hi'},
          ],
        },
        authorization: 'Bearer oc_test_key_123456',
        client: client,
      );
      expect(result.status, 502);
      expect(result.body, contains('unreachable'));
    });

    test('falls back to a working OpenCode Go model on upstream 5xx', () async {
      final requestedModels = <String>[];
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        requestedModels.add(body['model'] as String);
        if (body['model'] == 'glm-5.3') {
          return http.Response(
            '{"code":"server_error","message":"Server Error"}',
            500,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          '{"model":"gpt-6-luna","choices":[{"message":{"content":"ok"}}]}',
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final result = await proxyOpenCodeGo(
        payload: {
          'model': 'glm-5.3',
          'messages': [
            {'role': 'user', 'content': 'Hi'},
          ],
        },
        authorization: 'Bearer oc_test_key_123456',
        client: client,
        fallbackModels: ['gpt-6-luna', 'gpt-5.6-luna'],
      );
      expect(result.status, 200);
      expect(result.model, 'gpt-6-luna');
      expect(result.requestedModel, 'glm-5.3');
      expect(result.fallback, isTrue);
      expect(result.body, contains('"content":"ok"'));
      expect(requestedModels, ['glm-5.3', 'gpt-6-luna']);
    });

    test('falls back when a China-hosted model is blocked but not on auth errors', () async {
      final requestedModels = <String>[];
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        requestedModels.add(body['model'] as String);
        if (body['model'] == 'deepseek-v4-pro') {
          return http.Response(
            '{"error":{"message":"This OpenCode Go model is hosted outside Europe and the United States."}}',
            400,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"choices":[{"message":{"content":"ok"}}]}', 200);
      });
      final blocked = await proxyOpenCodeGo(
        payload: {
          'model': 'deepseek-v4-pro',
          'messages': [
            {'role': 'user', 'content': 'Hi'},
          ],
        },
        authorization: 'Bearer oc_test_key_123456',
        client: client,
        fallbackModels: ['gpt-6-luna'],
      );
      expect(blocked.status, 200);
      expect(blocked.fallback, isTrue);
      expect(blocked.model, 'gpt-6-luna');
      expect(requestedModels, ['deepseek-v4-pro', 'gpt-6-luna']);

      final authCalls = <String>[];
      final authClient = MockClient((request) async {
        authCalls.add(jsonDecode(request.body)['model'] as String);
        return http.Response('{"error":{"message":"Invalid credential"}}', 401);
      });
      final denied = await proxyOpenCodeGo(
        payload: {
          'model': 'glm-5.3',
          'messages': [
            {'role': 'user', 'content': 'Hi'},
          ],
        },
        authorization: 'Bearer oc_test_key_123456',
        client: authClient,
        fallbackModels: ['gpt-6-luna'],
      );
      expect(denied.status, 401);
      expect(denied.fallback, isFalse);
      expect(authCalls, ['glm-5.3']);
    });

    test('exhausts the fallback chain and returns the last server error', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls += 1;
        return http.Response('{"code":"server_error","message":"Server Error"}', 500);
      });
      final result = await proxyOpenCodeGo(
        payload: {
          'model': 'glm-5.3',
          'messages': [
            {'role': 'user', 'content': 'Hi'},
          ],
        },
        authorization: 'Bearer oc_test_key_123456',
        client: client,
        fallbackModels: ['gpt-6-luna', 'gpt-5.6-luna'],
      );
      expect(result.status, 500);
      expect(result.fallback, isTrue);
      expect(result.model, 'gpt-5.6-luna');
      expect(result.requestedModel, 'glm-5.3');
      expect(calls, 3);
      expect(result.body, contains('Server Error'));
    });

    test('forwards stream requests and relays SSE bytes without buffering', () async {
      late http.BaseRequest captured;
      late Map<String, dynamic> capturedBody;
      final client = MockClient.streaming((request, bodyStream) async {
        captured = request;
        capturedBody = jsonDecode(await bodyStream.bytesToString()) as Map<String, dynamic>;
        return http.StreamedResponse(
          Stream.value(utf8.encode('data: {"choices":[{"delta":{"content":"hi"}}]}\n\ndata: [DONE]\n\n')),
          200,
          headers: {'content-type': 'text/event-stream; charset=utf-8'},
        );
      });
      final result = await proxyOpenCodeGo(
        payload: {
          'model': 'gpt-6-luna',
          'messages': [
            {'role': 'user', 'content': 'Hi'},
          ],
          'stream': true,
        },
        authorization: 'Bearer oc_test_key_123456',
        client: client,
      );
      expect(result.stream, isNotNull);
      expect(result.status, 200);
      expect(result.contentType, contains('text/event-stream'));
      expect(result.model, 'gpt-6-luna');
      expect(result.fallback, isFalse);
      expect(capturedBody['stream'], isTrue);
      expect(captured.headers['accept'], 'text/event-stream');
      expect(await utf8.decodeStream(result.stream!), contains('"content":"hi"'));
    });

    test('falls back before streaming when the first model fails', () async {
      final models = <String>[];
      final client = MockClient.streaming((request, bodyStream) async {
        final body = jsonDecode(await bodyStream.bytesToString()) as Map<String, dynamic>;
        models.add(body['model'] as String);
        if (body['model'] == 'glm-5.3') {
          return http.StreamedResponse(
            Stream.value(utf8.encode('{"code":"server_error","message":"Server Error"}')),
            500,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.StreamedResponse(
          Stream.value(utf8.encode('data: {"choices":[{"delta":{"content":"fallback"}}]}\n\n')),
          200,
          headers: {'content-type': 'text/event-stream'},
        );
      });
      final result = await proxyOpenCodeGo(
        payload: {
          'model': 'glm-5.3',
          'messages': [
            {'role': 'user', 'content': 'Hi'},
          ],
          'stream': true,
        },
        authorization: 'Bearer oc_test_key_123456',
        client: client,
        fallbackModels: ['gpt-6-luna'],
      );
      expect(result.stream, isNotNull);
      expect(result.model, 'gpt-6-luna');
      expect(result.requestedModel, 'glm-5.3');
      expect(result.fallback, isTrue);
      expect(models, ['glm-5.3', 'gpt-6-luna']);
      expect(await utf8.decodeStream(result.stream!), contains('fallback'));
    });

    test('returns JSON body when a stream request gets a non-SSE response', () async {
      final client = MockClient.streaming((_, _) async {
        return http.StreamedResponse(
          Stream.value(utf8.encode('{"choices":[{"message":{"content":"whole"}}]}')),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final result = await proxyOpenCodeGo(
        payload: {
          'model': 'gpt-6-luna',
          'messages': [
            {'role': 'user', 'content': 'Hi'},
          ],
          'stream': true,
        },
        authorization: 'Bearer oc_test_key_123456',
        client: client,
      );
      expect(result.stream, isNull);
      expect(result.body, contains('whole'));
      expect(result.contentType, contains('application/json'));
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
