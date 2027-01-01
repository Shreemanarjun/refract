import 'dart:convert';

import 'models.dart';

class AiResponse {
  const AiResponse({required this.reply, required this.proposals, this.parseIssue});

  final String reply;
  final List<EditProposal> proposals;

  /// Set when the model output did not follow the expected JSON schema, so the
  /// caller can run a repair turn instead of silently showing no edits.
  final String? parseIssue;
}

class ProposalResult {
  const ProposalResult(this.project, {this.error});

  final Project project;
  final String? error;

  bool get ok => error == null;
}

class _ProposalLookup {
  const _ProposalLookup(this.threadIndex, this.messageIndex, this.proposalIndex, this.proposal);

  final int threadIndex;
  final int messageIndex;
  final int proposalIndex;
  final EditProposal proposal;
}

_ProposalLookup? _findProposal(Project project, String proposalId) {
  for (var t = 0; t < project.threads.length; t++) {
    final thread = project.threads[t];
    for (var m = 0; m < thread.messages.length; m++) {
      final message = thread.messages[m];
      for (var p = 0; p < message.proposals.length; p++) {
        if (message.proposals[p].id == proposalId) {
          return _ProposalLookup(t, m, p, message.proposals[p]);
        }
      }
    }
  }
  return null;
}

Project _replaceProposal(Project project, _ProposalLookup lookup, EditProposal next) {
  final threads = List<ChatThread>.from(project.threads);
  final thread = threads[lookup.threadIndex];
  final messages = List<ChatMessage>.from(thread.messages);
  final message = messages[lookup.messageIndex];
  final proposals = List<EditProposal>.from(message.proposals);
  proposals[lookup.proposalIndex] = next;
  messages[lookup.messageIndex] = message.copyWith(proposals: proposals);
  threads[lookup.threadIndex] = thread.copyWith(messages: messages);
  return project.copyWith(threads: threads, updatedAt: DateTime.now().toUtc());
}

AiResponse parseAiResponse(String content) {
  var text = content.trim();
  if (text.isEmpty) {
    return const AiResponse(
      reply: 'The model returned an empty response.',
      proposals: [],
      parseIssue: 'The model returned an empty response. Reply with the JSON object {"reply":"...","edits":[...]}.',
    );
  }
  final fence = RegExp(r'^```(?:json)?\s*([\s\S]*?)\s*```$', caseSensitive: false);
  final fenced = fence.firstMatch(text);
  if (fenced != null) text = fenced.group(1)!.trim();

  Map<String, dynamic>? parsed;
  String? parseIssue;
  try {
    final decoded = jsonDecode(text);
    if (decoded is Map) {
      parsed = Map<String, dynamic>.from(decoded);
    } else {
      parseIssue = 'Response JSON must be an object with "reply" and "edits", not ${decoded.runtimeType}.';
    }
  } catch (_) {
    final first = text.indexOf('{');
    final last = text.lastIndexOf('}');
    if (first != -1 && last > first) {
      try {
        final decoded = jsonDecode(text.substring(first, last + 1));
        if (decoded is Map) {
          parsed = Map<String, dynamic>.from(decoded);
        } else {
          parseIssue = 'Response JSON must be an object with "reply" and "edits", not ${decoded.runtimeType}.';
        }
      } catch (_) {
        parsed = null;
      }
    }
    parseIssue ??= 'Response was not valid JSON. Return only a JSON object with "reply" and "edits".';
  }
  if (parsed == null) {
    return AiResponse(reply: content.trim(), proposals: const [], parseIssue: parseIssue);
  }

  final replyRaw = parsed['reply'];
  final reply = replyRaw is String && replyRaw.trim().isNotEmpty ? replyRaw.trim() : 'Here are the suggested changes.';
  final hasEditsKey = parsed.containsKey('edits') || parsed.containsKey('proposals');
  final rawEdits = parsed['edits'] ?? parsed['proposals'];
  if (!hasEditsKey) {
    parseIssue ??= 'Response JSON is missing the "edits" array; include "edits": [] when there are no changes.';
  } else if (rawEdits is! List) {
    parseIssue ??= 'Response "edits" must be an array, not ${rawEdits.runtimeType}.';
  }
  final proposals = <EditProposal>[];
  var skipped = 0;
  if (rawEdits is List) {
    for (final raw in rawEdits) {
      if (raw is! Map) {
        skipped += 1;
        continue;
      }
      if (proposals.length >= 20) {
        skipped += 1;
        continue;
      }
      final map = Map<String, dynamic>.from(raw);
      final path = (map['path'] ?? '').toString().trim().normalizedPath;
      final search = (map['search'] ?? '').toString();
      final replace = (map['replace'] ?? '').toString();
      if (path.isEmpty || (search.isEmpty && replace.isEmpty)) {
        skipped += 1;
        continue;
      }
      final summary = (map['summary'] ?? '').toString().trim();
      proposals.add(
        EditProposal(
          id: (map['id'] ?? '').toString().isNotEmpty ? map['id'].toString() : newId('p'),
          path: path,
          search: search,
          replace: replace,
          summary: summary.isEmpty ? 'Edit $path' : summary,
        ),
      );
    }
  }
  if (skipped > 0) {
    parseIssue ??= '$skipped edit entr${skipped == 1 ? 'y was' : 'ies were'} missing a path, search, or replace value.';
  }
  return AiResponse(reply: reply, proposals: proposals, parseIssue: parseIssue);
}

class ProposalValidation {
  const ProposalValidation.valid(this.path) : error = null;
  const ProposalValidation.invalid(this.error) : path = null;

  /// Canonical path (existing file's exact casing, or the normalized new path).
  final String? path;
  final String? error;

  bool get ok => error == null;
}

String? _canonicalProjectPath(Project project, String path) {
  if (project.files.containsKey(path)) return path;
  final lower = path.toLowerCase();
  for (final existing in project.files.keys) {
    if (existing.toLowerCase() == lower) return existing;
  }
  return null;
}

/// Validates an AI-proposed edit against the current project before it is
/// shown to the author. Mirrors the checks in [applyProposal] and returns
/// actionable messages for the AI repair turn.
ProposalValidation validateAiProposal(Project project, EditProposal proposal) {
  final pathError = validateFilePath(proposal.path);
  if (pathError != null) {
    return ProposalValidation.invalid('Invalid path "${proposal.path}": $pathError');
  }
  final normalized = proposal.path.normalizedPath;
  if (proposal.search.isEmpty && proposal.replace.isEmpty) {
    return ProposalValidation.invalid('Edit for $normalized is empty (both search and replace are blank).');
  }
  final canonical = _canonicalProjectPath(project, normalized);
  final path = canonical ?? normalized;
  final existing = project.files[path];
  if (proposal.search.isEmpty) {
    if (existing == null) {
      if (project.files.length >= maxProjectFiles) {
        return ProposalValidation.invalid('This project already has the maximum number of files ($maxProjectFiles).');
      }
      if (proposal.replace.length > maxFileBytes) {
        return ProposalValidation.invalid('The proposed new file $path is larger than the 3 MB limit.');
      }
      return ProposalValidation.valid(path);
    }
    if (existing.isBinary) {
      return ProposalValidation.invalid('$path is a binary file; text cannot be appended to it.');
    }
    final separator = existing.content.isEmpty ? '' : (existing.content.endsWith('\n') ? '\n' : '\n\n');
    if (existing.content.length + separator.length + proposal.replace.length > maxFileBytes) {
      return ProposalValidation.invalid('Appending to $path would exceed the 3 MB file size limit.');
    }
    return ProposalValidation.valid(path);
  }
  if (existing == null) {
    final files = project.sortedFiles.map((file) => file.path).join(', ');
    return ProposalValidation.invalid(
      'Path "$normalized" does not exist in the project. Existing files: $files. Use an exact project path.',
    );
  }
  if (existing.isBinary) {
    return ProposalValidation.invalid('$path is a binary file; text edits are not allowed.');
  }
  final matches = RegExp(RegExp.escape(proposal.search)).allMatches(existing.content).length;
  if (matches == 0) {
    return ProposalValidation.invalid(
      'The search text was not found in $path. Copy the exact current text from the file in PROJECT FILES (no ellipses, paraphrasing, or stale text).',
    );
  }
  if (matches > 1) {
    return ProposalValidation.invalid(
      'The search text matches $matches places in $path. Include more unique surrounding text from the file so it matches exactly once.',
    );
  }
  return ProposalValidation.valid(path);
}

class AiResponseCheck {
  const AiResponseCheck({required this.response, required this.issues, required this.invalidProposals});

  /// Response with canonicalized paths and only valid proposals.
  final AiResponse response;

  /// Human-readable validation/schema issues for the repair prompt.
  final List<String> issues;
  final List<EditProposal> invalidProposals;

  bool get valid => issues.isEmpty;
}

/// Validates every AI edit against [project], canonicalizing path casing and
/// simulating edits in order so a later edit cannot rely on text an earlier
/// edit already changed. Invalid proposals and schema problems become issues
/// for the one-turn repair pass.
AiResponseCheck checkAiResponse(Project project, AiResponse response) {
  final proposals = <EditProposal>[];
  final issues = <String>[];
  final invalid = <EditProposal>[];
  if (response.parseIssue != null && response.parseIssue!.isNotEmpty) {
    issues.add(response.parseIssue!);
  }
  var shadow = project;
  for (var i = 0; i < response.proposals.length; i++) {
    final proposal = response.proposals[i];
    final validation = validateAiProposal(shadow, proposal);
    if (validation.ok && validation.path != null) {
      final canonical = validation.path!;
      final normalized = canonical == proposal.path ? proposal : proposal.copyWith(path: canonical);
      proposals.add(normalized);
      shadow = _applyProposalToShadow(shadow, normalized);
    } else {
      invalid.add(proposal);
      issues.add('Edit ${i + 1} for "${proposal.path}" (${proposal.summary}): ${validation.error}');
    }
  }
  return AiResponseCheck(
    response: AiResponse(reply: response.reply, proposals: proposals),
    issues: issues,
    invalidProposals: invalid,
  );
}

Project _applyProposalToShadow(Project project, EditProposal proposal) {
  final files = Map<String, ProjectFile>.from(project.files);
  final existing = files[proposal.path];
  if (proposal.search.isEmpty) {
    if (existing == null) {
      files[proposal.path] = ProjectFile(path: proposal.path, content: proposal.replace);
    } else {
      final separator = existing.content.isEmpty ? '' : (existing.content.endsWith('\n') ? '\n' : '\n\n');
      files[proposal.path] = existing.copyWith(content: '${existing.content}$separator${proposal.replace}');
    }
  } else {
    files[proposal.path] = existing!.copyWith(
      content: existing.content.replaceFirst(proposal.search, proposal.replace),
    );
  }
  return project.copyWith(files: files);
}

/// Prompt sent back to the model when its first set of edits did not validate.
String buildEditRepairPrompt(List<String> issues) {
  final details = issues.map((issue) => '- $issue').join('\n');
  return 'Your proposed edits did not validate against the current workspace files:\n$details\n\n'
      'Return the corrected complete JSON object only, using the same shape {"reply":"...","edits":[...]}. '
      'Every "search" string must be copied verbatim from the current file content shown in PROJECT FILES and match exactly once. '
      'Use exact project paths. If no valid edit is possible, return an empty "edits" array and explain briefly in "reply". '
      'Do not claim an edit was applied; the app applies edits only after your response.';
}

ProposalResult applyProposal(Project project, String proposalId) {
  final lookup = _findProposal(project, proposalId);
  if (lookup == null) return ProposalResult(project, error: 'That suggestion no longer exists.');
  final proposal = lookup.proposal;
  if (proposal.status != ProposalStatus.pending) {
    return ProposalResult(project, error: 'That suggestion has already been handled.');
  }
  final pathError = validateFilePath(proposal.path);
  if (pathError != null) return ProposalResult(project, error: 'The suggested path is invalid: $pathError');

  final files = Map<String, ProjectFile>.from(project.files);
  final existing = files[proposal.path];
  EditProposal next;

  if (proposal.search.isEmpty) {
    if (existing == null) {
      if (files.length >= maxProjectFiles) {
        return ProposalResult(project, error: 'This project already has the maximum number of files.');
      }
      if (proposal.replace.length > maxFileBytes) {
        return ProposalResult(project, error: 'The suggested file is too large.');
      }
      files[proposal.path] = ProjectFile(path: proposal.path, content: proposal.replace);
      next = proposal.copyWith(
        status: ProposalStatus.applied,
        undoBefore: null,
        undoAfter: proposal.replace,
        clearUndo: false,
      );
    } else {
      if (existing.isBinary) {
        return ProposalResult(project, error: 'Cannot append text to the binary file ${proposal.path}.');
      }
      final separator = existing.content.isEmpty ? '' : (existing.content.endsWith('\n') ? '\n' : '\n\n');
      final updatedContent = existing.content + separator + proposal.replace;
      files[proposal.path] = existing.copyWith(content: updatedContent);
      next = proposal.copyWith(status: ProposalStatus.applied, undoBefore: existing.content, undoAfter: updatedContent);
    }
  } else {
    if (existing == null) return ProposalResult(project, error: '${proposal.path} does not exist in this project.');
    if (existing.isBinary) {
      return ProposalResult(project, error: 'Cannot apply a text edit to the binary file ${proposal.path}.');
    }
    final matches = RegExp(RegExp.escape(proposal.search)).allMatches(existing.content).length;
    if (matches == 0) {
      return ProposalResult(project, error: 'The text this edit wanted to change is no longer in ${proposal.path}.');
    }
    if (matches > 1) {
      return ProposalResult(
        project,
        error: 'This edit matches $matches places in ${proposal.path}. Ask the assistant for a more specific change.',
      );
    }
    final updatedContent = existing.content.replaceFirst(proposal.search, proposal.replace);
    files[proposal.path] = existing.copyWith(content: updatedContent);
    next = proposal.copyWith(status: ProposalStatus.applied, undoBefore: existing.content, undoAfter: updatedContent);
  }

  final updated = project.copyWith(files: files, updatedAt: DateTime.now().toUtc());
  return ProposalResult(_replaceProposal(updated, lookup, next));
}

ProposalResult undoProposal(Project project, String proposalId) {
  final lookup = _findProposal(project, proposalId);
  if (lookup == null) return ProposalResult(project, error: 'That suggestion no longer exists.');
  final proposal = lookup.proposal;
  if (proposal.status != ProposalStatus.applied || proposal.undoAfter == null) {
    return ProposalResult(project, error: 'Only applied suggestions can be undone.');
  }
  final files = Map<String, ProjectFile>.from(project.files);
  final current = files[proposal.path];
  if (current == null || current.content != proposal.undoAfter) {
    return ProposalResult(
      project,
      error: '${proposal.path} changed after this edit was applied, so it cannot be undone automatically.',
    );
  }
  if (proposal.undoBefore == null) {
    if (proposal.path == project.mainFile) {
      return ProposalResult(project, error: 'Set another main file before undoing the creation of ${proposal.path}.');
    }
    files.remove(proposal.path);
  } else {
    files[proposal.path] = current.copyWith(content: proposal.undoBefore);
  }
  final updated = project.copyWith(files: files, updatedAt: DateTime.now().toUtc());
  return ProposalResult(
    _replaceProposal(updated, lookup, proposal.copyWith(status: ProposalStatus.pending, clearUndo: true)),
  );
}

ProposalResult dismissProposal(Project project, String proposalId) {
  final lookup = _findProposal(project, proposalId);
  if (lookup == null) return ProposalResult(project, error: 'That suggestion no longer exists.');
  if (lookup.proposal.status != ProposalStatus.pending) {
    return ProposalResult(project, error: 'Only pending suggestions can be dismissed.');
  }
  return ProposalResult(_replaceProposal(project, lookup, lookup.proposal.copyWith(status: ProposalStatus.dismissed)));
}
