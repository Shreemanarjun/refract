import 'dart:convert';

import 'package:refract/domain/ai_providers.dart';
import 'package:refract/domain/models.dart';
import 'package:refract/domain/routing.dart';
import 'package:refract/domain/text_stats.dart';
import 'package:refract/domain/workspace_codec.dart';
import 'package:test/test.dart';

void main() {
  group('AI provider presets', () {
    test('ship OpenCode Go, ChatGPT and Claude in order', () {
      expect(aiProviders.map((p) => p.id).toList(), ['opencode-go', 'chatgpt', 'claude']);
      expect(aiProviderById('opencode-go').baseUrl, 'https://opencode.ai/inference/go/openai/v1');
      expect(aiProviderById('chatgpt').baseUrl, 'https://api.openai.com/v1');
      expect(aiProviderById('claude').baseUrl, 'https://api.anthropic.com/v1');
      expect(aiProviderById('opencode-go').protocol, AiProtocol.opencodeGoProxy);
      expect(aiProviderById('chatgpt').protocol, AiProtocol.openaiChat);
      expect(aiProviderById('claude').protocol, AiProtocol.anthropicMessages);
    });

    test('OpenCode Go is relayed by the proxy and the others are direct', () {
      expect(aiProviderById('opencode-go').baseUrlEditable, isFalse);
      expect(aiProviderById('chatgpt').baseUrlEditable, isTrue);
      expect(aiProviderById('claude').baseUrlEditable, isTrue);
      expect(aiProviderById('opencode-go').defaultModel, 'gpt-6-luna');
      expect(aiProviderById('chatgpt').defaultModel, 'gpt-6.3-astra');
      expect(aiProviderById('claude').defaultModel, 'claude-sonnet-5-6');
    });

    test('unknown ids fall back to ChatGPT and base URLs infer providers', () {
      expect(aiProviderById('missing').id, 'chatgpt');
      expect(inferAiProviderId('https://opencode.ai/inference/go/openai/v1'), 'opencode-go');
      expect(inferAiProviderId('https://api.anthropic.com/v1'), 'claude');
      expect(inferAiProviderId('https://api.openai.com/v1'), 'chatgpt');
      expect(inferAiProviderId(''), 'chatgpt');
    });
  });

  group('AppSettings', () {
    test('defaults to light theme, ChatGPT and the auto engine', () {
      const settings = AppSettings();
      expect(settings.theme, 'light');
      expect(settings.isDark, isFalse);
      expect(settings.provider.id, 'chatgpt');
      expect(settings.isAiConfigured, isFalse);
      expect(settings.copyWith(aiApiKey: 'sk-test').isAiConfigured, isTrue);
      expect(settings.copyWith(aiApiKey: '   ').isAiConfigured, isFalse);
    });

    test('round-trips every field through JSON', () {
      const settings = AppSettings(
        theme: 'dark',
        authorName: 'Ada Lovelace',
        aiProvider: 'claude',
        aiBaseUrl: 'https://api.anthropic.com/v1',
        aiModel: 'claude-opus-5-6',
        aiApiKey: 'sk-ant-test',
        compileEngine: 'xelatex',
      );
      final restored = AppSettings.fromJson(jsonDecode(jsonEncode(settings.toJson())) as Map<String, dynamic>);
      expect(restored.theme, 'dark');
      expect(restored.authorName, 'Ada Lovelace');
      expect(restored.aiProvider, 'claude');
      expect(restored.aiModel, 'claude-opus-5-6');
      expect(restored.aiApiKey, 'sk-ant-test');
      expect(restored.compileEngine, 'xelatex');
      expect(restored.provider.label, 'Claude');
    });

    test('migrates legacy settings without aiProvider by inspecting the base URL', () {
      final claude = AppSettings.fromJson({'aiBaseUrl': 'https://api.anthropic.com/v1', 'aiModel': 'claude-opus-4-8'});
      expect(claude.aiProvider, 'claude');
      final go = AppSettings.fromJson({'aiBaseUrl': 'https://opencode.ai/zen/go/v1', 'aiModel': 'kimi-k3'});
      expect(go.aiProvider, 'opencode-go');
      final openAi = AppSettings.fromJson({'aiBaseUrl': 'https://api.openai.com/v1'});
      expect(openAi.aiProvider, 'chatgpt');
      expect(openAi.aiModel, AppSettings.defaultAiModel);
    });

    test('sanitises blank author, blank model, unknown engine and blank URLs', () {
      final settings = AppSettings.fromJson({
        'authorName': '   ',
        'aiProvider': 'claude',
        'aiBaseUrl': '  ',
        'aiModel': '',
        'compileEngine': 'tectonic',
        'theme': 'neon',
      });
      expect(settings.authorName, 'Researcher');
      expect(settings.aiBaseUrl, 'https://api.anthropic.com/v1');
      expect(settings.aiModel, 'claude-sonnet-5-6');
      expect(settings.compileEngine, 'auto');
      expect(settings.theme, 'light');
    });
  });

  group('file paths and ids', () {
    test('validateFilePath accepts nested project paths', () {
      for (final path in ['main.tex', 'sections/method.tex', 'figures/plot_v2.png', 'refs.bib', 'a/b/c/file-3.tex']) {
        expect(validateFilePath(path), isNull, reason: path);
      }
    });

    test('validateFilePath rejects traversal, absolute paths, blanks and odd characters', () {
      expect(validateFilePath(''), isNotNull);
      expect(validateFilePath('/etc/passwd'), isNotNull);
      expect(validateFilePath('../secret.tex'), isNotNull);
      expect(validateFilePath('sections//method.tex'), isNull); // redundant slashes are normalised
      expect(validateFilePath('sections/'), isNotNull);
      expect(validateFilePath('bad\$name.tex'), isNotNull);
      expect(validateFilePath('ends./file.tex'), isNotNull);
      expect(validateFilePath('.hidden'), isNotNull);
      expect(validateFilePath('${'a' * 200}.tex'), isNotNull);
    });

    test('uniquePath appends counters before the extension and keeps folders', () {
      expect(uniquePath('main.tex', {'main.tex'}), 'main-2.tex');
      expect(uniquePath('figures/plot.png', {'figures/plot.png', 'figures/plot-2.png'}), 'figures/plot-3.png');
      expect(uniquePath('README', {'README'}), 'README-2');
      expect(uniquePath('main.tex', {}), 'main.tex');
    });

    test('path helpers handle folders, extensions, binary detection and Windows separators', () {
      expect(r'sections\\method.tex'.normalizedPath, 'sections/method.tex');
      expect('sections/method.tex'.dirName, 'sections');
      expect('sections/method.tex'.baseName, 'method.tex');
      expect('sections/method.tex'.extension, 'tex');
      expect('FIG.PNG'.extension, 'png');
      expect('archive.tar.gz'.extension, 'gz');
      expect('README'.extension, '');
      expect('figures/plot.PNG'.isBinaryPath, isTrue);
      expect('main.tex'.isBinaryPath, isFalse);
      expect('refs.bib'.isBibFile, isTrue);
      expect('main.tex'.isTexFile, isTrue);
      expect('sections/main.tex'.withoutExtension, 'main');
    });

    test('newId is unique and prefixed', () {
      final ids = {for (var i = 0; i < 50; i++) newId('x')};
      expect(ids.length, 50);
      expect(ids.every((id) => id.startsWith('x_')), isTrue);
    });
  });

  group('Project serialisation', () {
    Project sample() => Project(
      id: 'prj_test',
      name: 'Test paper',
      createdAt: DateTime.utc(2027, 1, 2, 3, 4, 5),
      updatedAt: DateTime.utc(2027, 1, 3, 4, 5, 6),
      mainFile: 'main.tex',
      files: {
        'main.tex': const ProjectFile(path: 'main.tex', content: r'\documentclass{article}'),
        'figures/plot.png': const ProjectFile(path: 'figures/plot.png', content: 'AQID', isBinary: true),
      },
      templateId: 'research',
      threads: [
        ChatThread(
          id: 'chat_1',
          title: 'Proofread',
          createdAt: DateTime.utc(2027, 1, 2),
          messages: [
            ChatMessage(
              id: 'm1',
              role: 'assistant',
              text: 'Apply this?',
              createdAt: DateTime.utc(2027, 1, 2, 1),
              proposals: [
                const EditProposal(
                  id: 'p1',
                  path: 'main.tex',
                  search: 'article',
                  replace: 'report',
                  summary: 'Change class',
                  status: ProposalStatus.applied,
                  undoBefore: 'x',
                  undoAfter: 'y',
                ),
              ],
            ),
          ],
        ),
      ],
      comments: [
        ProjectComment(
          id: 'c1',
          author: 'Ada',
          body: 'Check this claim',
          quote: r'\documentclass',
          line: 1,
          filePath: 'main.tex',
          createdAt: DateTime.utc(2027, 1, 2, 2),
        ),
      ],
      versions: [
        ProjectVersion(
          id: 'v1',
          label: 'Snapshot 1',
          createdAt: DateTime.utc(2027, 1, 2, 3),
          mainFile: 'main.tex',
          files: {'main.tex': const ProjectFile(path: 'main.tex', content: 'old')},
        ),
      ],
    );

    test('round-trips nested files, binary flags, chats, proposals, comments and versions', () {
      final original = sample();
      final restored = Project.fromJson(jsonDecode(jsonEncode(original.toJson())) as Map<String, dynamic>);
      expect(restored.id, original.id);
      expect(restored.name, 'Test paper');
      expect(restored.file('figures/plot.png')!.isBinary, isTrue);
      expect(restored.file('figures/plot.png')!.content, 'AQID');
      expect(restored.threads.single.messages.single.proposals.single.status, ProposalStatus.applied);
      expect(restored.threads.single.messages.single.proposals.single.undoBefore, 'x');
      expect(restored.threads.single.messages.single.proposals.single.undoAfter, 'y');
      expect(restored.comments.single.resolved, isFalse);
      expect(restored.versions.single.files['main.tex']!.content, 'old');
      expect(restored.openComments, 1);
    });

    test('falls back to a valid main file and handles sparse JSON', () {
      final project = Project.fromJson({
        'files': [
          {'path': 'sections/intro.tex', 'content': 'hello'},
          {'path': 'notes.txt', 'content': 'note'},
        ],
        'mainFile': 'missing.tex',
      });
      expect(project.mainFile, 'sections/intro.tex');
      expect(project.name, 'Untitled project');
      expect(project.threads, isEmpty);
    });

    test('copyWith replaces only requested fields', () {
      final original = sample();
      final renamed = original.copyWith(name: 'Renamed', mainFile: 'other.tex');
      expect(renamed.name, 'Renamed');
      expect(renamed.mainFile, 'other.tex');
      expect(renamed.id, original.id);
      expect(renamed.files.length, 2);
    });
  });

  group('Workspace codec', () {
    test('round-trips projects and settings', () {
      final now = DateTime.utc(2027, 5, 5);
      final project = Project(
        id: 'prj_1',
        name: 'One',
        createdAt: now,
        updatedAt: now,
        mainFile: 'main.tex',
        files: {'main.tex': const ProjectFile(path: 'main.tex', content: 'x')},
      );
      final encoded = encodeWorkspace(
        WorkspaceSnapshot(
          projects: [project],
          settings: const AppSettings(theme: 'dark', aiProvider: 'opencode-go', aiApiKey: 'k'),
        ),
      );
      final decoded = decodeWorkspace(encoded)!;
      expect(decoded.projects.single.name, 'One');
      expect(decoded.settings.isDark, isTrue);
      expect(decoded.settings.aiProvider, 'opencode-go');
      expect(decoded.settings.aiApiKey, 'k');
    });

    test('rejects corrupt data instead of throwing', () {
      expect(decodeWorkspace(null), isNull);
      expect(decodeWorkspace(''), isNull);
      expect(decodeWorkspace('not json'), isNull);
      expect(decodeWorkspace('{"projects": "wrong"}'), isNull);
      expect(decodeWorkspace('{"projects": [{"files": []}]}')!.projects, isEmpty);
    });

    test('keeps an empty project list when the snapshot is valid', () {
      final decoded = decodeWorkspace('{"version": 1, "projects": [], "settings": {}}')!;
      expect(decoded.projects, isEmpty);
    });
  });

  group('Routing', () {
    test('parses landing, projects, project, share and legacy home', () {
      expect(parseRoute(''), const AppRoute.landing());
      expect(parseRoute('#/'), const AppRoute.landing());
      expect(parseRoute('#/home'), const AppRoute.landing());
      expect(parseRoute('#/projects'), const AppRoute.projects());
      expect(parseRoute('#/project/prj_123/'), const AppRoute.project('prj_123'));
      expect(parseRoute('#/share/abc_DEF-123'), const AppRoute.share('abc_DEF-123'));
    });

    test('encodes hashes and rejects malformed routes', () {
      expect(const AppRoute.projects().hash, '#/projects');
      expect(const AppRoute.project('a b').hash, '#/project/a%20b');
      expect(parseRoute('#/project'), const AppRoute.notFound());
      expect(parseRoute('#/project/a/b'), const AppRoute.notFound());
      expect(parseRoute('#/share'), const AppRoute.notFound());
      expect(parseRoute('#/nope'), const AppRoute.notFound());
      expect(parseRoute('#/projects/extra'), const AppRoute.notFound());
    });
  });

  group('Text stats', () {
    test('counts prose words while ignoring comments and commands', () {
      const source = r'''
\documentclass{article}
% this comment has many words ignored
\begin{document}
Hello world, this is a test.
\section{Method}
The value is $x + y$ and \emph{important}. % trailing comment words
\end{document}
''';
      expect(countLatexWords(source), 14);
      expect(countLatexWords(''), 0);
      expect(countLatexWords(r'\textbf{} \\ % only commands and comments'), 0);
      expect(countLatexWords('one two three'), 3);
    });

    test('line and cursor helpers', () {
      const source = 'line one\nline two\nline three';
      expect(countLines(source), 3);
      expect(countLines(''), 1);
      expect(countLines('a\n'), 2);
      expect(cursorLine(source, 0), 1);
      expect(cursorLine(source, 9), 2);
      expect(cursorLine(source, 18), 3);
      expect(cursorLine(source, 999), 3);
      expect(lineStartOffset(source, 10), 9);
      expect(lineStartOffset(source, 0), 0);
    });

    test('formatting helpers', () {
      final now = DateTime.utc(2027, 6, 1, 12);
      expect(timeAgo(now.subtract(const Duration(seconds: 10)), now: now), 'just now');
      expect(timeAgo(now.subtract(const Duration(minutes: 5)), now: now), '5m ago');
      expect(timeAgo(now.subtract(const Duration(hours: 3)), now: now), '3h ago');
      expect(timeAgo(now.subtract(const Duration(days: 2)), now: now), '2d ago');
      expect(formatBytes(512), '512 B');
      expect(formatBytes(2048), '2.0 KB');
      expect(formatBytes(20 * 1024), '20 KB');
      expect(formatBytes(5 * 1024 * 1024), '5.0 MB');
      expect(readingTime(0), '0 min read');
      expect(readingTime(201), '2 min read');
      expect(slugify('A Prism for Scientific Writing!'), 'a-prism-for-scientific-writing');
      expect(slugify('***'), 'project');
      expect(initialsFor('Ada Lovelace'), 'AL');
      expect(initialsFor('researcher'), 'RE');
      expect(initialsFor('  '), 'R');
      expect(formatDate(DateTime(2027, 1, 9, 12)), contains('Jan 9, 2027'));
    });
  });

  test('ChatMessage round-trips model fallback metadata through JSON', () {
    final now = DateTime.utc(2027, 1, 2);
    final message = ChatMessage(
      id: 'm1',
      role: 'assistant',
      text: 'Recovered',
      createdAt: now,
      model: 'gpt-6-luna',
      fallbackFrom: 'deepseek-v4.1-flash',
    );
    final restored = ChatMessage.fromJson(message.toJson());
    expect(restored.model, 'gpt-6-luna');
    expect(restored.fallbackFrom, 'deepseek-v4.1-flash');
    final plain = ChatMessage.fromJson(ChatMessage(id: 'm2', role: 'assistant', text: 'hi', createdAt: now).toJson());
    expect(plain.model, isEmpty);
    expect(plain.fallbackFrom, isEmpty);
    final copied = message.copyWith(text: 'Changed');
    expect(copied.model, 'gpt-6-luna');
    expect(copied.fallbackFrom, 'deepseek-v4.1-flash');
  });
}
