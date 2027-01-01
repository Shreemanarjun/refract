import 'package:refract/domain/ai_prompt.dart';
import 'package:refract/domain/edit_targets.dart';
import 'package:refract/domain/models.dart';
import 'package:test/test.dart';

Project project() => Project(
  id: 'prj_targets',
  name: 'Targets',
  createdAt: DateTime.utc(2027),
  updatedAt: DateTime.utc(2027),
  mainFile: 'main.tex',
  files: const {
    'main.tex': ProjectFile(path: 'main.tex', content: 'root'),
    'sections/approach.tex': ProjectFile(path: 'sections/approach.tex', content: 'approach'),
    'references.bib': ProjectFile(path: 'references.bib', content: '@article{k, title={T}}'),
  },
);

void main() {
  group('namedFilesInPrompt', () {
    test('finds files by full path or basename, case-insensitively', () {
      final p = project();
      expect(namedFilesInPrompt('Tighten sections/approach.tex please', p), {'sections/approach.tex'});
      expect(namedFilesInPrompt('Add an entry to REFERENCES.BIB', p), {'references.bib'});
      expect(namedFilesInPrompt('Fix main.tex and references.bib', p), {'main.tex', 'references.bib'});
      expect(namedFilesInPrompt('Proofread my paper', p), isEmpty);
    });

    test('respects token boundaries so partial path words do not match', () {
      final p = project();
      expect(namedFilesInPrompt('Explain notes.texs somehow', p), isEmpty);
      expect(namedFilesInPrompt('Try domain.tex', p), isEmpty);
      expect(namedFilesInPrompt('Open references.bib.', p), {'references.bib'});
      expect(namedFilesInPrompt('(main.tex)', p), {'main.tex'});
    });
  });

  group('proposalMatchesPromptTarget', () {
    test('defaults to the active file when no file is named', () {
      final p = project();
      expect(
        proposalMatchesPromptTarget(
          'Fix the compile error',
          p,
          activeFile: 'sections/approach.tex',
          proposalPath: 'sections/approach.tex',
        ),
        isTrue,
      );
      expect(
        proposalMatchesPromptTarget(
          'Fix the compile error',
          p,
          activeFile: 'sections/approach.tex',
          proposalPath: 'main.tex',
        ),
        isFalse,
      );
      expect(
        proposalMatchesPromptTarget(
          'Fix the compile error',
          p,
          activeFile: 'sections/approach.tex',
          proposalPath: 'sections/new.tex',
        ),
        isFalse,
      );
    });

    test('uses the main file when no file is active', () {
      final p = project();
      expect(proposalMatchesPromptTarget('Fix it', p, activeFile: null, proposalPath: 'main.tex'), isTrue);
      expect(proposalMatchesPromptTarget('Fix it', p, activeFile: null, proposalPath: 'references.bib'), isFalse);
    });

    test('allows explicitly named files even when the active file differs', () {
      final p = project();
      expect(
        proposalMatchesPromptTarget(
          'Add a citation to references.bib',
          p,
          activeFile: 'main.tex',
          proposalPath: 'references.bib',
        ),
        isTrue,
      );
      expect(
        proposalMatchesPromptTarget(
          'Add a citation to references.bib',
          p,
          activeFile: 'main.tex',
          proposalPath: 'main.tex',
        ),
        isFalse,
      );
      expect(
        proposalMatchesPromptTarget(
          'Tighten approach.tex',
          p,
          activeFile: 'main.tex',
          proposalPath: 'sections/approach.tex',
        ),
        isTrue,
      );
    });

    test('allows a new file path when the prompt explicitly names it', () {
      final p = project();
      expect(
        proposalMatchesPromptTarget(
          'Create sections/new.tex with the methods',
          p,
          activeFile: 'main.tex',
          proposalPath: 'sections/new.tex',
        ),
        isTrue,
      );
      expect(
        proposalMatchesPromptTarget(
          'Create sections/new.tex with the methods',
          p,
          activeFile: 'main.tex',
          proposalPath: 'main.tex',
        ),
        isFalse,
      );
    });

    test('handles prompts naming several files and stray path words', () {
      final p = project();
      expect(
        proposalMatchesPromptTarget(
          'Update main.tex and references.bib',
          p,
          activeFile: 'sections/approach.tex',
          proposalPath: 'main.tex',
        ),
        isTrue,
      );
      expect(
        proposalMatchesPromptTarget(
          'Update main.tex and references.bib',
          p,
          activeFile: 'sections/approach.tex',
          proposalPath: 'references.bib',
        ),
        isTrue,
      );
      expect(
        proposalMatchesPromptTarget(
          'Update main.tex and references.bib',
          p,
          activeFile: 'sections/approach.tex',
          proposalPath: 'sections/approach.tex',
        ),
        isFalse,
      );
    });
  });

  group('AI prompt target focus', () {
    test('tells the model the default edit target and path rules', () {
      final p = project();
      final messages = buildAiMessages(
        ChatThread(id: 'chat', title: 'Chat', createdAt: DateTime.utc(2027)),
        project: p,
        activeFile: 'sections/approach.tex',
      );
      final system = messages.first['content']!;
      expect(system, contains('ACTIVE FILE: sections/approach.tex'));
      expect(system, contains('DEFAULT EDIT TARGET: sections/approach.tex'));
      expect(system, contains('never redirect an edit to another file'));
      expect(system, contains('PROJECT FILES:'));
    });
  });
}
