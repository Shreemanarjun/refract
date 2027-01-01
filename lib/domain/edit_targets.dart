import 'models.dart';

final RegExp _pathChar = RegExp(r'[a-z0-9_/-]');
final RegExp _pathToken = RegExp(r'[A-Za-z0-9_./-]+\.(?:tex|bib|sty|cls|txt|bst|md)(?![A-Za-z0-9.])');

bool _boundaryAt(String text, int index, int step) {
  if (index < 0 || index >= text.length) return true;
  final ch = text[index];
  if (_pathChar.hasMatch(ch)) return false;
  if (ch == '.') {
    final next = index + step;
    if (next < 0 || next >= text.length) return true;
    return !RegExp(r'[a-z0-9]').hasMatch(text[next]);
  }
  return true;
}

bool _mentionsToken(String text, String token) {
  if (token.isEmpty) return false;
  var from = 0;
  while (true) {
    final index = text.indexOf(token, from);
    if (index == -1) return false;
    final end = index + token.length;
    if (_boundaryAt(text, index - 1, -1) && _boundaryAt(text, end, 1)) return true;
    from = index + 1;
  }
}

/// File-like tokens in [prompt] (for example a new path not yet in the project).
Set<String> fileTokensInPrompt(String prompt) {
  return {
    for (final match in _pathToken.allMatches(prompt)) match.group(0)!.toLowerCase(),
  };
}

/// Project files explicitly named in [prompt] by full path or basename.
Set<String> namedFilesInPrompt(String prompt, Project project) {
  final lower = prompt.toLowerCase();
  final named = <String>{};
  for (final file in project.files.values) {
    final path = file.path.toLowerCase();
    final base = path.contains('/') ? path.substring(path.lastIndexOf('/') + 1) : path;
    if (_mentionsToken(lower, path) || _mentionsToken(lower, base)) {
      named.add(file.path);
    }
  }
  return named;
}

/// Decides whether an AI proposal may be applied automatically without review.
///
/// Auto-apply only writes to files the user explicitly named in the prompt, or
/// to the file that was open when they sent it. A proposal that targets a
/// different file is held for manual Apply/Dismiss so the selected model can
/// never silently edit the wrong file.
bool proposalMatchesPromptTarget(
  String prompt,
  Project project, {
  required String? activeFile,
  required String proposalPath,
}) {
  final lower = prompt.toLowerCase();
  final mentioned = namedFilesInPrompt(prompt, project);
  final tokens = fileTokensInPrompt(prompt);
  final proposalLower = proposalPath.toLowerCase();
  if (tokens.contains(proposalLower) || _mentionsToken(lower, proposalLower)) mentioned.add(proposalPath);
  final defaultTarget = activeFile ?? project.mainFile;
  if (mentioned.isNotEmpty || tokens.isNotEmpty) return mentioned.contains(proposalPath);
  return proposalPath == defaultTarget;
}
