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
