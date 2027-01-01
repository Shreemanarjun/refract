import 'package:refract/domain/compile_diagnostics.dart';
import 'package:test/test.dart';

void main() {
  test('minted failures point to listings as the bundled alternative', () {
    final d = diagnoseCompileFailure(
      error: '/texlive/texmf-dist/tex/latex/minted/minted.sty:37: Emergency stop.',
      log: "! LaTeX Error: File `etoolbox.sty' not found.\n! LaTeX Error: File `minted.sty' not found.",
    );
    expect(d.summary, contains('minted'));
    expect(d.summary, contains('shell execution'));
    expect(d.steps.join(' '), contains('listings'));
    expect(d.steps.join(' '), contains('Fix with AI'));
  });

  test('biblatex failures point to BibTeX and natbib', () {
    final d = diagnoseCompileFailure(
      error: '/texlive/texmf-dist/tex/latex/biblatex/biblatex.sty:43: Emergency stop.',
      log: "! LaTeX Error: File `logreq.sty' not found.\n! LaTeX Error: File `biblatex.sty' not found.",
    );
    expect(d.summary, contains('BibLaTeX'));
    expect(d.steps.join(' '), contains('BibTeX'));
    expect(d.steps.join(' '), contains('references.bib'));
  });

  test('beamer failures explain the browser bundle limit and suggest article', () {
    final d = diagnoseCompileFailure(
      error: '/texlive/texmf-dist/tex/latex/beamer/beamer.cls:370: Emergency stop.',
      log: "! LaTeX Error: File `pgfmath.sty' not found.\n! LaTeX Error: File `beamer.cls' not found.",
      source: r'\documentclass{beamer}\begin{document}\end{document}',
    );
    expect(d.summary, contains('Beamer'));
    expect(d.steps.join(' '), contains('article'));
  });

  test('generic missing packages name the file and suggest checking spelling', () {
    final d = diagnoseCompileFailure(
      error: "File `customfont.sty' not found",
      log: "! LaTeX Error: File `customfont.sty' not found.",
    );
    expect(d.summary, contains('customfont.sty'));
    expect(d.steps.join(' '), contains('typos'));
    expect(d.steps.join(' '), contains('Fix with AI'));
  });

  test('missing assets ask the author to upload the file', () {
    final d = diagnoseCompileFailure(
      error: "LaTeX Error: File `figures/plot.png' not found.",
      log: "! LaTeX Error: File `figures/plot.png' not found.",
    );
    expect(d.summary, contains('figures/plot.png'));
    expect(d.steps.join(' '), contains('Upload'));
    expect(d.steps.join(' '), contains('\\includegraphics'));
  });

  test('missing fonts suggest Latin Modern and list troubleshooting steps', () {
    final d = diagnoseCompileFailure(
      error: "/main.tex:3: Font OT1/ptm/m/n/10=ptmr7t at 10.0pt not loadable: Metric (TFM) file not found.",
      log: 'Font OT1/ptm/m/n/10=ptmr7t at 10.0pt not loadable: Metric (TFM) file not found.',
    );
    expect(d.summary, contains('font'));
    expect(d.steps.join(' '), contains('lmodern'));
    expect(d.steps.join(' '), contains('mathptmx'));
  });

  test('fontspec and unicode-math failures point to Auto mode', () {
    final d = diagnoseCompileFailure(
      error: 'Fatal Package fontspec Error: The fontspec package requires either XeTeX or LuaTeX.',
      log: '! Fatal Package fontspec Error: The fontspec package requires either XeTeX or LuaTeX.',
    );
    expect(d.summary, contains('fontspec'));
    expect(d.steps.join(' '), contains('Auto'));
    expect(d.steps.join(' '), contains('pdfLaTeX'));
  });

  test('XeLaTeX font-database failures explain the engine problem', () {
    final d = diagnoseCompileFailure(
      error: 'TeX compilation failed for /main.tex (exit code 3)',
      log: 'This is XeTeX ... internal error; cannot read font names',
    );
    expect(d.summary, contains('XeLaTeX could not start'));
    expect(d.steps.join(' '), contains('Auto'));
  });

  test('undefined control sequences distinguish XeLaTeX-only commands', () {
    final generic = diagnoseCompileFailure(
      error: '/main.tex:12: Undefined control sequence.',
      log: 'l.12 \\mycommand\n                   test\n! Undefined control sequence.',
    );
    expect(generic.summary, contains('\\mycommand'));
    expect(generic.steps.join(' '), contains('usepackage'));

    final xelatex = diagnoseCompileFailure(
      error: '/main.tex:5: Undefined control sequence.',
      log: 'l.5 \\babelprovide{english}\n! Undefined control sequence.',
    );
    expect(xelatex.summary, contains('\\babelprovide'));
    expect(xelatex.summary, contains('XeLaTeX-only'));
    expect(xelatex.steps.join(' '), contains('Auto'));
  });

  test('undefined environments, capacity errors, syntax errors and fallbacks are classified', () {
    final env = diagnoseCompileFailure(
      error: 'Environment foo undefined.',
      log: "! LaTeX Error: Environment foo undefined.\nSee the LaTeX manual",
    );
    expect(env.summary, contains('environment'));
    expect(env.steps.join(' '), contains('\\begin'));

    final capacity = diagnoseCompileFailure(
      error: 'TeX capacity exceeded, sorry [main memory size=5000000].',
      log: '! TeX capacity exceeded, sorry [main memory size=5000000].',
    );
    expect(capacity.summary, contains('capacity'));
    expect(capacity.steps.join(' '), contains('Split'));

    final syntax = diagnoseCompileFailure(
      error: r'Missing $ inserted.',
      log: '! Missing \$ inserted.\nl.9 x_1',
    );
    expect(syntax.summary, contains('syntax error'));
    expect(syntax.steps.join(' '), contains('compile log'));

    final fallback = diagnoseCompileFailure(error: 'something odd happened', log: 'no exclamation errors here');
    expect(fallback.summary, contains('did not report a recognised cause'));
    expect(fallback.steps.join(' '), contains('Fix with AI'));
    expect(fallback.steps.join(' '), contains('Retry'));
  });
}
