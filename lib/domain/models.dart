import 'dart:math';

import 'ai_providers.dart';

const int workspaceSchemaVersion = 1;
const int maxProjectFiles = 200;
const int maxFileBytes = 3 * 1024 * 1024;
const int maxProjectBytes = 4 * 1024 * 1024;

final _random = Random.secure();

String newId([String prefix = 'id']) {
  final bytes = List<int>.generate(8, (_) => _random.nextInt(256));
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${prefix}_$hex';
}

DateTime clockNow() => DateTime.now().toUtc();

const _binaryExtensions = {
  'png',
  'jpg',
  'jpeg',
  'gif',
  'webp',
  'bmp',
  'ico',
  'tif',
  'tiff',
  'pdf',
  'eps',
  'ps',
  'ttf',
  'otf',
  'woff',
  'woff2',
  'zip',
  'gz',
  'tar',
  'mp3',
  'mp4',
  'wav',
};

extension PathHelpers on String {
  String get normalizedPath => replaceAll('\\', '/').replaceAll(RegExp(r'/+'), '/').replaceFirst(RegExp(r'^\./'), '');

  String get baseName {
    final normalized = normalizedPath;
    final slash = normalized.lastIndexOf('/');
    return slash == -1 ? normalized : normalized.substring(slash + 1);
  }

  String get dirName {
    final normalized = normalizedPath;
    final slash = normalized.lastIndexOf('/');
    return slash == -1 ? '' : normalized.substring(0, slash);
  }

  String get extension {
    final name = baseName;
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }

  bool get isBinaryPath => _binaryExtensions.contains(extension);

  bool get isTexFile => extension == 'tex';

  bool get isBibFile => extension == 'bib';

  String get withoutExtension {
    final name = baseName;
    final dot = name.lastIndexOf('.');
    return dot <= 0 ? name : name.substring(0, dot);
  }
}

String? validateFilePath(String raw) {
  final path = raw.trim().normalizedPath;
  if (path.isEmpty) return 'Enter a file name.';
  if (path.length > 160) return 'Keep paths under 160 characters.';
  if (path.startsWith('/') || path.endsWith('/')) return 'Use a relative path such as sections/method.tex.';
  final segmentPattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9 _\-.]*$');
  for (final segment in path.split('/')) {
    if (!segmentPattern.hasMatch(segment)) {
      return 'Use letters, numbers, spaces, dots, dashes, and underscores in each path segment.';
    }
    if (segment.endsWith('.')) return 'Path segments cannot end with a dot.';
  }
  return null;
}

String uniquePath(String desired, Set<String> taken) {
  final normalized = desired.normalizedPath;
  if (!taken.contains(normalized)) return normalized;
  final dir = normalized.dirName;
  final ext = normalized.extension;
  final stem = normalized.withoutExtension;
  for (var i = 2; i < 10000; i++) {
    final candidate = '${dir.isEmpty ? '' : '$dir/'}$stem-$i${ext.isEmpty ? '' : '.$ext'}';
    if (!taken.contains(candidate)) return candidate;
  }
  return '$stem-${newId('f')}.$ext';
}

class ProjectFile {
  const ProjectFile({required this.path, required this.content, this.isBinary = false});

  final String path;

  /// UTF-8 source for text files, base64 for binary assets.
  final String content;
  final bool isBinary;

  ProjectFile copyWith({String? path, String? content, bool? isBinary}) =>
      ProjectFile(path: path ?? this.path, content: content ?? this.content, isBinary: isBinary ?? this.isBinary);

  Map<String, dynamic> toJson() => {'path': path, 'content': content, 'binary': isBinary};

  factory ProjectFile.fromJson(Map<String, dynamic> json) => ProjectFile(
    path: (json['path'] ?? '').toString(),
    content: (json['content'] ?? '').toString(),
    isBinary: json['binary'] == true,
  );
}

enum ProposalStatus { pending, applied, dismissed }

extension ProposalStatusWire on ProposalStatus {
  String get wire => name;
}

ProposalStatus proposalStatusFromWire(Object? value) {
  for (final status in ProposalStatus.values) {
    if (status.name == value) return status;
  }
  return ProposalStatus.pending;
}

class EditProposal {
  const EditProposal({
    required this.id,
    required this.path,
    required this.search,
    required this.replace,
    required this.summary,
    this.status = ProposalStatus.pending,
    this.undoBefore,
    this.undoAfter,
  });

  final String id;
  final String path;
  final String search;
  final String replace;
  final String summary;
  final ProposalStatus status;

  /// File content before an applied edit. Null means the edit created the file.
  final String? undoBefore;

  /// File content right after an applied edit; undo only runs while it still matches.
  final String? undoAfter;

  bool get canUndo => status == ProposalStatus.applied && undoAfter != null;

  EditProposal copyWith({
    String? path,
    String? search,
    String? replace,
    String? summary,
    ProposalStatus? status,
    String? undoBefore,
    String? undoAfter,
    bool clearUndo = false,
  }) => EditProposal(
    id: id,
    path: path ?? this.path,
    search: search ?? this.search,
    replace: replace ?? this.replace,
    summary: summary ?? this.summary,
    status: status ?? this.status,
    undoBefore: clearUndo ? null : (undoBefore ?? this.undoBefore),
    undoAfter: clearUndo ? null : (undoAfter ?? this.undoAfter),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'path': path,
    'search': search,
    'replace': replace,
    'summary': summary,
    'status': status.wire,
    if (undoBefore != null) 'undoBefore': undoBefore,
    if (undoAfter != null) 'undoAfter': undoAfter,
  };

  factory EditProposal.fromJson(Map<String, dynamic> json) => EditProposal(
    id: (json['id'] ?? newId('p')).toString(),
    path: (json['path'] ?? '').toString(),
    search: (json['search'] ?? '').toString(),
    replace: (json['replace'] ?? '').toString(),
    summary: (json['summary'] ?? 'Edit ${json['path'] ?? 'file'}').toString(),
    status: proposalStatusFromWire(json['status']),
    undoBefore: json['undoBefore'] is String ? json['undoBefore'] as String : null,
    undoAfter: json['undoAfter'] is String ? json['undoAfter'] as String : null,
  );
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.role,
    required this.text,
    required this.createdAt,
    this.proposals = const [],
    this.isError = false,
    this.isLocal = false,
    this.model = '',
    this.fallbackFrom = '',
  });

  final String id;

  /// `user` or `assistant`.
  final String role;
  final String text;
  final DateTime createdAt;
  final List<EditProposal> proposals;
  final bool isError;
  final bool isLocal;

  /// The model that actually answered (empty for local/offline replies).
  final String model;

  /// Set when a fallback model answered after the selected model failed.
  final String fallbackFrom;

  bool get isUser => role == 'user';

  bool get hasPendingProposals => proposals.any((p) => p.status == ProposalStatus.pending);

  ChatMessage copyWith({
    String? text,
    List<EditProposal>? proposals,
    bool? isError,
    String? model,
    String? fallbackFrom,
  }) => ChatMessage(
    id: id,
    role: role,
    text: text ?? this.text,
    createdAt: createdAt,
    proposals: proposals ?? this.proposals,
    isError: isError ?? this.isError,
    isLocal: isLocal,
    model: model ?? this.model,
    fallbackFrom: fallbackFrom ?? this.fallbackFrom,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'role': role,
    'text': text,
    'createdAt': createdAt.toIso8601String(),
    'proposals': proposals.map((p) => p.toJson()).toList(),
    'isError': isError,
    'isLocal': isLocal,
    if (model.isNotEmpty) 'model': model,
    if (fallbackFrom.isNotEmpty) 'fallbackFrom': fallbackFrom,
  };

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
    id: (json['id'] ?? newId('m')).toString(),
    role: json['role'] == 'user' ? 'user' : 'assistant',
    text: (json['text'] ?? '').toString(),
    createdAt: DateTime.tryParse((json['createdAt'] ?? '').toString()) ?? DateTime.now().toUtc(),
    proposals: [
      for (final raw in (json['proposals'] as List? ?? const []))
        if (raw is Map) EditProposal.fromJson(Map<String, dynamic>.from(raw)),
    ],
    isError: json['isError'] == true,
    isLocal: json['isLocal'] == true,
    model: (json['model'] ?? '').toString(),
    fallbackFrom: (json['fallbackFrom'] ?? '').toString(),
  );
}

class ChatThread {
  const ChatThread({
    required this.id,
    required this.title,
    required this.createdAt,
    this.messages = const [],
  });

  final String id;
  final String title;
  final DateTime createdAt;
  final List<ChatMessage> messages;

  ChatThread copyWith({String? title, List<ChatMessage>? messages}) =>
      ChatThread(id: id, title: title ?? this.title, createdAt: createdAt, messages: messages ?? this.messages);

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'createdAt': createdAt.toIso8601String(),
    'messages': messages.map((m) => m.toJson()).toList(),
  };

  factory ChatThread.fromJson(Map<String, dynamic> json) => ChatThread(
    id: (json['id'] ?? newId('c')).toString(),
    title: (json['title'] ?? 'New chat').toString(),
    createdAt: DateTime.tryParse((json['createdAt'] ?? '').toString()) ?? DateTime.now().toUtc(),
    messages: [
      for (final raw in (json['messages'] as List? ?? const []))
        if (raw is Map) ChatMessage.fromJson(Map<String, dynamic>.from(raw)),
    ],
  );
}

class ProjectComment {
  const ProjectComment({
    required this.id,
    required this.author,
    required this.body,
    required this.quote,
    required this.line,
    required this.filePath,
    required this.createdAt,
    this.resolved = false,
  });

  final String id;
  final String author;
  final String body;
  final String quote;
  final int line;
  final String filePath;
  final DateTime createdAt;
  final bool resolved;

  ProjectComment copyWith({String? body, String? filePath, int? line, bool? resolved, String? quote}) => ProjectComment(
    id: id,
    author: author,
    body: body ?? this.body,
    quote: quote ?? this.quote,
    line: line ?? this.line,
    filePath: filePath ?? this.filePath,
    createdAt: createdAt,
    resolved: resolved ?? this.resolved,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'author': author,
    'body': body,
    'quote': quote,
    'line': line,
    'filePath': filePath,
    'createdAt': createdAt.toIso8601String(),
    'resolved': resolved,
  };

  factory ProjectComment.fromJson(Map<String, dynamic> json) => ProjectComment(
    id: (json['id'] ?? newId('n')).toString(),
    author: (json['author'] ?? 'Researcher').toString(),
    body: (json['body'] ?? '').toString(),
    quote: (json['quote'] ?? '').toString(),
    line: (json['line'] as num?)?.toInt() ?? 1,
    filePath: (json['filePath'] ?? 'main.tex').toString(),
    createdAt: DateTime.tryParse((json['createdAt'] ?? '').toString()) ?? DateTime.now().toUtc(),
    resolved: json['resolved'] == true,
  );
}

class ProjectVersion {
  const ProjectVersion({
    required this.id,
    required this.label,
    required this.createdAt,
    required this.files,
    required this.mainFile,
  });

  final String id;
  final String label;
  final DateTime createdAt;
  final Map<String, ProjectFile> files;
  final String mainFile;

  int get totalBytes => files.values.fold(0, (sum, f) => sum + f.content.length);

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'createdAt': createdAt.toIso8601String(),
    'mainFile': mainFile,
    'files': files.values.map((f) => f.toJson()).toList(),
  };

  factory ProjectVersion.fromJson(Map<String, dynamic> json) {
    final files = <String, ProjectFile>{};
    for (final raw in (json['files'] as List? ?? const [])) {
      if (raw is Map) {
        final file = ProjectFile.fromJson(Map<String, dynamic>.from(raw));
        files[file.path] = file;
      }
    }
    return ProjectVersion(
      id: (json['id'] ?? newId('v')).toString(),
      label: (json['label'] ?? 'Snapshot').toString(),
      createdAt: DateTime.tryParse((json['createdAt'] ?? '').toString()) ?? DateTime.now().toUtc(),
      files: files,
      mainFile: (json['mainFile'] ?? files.keys.firstOrNull ?? 'main.tex').toString(),
    );
  }
}

class EditSnapshot {
  const EditSnapshot({
    required this.id,
    required this.label,
    required this.createdAt,
    required this.files,
    required this.mainFile,
    this.key = '',
  });

  final String id;
  final String label;
  final DateTime createdAt;
  final Map<String, ProjectFile> files;
  final String mainFile;

  /// Coalescing key for bursts of typing; empty for discrete actions.
  final String key;

  int get approxBytes => files.values.fold<int>(0, (sum, file) => sum + file.content.length);

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'createdAt': createdAt.toIso8601String(),
    'mainFile': mainFile,
    'key': key,
    'files': files.values.map((f) => f.toJson()).toList(),
  };

  factory EditSnapshot.fromJson(Map<String, dynamic> json) {
    final files = <String, ProjectFile>{};
    for (final raw in (json['files'] as List? ?? const [])) {
      if (raw is Map) {
        final file = ProjectFile.fromJson(Map<String, dynamic>.from(raw));
        files[file.path] = file;
      }
    }
    return EditSnapshot(
      id: (json['id'] ?? newId('h')).toString(),
      label: (json['label'] ?? 'Edit').toString(),
      createdAt: DateTime.tryParse((json['createdAt'] ?? '').toString()) ?? DateTime.now().toUtc(),
      files: files,
      mainFile: (json['mainFile'] ?? files.keys.firstOrNull ?? 'main.tex').toString(),
      key: (json['key'] ?? '').toString(),
    );
  }
}

class Project {
  const Project({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    required this.mainFile,
    required this.files,
    this.templateId = 'blank',
    this.threads = const [],
    this.comments = const [],
    this.versions = const [],
    this.undoHistory = const [],
    this.redoHistory = const [],
  });

  final String id;
  final String name;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String mainFile;
  final Map<String, ProjectFile> files;
  final String templateId;
  final List<ChatThread> threads;
  final List<ProjectComment> comments;
  final List<ProjectVersion> versions;
  final List<EditSnapshot> undoHistory;
  final List<EditSnapshot> redoHistory;

  bool get canUndo => undoHistory.isNotEmpty;

  bool get canRedo => redoHistory.isNotEmpty;

  String? get nextUndoLabel => undoHistory.isEmpty ? null : undoHistory.last.label;

  String? get nextRedoLabel => redoHistory.isEmpty ? null : redoHistory.last.label;

  List<ProjectFile> get sortedFiles {
    final list = files.values.toList();
    list.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
    return list;
  }

  List<ProjectFile> get texFiles => sortedFiles.where((f) => f.path.isTexFile).toList();

  List<String> get filePaths => files.keys.toList();

  ProjectFile? file(String? path) => path == null ? null : files[path];

  int get totalBytes => files.values.fold(0, (sum, f) => sum + f.content.length);

  int get openComments => comments.where((c) => !c.resolved).length;

  ChatThread? thread(String? id) {
    if (id == null) return null;
    for (final t in threads) {
      if (t.id == id) return t;
    }
    return null;
  }

  Project copyWith({
    String? name,
    DateTime? updatedAt,
    String? mainFile,
    Map<String, ProjectFile>? files,
    String? templateId,
    List<ChatThread>? threads,
    List<ProjectComment>? comments,
    List<ProjectVersion>? versions,
    List<EditSnapshot>? undoHistory,
    List<EditSnapshot>? redoHistory,
  }) => Project(
    id: id,
    name: name ?? this.name,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    mainFile: mainFile ?? this.mainFile,
    files: files ?? this.files,
    templateId: templateId ?? this.templateId,
    threads: threads ?? this.threads,
    comments: comments ?? this.comments,
    versions: versions ?? this.versions,
    undoHistory: undoHistory ?? this.undoHistory,
    redoHistory: redoHistory ?? this.redoHistory,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'mainFile': mainFile,
    'templateId': templateId,
    'files': files.values.map((f) => f.toJson()).toList(),
    'threads': threads.map((t) => t.toJson()).toList(),
    'comments': comments.map((c) => c.toJson()).toList(),
    'versions': versions.map((v) => v.toJson()).toList(),
    'undoHistory': undoHistory.map((h) => h.toJson()).toList(),
    'redoHistory': redoHistory.map((h) => h.toJson()).toList(),
  };

  factory Project.fromJson(Map<String, dynamic> json) {
    final files = <String, ProjectFile>{};
    for (final raw in (json['files'] as List? ?? const [])) {
      if (raw is Map) {
        final file = ProjectFile.fromJson(Map<String, dynamic>.from(raw));
        if (file.path.isNotEmpty) files[file.path.normalizedPath] = file;
      }
    }
    final mainCandidate = (json['mainFile'] ?? '').toString();
    final mainFile = files.containsKey(mainCandidate)
        ? mainCandidate
        : files.values.where((f) => f.path.isTexFile).map((f) => f.path).firstOrNull ??
              files.keys.firstOrNull ??
              'main.tex';
    return Project(
      id: (json['id'] ?? newId('prj')).toString(),
      name: (json['name'] ?? 'Untitled project').toString(),
      createdAt: DateTime.tryParse((json['createdAt'] ?? '').toString()) ?? DateTime.now().toUtc(),
      updatedAt: DateTime.tryParse((json['updatedAt'] ?? '').toString()) ?? DateTime.now().toUtc(),
      mainFile: mainFile,
      files: files,
      templateId: (json['templateId'] ?? 'blank').toString(),
      threads: [
        for (final raw in (json['threads'] as List? ?? const []))
          if (raw is Map) ChatThread.fromJson(Map<String, dynamic>.from(raw)),
      ],
      comments: [
        for (final raw in (json['comments'] as List? ?? const []))
          if (raw is Map) ProjectComment.fromJson(Map<String, dynamic>.from(raw)),
      ],
      versions: [
        for (final raw in (json['versions'] as List? ?? const []))
          if (raw is Map) ProjectVersion.fromJson(Map<String, dynamic>.from(raw)),
      ],
      undoHistory: [
        for (final raw in (json['undoHistory'] as List? ?? const []))
          if (raw is Map) EditSnapshot.fromJson(Map<String, dynamic>.from(raw)),
      ],
      redoHistory: [
        for (final raw in (json['redoHistory'] as List? ?? const []))
          if (raw is Map) EditSnapshot.fromJson(Map<String, dynamic>.from(raw)),
      ],
    );
  }
}

class AppSettings {
  const AppSettings({
    this.theme = 'light',
    this.authorName = 'Researcher',
    this.aiProvider = 'chatgpt',
    this.aiBaseUrl = defaultAiBaseUrl,
    this.aiModel = defaultAiModel,
    this.aiApiKey = '',
    this.compileEngine = 'auto',
    this.autoApplyAiEdits = false,
  });

  static const String defaultAiProvider = 'chatgpt';
  static const String defaultAiBaseUrl = 'https://api.openai.com/v1';
  static const String defaultAiModel = 'gpt-6.3-astra';

  final String theme;
  final String authorName;
  final String aiProvider;
  final String aiBaseUrl;
  final String aiModel;
  final String aiApiKey;
  final String compileEngine;
  final bool autoApplyAiEdits;

  AiProviderPreset get provider => aiProviderById(aiProvider);

  bool get isDark => theme == 'dark';

  bool get isAiConfigured => aiApiKey.trim().isNotEmpty && aiBaseUrl.trim().isNotEmpty && aiModel.trim().isNotEmpty;

  AppSettings copyWith({
    String? theme,
    String? authorName,
    String? aiProvider,
    String? aiBaseUrl,
    String? aiModel,
    String? aiApiKey,
    String? compileEngine,
    bool? autoApplyAiEdits,
  }) => AppSettings(
    theme: theme ?? this.theme,
    authorName: authorName ?? this.authorName,
    aiProvider: aiProvider ?? this.aiProvider,
    aiBaseUrl: aiBaseUrl ?? this.aiBaseUrl,
    aiModel: aiModel ?? this.aiModel,
    aiApiKey: aiApiKey ?? this.aiApiKey,
    compileEngine: compileEngine ?? this.compileEngine,
    autoApplyAiEdits: autoApplyAiEdits ?? this.autoApplyAiEdits,
  );

  Map<String, dynamic> toJson() => {
    'theme': theme,
    'authorName': authorName,
    'aiProvider': aiProvider,
    'aiBaseUrl': aiBaseUrl,
    'aiModel': aiModel,
    'aiApiKey': aiApiKey,
    'compileEngine': compileEngine,
    'autoApplyAiEdits': autoApplyAiEdits,
  };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final theme = json['theme'] == 'dark' ? 'dark' : 'light';
    final engine = (json['compileEngine'] ?? 'auto').toString();
    final providerId = json['aiProvider'] is String
        ? json['aiProvider'] as String
        : inferAiProviderId(json['aiBaseUrl']?.toString());
    final preset = aiProviderById(providerId);
    final author = (json['authorName'] ?? 'Researcher').toString().trim();
    final baseUrl = (json['aiBaseUrl'] ?? preset.baseUrl).toString().trim();
    final model = (json['aiModel'] ?? preset.defaultModel).toString().trim();
    return AppSettings(
      theme: theme,
      authorName: author.isEmpty ? 'Researcher' : author,
      aiProvider: preset.id,
      aiBaseUrl: baseUrl.isEmpty ? preset.baseUrl : baseUrl,
      aiModel: model.isEmpty ? preset.defaultModel : model,
      aiApiKey: (json['aiApiKey'] ?? '').toString(),
      compileEngine: const {'auto', 'pdflatex', 'xelatex'}.contains(engine) ? engine : 'auto',
      autoApplyAiEdits: json['autoApplyAiEdits'] == true,
    );
  }
}
