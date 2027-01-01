import 'dart:convert';

import 'package:refract/domain/ai_prompt.dart';
import 'package:refract/domain/edit_proposals.dart';
import 'package:refract/domain/local_assistant.dart';
import 'package:refract/domain/models.dart';
import 'package:test/test.dart';

Project projectWithFiles(Map<String, String> files, {String? mainFile}) {
  final now = DateTime.utc(2027, 1, 1);
  final projectFiles = {
    for (final entry in files.entries)
      entry.key: ProjectFile(path: entry.key, content: entry.value, isBinary: entry.key.isBinaryPath),
  };
  return Project(
    id: 'prj',
    name: 'Test Paper',
    createdAt: now,
    updatedAt: now,
    mainFile: mainFile ?? 'main.tex',
    files: projectFiles,
  );
}

Project withProposal(Project project, EditProposal proposal) {
  final thread = ChatThread(
    id: 'chat_1',
    title: 'Test',
    createdAt: DateTime.utc(2027),
    messages: [
      ChatMessage(
        id: 'msg_1',
        role: 'assistant',
        text: 'Here is a change.',
        createdAt: DateTime.utc(2027),
        proposals: [proposal],
      ),
    ],
  );
  return project.copyWith(threads: [thread]);
}

EditProposal firstProposal(Project project) => project.threads.single.messages.single.proposals.single;

void main() {
  group('AI response parsing', () {
    test('parses a plain JSON reply with edits', () {
      final response = parseAiResponse(
        jsonEncode({
          'reply': 'I tightened the intro.',
          'edits': [
            {'path': r'sections\intro.tex', 'search': 'In order to', 'replace': 'To', 'summary': 'Tighten phrase'},
          ],
        }),
      );
      expect(response.reply, 'I tightened the intro.');
      expect(response.proposals.single.path, 'sections/intro.tex');
      expect(response.proposals.single.search, 'In order to');
      expect(response.proposals.single.replace, 'To');
      expect(response.proposals.single.summary, 'Tighten phrase');
      expect(response.proposals.single.status, ProposalStatus.pending);
    });

    test('unwraps fenced JSON and ignores invalid edits', () {
      final response = parseAiResponse('''
```json
{"reply":"Done","edits":[{"path":"main.tex","search":"a","replace":"b"},{"path":"","search":"x","replace":"y"},{"path":"main.tex","search":"","replace":""},{"path":"new.tex","search":"","replace":"hello","summary":"New file"}]}
```
''');
      expect(response.reply, 'Done');
      expect(response.proposals.length, 2);
      expect(response.proposals.last.path, 'new.tex');
      expect(response.proposals.last.summary, 'New file');
    });

    test('recovers JSON embedded in prose', () {
      final response = parseAiResponse('Here you go: {"reply":"Fixed","edits":[]} — enjoy!');
      expect(response.reply, 'Fixed');
      expect(response.proposals, isEmpty);
    });

    test('treats non-JSON text as a plain reply', () {
      final response = parseAiResponse('Just a plain answer with braces {not json}.');
      expect(response.reply, 'Just a plain answer with braces {not json}.');
      expect(response.proposals, isEmpty);
      expect(parseAiResponse('   ').reply, contains('empty'));
    });
  });

  group('Proposal apply, dismiss and undo', () {
    test('replaces a unique search fragment and restores it on undo', () {
      final base = projectWithFiles({'main.tex': 'Hello world, this is old text.'});
      final pending = withProposal(
        base,
        const EditProposal(
          id: 'p1',
          path: 'main.tex',
          search: 'old text',
          replace: 'new text',
          summary: 'Refresh wording',
        ),
      );
      final applied = applyProposal(pending, 'p1');
      expect(applied.ok, isTrue);
      expect(applied.project.files['main.tex']!.content, 'Hello world, this is new text.');
      expect(firstProposal(applied.project).status, ProposalStatus.applied);
      expect(firstProposal(applied.project).canUndo, isTrue);

      final undone = undoProposal(applied.project, 'p1');
      expect(undone.ok, isTrue);
      expect(undone.project.files['main.tex']!.content, 'Hello world, this is old text.');
      expect(firstProposal(undone.project).status, ProposalStatus.pending);
      expect(firstProposal(undone.project).canUndo, isFalse);
    });

    test('re-applying after undo works with a fresh undo snapshot', () {
      final pending = withProposal(
        projectWithFiles({'main.tex': 'alpha beta'}),
        const EditProposal(id: 'p1', path: 'main.tex', search: 'beta', replace: 'gamma', summary: 'Rename'),
      );
      final applied = applyProposal(pending, 'p1').project;
      final undone = undoProposal(applied, 'p1').project;
      expect(undone.files['main.tex']!.content, 'alpha beta');
      final again = applyProposal(undone, 'p1').project;
      expect(again.files['main.tex']!.content, 'alpha gamma');
      expect(undoProposal(again, 'p1').project.files['main.tex']!.content, 'alpha beta');
    });

    test('creates a new file and removes it on undo', () {
      final base = projectWithFiles({'main.tex': 'x'});
      final pending = withProposal(
        base,
        const EditProposal(
          id: 'p1',
          path: 'sections/new.tex',
          search: '',
          replace: 'Fresh content',
          summary: 'Create file',
        ),
      );
      final applied = applyProposal(pending, 'p1').project;
      expect(applied.files['sections/new.tex']!.content, 'Fresh content');
      final undone = undoProposal(applied, 'p1').project;
      expect(undone.files.containsKey('sections/new.tex'), isFalse);
      expect(undone.files['main.tex']!.content, 'x');
    });

    test('appends to an existing file with the right separator and undoes exactly', () {
      for (final initial in ['line', 'line\n', '']) {
        final pending = withProposal(
          projectWithFiles({'main.tex': initial, 'refs.bib': ''}),
          const EditProposal(
            id: 'p1',
            path: 'refs.bib',
            search: '',
            replace: '@article{k, title={T}}',
            summary: 'Add reference',
          ),
        );
        final applied = applyProposal(pending, 'p1').project;
        expect(applied.files['refs.bib']!.content, isNotEmpty);
        expect(applied.files['refs.bib']!.content, endsWith('@article{k, title={T}}'));
        final undone = undoProposal(applied, 'p1').project;
        expect(undone.files['refs.bib']!.content, '');
      }

      final notEmpty = projectWithFiles({'refs.bib': 'old entry'});
      final pending = withProposal(
        notEmpty,
        const EditProposal(id: 'p1', path: 'refs.bib', search: '', replace: 'new entry', summary: 'Append'),
      );
      final applied = applyProposal(pending, 'p1').project;
      expect(applied.files['refs.bib']!.content, 'old entry\n\nnew entry');
      expect(undoProposal(applied, 'p1').project.files['refs.bib']!.content, 'old entry');

      final withNewline = projectWithFiles({'refs.bib': 'old entry\n'});
      final pending2 = withProposal(
        withNewline,
        const EditProposal(id: 'p1', path: 'refs.bib', search: '', replace: 'new entry', summary: 'Append'),
      );
      final applied2 = applyProposal(pending2, 'p1').project;
      expect(applied2.files['refs.bib']!.content, 'old entry\n\nnew entry');
      expect(undoProposal(applied2, 'p1').project.files['refs.bib']!.content, 'old entry\n');
    });

    test('rejects ambiguous, missing, non-pending and binary edits', () {
      final base = projectWithFiles({'main.tex': 'same same', 'figures/img.png': 'AQID'});
      final ambiguous = withProposal(
        base,
        const EditProposal(id: 'p1', path: 'main.tex', search: 'same', replace: 'different', summary: 'Ambig'),
      );
      expect(applyProposal(ambiguous, 'p1').error, contains('2 places'));

      final missing = withProposal(
        base,
        const EditProposal(id: 'p1', path: 'main.tex', search: 'absent', replace: 'x', summary: 'Missing'),
      );
      expect(applyProposal(missing, 'p1').error, contains('no longer'));

      final missingFile = withProposal(
        base,
        const EditProposal(id: 'p1', path: 'nope.tex', search: 'x', replace: 'y', summary: 'No file'),
      );
      expect(applyProposal(missingFile, 'p1').error, contains('does not exist'));

      final binary = withProposal(
        base,
        const EditProposal(id: 'p1', path: 'figures/img.png', search: '', replace: 'data', summary: 'Binary'),
      );
      expect(applyProposal(binary, 'p1').error, contains('binary'));

      final badPath = withProposal(
        base,
        const EditProposal(id: 'p1', path: '../escape.tex', search: '', replace: 'x', summary: 'Escape'),
      );
      expect(applyProposal(badPath, 'p1').error, contains('invalid'));

      expect(applyProposal(base, 'missing-id').error, contains('no longer exists'));
      final applied = applyProposal(ambiguous, 'does-not-exist');
      expect(applied.ok, isFalse);
    });

    test('dismiss hides a pending suggestion and blocks apply', () {
      final pending = withProposal(
        projectWithFiles({'main.tex': 'alpha'}),
        const EditProposal(id: 'p1', path: 'main.tex', search: 'alpha', replace: 'beta', summary: 'Change'),
      );
      final dismissed = dismissProposal(pending, 'p1').project;
      expect(firstProposal(dismissed).status, ProposalStatus.dismissed);
      expect(applyProposal(dismissed, 'p1').error, contains('already been handled'));
      expect(dismissProposal(dismissed, 'p1').error, contains('Only pending'));
    });

    test('undo refuses to overwrite edits made after applying', () {
      final pending = withProposal(
        projectWithFiles({'main.tex': 'alpha beta'}),
        const EditProposal(id: 'p1', path: 'main.tex', search: 'beta', replace: 'gamma', summary: 'Rename'),
      );
      final applied = applyProposal(pending, 'p1').project;
      final manuallyEdited = applied.copyWith(
        files: {'main.tex': const ProjectFile(path: 'main.tex', content: 'alpha gamma plus my own words')},
      );
      final result = undoProposal(manuallyEdited, 'p1');
      expect(result.ok, isFalse);
      expect(result.error, contains('changed'));
      expect(result.project.files['main.tex']!.content, 'alpha gamma plus my own words');
      expect(undoProposal(pending, 'p1').error, contains('Only applied'));
    });

    test('undo refuses to delete a newly created file that became main', () {
      final pending = withProposal(
        projectWithFiles({'main.tex': 'x'}),
        const EditProposal(id: 'p1', path: 'newmain.tex', search: '', replace: 'fresh', summary: 'New main'),
      );
      final applied = applyProposal(pending, 'p1').project.copyWith(mainFile: 'newmain.tex');
      expect(undoProposal(applied, 'p1').error, contains('Set another main file'));
    });
  });

  group('Prompt context', () {
    test('includes files, active file, compile error and log tail', () {
      final project = projectWithFiles({
        'main.tex': 'main body',
        'refs.bib': '@article{k, title={T}}',
        'figures/plot.png': 'AQID',
      });
      final context = buildProjectContext(
        project,
        activeFile: 'refs.bib',
        compileError: '/main.tex:3: Undefined control sequence.',
        compileLog: 'x' * 5000 + 'TAIL-MARKER',
      );
      expect(context, contains('PROJECT: Test Paper'));
      expect(context, contains('MAIN FILE: main.tex'));
      expect(context, contains('ACTIVE FILE: refs.bib'));
      expect(context, contains('--- FILE: main.tex ---'));
      expect(context, contains('main body'));
      expect(context, contains('[binary asset, 4 base64 characters]'));
      expect(context, contains('Undefined control sequence'));
      expect(context, contains('TAIL-MARKER'));
      expect(context, isNot(contains('x' * 4500)));
    });

    test('truncates oversized files in context', () {
      final project = projectWithFiles({'main.tex': 'a' * 500});
      final context = buildProjectContext(project, maxFileChars: 100);
      expect(context, contains('[truncated 400 characters]'));
    });

    test('builds a system message plus recent non-error history', () {
      final project = projectWithFiles({'main.tex': 'main'});
      final messages = [
        for (var i = 0; i < 8; i++)
          ChatMessage(
            id: 'm$i',
            role: i.isEven ? 'user' : 'assistant',
            text: 'message $i',
            createdAt: DateTime.utc(2027),
          ),
        ChatMessage(id: 'err', role: 'assistant', text: 'API failed', createdAt: DateTime.utc(2027), isError: true),
      ];
      final thread = ChatThread(id: 'c', title: 'Chat', createdAt: DateTime.utc(2027), messages: messages);
      final built = buildAiMessages(thread, project: project, historyLimit: 4);
      expect(built.first['role'], 'system');
      expect(built.first['content'], contains('single JSON object'));
      expect(built.first['content'], contains('main'));
      expect(built.length, 5);
      expect(built.skip(1).map((m) => m['content']), ['message 4', 'message 5', 'message 6', 'message 7']);
      expect(built.any((m) => m['content'] == 'API failed'), isFalse);
    });
  });

  group('Local assistant', () {
    test('proofreads repeated words, wordy phrases, citations and ellipses', () {
      final project = projectWithFiles({
        'main.tex':
            'We utilize the the method in order to test results ... as shown \\citep{knuth}.\nA clean line.\n% utilize the the in order to in a comment\n',
      });
      final result = localAssistantReply(project: project, activeFile: 'main.tex', prompt: '/proofread');
      expect(result.proposals, isNotEmpty);
      expect(result.text, contains('suggested revision'));
      // All detected issues live on one line, so one proposal fixes the whole line.
      expect(result.proposals.length, 1);
      final proposal = result.proposals.single;
      expect(proposal.path, 'main.tex');
      expect(proposal.search, isNot(contains('%')));
      expect(proposal.replace, isNot(contains('utilize')));
      expect(proposal.replace, isNot(contains('the the')));
      expect(proposal.replace, isNot(contains('in order to')));
      expect(proposal.replace, contains(r'\ldots{}'));
      expect(proposal.replace, contains(r'~\citep{knuth}'));
      expect(proposal.search, isNot(contains('A clean line.')));
      expect(proposal.search, isNot(contains('%')));

      final pending = withProposal(project, proposal);
      final applied = applyProposal(pending, proposal.id);
      expect(applied.ok, isTrue);
      final content = applied.project.files['main.tex']!.content;
      expect(content, startsWith('We use the method to test results'));
      expect(content, contains(r'~\citep{knuth}'));
      expect(content, contains('% utilize the the in order to in a comment'));
    });

    test('proofreading proposals always apply cleanly even when lines repeat', () {
      final project = projectWithFiles({
        'a.tex': 'We utilize this.\nSame neutral line.\nAnother line.\nSame neutral line.\n',
        'b.tex': 'We utilize that in order to win.\n',
      });
      final result = localAssistantReply(project: project, activeFile: 'a.tex', prompt: 'Please proofread my paper');
      expect(result.proposals.length, 2);
      var current = project;
      for (final proposal in result.proposals) {
        current = withProposal(current, proposal);
        final applied = applyProposal(current, proposal.id);
        expect(applied.ok, isTrue, reason: applied.error);
        current = applied.project;
      }
      expect(current.files['a.tex']!.content, contains('We use this.'));
      expect(current.files['b.tex']!.content, contains('We use that to win.'));
    });

    test('proofreading a clean paper reports no issues and skips comments', () {
      final project = projectWithFiles({'main.tex': 'A clear sentence with no issues.\n% the the in order to\n'});
      final result = localAssistantReply(project: project, activeFile: 'main.tex', prompt: '/proofread');
      expect(result.proposals, isEmpty);
      expect(result.text, contains('no mechanical style issues'));
    });

    test('outline lists sections with their nesting and line numbers', () {
      final project = projectWithFiles({
        'main.tex': r'''\section{Introduction}
Text
\subsection{Background}
More
\subsubsection*{Detail}
\section{Method}
''',
      });
      final result = localAssistantReply(project: project, activeFile: 'main.tex', prompt: 'Outline the document');
      expect(result.proposals, isEmpty);
      expect(result.text, contains('Outline of main.tex (4 headings)'));
      expect(result.text, contains('• Introduction  (line 1)'));
      expect(result.text, contains('  • Background  (line 3)'));
      expect(result.text, contains('    • Detail  (line 5)'));
      expect(result.text, contains('• Method  (line 6)'));
    });

    test('stats reports words, files, sources, notes and main file', () {
      final project =
          projectWithFiles({
            'main.tex': 'One two three four five.',
            'refs.bib': '@article{a, title={A}}\n@book{b, title={B}}',
          }).copyWith(
            comments: [
              ProjectComment(
                id: 'n1',
                author: 'A',
                body: 'b',
                quote: '',
                line: 1,
                filePath: 'main.tex',
                createdAt: DateTime.utc(2027),
              ),
            ],
          );
      final result = localAssistantReply(project: project, activeFile: 'main.tex', prompt: 'Show stats for this paper');
      expect(result.text, contains('5 words'));
      expect(result.text, contains('1 LaTeX source'));
      expect(result.text, contains('2 bibliography entries'));
      expect(result.text, contains('1 open comments'));
    });

    test('points literature questions at the Sources tab and explains offline limits', () {
      final project = projectWithFiles({'main.tex': 'x'});
      final lit = localAssistantReply(project: project, activeFile: 'main.tex', prompt: 'Find papers about attention');
      expect(lit.text, contains('Sources tab'));
      expect(lit.text, contains('OpenAlex'));
      final fallback = localAssistantReply(
        project: project,
        activeFile: 'main.tex',
        prompt: 'Draft a new introduction for me',
      );
      expect(fallback.text, contains('offline assistant'));
      expect(fallback.text, contains('Settings'));
      expect(fallback.proposals, isEmpty);
    });

    test('fixes an undefined booktabs command by loading the package', () {
      final project = projectWithFiles({
        'main.tex': r'''\documentclass{article}
\usepackage{amsmath}
\begin{document}
\begin{tabular}{lr}
\toprule
A & B \\
\bottomrule
\end{tabular}
\end{document}''',
      });
      const error = '/main.tex:5: Undefined control sequence.';
      const log = '! Undefined control sequence.\nl.5 \\toprule\n';
      final result = localAssistantReply(
        project: project,
        activeFile: 'main.tex',
        prompt: 'Fix my compile error',
        compileError: error,
        compileLog: log,
      );
      expect(result.proposals.length, 1);
      final proposal = result.proposals.single;
      expect(proposal.path, 'main.tex');
      expect(proposal.search, r'\documentclass{article}');
      expect(proposal.replace, '\\documentclass{article}\n\\usepackage{booktabs}');
      expect(result.text, contains('booktabs'));

      final applied = applyProposal(withProposal(project, proposal), proposal.id);
      expect(applied.ok, isTrue);
      expect(applied.project.files['main.tex']!.content, contains('\\usepackage{booktabs}\n\\usepackage{amsmath}'));
    });

    test('does not duplicate a package that is already loaded', () {
      final project = projectWithFiles({
        'main.tex': r'''\documentclass{article}
\usepackage{amsmath,booktabs}
\begin{document}
\toprule
\end{document}''',
      });
      final result = localAssistantReply(
        project: project,
        activeFile: 'main.tex',
        prompt: 'fix the error',
        compileError: 'Undefined control sequence.',
        compileLog: 'l.4 \\toprule',
      );
      expect(result.proposals, isEmpty);
      expect(result.text, contains('already loaded'));
    });

    test('maps undefined environments to packages', () {
      final project = projectWithFiles({
        'main.tex': r'''\documentclass{article}
\begin{document}
\begin{tikzpicture}
\draw (0,0) -- (1,1);
\end{tikzpicture}
\end{document}''',
      });
      final result = localAssistantReply(
        project: project,
        activeFile: 'main.tex',
        prompt: 'Fix my compile error',
        compileError: "LaTeX Error: Environment tikzpicture undefined.",
      );
      expect(result.proposals.single.replace, contains(r'\usepackage{tikz}'));
      expect(result.text, contains('tikzpicture'));
    });

    test('adds a missing end document and explains missing asset files', () {
      final project = projectWithFiles({
        'main.tex': r'''\documentclass{article}
\begin{document}
\includegraphics{figures/missing.png}
''',
      });
      final result = localAssistantReply(
        project: project,
        activeFile: 'main.tex',
        prompt: 'Fix my compile error',
        compileError: "LaTeX Error: File `figures/missing.png' not found.",
        compileLog: '! LaTeX Error: File `figures/missing.png\' not found.\n! Emergency stop.',
      );
      expect(result.proposals.any((p) => p.search.isEmpty && p.replace.contains(r'\end{document}')), isTrue);
      expect(result.text, contains('figures/missing.png'));
      expect(result.text, contains('Upload it'));
    });

    test('reports when there is no compile error or no automatic fix', () {
      final project = projectWithFiles({'main.tex': 'x'});
      final none = localAssistantReply(project: project, activeFile: 'main.tex', prompt: 'Fix my compile errors');
      expect(none.proposals, isEmpty);
      expect(none.text, contains('no compile error'));
      final unknown = localAssistantReply(
        project: project,
        activeFile: 'main.tex',
        prompt: '/fix',
        compileError: '! Undefined control sequence: \\mysterymacro',
        compileLog: 'l.1 \\mysterymacro',
      );
      expect(unknown.proposals, isEmpty);
      expect(unknown.text, contains('\\mysterymacro'));
    });

    test('probability of proposals having unique ids', () {
      final project = projectWithFiles({'main.tex': 'We utilize this.\nWe utilize that.\n'});
      final result = localAssistantReply(project: project, activeFile: 'main.tex', prompt: '/proofread');
      expect(result.proposals.map((p) => p.id).toSet().length, result.proposals.length);
    });
  });
}
