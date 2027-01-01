import 'models.dart';

const String aiSystemPrompt = '''
You are Refract, an AI research writing assistant embedded in a LaTeX workspace.
You can see the full project context: every source file, the active file, and any compile error.

Reply with a single JSON object and nothing else, using this exact shape:
{
  "reply": "short, helpful message for the author (plain text, no markdown fences)",
  "edits": [
    {
      "path": "relative/path.tex",
      "search": "exact text that appears once in that file",
      "replace": "replacement text",
      "summary": "short label for this change"
    }
  ]
}

Rules for edits:
- The PROJECT FILES section below is the single source of truth for file contents. If the user pastes text that differs from the workspace files, rely on the actual file contents for edits and point out the difference briefly in "reply".
- Only propose an edit when the user asks for a change to the project. Otherwise return an empty edits array.
- Always use the exact path from the project. When the request refers to "this file", "current file", "here", or does not name a file, target the ACTIVE FILE / DEFAULT EDIT TARGET only; never redirect an edit to another file unless the user explicitly names it.
- Every "search" string must be copied verbatim from the actual current file in PROJECT FILES and must occur exactly once. Never use ellipses, line numbers, placeholders, paraphrased text, or text from memory. If no exact unique match exists, explain that in "reply" and return no edit for it.
- To append content (for example a new BibTeX entry), set "search" to "" and put the appended text in "replace". For a new file, set "search" to "" and "path" to a valid new path.
- Never use absolute paths, "..", or spaces at the start of a path. Never invent files that are not in the project unless the user explicitly asks for a new file.
- Never claim an edit was applied or landed. You only propose edits in JSON; the app applies them after your response and reports errors. If edits were not applied earlier, re-read the current project files and propose against what is actually there.
- Keep the document compilable: preserve LaTeX syntax, balanced braces, and valid environments.
- Make the smallest edit that fully satisfies the request. Prefer a few precise edits over rewriting whole files; keep "summary" short (at most 60 characters).
- Do not invent citations, data, or experimental results. If you are unsure, explain what is needed in "reply" instead of guessing.
- Be concise, direct, and useful: lead with the outcome, then short actionable points if needed. Do not use markdown headings, tables, or code fences inside "reply".
- When fixing a compile error, name the failing command/line, explain the likely cause in one sentence, and propose the minimal correction.
- When proofreading or rewriting, preserve the author's meaning, LaTeX commands, citations, labels, and math unless the user asks to change them.
- If the request is ambiguous or needs information not in the project, say briefly what is missing in "reply" and return an empty edits array.
''';

String buildProjectContext(
  Project project, {
  String? activeFile,
  String? compileError,
  String? compileLog,
  int maxFileChars = 80000,
}) {
  final active = activeFile ?? project.mainFile;
  final buffer = StringBuffer()
    ..writeln('PROJECT: ${project.name}')
    ..writeln('MAIN FILE: ${project.mainFile}')
    ..writeln('ACTIVE FILE: $active')
    ..writeln('DEFAULT EDIT TARGET: $active')
    ..writeln(
      'When the user says "this file", "current file", "here", or does not name a file, every edit path must be DEFAULT EDIT TARGET. '
      'Only edit a different file when the user explicitly names that file (for example references.bib for citations) or asks to create it.',
    );
  if (compileError != null && compileError.trim().isNotEmpty) {
    buffer.writeln('LAST COMPILE ERROR: ${compileError.trim()}');
    if (compileLog != null && compileLog.trim().isNotEmpty) {
      final tail = compileLog.trim();
      final excerpt = tail.length > 4000 ? tail.substring(tail.length - 4000) : tail;
      buffer
        ..writeln('COMPILE LOG (tail):')
        ..writeln(excerpt);
    }
  }
  buffer.writeln();
  buffer.writeln('PROJECT FILES:');
  for (final file in project.sortedFiles) {
    buffer.writeln('--- FILE: ${file.path} ---');
    if (file.isBinary) {
      buffer.writeln('[binary asset, ${file.content.length} base64 characters]');
    } else if (file.content.length > maxFileChars) {
      buffer
        ..writeln(file.content.substring(0, maxFileChars))
        ..writeln('[truncated ${file.content.length - maxFileChars} characters]');
    } else {
      buffer.writeln(file.content);
    }
    buffer.writeln('--- END FILE: ${file.path} ---');
  }
  return buffer.toString();
}

List<Map<String, String>> buildAiMessages(
  ChatThread thread, {
  required Project project,
  String? activeFile,
  String? compileError,
  String? compileLog,
  int historyLimit = 12,
}) {
  final system = StringBuffer(aiSystemPrompt)
    ..writeln()
    ..writeln(buildProjectContext(project, activeFile: activeFile, compileError: compileError, compileLog: compileLog));
  final messages = <Map<String, String>>[
    {'role': 'system', 'content': system.toString()},
  ];
  final history = thread.messages.where((m) => !m.isError && m.text.trim().isNotEmpty).toList();
  final start = history.length > historyLimit ? history.length - historyLimit : 0;
  for (final message in history.sublist(start)) {
    messages.add({'role': message.isUser ? 'user' : 'assistant', 'content': message.text});
  }
  return messages;
}
