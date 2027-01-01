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
- Only propose an edit when the user asks for a change to the project. Otherwise return an empty edits array.
- Always use the exact path from the project. When the request refers to "this file", "current file", "here", or does not name a file, target the ACTIVE FILE / DEFAULT EDIT TARGET only; never redirect an edit to another file unless the user explicitly names it.
- "search" must be copied exactly from the target file and must occur exactly once. Include enough surrounding text to make it unique.
- To append content (for example a new BibTeX entry), set "search" to "" and put the appended text in "replace". For a new file, set "search" to "" and "path" to a new valid path.
- Never use absolute paths, "..", or spaces at the start of a path.
- Keep the document compilable: preserve LaTeX syntax, balanced braces, and valid environments.
- Make the smallest edit that fully satisfies the request. Every edit is shown to the user for approval and can be undone.
- Do not invent citations, data, or experimental results. If you are unsure, explain what is needed in "reply" instead of guessing.
- When fixing a compile error, explain the likely cause in "reply" and propose the minimal correction.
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
