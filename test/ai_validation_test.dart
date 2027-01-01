import 'package:refract/domain/ai_prompt.dart';
import 'package:refract/domain/edit_proposals.dart';
import 'package:refract/domain/models.dart';
import 'package:test/test.dart';

Project project() => Project(
  id: 'prj_validate',
  name: 'Validation',
  createdAt: DateTime.utc(2027),
  updatedAt: DateTime.utc(2027),
  mainFile: 'main.tex',
  files: const {
    'main.tex': ProjectFile(
      path: 'main.tex',
      content: r'''\documentclass{article}
\begin{document}
Hello world. Hello world.
\section{Intro}
Text.
\end{document}''',
    ),
    'sections/approach.tex': ProjectFile(path: 'sections/approach.tex', content: 'Approach body'),
    'figures/plot.png': ProjectFile(path: 'figures/plot.png', content: 'aGVsbG8=', isBinary: true),
  },
);

EditProposal proposal({
  String path = 'main.tex',
  String search = '',
  String replace = '% appended',
  String summary = 'Edit',
}) => EditProposal(id: 'p1', path: path, search: search, replace: replace, summary: summary);

void main() {
  group('validateAiProposal', () {
    test('accepts a unique exact search match and returns the canonical path', () {
      final p = project();
      final ok = validateAiProposal(p, proposal(search: r'\section{Intro}', replace: r'\section{Background}'));
      expect(ok.ok, isTrue);
      expect(ok.path, 'main.tex');
    });

    test('canonicalizes path casing against project files', () {
      final p = project();
      final ok = validateAiProposal(
        p,
        proposal(path: 'Sections/Approach.tex', search: 'Approach body', replace: 'New approach'),
      );
      expect(ok.ok, isTrue);
      expect(ok.path, 'sections/approach.tex');
    });

    test('rejects search text that is missing or matches more than once', () {
      final p = project();
      final missing = validateAiProposal(p, proposal(search: 'Not in the file'));
      expect(missing.ok, isFalse);
      expect(missing.error, contains('not found in main.tex'));
      expect(missing.error, contains('Copy the exact current text'));

      final ambiguous = validateAiProposal(p, proposal(search: 'Hello world.'));
      expect(ambiguous.ok, isFalse);
      expect(ambiguous.error, contains('matches 2 places'));
      expect(ambiguous.error, contains('surrounding text'));
    });

    test('rejects missing files for text edits and lists existing project files', () {
      final p = project();
      final missing = validateAiProposal(p, proposal(path: 'sections/missing.tex', search: 'x', replace: 'y'));
      expect(missing.ok, isFalse);
      expect(missing.error, contains('does not exist in the project'));
      expect(missing.error, contains('main.tex'));
      expect(missing.error, contains('sections/approach.tex'));
    });

    test('supports append and new-file edits while rejecting binary edits and invalid paths', () {
      final p = project();
      final append = validateAiProposal(p, proposal(path: 'sections/approach.tex', replace: 'more'));
      expect(append.ok, isTrue);

      final newFile = validateAiProposal(p, proposal(path: 'sections/new.tex', replace: 'Fresh'));
      expect(newFile.ok, isTrue);
      expect(newFile.path, 'sections/new.tex');

      final binarySearch = validateAiProposal(p, proposal(path: 'figures/plot.png', search: 'aGVsbG8=', replace: 'x'));
      expect(binarySearch.ok, isFalse);
      expect(binarySearch.error, contains('binary file'));

      final binaryAppend = validateAiProposal(p, proposal(path: 'figures/plot.png', replace: 'x'));
      expect(binaryAppend.ok, isFalse);
      expect(binaryAppend.error, contains('binary file'));

      final empty = validateAiProposal(p, proposal(replace: ''));
      expect(empty.ok, isFalse);
      expect(empty.error, contains('empty'));

      final traversal = validateAiProposal(p, proposal(path: '../escape.tex', replace: 'x'));
      expect(traversal.ok, isFalse);
      expect(traversal.error, contains('Invalid path'));
    });

    test('rejects edits that would exceed file or project limits', () {
      final p = project();
      final tooBig = validateAiProposal(p, proposal(path: 'big.tex', replace: 'x' * (maxFileBytes + 1)));
      expect(tooBig.ok, isFalse);
      expect(tooBig.error, contains('3 MB'));

      final files = <String, ProjectFile>{};
      for (var i = 0; i < maxProjectFiles; i++) {
        files['f$i.tex'] = ProjectFile(path: 'f$i.tex', content: 'x');
      }
      final full = Project(
        id: 'p',
        name: 'Full',
        createdAt: DateTime.utc(2027),
        updatedAt: DateTime.utc(2027),
        mainFile: 'f0.tex',
        files: files,
      );
      final extra = validateAiProposal(full, proposal(path: 'extra.tex', replace: 'x'));
      expect(extra.ok, isFalse);
      expect(extra.error, contains('maximum number of files'));
    });
  });

  group('checkAiResponse', () {
    test('keeps valid proposals, canonicalizes casing, and reports invalid ones', () {
      final p = project();
      final response = AiResponse(
        reply: 'Proposed changes.',
        proposals: [
          const EditProposal(
            id: 'a',
            path: 'Sections/Approach.tex',
            search: 'Approach body',
            replace: 'Better body',
            summary: 'Improve approach',
          ),
          const EditProposal(id: 'b', path: 'main.tex', search: 'stale text', replace: 'new', summary: 'Stale edit'),
          const EditProposal(id: 'c', path: 'main.tex', search: '', replace: '% appendix', summary: 'Append appendix'),
        ],
      );
      final check = checkAiResponse(p, response);
      expect(check.valid, isFalse);
      expect(check.response.proposals.map((e) => e.id), ['a', 'c']);
      expect(check.response.proposals.first.path, 'sections/approach.tex');
      expect(check.invalidProposals.single.id, 'b');
      expect(check.issues.single, contains('stale text'));
      expect(check.issues.single, contains('Stale edit'));
    });

    test('all-valid responses have no issues and repair prompt contains each issue', () {
      final p = project();
      final response = AiResponse(
        reply: 'Good.',
        proposals: [proposal(search: 'Text.', replace: 'Better text.')],
      );
      final check = checkAiResponse(p, response);
      expect(check.valid, isTrue);
      expect(check.issues, isEmpty);
      final prompt = buildEditRepairPrompt(['Edit 1 for "main.tex": search text was not found']);
      expect(prompt, contains('did not validate'));
      expect(prompt, contains('Edit 1 for "main.tex"'));
      expect(prompt, contains('Return the corrected complete JSON object only'));
      expect(prompt, contains('copied verbatim'));
      expect(prompt, contains('Do not claim an edit was applied'));
    });
  });

  group('AI prompt correctness rules', () {
    test('system prompt states workspace files are the source of truth and bans stale search fragments', () {
      final p = project();
      final messages = buildAiMessages(
        ChatThread(id: 'c', title: 'Chat', createdAt: DateTime.utc(2027)),
        project: p,
        activeFile: 'main.tex',
      );
      final system = messages.first['content']!;
      expect(system, contains('single source of truth for file contents'));
      expect(system, contains('If the user pastes text that differs'));
      expect(system, contains('Every "search" string must be copied verbatim'));
      expect(system, contains('Never use ellipses, line numbers, placeholders'));
      expect(system, contains('Never claim an edit was applied'));
      expect(system, contains('If the request is ambiguous'));
      expect(system, contains('Be concise, direct, and useful'));
    });
  });
}
