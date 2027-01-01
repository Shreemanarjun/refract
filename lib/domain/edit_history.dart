import 'models.dart';

const int defaultHistoryLimit = 30;
const int defaultHistoryByteBudget = 600000;
const Duration historyCoalesceWindow = Duration(seconds: 3);

class HistoryResult {
  const HistoryResult(this.project, {this.label, this.error});

  final Project project;
  final String? label;
  final String? error;

  bool get ok => error == null;
}

/// Records the current files before a change. Continuous typing with the same
/// [key] inside [historyCoalesceWindow] shares one snapshot. Any new edit
/// clears the redo stack.
Project pushUndo(
  Project project, {
  required String label,
  String? key,
  DateTime? now,
  int maxEntries = defaultHistoryLimit,
  int maxBytes = defaultHistoryByteBudget,
}) {
  final timestamp = (now ?? DateTime.now()).toUtc();
  final existing = project.undoHistory;
  if (key != null &&
      key.isNotEmpty &&
      project.redoHistory.isEmpty &&
      existing.isNotEmpty &&
      existing.last.key == key &&
      timestamp.difference(existing.last.createdAt) <= historyCoalesceWindow) {
    return project;
  }
  final entry = EditSnapshot(
    id: newId('hist'),
    label: label,
    createdAt: timestamp,
    files: Map<String, ProjectFile>.from(project.files),
    mainFile: project.mainFile,
    key: key ?? '',
  );
  final entries = [...existing, entry];
  var bytes = entries.fold<int>(0, (sum, e) => sum + e.approxBytes);
  while (entries.length > maxEntries || (bytes > maxBytes && entries.length > 1)) {
    bytes -= entries.removeAt(0).approxBytes;
  }
  return project.copyWith(undoHistory: entries, redoHistory: const []);
}

/// Restores the files from the newest undo snapshot and moves the current files
/// onto the redo stack.
HistoryResult undoProject(Project project, {DateTime? now}) {
  if (project.undoHistory.isEmpty) {
    return HistoryResult(project, error: 'Nothing to undo yet.');
  }
  final timestamp = (now ?? DateTime.now()).toUtc();
  final entry = project.undoHistory.last;
  final undoRemaining = project.undoHistory.sublist(0, project.undoHistory.length - 1);
  final redoEntry = EditSnapshot(
    id: newId('hist'),
    label: entry.label,
    createdAt: timestamp,
    files: Map<String, ProjectFile>.from(project.files),
    mainFile: project.mainFile,
  );
  final next = project.copyWith(
    files: Map<String, ProjectFile>.from(entry.files),
    mainFile: entry.files.containsKey(entry.mainFile) ? entry.mainFile : _safeMain(entry.files, project.mainFile),
    undoHistory: undoRemaining,
    redoHistory: [...project.redoHistory, redoEntry],
    updatedAt: timestamp,
  );
  return HistoryResult(next, label: entry.label);
}

/// Re-applies the newest redo snapshot and puts the current files back on the
/// undo stack.
HistoryResult redoProject(Project project, {DateTime? now}) {
  if (project.redoHistory.isEmpty) {
    return HistoryResult(project, error: 'Nothing to redo.');
  }
  final timestamp = (now ?? DateTime.now()).toUtc();
  final entry = project.redoHistory.last;
  final redoRemaining = project.redoHistory.sublist(0, project.redoHistory.length - 1);
  final undoEntry = EditSnapshot(
    id: newId('hist'),
    label: entry.label,
    createdAt: timestamp,
    files: Map<String, ProjectFile>.from(project.files),
    mainFile: project.mainFile,
  );
  final next = project.copyWith(
    files: Map<String, ProjectFile>.from(entry.files),
    mainFile: entry.files.containsKey(entry.mainFile) ? entry.mainFile : _safeMain(entry.files, project.mainFile),
    undoHistory: [...project.undoHistory, undoEntry],
    redoHistory: redoRemaining,
    updatedAt: timestamp,
  );
  return HistoryResult(next, label: entry.label);
}

String _safeMain(Map<String, ProjectFile> files, String fallback) {
  if (files.containsKey(fallback)) return fallback;
  return files.values.where((f) => f.path.isTexFile).map((f) => f.path).firstOrNull ??
      files.keys.firstOrNull ??
      fallback;
}

/// Appends a named version-history snapshot of the project's current files.
Project withVersionSnapshot(Project project, String label, {DateTime? now}) {
  final timestamp = (now ?? DateTime.now()).toUtc();
  final version = ProjectVersion(
    id: newId('ver'),
    label: label,
    createdAt: timestamp,
    files: Map<String, ProjectFile>.from(project.files),
    mainFile: project.mainFile,
  );
  return project.copyWith(versions: [...project.versions, version], updatedAt: timestamp);
}
