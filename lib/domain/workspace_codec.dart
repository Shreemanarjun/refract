import 'dart:convert';

import 'models.dart';

class WorkspaceSnapshot {
  const WorkspaceSnapshot({required this.projects, required this.settings});

  final List<Project> projects;
  final AppSettings settings;
}

String encodeWorkspace(WorkspaceSnapshot snapshot) => jsonEncode({
  'version': workspaceSchemaVersion,
  'settings': snapshot.settings.toJson(),
  'projects': snapshot.projects.map((p) => p.toJson()).toList(),
});

WorkspaceSnapshot? decodeWorkspace(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    final map = Map<String, dynamic>.from(decoded);
    final rawProjects = map['projects'];
    if (rawProjects is! List) return null;
    final projects = <Project>[];
    for (final raw in rawProjects) {
      if (raw is Map) {
        final project = Project.fromJson(Map<String, dynamic>.from(raw));
        if (project.files.isNotEmpty) projects.add(project);
      }
    }
    final settingsRaw = map['settings'];
    final settings = settingsRaw is Map
        ? AppSettings.fromJson(Map<String, dynamic>.from(settingsRaw))
        : const AppSettings();
    return WorkspaceSnapshot(projects: projects, settings: settings);
  } catch (_) {
    return null;
  }
}

/// Encodes the workspace for storage. Chat threads are encrypted through
/// [encryptThreads] and plaintext `threads` are never written.
Future<String> encodeWorkspaceEncrypted(
  WorkspaceSnapshot snapshot,
  Future<String> Function(String projectId, List<ChatThread> threads) encryptThreads,
) async {
  final projects = <Map<String, dynamic>>[];
  for (final project in snapshot.projects) {
    final json = project.toJson();
    if (project.threads.isNotEmpty) {
      json['encryptedThreads'] = await encryptThreads(project.id, project.threads);
    }
    json.remove('threads');
    projects.add(json);
  }
  return jsonEncode({
    'version': workspaceSchemaVersion,
    'chatEncryption': 'AES-256-GCM',
    'settings': snapshot.settings.toJson(),
    'projects': projects,
  });
}

/// Decodes a workspace, decrypting `encryptedThreads` project by project.
/// Legacy plaintext `threads` are still read so existing workspaces upgrade
/// cleanly; the next save writes them encrypted.
Future<WorkspaceSnapshot?> decodeWorkspaceEncrypted(
  String? raw,
  Future<List<ChatThread>> Function(String projectId, String ciphertext) decryptThreads,
) async {
  if (raw == null || raw.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    final map = Map<String, dynamic>.from(decoded);
    final rawProjects = map['projects'];
    if (rawProjects is! List) return null;
    final projects = <Project>[];
    for (final rawProject in rawProjects) {
      if (rawProject is! Map) continue;
      final projectMap = Map<String, dynamic>.from(rawProject);
      final encrypted = projectMap['encryptedThreads'];
      if (encrypted is String && encrypted.isNotEmpty) {
        final projectId = (projectMap['id'] ?? '').toString();
        try {
          final threads = await decryptThreads(projectId, encrypted);
          projectMap['threads'] = threads.map((t) => t.toJson()).toList();
        } catch (_) {
          // A different device key or corrupted blob must not take the whole workspace down.
          projectMap['threads'] = const <Object>[];
        }
        projectMap.remove('encryptedThreads');
      }
      final project = Project.fromJson(projectMap);
      if (project.files.isNotEmpty) projects.add(project);
    }
    final settingsRaw = map['settings'];
    final settings = settingsRaw is Map
        ? AppSettings.fromJson(Map<String, dynamic>.from(settingsRaw))
        : const AppSettings();
    return WorkspaceSnapshot(projects: projects, settings: settings);
  } catch (_) {
    return null;
  }
}
