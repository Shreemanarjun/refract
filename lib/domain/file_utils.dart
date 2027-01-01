import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'models.dart';

class ProjectFileFactory {
  static ProjectFile fromBytes(String path, List<int> bytes) {
    final normalized = path.normalizedPath;
    final copy = Uint8List.fromList(bytes);
    if (normalized.isBinaryPath) {
      return ProjectFile(path: normalized, content: base64Encode(copy), isBinary: true);
    }
    try {
      return ProjectFile(path: normalized, content: utf8.decode(copy), isBinary: false);
    } catch (_) {
      return ProjectFile(path: normalized, content: base64Encode(copy), isBinary: true);
    }
  }

  static Uint8List bytesOf(ProjectFile file) =>
      file.isBinary ? base64Decode(file.content) : Uint8List.fromList(utf8.encode(file.content));
}

String? findMainFile(Map<String, ProjectFile> files) {
  final texFiles = files.values.where((f) => !f.isBinary && f.path.isTexFile).toList()
    ..sort((left, right) => left.path.compareTo(right.path));
  if (texFiles.isEmpty) return null;
  final exact = texFiles.where((f) => f.path == 'main.tex').firstOrNull;
  if (exact != null) return exact.path;
  final rootDoc = texFiles.where((f) => !f.path.contains('/') && f.content.contains(r'\documentclass')).firstOrNull;
  if (rootDoc != null) return rootDoc.path;
  final anyDoc = texFiles.where((f) => f.content.contains(r'\documentclass')).firstOrNull;
  if (anyDoc != null) return anyDoc.path;
  return texFiles.first.path;
}

Uint8List exportProjectZip(Project project) {
  final archive = Archive();
  for (final file in project.sortedFiles) {
    archive.add(ArchiveFile.bytes(file.path, ProjectFileFactory.bytesOf(file)));
  }
  return ZipEncoder().encodeBytes(archive);
}

class ImportedProjectData {
  const ImportedProjectData({required this.name, required this.files, required this.mainFile});

  final String name;
  final Map<String, ProjectFile> files;
  final String mainFile;
}

ImportedProjectData importProjectZip({required String archiveName, required List<int> bytes}) {
  Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes, verify: true);
  } catch (_) {
    throw const FormatException('That file is not a valid .zip archive.');
  }

  final raw = <(String, ArchiveFile)>[];
  final names = <String>[];
  for (final entry in archive) {
    if (!entry.isFile) continue;
    var name = entry.name.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');
    if (name.isEmpty ||
        name.startsWith('__MACOSX/') ||
        name.endsWith('/.DS_Store') ||
        name == '.DS_Store' ||
        name.endsWith('Thumbs.db')) {
      continue;
    }
    if (name.startsWith('./')) name = name.substring(2);
    names.add(name);
    raw.add((name, entry));
  }
  if (raw.isEmpty) throw const FormatException('That zip archive is empty.');

  var prefix = '';
  if (names.length > 1 && names.every((n) => n.contains('/'))) {
    final first = names.first.split('/').first;
    if (names.every((n) => n.split('/').first == first)) prefix = '$first/';
  }

  final files = <String, ProjectFile>{};
  var totalBytes = 0;
  for (final (rawName, entry) in raw) {
    final name = rawName.startsWith(prefix) ? rawName.substring(prefix.length) : rawName;
    if (name.isEmpty || validateFilePath(name) != null) continue;
    final size = entry.size;
    if (size > maxFileBytes) throw FormatException('$name is larger than 3 MB.');
    totalBytes += size;
    if (totalBytes > maxProjectBytes) {
      throw const FormatException('This project is larger than 4 MB. Split it before importing.');
    }
    if (files.length >= maxProjectFiles) {
      throw const FormatException('This project has more than $maxProjectFiles files.');
    }
    Uint8List content;
    try {
      content = entry.readBytes() ?? Uint8List(0);
    } catch (_) {
      throw FormatException('Could not read $name from the archive.');
    }
    files[name] = ProjectFileFactory.fromBytes(name, content);
  }
  if (files.isEmpty) throw const FormatException('The archive did not contain any usable project files.');
  final mainFile = findMainFile(files);
  if (mainFile == null) throw const FormatException('The archive needs at least one .tex file.');
  final cleanName = archiveName.baseName.withoutExtension.trim();
  return ImportedProjectData(
    name: cleanName.isEmpty ? 'Imported project' : cleanName,
    files: files,
    mainFile: mainFile,
  );
}

Project projectFromImport(ImportedProjectData data, {DateTime? now, String templateId = 'imported'}) {
  final timestamp = (now ?? DateTime.now()).toUtc();
  return Project(
    id: newId('prj'),
    name: data.name,
    createdAt: timestamp,
    updatedAt: timestamp,
    mainFile: data.mainFile,
    files: data.files,
    templateId: templateId,
  );
}
