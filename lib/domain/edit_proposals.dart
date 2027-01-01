import 'dart:convert';

import 'models.dart';

class AiResponse {
  const AiResponse({required this.reply, required this.proposals});

  final String reply;
  final List<EditProposal> proposals;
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
  if (text.isEmpty) return const AiResponse(reply: 'The model returned an empty response.', proposals: []);
  final fence = RegExp(r'^```(?:json)?\s*([\s\S]*?)\s*```$', caseSensitive: false);
  final fenced = fence.firstMatch(text);
  if (fenced != null) text = fenced.group(1)!.trim();

  Map<String, dynamic>? parsed;
  try {
    final decoded = jsonDecode(text);
    if (decoded is Map) parsed = Map<String, dynamic>.from(decoded);
  } catch (_) {
    final first = text.indexOf('{');
    final last = text.lastIndexOf('}');
    if (first != -1 && last > first) {
      try {
        final decoded = jsonDecode(text.substring(first, last + 1));
        if (decoded is Map) parsed = Map<String, dynamic>.from(decoded);
      } catch (_) {
        parsed = null;
      }
    }
  }
  if (parsed == null) {
    return AiResponse(reply: content.trim(), proposals: const []);
  }
  final replyRaw = parsed['reply'];
  final reply = replyRaw is String && replyRaw.trim().isNotEmpty ? replyRaw.trim() : 'Here are the suggested changes.';
  final proposals = <EditProposal>[];
  final rawEdits = parsed['edits'] ?? parsed['proposals'];
  if (rawEdits is List) {
    for (final raw in rawEdits) {
      if (raw is! Map || proposals.length >= 20) continue;
      final map = Map<String, dynamic>.from(raw);
      final path = (map['path'] ?? '').toString().trim().normalizedPath;
      final search = (map['search'] ?? '').toString();
      final replace = (map['replace'] ?? '').toString();
      if (path.isEmpty || (search.isEmpty && replace.isEmpty)) continue;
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
  return AiResponse(reply: reply, proposals: proposals);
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
