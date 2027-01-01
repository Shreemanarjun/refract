import 'package:refract/domain/highlight.dart';
import 'package:refract/domain/snippets.dart';
import 'package:test/test.dart';

String typeOf(List<HighlightToken> tokens, String text) => tokens.firstWhere((t) => t.text == text).type;

void main() {
  group('LaTeX highlighting', () {
    test('tokens always preserve the exact source text', () {
      const samples = [
        '',
        r'\documentclass{article}',
        r'Hello % comment'
            '\n'
            r'\textbf{bold}',
        r'$E = mc^2$ and \[x \in \mathbb{R}\]',
        r'\begin{equation} a = b \label{eq:1} \end{equation}',
        r'\citep[see][p. 2]{knuth1984, lamport1994}',
        r'An escaped \% sign and a \\ line break',
        'multi\nline\n'
            r'$unclosed math',
      ];
      for (final sample in samples) {
        final tokens = highlightLatex(sample);
        expect(tokens.map((t) => t.text).join(), sample, reason: sample);
        expect(tokens.every((t) => t.text.isNotEmpty), isTrue);
      }
    });

    test('classifies comments, commands, braces, environments and arguments', () {
      final tokens = highlightLatex(
        'Text % note\n\\section{Intro}\n\\begin{align}\na &= b \\label{eq:a}\n\\end{align}',
      );
      expect(typeOf(tokens, '% note'), 'comment');
      expect(typeOf(tokens, r'\section'), 'command');
      expect(typeOf(tokens, 'Intro'), 'plain');
      expect(typeOf(tokens, r'\begin'), 'command');
      expect(typeOf(tokens, 'align'), 'env');
      expect(typeOf(tokens, '{'), 'brace');
      expect(typeOf(tokens, r'\label'), 'command');
      expect(typeOf(tokens, 'eq:a'), 'ref');
    });

    test('distinguishes citations, references and math', () {
      final cite = highlightLatex(r'See \citep[see][p. 2]{vaswani2017attention} and \ref{fig:one}.');
      expect(typeOf(cite, 'vaswani2017attention'), 'cite');
      expect(typeOf(cite, 'fig:one'), 'ref');
      expect(typeOf(cite, r'\citep'), 'command');
      expect(cite.any((t) => t.type == 'plain' && t.text.contains('see')), isTrue);

      final math = highlightLatex(r'Inline $a+b$ and display \[c^2\] plus \(d\)');
      expect(math.where((t) => t.type == 'math').map((t) => t.text).join(), r'$a+b$\[c^2\]\(d\)');
      expect(math.where((t) => t.type == 'plain').map((t) => t.text).join(), 'Inline  and display  plus ');
    });

    test('math environments mark their body as math until the closing environment', () {
      final tokens = highlightLatex('\\begin{equation}\nE = mc^2\n\\end{equation}\nafter');
      final mathText = tokens.where((t) => t.type == 'math').map((t) => t.text).join();
      expect(mathText, contains('E = mc^2'));
      expect(mathText, isNot(contains('after')));
      expect(tokens.last.text.trim(), 'after');
      expect(tokens.last.type, 'plain');
    });

    test('escaped percent signs do not start comments', () {
      final tokens = highlightLatex(r'50\% done % real comment');
      expect(tokens.any((t) => t.type == 'comment' && t.text == '% real comment'), isTrue);
      expect(tokens.where((t) => t.type == 'comment').length, 1);
      expect(tokens.any((t) => t.text == r'\%' && t.type == 'command'), isTrue);
    });

    test('math delimiters inside a math environment stay math', () {
      final tokens = highlightLatex(r'\begin{align} \text{cost \$5} \end{align}');
      expect(tokens.map((t) => t.text).join(), r'\begin{align} \text{cost \$5} \end{align}');
      expect(tokens.any((t) => t.type == 'math' && t.text.contains('cost')), isTrue);
    });
  });

  group('Snippets', () {
    test('all snippet ids are unique and non-empty', () {
      final ids = <String>[];
      for (final group in snippetGroups) {
        for (final item in group.items) {
          ids.add(item.id);
          expect(item.label.isNotEmpty, isTrue);
          expect(item.template.isNotEmpty, isTrue);
          expect(item.detail.isNotEmpty, isTrue);
        }
      }
      expect(ids.toSet().length, ids.length);
      expect(snippetById.length, ids.length);
      expect(snippetById.keys.toSet(), ids.toSet());
    });

    test('insertSnippetAt removes the caret marker and places the cursor there', () {
      final edit = insertSnippetAt('Hello world', 6, 11, '\\textbf{${snippetCursor}}');
      expect(edit.source, r'Hello \textbf{}');
      expect(edit.cursor, r'Hello \textbf{'.length);
      final plain = insertSnippetAt('ab', 1, 1, r'\alpha');
      expect(plain.source, r'a\alphab');
      expect(plain.cursor, r'a\alpha'.length);
    });

    test('insertSnippetAt replaces a selected range', () {
      final edit = insertSnippetAt(r'Use TEXT here', 4, 8, '\\emph{${snippetCursor}}');
      expect(edit.source, r'Use \emph{} here');
      expect(edit.cursor, r'Use \emph{'.length);
    });
  });

  group('Autocomplete', () {
    test('suggests LaTeX commands from a backslash prefix', () {
      final context = completionContext(r'\doc', 4)!;
      expect(context.kind, CompletionKind.command);
      expect(context.start, 0);
      expect(context.items.first.label, r'\documentclass');
      expect(context.items.first.insertText, '\\documentclass{${snippetCursor}}');

      final section = completionContext(r'\subs', 5)!;
      expect(section.items.map((i) => i.label), containsAll([r'\subsection', r'\subsubsection']));
      expect(section.items.length, lessThanOrEqualTo(8));
    });

    test('returns null when nothing matches or the backslash is escaped', () {
      expect(completionContext(r'\zzzznotacommand', 16), isNull);
      expect(completionContext(r'\\section', 9), isNull);
      expect(completionContext('plain text', 10), isNull);
      expect(completionContext('', 0), isNull);
    });

    test('completes citation keys inside cite commands and after commas', () {
      final keys = {'vaswani2017attention', 'lamport1994latex', 'shannon1948mathematical'};
      final titles = {'vaswani2017attention': 'Attention Is All You Need'};
      final context = completionContext(r'As shown in \citep[see]{vas', 29, bibKeys: keys, bibTitles: titles)!;
      expect(context.kind, CompletionKind.citation);
      expect(context.query, 'vas');
      expect(context.start, 24);
      expect(context.items.single.label, 'vaswani2017attention');
      expect(context.items.single.detail, 'Attention Is All You Need');
      expect(
        applyCompletion(r'As shown in \citep[see]{vas', 29, context, context.items.single).source,
        r'As shown in \citep[see]{vaswani2017attention',
      );

      const multi = r'\cite{lamport1994latex, sha';
      final second = completionContext(multi, multi.length, bibKeys: keys)!;
      expect(second.query, 'sha');
      expect(second.start, multi.indexOf('sha'));
      expect(second.items.single.label, 'shannon1948mathematical');
      final applied = applyCompletion(multi, multi.length, second, second.items.single);
      expect(applied.source, r'\cite{lamport1994latex, shannon1948mathematical');
    });

    test('completes labels for ref commands', () {
      final source = r'See Figure~\ref{fig:';
      final context = completionContext(source, source.length, labels: {'fig:benchmark', 'fig:overview', 'eq:main'})!;
      expect(context.kind, CompletionKind.reference);
      expect(context.items.map((i) => i.label), ['fig:benchmark', 'fig:overview']);
      final applied = applyCompletion(source, source.length, context, context.items.first);
      expect(applied.source, r'See Figure~\ref{fig:benchmark');
      expect(applied.cursor, applied.source.length);
    });

    test('applyCompletion removes the placeholder marker and positions the caret', () {
      final context = completionContext(r'\sect', 5)!;
      final item = context.items.firstWhere((i) => i.label == r'\section');
      const draft = 'Intro\n\\sect';
      final applied = applyCompletion(draft, draft.length, completionContext(draft, draft.length)!, item);
      expect(applied.source, 'Intro\n\\section{}');
      expect(applied.cursor, applied.source.length - 1);
    });
  });
}
