/// Turns raw TeX/pdfLaTeX failures into plain-language guidance with concrete
/// next steps for the author.
class CompileDiagnosis {
  const CompileDiagnosis({required this.summary, required this.steps});

  final String summary;
  final List<String> steps;
}

final RegExp _missingFile = RegExp(r"File [`']([^'`]+)' not found");
final RegExp _undefinedCommand = RegExp(r'Undefined control sequence');
final RegExp _controlSequenceName = RegExp(r'\\([A-Za-z@]+)');
final RegExp _missingFont = RegExp(
  r'Font\s+[A-Za-z0-9_-]+\s+at\s+[0-9.]+\s+not found|Metric \(TFM\) file not found|Type 1 font file|cannot read font names',
  caseSensitive: false,
);

const Set<String> _xelatexOnlyCommands = {
  'setmainfont',
  'setsansfont',
  'setmonofont',
  'setmathfont',
  'setmathrm',
  'setboldmathrm',
  'newfontfamily',
  'newfontface',
  'defaultfontfeatures',
  'fontspec',
  'addfontfeature',
  'addfontfeatures',
  'babelfont',
  'babelprovide',
  'setdefaultlanguage',
  'setmainlanguage',
  'setotherlanguage',
  'setCJKmainfont',
  'setCJKsansfont',
  'setCJKmonofont',
};

CompileDiagnosis diagnoseCompileFailure({
  required String error,
  required String log,
  String source = '',
  String engine = 'auto',
}) {
  final combined = '$error\n$log';

  final missingFile = _missingFile.firstMatch(combined);
  if (missingFile != null) {
    final file = missingFile.group(1)!;
    return _missingFileDiagnosis(file, combined, source);
  }

  if (combined.toLowerCase().contains('cannot read font names') ||
      (combined.contains('This is XeTeX') && combined.contains('exit code 3'))) {
    return const CompileDiagnosis(
      summary: 'XeLaTeX could not start in this browser build because its font database is unavailable.',
      steps: [
        'Switch the compiler engine to Auto or pdfLaTeX in Settings.',
        'Keep auto compatibility on: Refract strips XeLaTeX-only font setup and compiles with pdfLaTeX.',
        'If you explicitly chose XeLaTeX, Retry once with Auto selected.',
      ],
    );
  }

  if (_missingFont.hasMatch(combined)) {
    return const CompileDiagnosis(
      summary: 'The document asks for a font that is not part of the bundled TeX Live fonts.',
      steps: [
        'Use \\usepackage{lmodern} (or another bundled font package such as tgtermes, tgpagella, libertine, ebgaramond, kpfonts, or stix2).',
        'Remove font packages that need missing Type 1 files (for example mathptmx, times, helvet, mathpazo, newtx, newpx, XCharter, charter, fourier, utopia, bookman, cmbright).',
        'Auto mode substitutes Latin Modern for those packages; if the error remains, replace custom \\fontfamily or \\setmainfont commands and Retry.',
      ],
    );
  }

  if (combined.contains('fontspec') || combined.contains('unicode-math')) {
    return const CompileDiagnosis(
      summary: 'fontspec and unicode-math require XeLaTeX or LuaLaTeX, which cannot run in this browser build.',
      steps: [
        'Choose Auto in Settings so Refract removes those packages and compiles with pdfLaTeX + Latin Modern.',
        'Remove \\setmainfont, \\setsansfont, and \\setmathfont declarations.',
        'Use standard LaTeX math commands instead of unicode-math.',
      ],
    );
  }

  if (_undefinedCommand.hasMatch(combined)) {
    final command = _undefinedCommandName(combined);
    final isXelatex = command != null && _xelatexOnlyCommands.contains(command.substring(1));
    if (isXelatex) {
      return CompileDiagnosis(
        summary: '$command is a XeLaTeX-only command and is not available under pdfLaTeX.',
        steps: [
          'Remove $command or replace it with a standard LaTeX/pdfLaTeX alternative.',
          'Choose Auto in Settings so Refract adapts XeLaTeX-only setup automatically.',
          'Use Fix with AI to rewrite the font/language declaration.',
        ],
      );
    }
    return CompileDiagnosis(
      summary: command == null
          ? 'The document uses a command LaTeX does not recognise (undefined control sequence).'
          : 'The compiler does not recognise the command $command.',
      steps: [
        'Check the spelling and letter case of ${command ?? 'the command'}.',
        'If it comes from a package, load that package in the preamble with \\usepackage{...}.',
        'Remove unsupported commands or use Fix with AI to propose a minimal correction.',
      ],
    );
  }

  if (combined.contains('Environment ') && combined.contains('undefined')) {
    return const CompileDiagnosis(
      summary: 'The document uses an environment that LaTeX does not recognise.',
      steps: [
        'Check that \\begin{...} matches the environment name and spelling.',
        'Load the package that defines the environment in the preamble.',
        'Use Fix with AI to propose the missing package or closing command.',
      ],
    );
  }

  if (combined.contains('TeX capacity exceeded')) {
    return const CompileDiagnosis(
      summary: 'The TeX engine ran out of memory or capacity while typesetting this document.',
      steps: [
        'Split very large tables, TikZ figures, or deeply nested macros into smaller pieces.',
        'Remove the most recent large edit and Retry.',
        'Use Fix with AI to simplify the offending section.',
      ],
    );
  }

  if (RegExp(r'^! ', multiLine: true).hasMatch(combined) ||
      combined.contains('LaTeX Error') ||
      combined.contains(r'Missing $ inserted') ||
      combined.contains('Runaway argument')) {
    return const CompileDiagnosis(
      summary: 'LaTeX found a syntax error while typesetting the document.',
      steps: [
        'Open the compile log and find the line number next to the first "!" error.',
        'Check that braces, math delimiters, and \\begin/\\end pairs are balanced near that line.',
        'Use Fix with AI for a proposed patch, or Undo your last edit and Retry.',
      ],
    );
  }

  return const CompileDiagnosis(
    summary: 'The TeX engine stopped before producing a PDF and did not report a recognised cause.',
    steps: [
      'Read the first line starting with "!" in the compile log below.',
      'Use Fix with AI to diagnose the error with the full project in context.',
      'Undo the most recent change or remove the last package you added, then Retry.',
    ],
  );
}

CompileDiagnosis _missingFileDiagnosis(String file, String combined, String source) {
  final lower = file.toLowerCase();
  final package = lower.endsWith('.sty') || lower.endsWith('.cls');
  if (package) {
    if (lower == 'minted.sty' || (combined.contains('minted') && (lower == 'etoolbox.sty' || lower == 'fvextra.sty'))) {
      return const CompileDiagnosis(
        summary:
            'The minted package needs Python/Pygments and shell execution, which the in-browser compiler cannot run.',
        steps: [
          'Replace \\usepackage{minted} with \\usepackage{listings}.',
          'Replace \\begin{minted}{python}...\\end{minted} with \\begin{lstlisting}[language=Python]...\\end{lstlisting}.',
          'Use Fix with AI to rewrite all code blocks automatically, then Retry.',
        ],
      );
    }
    if (lower == 'biblatex.sty' || lower == 'logreq.sty' || lower == 'biber.sty') {
      return const CompileDiagnosis(
        summary: 'BibLaTeX needs Biber, which is not available in the browser compiler.',
        steps: [
          'Replace biblatex with BibTeX: remove \\usepackage{biblatex} and use \\bibliographystyle{plain} (or natbib) plus \\bibliography{references}.',
          'Keep your .bib entries in references.bib and compile again — Refract runs BibTeX automatically.',
          'Use Fix with AI to convert the bibliography commands, then Retry.',
        ],
      );
    }
    if (lower == 'pgfmath.sty' && (source.contains('\\documentclass{beamer}') || combined.contains('beamer.cls'))) {
      return CompileDiagnosis(
        summary: 'The Beamer presentation class is not fully available in the browser TeX Live bundle (missing $file).',
        steps: [
          'Beamer-specific internals cannot be fetched in this browser build yet.',
          'Convert the slides to a standard article/report document to compile now, or remove Beamer-only packages and frames.',
          'Use Fix with AI to help rewrite the presentation as a standard LaTeX document.',
        ],
      );
    }
    if (lower.contains('beamer')) {
      return CompileDiagnosis(
        summary: 'The Beamer class or one of its dependencies ($file) is missing from the browser TeX bundle.',
        steps: const [
          'Beamer is not fully supported in the browser TeX Live bundle yet.',
          'Convert the content to a standard article/report document, or remove Beamer-only commands.',
          'Use Fix with AI to propose a compatible standard-class rewrite.',
        ],
      );
    }
    return CompileDiagnosis(
      summary: 'The package file $file is not available in the browser TeX Live bundle.',
      steps: [
        'Check the package name for typos (LaTeX package names are case-sensitive).',
        'Remove the package if it is optional, or replace it with a bundled alternative.',
        'Use Fix with AI to propose a compatible replacement, then Retry.',
      ],
    );
  }
  return CompileDiagnosis(
    summary: 'The file $file is referenced by the document but is missing from the project.',
    steps: [
      'Upload the file in the project sidebar using the exact name and folder path shown above (case-sensitive).',
      'Fix the path in \\includegraphics, \\input, \\include, or \\bibliography if it is misspelled.',
      'Remove the reference if the asset is not needed, then Retry.',
    ],
  );
}

String? _undefinedCommandName(String text) {
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    if (!lines[i].contains('Undefined control sequence')) continue;
    for (var j = i; j < lines.length && j <= i + 3; j++) {
      final segment = lines[j].replaceAll('Undefined control sequence', '');
      final match = _controlSequenceName.firstMatch(segment);
      if (match != null) return match.group(0);
    }
  }
  return null;
}
