import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'models.dart';

const int maxShareCodeLength = 120000;
const int _maxSharePayloadBytes = 3 * 1024 * 1024;

class ShareSnapshot {
  const ShareSnapshot({required this.name, required this.mainFile, required this.files, this.templateId = 'shared'});

  final String name;
  final String mainFile;
  final Map<String, ProjectFile> files;
  final String templateId;

  Project toImportedProject({DateTime? now}) {
    final timestamp = (now ?? DateTime.now()).toUtc();
    return Project(
      id: newId('prj'),
      name: name,
      createdAt: timestamp,
      updatedAt: timestamp,
      mainFile: mainFile,
      files: Map<String, ProjectFile>.from(files),
      templateId: 'shared',
    );
  }
}

String encodeShareCode(Project project) {
  final payload = {
    'v': 1,
    'name': project.name,
    'mainFile': project.mainFile,
    'templateId': project.templateId,
    'files': project.sortedFiles.map((f) => f.toJson()).toList(),
  };
  final jsonBytes = utf8.encode(jsonEncode(payload));
  final compressed = const GZipEncoder().encodeBytes(jsonBytes, level: 9);
  return base64Url.encode(compressed).replaceAll('=', '');
}

ShareSnapshot decodeShareCode(String rawCode) {
  final code = rawCode.trim();
  if (code.isEmpty) throw const FormatException('This share link is missing its project code.');
  if (code.length > maxShareCodeLength) {
    throw const FormatException('This share link is too long to open in a browser.');
  }
  if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(code)) {
    throw const FormatException('This share link is not valid. It may have been truncated when copied.');
  }
  Uint8List compressed;
  try {
    final padded = code.padRight(code.length + ((4 - code.length % 4) % 4), '=');
    compressed = base64Url.decode(padded);
  } catch (_) {
    throw const FormatException('This share link is not valid. It may have been truncated when copied.');
  }
  Uint8List jsonBytes;
  try {
    jsonBytes = const GZipDecoder().decodeBytes(compressed, maxOutputSize: _maxSharePayloadBytes);
  } catch (_) {
    throw const FormatException('This share link could not be decoded. Ask the author to copy it again.');
  }
  Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(jsonBytes));
  } catch (_) {
    throw const FormatException('This share link does not contain a readable project.');
  }
  if (decoded is! Map || decoded['v'] != 1) {
    throw const FormatException('This share link uses an unsupported format.');
  }
  final map = Map<String, dynamic>.from(decoded);
  final rawFiles = map['files'];
  if (rawFiles is! List || rawFiles.isEmpty) {
    throw const FormatException('This share link contains no project files.');
  }
  final files = <String, ProjectFile>{};
  for (final raw in rawFiles) {
    if (raw is! Map) continue;
    final file = ProjectFile.fromJson(Map<String, dynamic>.from(raw));
    final path = file.path.normalizedPath;
    if (validateFilePath(path) != null) continue;
    files[path] = file.copyWith(path: path);
  }
  if (files.isEmpty) throw const FormatException('This share link contains no readable project files.');
  final mainCandidate = (map['mainFile'] ?? '').toString();
  final mainFile = files.containsKey(mainCandidate)
      ? mainCandidate
      : files.values.where((f) => f.path.isTexFile).map((f) => f.path).firstOrNull;
  if (mainFile == null) throw const FormatException('This shared project has no LaTeX entry file.');
  final name = (map['name'] ?? 'Shared project').toString().trim();
  return ShareSnapshot(
    name: name.isEmpty ? 'Shared project' : name,
    mainFile: mainFile,
    files: files,
    templateId: (map['templateId'] ?? 'shared').toString(),
  );
}
