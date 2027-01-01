import 'bibtex.dart';
import 'models.dart';
import 'text_stats.dart';

class LocalAssistantResult {
  const LocalAssistantResult(this.text, [this.proposals = const []]);

  final String text;
  final List<EditProposal> proposals;
}

const _commandPackages = <String, String>{
  'toprule': 'booktabs',
  'midrule': 'booktabs',
  'bottomrule': 'booktabs',
  'mathbb': 'amssymb',
  'mathfrak': 'amssymb',
  'text': 'amsmath',
  'eqref': 'amsmath',
  'includegraphics': 'graphicx',
  'href': 'hyperref',
  'url': 'hyperref',
  'textcolor': 'xcolor',
  'color': 'xcolor',
  'tikz': 'tikz',
  'draw': 'tikz',
  'ce': 'mhchem',
  'SI': 'siunitx',
  'si': 'siunitx',
  'num': 'siunitx',
  'lstinline': 'listings',
  'lstinputlisting': 'listings',
  'multicol': 'multicol',
  'multirow': 'multirow',
  'subcaption': 'subcaption',
  'geometry': 'geometry',
  'setlength': 'geometry',
  'qty': 'siunitx',
  'ang': 'siunitx',
  'dvipsnames': 'xcolor',
};

const _environmentPackages = <String, String>{
  'tikzpicture': 'tikz',
  'axis': 'pgfplots',
  'lstlisting': 'listings',
  'multicols': 'multicol',
  'algorithm': 'algorithm',
  'algorithmic': 'algpseudocode',
  'sidewaysfigure': 'rotating',
  'sidewaystable': 'rotating',
  'subfigure': 'subcaption',
  'minted': 'minted',
};

LocalAssistantResult localAssistantReply({
  required Project project,
  required String activeFile,
  required String prompt,
  String? compileError,
  String? compileLog,
}) {
  final normalized = prompt.trim().toLowerCase();
  final error = (compileError ?? '').trim();
  final wantsFix =
      normalized.startsWith('/fix') ||
      normalized.contains('compile error') ||
      normalized.contains('fix') &&
          (normalized.contains('error') || normalized.contains('latex') || normalized.contains('compile')) ||
      (error.isNotEmpty &&
          (normalized.contains('error') || normalized.contains('compile') || normalized.contains('fix')));
  if (wantsFix) {
    return _fixCompile(project, activeFile, compileError: error, compileLog: compileLog ?? '');
  }
  if (normalized.startsWith('/proofread') ||
      normalized.contains('proofread') ||
      normalized.contains('polish') ||
      normalized.contains('grammar') ||
      normalized.contains('typo') ||
      normalized.contains('revise') &&
          (normalized.contains('writing') || normalized.contains('paper') || normalized.contains('abstract'))) {
    return _proofread(project, activeFile);
  }
  if (normalized.contains('outline') ||
      normalized.contains('structure') ||
      normalized.contains('headings') ||
      normalized.contains('sections')) {
    return _outline(project, activeFile);
  }
  if (normalized.contains('word count') ||
      normalized.contains('stats') ||
      normalized.contains('statistics') ||
      normalized.contains('how long')) {
    return _stats(project, activeFile);
  }
  if (normalized.contains('paper') ||
      normalized.contains('literature') ||
      normalized.contains('citation') ||
      normalized.contains('cite') ||
      normalized.contains('reference')) {
    return const LocalAssistantResult(
      'To find papers, open the Sources tab in the left sidebar. Search runs against OpenAlex (with Crossref as a fallback), and "Add & cite" appends a BibTeX entry to your bibliography and inserts the citation. You can also type \\cite{ and pick an existing key from autocomplete.',
    );
  }
  return const LocalAssistantResult(
    'I am Refract\'s offline assistant. I can proofread your LaTeX, fix common compile errors, outline the document, and report stats — no API key needed.\n\nFor free-form drafting, rewriting, or generating LaTeX, open Settings and connect an OpenAI-compatible model. Every suggested edit is shown for your approval before it touches a file.',
  );
}

LocalAssistantResult _stats(Project project, String activeFile) {
  final words = countProjectWords(project);
  final sections = _sections(project, project.mainFile).length;
  final bib = projectBibEntries(project).length;
  final comments = project.openComments;
  return LocalAssistantResult(
    '${project.name}\n'
    '• $words words · ${readingTime(words)}\n'
    '• ${project.files.length} files · ${project.texFiles.length} LaTeX source${project.texFiles.length == 1 ? '' : 's'}\n'
    '• $sections sections · $bib bibliography entries\n'
    '• $comments open comments\n'
    '• Main file: ${project.mainFile}',
  );
}

List<({int level, String title, int line})> _sections(Project project, String path) {
  final file = project.file(path);
  if (file == null || file.isBinary) return const [];
  final pattern = RegExp(r'\\(section|subsection|subsubsection)\*?\{([^}]*)\}');
  final result = <({int level, String title, int line})>[];
  for (final match in pattern.allMatches(file.content)) {
    final command = match.group(1)!;
    final level = command == 'section' ? 0 : (command == 'subsection' ? 1 : 2);
    result.add((level: level, title: match.group(2)!.trim(), line: cursorLine(file.content, match.start)));
  }
  return result;
}

LocalAssistantResult _outline(Project project, String activeFile) {
  final path = activeFile.isTexFile ? activeFile : project.mainFile;
  final sections = _sections(project, path);
  if (sections.isEmpty) {
    return LocalAssistantResult('I could not find any \\section, \\subsection, or \\subsubsection headings in $path.');
  }
  final buffer = StringBuffer('Outline of $path (${sections.length} headings):\n');
  for (final section in sections) {
    buffer.writeln('${'  ' * section.level}• ${section.title}  (line ${section.line})');
  }
  return LocalAssistantResult(buffer.toString().trimRight());
}

LocalAssistantResult _proofread(Project project, String activeFile) {
  final proposals = <EditProposal>[];
  const maxProposals = 8;
  final texFiles = project.texFiles.toList()
    ..sort((a, b) {
      if (a.path == activeFile) return -1;
      if (b.path == activeFile) return 1;
      if (a.path == project.mainFile) return -1;
      if (b.path == project.mainFile) return 1;
      return a.path.compareTo(b.path);
    });
  for (final file in texFiles) {
    if (proposals.length >= maxProposals) break;
    proposals.addAll(_proofreadFile(file, maxProposals - proposals.length));
  }
  if (proposals.isEmpty) {
    return LocalAssistantResult(
      'I checked ${texFiles.length} LaTeX source${texFiles.length == 1 ? '' : 's'} and found no mechanical style issues. For deeper feedback on argument and clarity, connect an AI model in Settings.',
    );
  }
  return LocalAssistantResult(
    'I found ${proposals.length} suggested revision${proposals.length == 1 ? '' : 's'}. Nothing changes until you approve each edit — use Apply to keep it, or Dismiss to skip.',
    proposals,
  );
}

class _StyleRule {
  const _StyleRule(this.pattern, this.replace, this.summary);

  final RegExp pattern;
  final String Function(Match match) replace;
  final String summary;
}

String _matchCase(String original, String replacement) {
  if (original.isEmpty || replacement.isEmpty) return replacement;
  final first = original[0];
  if (first == first.toUpperCase() && first != first.toLowerCase()) {
    return replacement[0].toUpperCase() + replacement.substring(1);
  }
  return replacement;
}

final _styleRules = <_StyleRule>[
  _StyleRule(
    RegExp(r'\b([A-Za-z]{2,})\s+\1\b', caseSensitive: false),
    (m) => m.group(1)!,
    'Remove a repeated word',
  ),
  _StyleRule(
    RegExp(r'\bin order to\b', caseSensitive: false),
    (m) => _matchCase(m.group(0)!, 'to'),
    'Tighten "in order to" to "to"',
  ),
  _StyleRule(
    RegExp(r'\bdue to the fact that\b', caseSensitive: false),
    (m) => _matchCase(m.group(0)!, 'because'),
    'Tighten "due to the fact that" to "because"',
  ),
  _StyleRule(
    RegExp(r'\bat this point in time\b', caseSensitive: false),
    (m) => _matchCase(m.group(0)!, 'now'),
    'Tighten "at this point in time" to "now"',
  ),
  _StyleRule(
    RegExp(r'\bin the event that\b', caseSensitive: false),
    (m) => _matchCase(m.group(0)!, 'if'),
    'Tighten "in the event that" to "if"',
  ),
  _StyleRule(
    RegExp(r'\ba large number of\b', caseSensitive: false),
    (m) => _matchCase(m.group(0)!, 'many'),
    'Tighten "a large number of" to "many"',
  ),
  _StyleRule(
    RegExp(r'\butilize\b', caseSensitive: false),
    (m) => _matchCase(m.group(0)!, 'use'),
    'Prefer "use" over "utilize"',
  ),
  _StyleRule(
    RegExp(r'\butilizes\b', caseSensitive: false),
    (m) => _matchCase(m.group(0)!, 'uses'),
    'Prefer "uses" over "utilizes"',
  ),
  _StyleRule(
    RegExp(r'\butilized\b', caseSensitive: false),
    (m) => _matchCase(m.group(0)!, 'used'),
    'Prefer "used" over "utilized"',
  ),
  _StyleRule(
    RegExp(r'\butilizing\b', caseSensitive: false),
    (m) => _matchCase(m.group(0)!, 'using'),
    'Prefer "using" over "utilizing"',
  ),
  _StyleRule(
    RegExp(r' (?=\\(?:cite|citep|citet|autocite|parencite)\{)'),
    (m) => '~',
    'Use a non-breaking space before citations',
  ),
  _StyleRule(RegExp(r'\.\.\.'), (m) => r'\ldots{}', 'Use \\ldots{} instead of three dots'),
];

(int, String)? _splitInlineComment(String line) {
  for (var i = 0; i < line.length; i++) {
    if (line[i] != '%') continue;
    var backslashes = 0;
    var cursor = i - 1;
    while (cursor >= 0 && line[cursor] == '\\') {
      backslashes += 1;
      cursor -= 1;
    }
    if (backslashes.isEven) return (i, line.substring(i));
  }
  return null;
}

List<EditProposal> _proofreadFile(ProjectFile file, int limit) {
  final results = <EditProposal>[];
  final lines = file.content.split('\n');
  final changedLines = <int, String>{};
  final summaries = <int, List<String>>{};
  for (var index = 0; index < lines.length; index++) {
    final line = lines[index];
    if (line.trimLeft().startsWith('%') || line.trim().isEmpty) continue;
    final split = _splitInlineComment(line);
    var code = split == null ? line : line.substring(0, split.$1);
    final comment = split == null ? '' : split.$2;
    final notes = <String>[];
    for (final rule in _styleRules) {
      final updated = code.replaceAllMapped(rule.pattern, (match) {
        final replacement = rule.replace(match);
        if (replacement != match.group(0)) notes.add(rule.summary);
        return replacement;
      });
      code = updated;
    }
    if (code != (split == null ? line : line.substring(0, split.$1))) {
      changedLines[index] = code + comment;
      summaries[index] = notes.toSet().toList();
    }
  }
  for (final entry in changedLines.entries) {
    if (results.length >= limit) break;
    final lineIndex = entry.key;
    var window = 0;
    var from = lineIndex;
    var to = lineIndex;
    var search = lines[lineIndex];
    var count = _countOccurrences(file.content, search);
    while ((count != 1 || search.isEmpty) && window < lines.length) {
      window += 1;
      from = (lineIndex - window).clamp(0, lines.length - 1);
      to = (lineIndex + window).clamp(0, lines.length - 1);
      search = lines.sublist(from, to + 1).join('\n');
      count = _countOccurrences(file.content, search);
      if (from == 0 && to == lines.length - 1) break;
    }
    if (count != 1) {
      from = 0;
      to = lines.length - 1;
      search = file.content;
    }
    final windowLines = lines.sublist(from, to + 1);
    windowLines[lineIndex - from] = entry.value;
    final replace = windowLines.join('\n');
    final notes = summaries[lineIndex] ?? const ['Revise wording'];
    final summary = notes.length <= 2 ? notes.join(' · ') : '${notes.take(2).join(' · ')} · +${notes.length - 2} more';
    results.add(EditProposal(id: newId('p'), path: file.path, search: search, replace: replace, summary: summary));
  }
  return results;
}

int _countOccurrences(String source, String pattern) {
  if (pattern.isEmpty) return 0;
  final regExp = RegExp(RegExp.escape(pattern));
  return regExp.allMatches(source).length;
}

LocalAssistantResult _fixCompile(
  Project project,
  String activeFile, {
  required String compileError,
  required String compileLog,
}) {
  if (compileError.isEmpty) {
    return const LocalAssistantResult(
      'There is no compile error to fix yet. Compile the project first (Ctrl/⌘ + Enter). If it fails, I can suggest a fix for the error.',
    );
  }
  final combined = '$compileError\n$compileLog';
  final proposals = <EditProposal>[];
  final notes = <String>[];
  final mainPath = project.file(project.mainFile)?.isBinary == false ? project.mainFile : null;
  final targetPath = mainPath ?? (activeFile.isTexFile ? activeFile : project.texFiles.firstOrNull?.path);
  final target = targetPath == null ? null : project.file(targetPath);

  final undefinedEnv = RegExp(r'Environment (\w+) undefined').firstMatch(combined)?.group(1);
  final mappedEnvPackage = undefinedEnv == null ? null : _environmentPackages[undefinedEnv];
  String? packageToAdd = mappedEnvPackage;
  String? trigger;

  if (packageToAdd != null) {
    trigger = 'the $undefinedEnv environment';
    notes.add('The $undefinedEnv environment needs the $packageToAdd package.');
  } else {
    final undefinedSequence =
        combined.contains('Undefined control sequence') ||
        combined.toLowerCase().contains('undefined control sequence');
    String? command;
    final logMatch = RegExp(r'l\.\d+\s+(\\[A-Za-z@]+)').firstMatch(compileLog);
    if (logMatch != null) command = logMatch.group(1)!.substring(1);
    if (command == null && target != null) {
      for (final entry in _commandPackages.entries) {
        if (RegExp('\\\\${entry.key}(?![A-Za-z@])').hasMatch(target.content)) {
          final loaded = _loadedPackages(target.content);
          if (!loaded.contains(entry.value)) {
            command = entry.key;
            break;
          }
        }
      }
    }
    if (undefinedSequence && command != null) {
      final mapped = _commandPackages[command];
      if (mapped != null) {
        packageToAdd = mapped;
        trigger = '\\$command';
        notes.add('\\$command is provided by the $packageToAdd package.');
      } else {
        notes.add('The command \\$command is not defined. Check its spelling or load the package that provides it.');
      }
    }
  }

  final missingStyle = RegExp(r"File [`']([^'`\s]+)\.sty['`] not found").firstMatch(combined)?.group(1);
  if (missingStyle != null && packageToAdd == null) {
    packageToAdd = missingStyle;
    notes.add('The document requests $missingStyle.sty, but the package is not loaded.');
  }

  if (target != null && packageToAdd != null) {
    final loaded = _loadedPackages(target.content);
    if (!loaded.contains(packageToAdd)) {
      final docClass = RegExp(
        r'^\\documentclass(?:\[[^\]]*\])?\{[^}]+\}[^\n]*$',
        multiLine: true,
      ).firstMatch(target.content);
      if (docClass != null) {
        final line = docClass.group(0)!;
        proposals.add(
          EditProposal(
            id: newId('p'),
            path: target.path,
            search: line,
            replace: '$line\n\\usepackage{$packageToAdd}',
            summary: 'Load the $packageToAdd package${trigger == null ? '' : ' for $trigger'}',
          ),
        );
      } else {
        notes.add('Add \\usepackage{$packageToAdd} to the preamble of ${target.path}.');
      }
    } else {
      notes.add('$packageToAdd is already loaded, so the error is likely caused by something else.');
    }
  }

  if (target != null) {
    if (target.content.contains(r'\begin{document}') && !target.content.contains(r'\end{document}')) {
      notes.add('The document never closes its document environment.');
      proposals.add(
        EditProposal(
          id: newId('p'),
          path: target.path,
          search: '',
          replace: '\\end{document}\n',
          summary: 'Add the missing \\end{document}',
        ),
      );
    }
  }

  final missingFile = RegExp(r"File [`']([^'`\s]+)['`] not found").firstMatch(combined)?.group(1);
  if (missingFile != null && !missingFile.endsWith('.sty')) {
    notes.add(
      'The build cannot find "$missingFile". Upload it to the project at the exact path your LaTeX references, or correct the path.',
    );
  }

  if (proposals.isNotEmpty) {
    final lead = notes.isEmpty ? 'I found a likely fix for the compile error.' : notes.join(' ');
    return LocalAssistantResult(
      '$lead Review the suggested edit, apply it, and compile again. Error reported: $compileError',
      proposals,
    );
  }
  if (notes.isNotEmpty) {
    return LocalAssistantResult('${notes.join(' ')}\n\nError reported: $compileError');
  }
  final firstLine = compileError.split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => compileError);
  return LocalAssistantResult(
    'I could not find an automatic local fix for this error:\n$firstLine\n\nCheck the line number in the compile log. For deeper repairs, connect an AI model in Settings and ask again.',
  );
}

Set<String> _loadedPackages(String source) {
  final packages = <String>{};
  final pattern = RegExp(r'\\usepackage(?:\[[^\]]*\])?\{([^}]*)\}');
  for (final match in pattern.allMatches(source)) {
    for (final name in match.group(1)!.split(',')) {
      final trimmed = name.trim();
      if (trimmed.isNotEmpty) packages.add(trimmed);
    }
  }
  return packages;
}
