import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:signals_core/signals_core.dart';
import 'package:web/web.dart' as web;

import '../components/brand.dart';
import '../components/icon.dart';
import '../components/modal_shell.dart';
import '../components/ui_helpers.dart';
import '../components/version_badge.dart';
import '../domain/ai_prompt.dart';
import '../domain/ai_stream.dart';
import '../domain/ats_check.dart';
import '../domain/bibtex.dart';
import '../domain/compile_diagnostics.dart';
import '../domain/edit_history.dart';
import '../domain/edit_proposals.dart';
import '../domain/edit_targets.dart';
import '../domain/file_utils.dart';
import '../domain/highlight.dart';
import '../domain/literature.dart';
import '../domain/local_assistant.dart';
import '../domain/models.dart';
import '../domain/share_code.dart';
import '../domain/snippets.dart';
import '../domain/text_stats.dart';
import '../services/ai_service.dart';
import '../services/browser_service.dart';
import '../services/compiler_service.dart';
import '../services/literature_service.dart';
import '../state/app_controller.dart';
import '../state/signal_state.dart';

class EditorPage extends StatefulComponent {
  const EditorPage({super.key, required this.controller, required this.projectId});

  final AppController controller;
  final String projectId;

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends SignalState<EditorPage> {
  final _project = signal<Project?>(null);
  final _activeFile = signal<String?>(null);
  final _activeThreadId = signal<String?>(null);

  final _layout = signal('split');
  final _sidebarOpen = signal(true);
  final _aiOpen = signal(true);
  final _sidebarTab = signal(0);

  final _saving = signal('saved');
  Timer? _saveTimer;
  Timer? _broadcastTimer;
  bool _saveErrorShown = false;

  final _compileResult = signal<CompileOutcome?>(null);
  final _compiling = signal(false);
  final _compileResultDetail = signal('');

  final _modal = signal<String?>(null);
  final _fileTarget = signal<String?>(null);
  final _modalInput = signal('');
  final _modalError = signal('');
  final _shareLink = signal('');
  final _shareLinkLength = signal(0);

  final _symbolsOpen = signal(false);
  final _completion = signal<CompletionContext?>(null);
  final _completionIndex = signal(0);
  int _cursor = 0;

  final _aiInput = signal('');
  final _aiBusy = signal(false);
  final _aiStreamingText = signal('');
  final _aiStreamingModel = signal('');
  final _aiStreamingFallbackFrom = signal('');
  String _aiStreamingRaw = '';

  final _litQuery = signal('');
  final _litResults = signal<List<Paper>>(const []);
  final _litLoading = signal(false);
  final _litSearched = signal(false);
  final _litError = signal('');
  final _litNotice = signal('');
  final _litSource = signal('');
  int _litSeq = 0;

  final _commentComposing = signal(false);
  final _commentBody = signal('');
  final _commentQuote = signal('');
  final _commentLine = signal(1);
  final _commentTargetFile = signal('');

  final String _senderId = newId('tab');
  web.BroadcastChannel? _channel;
  final _peers = signal<Map<String, String>>(const {});
  final Map<String, DateTime> _peerSeen = {};
  Timer? _presenceTimer;

  JSExportedDartFunction? _docKeyHandler;

  AppController get _controller => component.controller;
  Project get _p => _project.value!;

  void _update(void Function() mutate) {
    batch(mutate);
  }

  @override
  void trackSignals() {
    _controller.settings.value;
    _project.value;
    _activeFile.value;
    _activeThreadId.value;
    _layout.value;
    _sidebarOpen.value;
    _aiOpen.value;
    _sidebarTab.value;
    _saving.value;
    _compileResult.value;
    _compiling.value;
    _compileResultDetail.value;
    _modal.value;
    _fileTarget.value;
    _modalError.value;
    _shareLinkLength.value;
    _symbolsOpen.value;
    _completion.value;
    _completionIndex.value;
    _aiInput.value;
    _aiBusy.value;
    _aiStreamingText.value;
    _aiStreamingModel.value;
    _aiStreamingFallbackFrom.value;
    _litResults.value;
    _litLoading.value;
    _litSearched.value;
    _litError.value;
    _litNotice.value;
    _litSource.value;
    _commentComposing.value;
    _commentQuote.value;
    _commentLine.value;
    _commentTargetFile.value;
    _peers.value;
  }

  @override
  void initSignalState() {
    final found = _controller.projectById(component.projectId);
    _project.value = found;
    if (found == null) return;
    _activeFile.value = _initialFile(found);
    _activeThreadId.value = found.threads.isNotEmpty ? found.threads.last.id : null;
    final width = web.window.innerWidth;
    _layout.value = width >= 1000 ? 'split' : 'editor';
    _aiOpen.value = width >= 1180;
    _sidebarOpen.value = width >= 860;
    _initLive();
    _installKeyHandler();
    Future.microtask(() {
      _syncEditorDom();
      _scrollChatSoon();
    });
  }

  String _initialFile(Project project) {
    if (project.files.containsKey(project.mainFile)) return project.mainFile;
    final preferred = project.files.containsKey('main.tex') ? 'main.tex' : project.files.keys.first;
    return preferred;
  }

  @override
  void disposeSignalState() {
    _saveTimer?.cancel();
    _broadcastTimer?.cancel();
    _presenceTimer?.cancel();
    if (_saving.value == 'saving' && _project.value != null) {
      unawaited(_controller.saveProjectSilently(_project.value!));
    }
    final channel = _channel;
    _channel = null;
    if (channel != null) {
      try {
        channel.postMessage(jsonEncode({'type': 'bye', 'sender': _senderId}).toJS);
      } catch (_) {
        // Ignore a channel that is already closed.
      }
      channel.onmessage = null;
      Future<void>.delayed(const Duration(milliseconds: 150), () {
        try {
          channel.close();
        } catch (_) {
          // Already closed.
        }
      });
    }
    final handler = _docKeyHandler;
    if (handler != null) web.document.removeEventListener('keydown', handler);
  }

  // ---------------------------------------------------------------------------
  // Persistence & live sync
  // ---------------------------------------------------------------------------

  void _commit(Project next, {bool immediate = false}) {
    if (!mounted) return;
    _update(() {
      _project.value = next;
      _saving.value = 'saving';
    });
    _scheduleSave(immediate: immediate);
    _scheduleBroadcast();
  }

  int _saveGeneration = 0;

  void _scheduleSave({bool immediate = false}) {
    _saveTimer?.cancel();
    final generation = ++_saveGeneration;
    if (immediate) {
      unawaited(_saveNow(generation));
      return;
    }
    _saveTimer = Timer(const Duration(milliseconds: 380), () {
      unawaited(_saveNow(generation));
    });
  }

  Future<void> _saveNow(int generation) async {
    _saveTimer?.cancel();
    final project = _project.value;
    if (project == null || !mounted) return;
    final ok = await _controller.saveProjectSilently(project);
    if (!mounted || generation != _saveGeneration) return;
    _update(() {
      _saving.value = ok ? 'saved' : 'error';
    });
    if (!ok && !_saveErrorShown) {
      _saveErrorShown = true;
      _controller.showToast('Could not save — browser storage is full. Export a .zip backup.', kind: 'error');
    }
    if (ok) _saveErrorShown = false;
  }

  void _scheduleBroadcast() {
    _broadcastTimer?.cancel();
    _broadcastTimer = Timer(const Duration(milliseconds: 90), () {
      final project = _project.value;
      if (project == null) return;
      _postLive({'type': 'sync', 'sender': _senderId, 'author': _author, 'project': project.toJson()});
    });
  }

  String get _author {
    final name = _controller.settings.value.authorName.trim();
    return name.isEmpty ? 'Researcher' : name;
  }

  void _postLive(Map<String, dynamic> payload) {
    try {
      _channel?.postMessage(jsonEncode(payload).toJS);
    } catch (_) {
      // BroadcastChannel can be unavailable in restricted browser contexts.
    }
  }

  void _initLive() {
    final project = _project.value;
    if (project == null) return;
    try {
      final channel = web.BroadcastChannel('refract-live-${project.id}');
      channel.onmessage = ((web.MessageEvent event) {
        final data = event.data;
        if (data.isA<JSString>()) _handleLiveMessage((data as JSString).toDart);
      }).toJS;
      _channel = channel;
    } catch (_) {
      _channel = null;
      return;
    }
    _postPresence();
    _presenceTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      _postPresence();
      final cutoff = DateTime.now().subtract(const Duration(seconds: 30));
      final stale = _peerSeen.entries.where((e) => e.value.isBefore(cutoff)).map((e) => e.key).toList();
      if (stale.isEmpty) return;
      final nextPeers = Map<String, String>.from(_peers.value);
      for (final id in stale) {
        _peerSeen.remove(id);
        nextPeers.remove(id);
      }
      _peers.value = nextPeers;
    });
  }

  void _postPresence() {
    _postLive({'type': 'presence', 'sender': _senderId, 'author': _author, 'file': _activeFile.value});
  }

  void _handleLiveMessage(String raw) {
    final project = _project.value;
    if (project == null) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final message = Map<String, dynamic>.from(decoded);
      final sender = (message['sender'] ?? '').toString();
      if (sender.isEmpty || sender == _senderId) return;
      final author = (message['author'] ?? 'Collaborator').toString();
      final type = message['type'];
      if (type == 'bye') {
        _peerSeen.remove(sender);
        if (_peers.value.containsKey(sender)) {
          _peers.value = Map<String, String>.from(_peers.value)..remove(sender);
        }
        return;
      }
      final wasNew = !_peers.value.containsKey(sender);
      _peers.value = {..._peers.value, sender: author};
      _peerSeen[sender] = DateTime.now();
      if (type == 'presence') {
        if (wasNew) _postPresence();
        return;
      }
      if (type == 'sync') {
        final rawProject = message['project'];
        if (rawProject is! Map) return;
        final remote = Project.fromJson(Map<String, dynamic>.from(rawProject));
        if (remote.id != component.projectId) return;
        _applyRemoteProject(remote);
      }
    } catch (_) {
      // Ignore malformed messages from other tabs.
    }
  }

  void _applyRemoteProject(Project remote) {
    if (!mounted) return;
    final active = _activeFile.value;
    final nextActive = active != null && remote.files.containsKey(active) ? active : _initialFile(remote);
    _update(() {
      _project.value = remote;
      _activeFile.value = nextActive;
      if (_activeThreadId.value == null || remote.thread(_activeThreadId.value) == null) {
        _activeThreadId.value = remote.threads.isNotEmpty ? remote.threads.last.id : null;
      }
      _completion.value = null;
      _symbolsOpen.value = false;
      _saving.value = 'saved';
    });
    unawaited(_controller.saveProjectSilently(remote));
    Future.microtask(() {
      _syncEditorDom();
      _syncThreadSelect();
    });
  }

  // ---------------------------------------------------------------------------
  // Editor DOM helpers
  // ---------------------------------------------------------------------------

  ProjectFile? get _activeFileObj {
    final project = _project.value;
    final path = _activeFile.value;
    if (project == null || path == null) return null;
    return project.files[path];
  }

  void _syncEditorDom({bool resetScroll = false}) {
    if (!mounted) return;
    final file = _activeFileObj;
    if (file == null || file.isBinary) {
      _syncThreadSelect();
      return;
    }
    final area = textAreaById('latex-editor-input');
    if (area != null) {
      if (area.value != file.content) area.value = file.content;
      if (resetScroll) {
        area.scrollTop = 0;
        area.scrollLeft = 0;
      }
      _syncEditorScrollFrom(area);
    }
    _syncThreadSelect();
  }

  void _syncEditorScrollFrom(web.HTMLTextAreaElement area) {
    final top = area.scrollTop;
    final left = area.scrollLeft;
    setElementScrollTop('latex-editor-highlight', top);
    setElementScrollLeft('latex-editor-highlight', left);
    setElementScrollTop('latex-editor-lines', top);
  }

  void _syncThreadSelect() {
    final element = asSelectElement(web.document.getElementById('ai-thread-select'));
    element?.value = _activeThreadId.value ?? '';
  }

  CompletionContext? _completionFor(String source, int cursor) {
    final project = _project.value;
    if (project == null) return null;
    final entries = projectBibEntries(project);
    return completionContext(
      source,
      cursor,
      bibKeys: entries.map((e) => e.key).toSet(),
      bibTitles: {for (final entry in entries) entry.key: entry.displayTitle},
      labels: projectLabels(project),
    );
  }

  void _onEditorInput(String value) {
    final project = _project.value;
    final file = _activeFileObj;
    if (project == null || file == null || file.isBinary) return;
    final area = textAreaById('latex-editor-input');
    final cursor = area?.selectionStart ?? value.length;
    _cursor = cursor;
    final completion = _completionFor(value, cursor);
    final base = pushUndo(project, label: 'Edit ${file.path}', key: 'type:${file.path}');
    final next = base.copyWith(
      files: {
        ...project.files,
        file.path: file.copyWith(content: value),
      },
      updatedAt: DateTime.now().toUtc(),
    );
    _update(() {
      _project.value = next;
      _completion.value = completion;
      _completionIndex.value = 0;
      _saving.value = 'saving';
    });
    _scheduleSave();
    _scheduleBroadcast();
  }

  void _onEditorCursorActivity(web.Event event) {
    final area = textAreaById('latex-editor-input');
    if (area != null) _cursor = area.selectionStart;
  }

  void _onEditorScroll(web.Event event) {
    final area = textAreaById('latex-editor-input');
    if (area != null) _syncEditorScrollFrom(area);
  }

  void _handleEditorKeyDown(web.KeyboardEvent event) {
    final key = event.key;
    final mod = event.metaKey || event.ctrlKey;
    if (mod && key.toLowerCase() == 'z') {
      event.preventDefault();
      if (event.shiftKey) {
        _redoEdit();
      } else {
        _undoEdit();
      }
      return;
    }
    if (mod && key.toLowerCase() == 'y') {
      event.preventDefault();
      _redoEdit();
      return;
    }
    final completion = _completion.value;
    if (completion != null && completion.items.isNotEmpty) {
      if (key == 'ArrowDown') {
        event.preventDefault();
        _update(() => _completionIndex.value = (_completionIndex.value + 1) % completion.items.length);
        return;
      }
      if (key == 'ArrowUp') {
        event.preventDefault();
        _update(
          () =>
              _completionIndex.value = (_completionIndex.value - 1 + completion.items.length) % completion.items.length,
        );
        return;
      }
      if (key == 'Enter' || key == 'Tab') {
        event.preventDefault();
        final index = _completionIndex.value.clamp(0, completion.items.length - 1);
        _applyCompletionItem(completion.items[index]);
        return;
      }
      if (key == 'Escape') {
        event.preventDefault();
        _update(() => _completion.value = null);
        return;
      }
    }
    if (key == 'Tab' && !event.shiftKey && !event.metaKey && !event.ctrlKey && !event.altKey) {
      event.preventDefault();
      _insertTemplateText('  ');
      return;
    }
    if (key == 'Escape' && _symbolsOpen.value) {
      event.preventDefault();
      _update(() => _symbolsOpen.value = false);
    }
  }

  void _insertTemplateText(String template) {
    final project = _project.value;
    final file = _activeFileObj;
    final area = textAreaById('latex-editor-input');
    if (project == null || file == null || file.isBinary || area == null) return;
    final source = area.value;
    final start = area.selectionStart;
    final end = area.selectionEnd;
    final edit = insertSnippetAt(source, start, end, template);
    area.value = edit.source;
    area.selectionStart = edit.cursor;
    area.selectionEnd = edit.cursor;
    area.focus();
    _cursor = edit.cursor;
    _syncEditorScrollFrom(area);
    final base = pushUndo(project, label: 'Insert into ${file.path}');
    final next = base.copyWith(
      files: {
        ...base.files,
        file.path: file.copyWith(content: edit.source),
      },
      updatedAt: DateTime.now().toUtc(),
    );
    _update(() {
      _project.value = next;
      _completion.value = _completionFor(edit.source, edit.cursor);
      _completionIndex.value = 0;
      _symbolsOpen.value = false;
      _saving.value = 'saving';
    });
    _scheduleSave();
    _scheduleBroadcast();
  }

  void _applyCompletionItem(CompletionItem item) {
    final context = _completion.value;
    final project = _project.value;
    final file = _activeFileObj;
    final area = textAreaById('latex-editor-input');
    if (context == null || project == null || file == null || file.isBinary || area == null) return;
    final edit = applyCompletion(area.value, area.selectionStart, context, item);
    area.value = edit.source;
    area.selectionStart = edit.cursor;
    area.selectionEnd = edit.cursor;
    area.focus();
    _cursor = edit.cursor;
    _syncEditorScrollFrom(area);
    final base = pushUndo(project, label: 'Insert into ${file.path}');
    final next = base.copyWith(
      files: {
        ...base.files,
        file.path: file.copyWith(content: edit.source),
      },
      updatedAt: DateTime.now().toUtc(),
    );
    _update(() {
      _project.value = next;
      _completion.value = null;
      _completionIndex.value = 0;
      _saving.value = 'saving';
    });
    _scheduleSave();
    _scheduleBroadcast();
  }

  void _insertSnippet(String template) {
    _insertTemplateText(template);
  }

  void _selectFile(String path) {
    if (_activeFile.value == path) {
      _update(() {
        _completion.value = null;
        _symbolsOpen.value = false;
        _sidebarOpen.value = web.window.innerWidth >= 860;
      });
      return;
    }
    _update(() {
      _activeFile.value = path;
      _completion.value = null;
      _symbolsOpen.value = false;
    });
    Future.microtask(() => _syncEditorDom(resetScroll: true));
    _postPresence();
  }

  void _afterFileChange({String? newPath}) {
    _update(() {
      _completion.value = null;
      _symbolsOpen.value = false;
      if (newPath != null) _activeFile.value = newPath;
    });
    Future.microtask(() => _syncEditorDom(resetScroll: true));
    _postPresence();
  }

  // ---------------------------------------------------------------------------
  // Sidebar: files
  // ---------------------------------------------------------------------------

  Future<void> _handleUpload(web.Event event) async {
    final input = event.target as web.HTMLInputElement?;
    final files = input?.files;
    final project = _project.value;
    if (input == null || files == null || files.length == 0 || project == null) return;
    var next = project;
    final added = <String>[];
    final errors = <String>[];
    for (var i = 0; i < files.length; i++) {
      final file = files.item(i);
      if (file == null) continue;
      try {
        if (file.size > maxFileBytes) {
          errors.add('${file.name} is larger than 3 MB.');
          continue;
        }
        if (next.files.length >= maxProjectFiles) {
          errors.add('This project already has the maximum number of files.');
          break;
        }
        final bytes = await readBrowserFile(file);
        final path = uniquePath(file.name.normalizedPath, next.files.keys.toSet());
        if (validateFilePath(path) != null) {
          errors.add('${file.name} has characters that are not supported in a path.');
          continue;
        }
        final created = ProjectFileFactory.fromBytes(path, bytes);
        if (next.totalBytes + created.content.length > maxProjectBytes) {
          errors.add('That upload would push the project over 4 MB.');
          break;
        }
        next = next.copyWith(files: {...next.files, path: created}, updatedAt: DateTime.now().toUtc());
        added.add(path);
      } catch (_) {
        errors.add('Could not read ${file.name}.');
      }
    }
    input.value = '';
    if (!mounted) return;
    if (added.isNotEmpty) {
      final historyBase = pushUndo(
        project,
        label: added.length == 1 ? 'Upload ${added.first}' : 'Upload ${added.length} files',
      );
      next = historyBase.copyWith(files: next.files, updatedAt: DateTime.now().toUtc());
      _commit(next);
      _afterFileChange(newPath: added.first);
      _controller.showToast(added.length == 1 ? 'Added ${added.first}' : 'Added ${added.length} files');
    }
    if (errors.isNotEmpty) _controller.showToast(errors.first, kind: 'error');
  }

  void _openModal(String name, {String? filePath, String initial = ''}) {
    _update(() {
      _modal.value = name;
      _fileTarget.value = filePath;
      _modalInput.value = initial;
      _modalError.value = '';
      _symbolsOpen.value = false;
      _completion.value = null;
    });
    if (name == 'renameProject' || name == 'newFile' || name == 'renameFile') {
      Future.microtask(() => focusElementById('modal-text-input'));
    }
  }

  void _closeModal() {
    if (_modal.value == null) return;
    _update(() {
      _modal.value = null;
      _fileTarget.value = null;
      _modalInput.value = '';
      _modalError.value = '';
    });
  }

  void _submitRenameProject() {
    final project = _project.value;
    if (project == null) return;
    final name = _modalInput.value.trim();
    if (name.isEmpty) {
      _update(() => _modalError.value = 'Give the project a name.');
      return;
    }
    final next = project.copyWith(name: name, updatedAt: DateTime.now().toUtc());
    _closeModal();
    _commit(next);
    _controller.showToast('Project renamed');
  }

  void _submitNewFile() {
    final project = _project.value;
    if (project == null) return;
    final raw = _modalInput.value.trim().normalizedPath;
    final validation = validateFilePath(raw);
    if (validation != null) {
      _update(() => _modalError.value = validation);
      return;
    }
    if (project.files.containsKey(raw)) {
      _update(() => _modalError.value = '$raw already exists in this project.');
      return;
    }
    if (raw.isBinaryPath) {
      _update(() => _modalError.value = 'Use Upload for images and other binary assets.');
      return;
    }
    if (project.files.length >= maxProjectFiles) {
      _update(() => _modalError.value = 'This project already has the maximum number of files.');
      return;
    }
    final base = pushUndo(project, label: 'New file $raw');
    final next = base.copyWith(
      files: {
        ...base.files,
        raw: ProjectFile(path: raw, content: ''),
      },
      updatedAt: DateTime.now().toUtc(),
    );
    _closeModal();
    _commit(next);
    _afterFileChange(newPath: raw);
    _controller.showToast('Created $raw');
  }

  void _submitRenameFile() {
    final project = _project.value;
    final oldPath = _fileTarget.value;
    if (project == null || oldPath == null) return;
    final existing = project.files[oldPath];
    if (existing == null) {
      _closeModal();
      return;
    }
    final raw = _modalInput.value.trim().normalizedPath;
    final validation = validateFilePath(raw);
    if (validation != null) {
      _update(() => _modalError.value = validation);
      return;
    }
    if (raw == oldPath) {
      _closeModal();
      return;
    }
    if (project.files.containsKey(raw)) {
      _update(() => _modalError.value = '$raw already exists in this project.');
      return;
    }
    final files = <String, ProjectFile>{};
    for (final entry in project.files.entries) {
      if (entry.key == oldPath) {
        files[raw] = existing.copyWith(path: raw);
      } else {
        files[entry.key] = entry.value;
      }
    }
    final comments = project.comments.map((c) => c.filePath == oldPath ? c.copyWith(filePath: raw) : c).toList();
    final next = pushUndo(project, label: 'Rename $oldPath').copyWith(
      files: files,
      mainFile: project.mainFile == oldPath ? raw : project.mainFile,
      comments: comments,
      updatedAt: DateTime.now().toUtc(),
    );
    final wasActive = _activeFile.value == oldPath;
    _closeModal();
    _commit(next);
    _afterFileChange(newPath: wasActive ? raw : null);
    _controller.showToast('Renamed file to $raw');
  }

  void _submitDeleteFile() {
    final project = _project.value;
    final target = _fileTarget.value;
    if (project == null || target == null) return;
    final existing = project.files[target];
    if (existing == null) {
      _closeModal();
      return;
    }
    if (project.files.length <= 1) {
      _update(() => _modalError.value = 'A project needs at least one file.');
      return;
    }
    if (existing.path.isTexFile) {
      final remainingTex = project.texFiles.where((f) => f.path != target).toList();
      if (remainingTex.isEmpty) {
        _update(() => _modalError.value = 'A project needs at least one .tex file.');
        return;
      }
    }
    final files = Map<String, ProjectFile>.from(project.files)..remove(target);
    final newMain = target == project.mainFile ? findMainFile(files) : project.mainFile;
    if (newMain == null) {
      _update(() => _modalError.value = 'A project needs at least one .tex file.');
      return;
    }
    final comments = project.comments.where((c) => c.filePath != target).toList();
    final next = pushUndo(project, label: 'Delete $target').copyWith(
      files: files,
      mainFile: newMain,
      comments: comments,
      updatedAt: DateTime.now().toUtc(),
    );
    _closeModal();
    _commit(next);
    if (_activeFile.value == target) {
      _afterFileChange(newPath: newMain);
    } else {
      _afterFileChange();
    }
    _controller.showToast('Deleted $target');
  }

  void _setMainFile(String path) {
    final project = _project.value;
    final file = project?.files[path];
    if (project == null || file == null || file.isBinary || !file.path.isTexFile) return;
    if (project.mainFile == path) return;
    _commit(
      pushUndo(
        project,
        label: 'Set main file ${file.path.baseName}',
      ).copyWith(mainFile: path, updatedAt: DateTime.now().toUtc()),
    );
    _controller.showToast('${file.path.baseName} is now the main file');
  }

  // ---------------------------------------------------------------------------
  // Snapshots
  // ---------------------------------------------------------------------------

  void _createSnapshot({String? label}) {
    final project = _project.value;
    if (project == null) return;
    final now = DateTime.now().toUtc();
    final version = ProjectVersion(
      id: newId('ver'),
      label: label ?? 'Snapshot ${project.versions.length + 1} · ${formatClock(now)}',
      createdAt: now,
      files: Map<String, ProjectFile>.from(project.files),
      mainFile: project.mainFile,
    );
    _commit(project.copyWith(versions: [...project.versions, version], updatedAt: now));
    _controller.showToast('Snapshot saved');
  }

  void _restoreVersion(ProjectVersion version) {
    final project = _project.value;
    if (project == null) return;
    final now = DateTime.now().toUtc();
    final safety = ProjectVersion(
      id: newId('ver'),
      label: 'Before restoring ${version.label}',
      createdAt: now,
      files: Map<String, ProjectFile>.from(project.files),
      mainFile: project.mainFile,
    );
    final next = pushUndo(project, label: 'Restore ${version.label}').copyWith(
      files: Map<String, ProjectFile>.from(version.files),
      mainFile: version.mainFile,
      versions: [...project.versions, safety],
      updatedAt: now,
    );
    final nextActive = _activeFile.value != null && next.files.containsKey(_activeFile.value)
        ? _activeFile.value
        : _initialFile(next);
    _commit(next, immediate: true);
    _update(() {
      _activeFile.value = nextActive;
      _completion.value = null;
      _symbolsOpen.value = false;
    });
    Future.microtask(() => _syncEditorDom(resetScroll: true));
    _controller.showToast('Restored ${version.label}');
  }

  void _deleteVersion(String id) {
    final project = _project.value;
    if (project == null) return;
    _commit(
      project.copyWith(versions: project.versions.where((v) => v.id != id).toList(), updatedAt: DateTime.now().toUtc()),
    );
    _controller.showToast('Snapshot deleted');
  }

  // ---------------------------------------------------------------------------
  // Sharing
  // ---------------------------------------------------------------------------

  String _baseUrl() => '${web.window.location.origin}${web.window.location.pathname}';

  void _openShareModal() {
    final project = _project.value;
    if (project == null) return;
    final code = encodeShareCode(project);
    _update(() {
      _shareLink.value = '${_baseUrl()}#/share/$code';
      _shareLinkLength.value = _shareLink.value.length;
    });
    _openModal('share');
  }

  Future<void> _copyShareLink() async {
    final ok = await copyToClipboard(_shareLink.value);
    if (!mounted) return;
    if (ok) {
      _controller.showToast('Snapshot link copied');
    } else {
      final input = asInputElement(web.document.getElementById('share-link-input'));
      if (input != null) {
        input.focus();
        input.select();
      }
      _controller.showToast('Clipboard is blocked — the link is selected, press Ctrl/⌘ + C.', kind: 'error');
    }
  }

  // ---------------------------------------------------------------------------
  // Comments
  // ---------------------------------------------------------------------------

  void _startCommentFromSelection() {
    final file = _activeFileObj;
    if (file == null || file.isBinary) {
      _controller.showToast('Open a LaTeX source file to add a review note.', kind: 'error');
      return;
    }
    final area = textAreaById('latex-editor-input');
    final source = area?.value ?? file.content;
    var start = area?.selectionStart ?? _cursor.clamp(0, source.length);
    var end = area?.selectionEnd ?? start;
    if (start > source.length) start = source.length;
    if (end > source.length) end = source.length;
    if (end < start) end = start;
    final line = cursorLine(source, start);
    String quote;
    if (end > start) {
      quote = source.substring(start, end).replaceAll(RegExp(r'\s+'), ' ').trim();
    } else {
      final lineStart = lineStartOffset(source, start);
      var lineEnd = source.indexOf('\n', start);
      if (lineEnd == -1) lineEnd = source.length;
      quote = source.substring(lineStart, lineEnd).trim();
    }
    if (quote.length > 140) quote = '${quote.substring(0, 137)}…';
    _update(() {
      _sidebarOpen.value = true;
      _sidebarTab.value = 3;
      _commentComposing.value = true;
      _commentBody.value = '';
      _commentQuote.value = quote;
      _commentLine.value = line;
      _commentTargetFile.value = file.path;
    });
    Future.microtask(() => focusElementById('comment-body-input'));
  }

  void _postComment() {
    final project = _project.value;
    if (project == null) return;
    final body = _commentBody.value.trim();
    if (body.isEmpty) {
      _controller.showToast('Write a comment first.', kind: 'error');
      Future.microtask(() => focusElementById('comment-body-input'));
      return;
    }
    final filePath = _commentTargetFile.value.isEmpty
        ? (_activeFile.value ?? project.mainFile)
        : _commentTargetFile.value;
    final comment = ProjectComment(
      id: newId('note'),
      author: _author,
      body: body,
      quote: _commentQuote.value,
      line: _commentLine.value,
      filePath: filePath,
      createdAt: DateTime.now().toUtc(),
    );
    _update(() {
      _commentComposing.value = false;
      _commentBody.value = '';
      _commentQuote.value = '';
    });
    _commit(project.copyWith(comments: [...project.comments, comment], updatedAt: DateTime.now().toUtc()));
    _controller.showToast('Comment added');
  }

  void _toggleCommentResolved(ProjectComment comment) {
    final project = _project.value;
    if (project == null) return;
    final comments = project.comments.map((c) => c.id == comment.id ? c.copyWith(resolved: !c.resolved) : c).toList();
    _commit(project.copyWith(comments: comments, updatedAt: DateTime.now().toUtc()));
  }

  void _deleteComment(String id) {
    final project = _project.value;
    if (project == null) return;
    final comments = project.comments.where((c) => c.id != id).toList();
    _commit(project.copyWith(comments: comments, updatedAt: DateTime.now().toUtc()));
    _controller.showToast('Comment deleted');
  }

  int _offsetForLine(String source, int line) {
    if (line <= 1) return 0;
    var current = 1;
    for (var i = 0; i < source.length; i++) {
      if (source.codeUnitAt(i) == 10) {
        current += 1;
        if (current == line) return i + 1;
      }
    }
    return source.length;
  }

  void _jumpToLocation(String path, int line) {
    final project = _project.value;
    final file = project?.files[path];
    if (project == null || file == null) {
      _controller.showToast('That file is no longer in the project.', kind: 'error');
      return;
    }
    if (!file.isBinary && file.path.isTexFile) {
      _update(() {
        _activeFile.value = path;
        _completion.value = null;
        _symbolsOpen.value = false;
        if (web.window.innerWidth < 860) _sidebarOpen.value = false;
      });
    }
    Future.microtask(() {
      _syncEditorDom();
      final area = textAreaById('latex-editor-input');
      if (area == null) return;
      final start = _offsetForLine(area.value, line).clamp(0, area.value.length);
      var end = area.value.indexOf('\n', start);
      if (end == -1) end = area.value.length;
      area.focus();
      area.setSelectionRange(start, end);
      area.scrollTop = math.max(0, (line - 1) * 22.3 - 80).toDouble();
      _cursor = start;
      area.dispatchEvent(web.Event('scroll'));
      _syncEditorScrollFrom(area);
    });
  }

  // ---------------------------------------------------------------------------
  // Outline
  // ---------------------------------------------------------------------------

  List<({int level, String title, int line})> _sectionsOf(ProjectFile file) {
    if (file.isBinary) return const [];
    final pattern = RegExp(r'\\(section|subsection|subsubsection)\*?\{([^}]*)\}');
    final result = <({int level, String title, int line})>[];
    for (final match in pattern.allMatches(file.content)) {
      final command = match.group(1)!;
      result.add((
        level: command == 'section' ? 0 : (command == 'subsection' ? 1 : 2),
        title: match.group(2)!.trim(),
        line: cursorLine(file.content, match.start),
      ));
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // Literature
  // ---------------------------------------------------------------------------

  Future<void> _searchLiterature() async {
    final query = _litQuery.value.trim();
    if (query.length < 2) {
      _update(() {
        _litError.value = 'Type at least two characters to search the literature.';
        _litResults.value = [];
      });
      return;
    }
    final seq = ++_litSeq;
    _update(() {
      _litLoading.value = true;
      _litError.value = '';
      _litNotice.value = '';
      _litSearched.value = true;
    });
    try {
      final result = await searchLiterature(query);
      if (!mounted || seq != _litSeq) return;
      _update(() {
        _litLoading.value = false;
        _litResults.value = result.papers;
        _litSource.value = result.source;
        _litNotice.value = result.notice;
      });
    } on LiteratureException catch (error) {
      if (!mounted || seq != _litSeq) return;
      _update(() {
        _litLoading.value = false;
        _litError.value = error.message;
        _litResults.value = [];
      });
    } catch (_) {
      if (!mounted || seq != _litSeq) return;
      _update(() {
        _litLoading.value = false;
        _litError.value = 'Literature search is unavailable right now. Check your connection and try again.';
        _litResults.value = [];
      });
    }
  }

  bool _paperInBib(Project project, Paper paper) {
    final title = paper.title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    final doi = paper.doi.toLowerCase().trim();
    for (final entry in projectBibEntries(project)) {
      if (doi.isNotEmpty && entry.doi.toLowerCase().trim() == doi) return true;
      final entryTitle = entry.displayTitle.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
      if (title.isNotEmpty && entryTitle == title) return true;
    }
    return false;
  }

  void _addPaper(Paper paper, {required bool cite}) {
    final project = _project.value;
    if (project == null) return;
    if (_paperInBib(project, paper)) {
      _controller.showToast('That paper is already in your bibliography.');
      return;
    }
    final entry = bibEntryForPaper(paper, taken: projectCitationKeys(project));
    var next = appendBibEntries(pushUndo(project, label: 'Add reference ${entry.key}'), [entry]);
    var citeInserted = false;
    final active = next.file(_activeFile.value);
    if (cite && active != null && !active.isBinary && active.path.isTexFile) {
      final area = textAreaById('latex-editor-input');
      final source = area?.value ?? active.content;
      final start = area?.selectionStart ?? source.length;
      final end = area?.selectionEnd ?? start;
      final edit = insertSnippetAt(source, start, end, '\\cite{${entry.key}}');
      if (area != null) {
        area.value = edit.source;
        area.selectionStart = edit.cursor;
        area.selectionEnd = edit.cursor;
      }
      _cursor = edit.cursor;
      next = next.copyWith(
        files: {
          ...next.files,
          active.path: active.copyWith(content: edit.source),
        },
      );
      citeInserted = true;
    }
    _commit(next);
    Future.microtask(() => _syncEditorDom());
    if (citeInserted) {
      _controller.showToast('Added ${entry.key} and inserted \\cite{${entry.key}}');
    } else if (cite) {
      _controller.showToast('Added ${entry.key} — open a .tex file and use Cite to insert it.');
    } else {
      _controller.showToast('Added ${entry.key} to ${preferredBibPath(next)}');
    }
  }

  // ---------------------------------------------------------------------------
  // AI assistant
  // ---------------------------------------------------------------------------

  void _newChat() {
    _update(() {
      _activeThreadId.value = null;
      _aiInput.value = '';
    });
    final input = asTextAreaElement(web.document.getElementById('ai-input'));
    input?.value = '';
    Future.microtask(_syncThreadSelect);
  }

  void _selectThread(String? id) {
    _update(() {
      _activeThreadId.value = id;
      _aiInput.value = '';
    });
    final input = asTextAreaElement(web.document.getElementById('ai-input'));
    input?.value = '';
    Future.microtask(_syncThreadSelect);
    _scrollChatSoon();
  }

  void _deleteActiveThread() {
    final project = _project.value;
    final id = _activeThreadId.value;
    if (project == null || id == null) return;
    final remaining = project.threads.where((t) => t.id != id).toList();
    final next = project.copyWith(threads: remaining, updatedAt: DateTime.now().toUtc());
    _update(() {
      _activeThreadId.value = remaining.isNotEmpty ? remaining.last.id : null;
    });
    _commit(next, immediate: true);
    _controller.showToast('Chat deleted');
    Future.microtask(_syncThreadSelect);
    _scrollChatSoon();
  }

  String _chatTitle(String prompt) {
    var text = prompt.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (text.startsWith('/')) text = text.substring(1);
    if (text.isEmpty) return 'New chat';
    text = text[0].toUpperCase() + text.substring(1);
    return text.length > 42 ? '${text.substring(0, 41)}…' : text;
  }

  int _chatScrollRequest = 0;

  /// Scrolls the AI transcript to the newest message. On refresh the panel can
  /// render a frame or two after this call, and thread switches replace the
  /// message list, so retry on animation frames until the list exists and its
  /// height settles (then keep the latest request only).
  void _scrollChatSoon() {
    final request = ++_chatScrollRequest;
    var attempts = 0;
    void step() {
      if (!mounted || request != _chatScrollRequest) return;
      attempts += 1;
      final element = asHtmlElement(web.document.getElementById('ai-chat-scroll'));
      if (element != null) {
        element.scrollTop = element.scrollHeight;
        if (attempts < 8) {
          web.window.requestAnimationFrame(((num _) => step()).toJS);
        }
      } else if (attempts < 20) {
        web.window.requestAnimationFrame(((num _) => step()).toJS);
      }
    }

    Future.microtask(step);
  }

  Future<void> _sendPrompt(String rawPrompt) async {
    final prompt = rawPrompt.trim();
    final project = _project.value;
    if (prompt.isEmpty || _aiBusy.value || project == null) return;
    final now = DateTime.now().toUtc();
    final threads = List<ChatThread>.from(project.threads);
    var index = threads.indexWhere((t) => t.id == _activeThreadId.value);
    ChatThread thread;
    if (index == -1) {
      thread = ChatThread(id: newId('chat'), title: _chatTitle(prompt), createdAt: now);
      threads.add(thread);
      index = threads.length - 1;
    } else {
      thread = threads[index];
    }
    final userMessage = ChatMessage(id: newId('msg'), role: 'user', text: prompt, createdAt: now);
    thread = thread.copyWith(messages: [...thread.messages, userMessage]);
    threads[index] = thread;
    final updated = project.copyWith(threads: threads, updatedAt: now);
    _update(() {
      _project.value = updated;
      _activeThreadId.value = thread.id;
      _aiBusy.value = true;
      _aiInput.value = '';
      _saving.value = 'saving';
    });
    final input = asTextAreaElement(web.document.getElementById('ai-input'));
    input?.value = '';
    _scheduleSave();
    _scheduleBroadcast();
    _scrollChatSoon();
    Future.microtask(_syncThreadSelect);
    await _completeAiTurn(prompt: prompt, project: updated, threadId: thread.id);
  }

  /// Re-runs the failed request in [failed] using the previous user prompt.
  /// The error bubble is removed from the thread before sending again, so the
  /// retried exchange does not duplicate the user's message.
  Future<void> _retryAiMessage(ChatMessage failed) async {
    if (_aiBusy.value) return;
    final project = _project.value;
    if (project == null) return;
    final threads = List<ChatThread>.from(project.threads);
    var threadIndex = threads.indexWhere((t) => t.messages.any((m) => m.id == failed.id));
    if (threadIndex == -1) return;
    final thread = threads[threadIndex];
    final failedIndex = thread.messages.indexWhere((m) => m.id == failed.id);
    var prompt = '';
    for (var i = failedIndex - 1; i >= 0; i--) {
      if (thread.messages[i].isUser) {
        prompt = thread.messages[i].text;
        break;
      }
    }
    if (prompt.trim().isEmpty) return;
    final remaining = [...thread.messages]..removeAt(failedIndex);
    threads[threadIndex] = thread.copyWith(messages: remaining);
    final now = DateTime.now().toUtc();
    final updated = project.copyWith(threads: threads, updatedAt: now);
    _update(() {
      _project.value = updated;
      _activeThreadId.value = thread.id;
      _aiBusy.value = true;
      _saving.value = 'saving';
    });
    _scheduleSave();
    _scheduleBroadcast();
    _scrollChatSoon();
    Future.microtask(_syncThreadSelect);
    await _completeAiTurn(prompt: prompt, project: updated, threadId: thread.id);
  }

  void _resetAiStreaming() {
    _aiStreamingRaw = '';
    _aiStreamingText.value = '';
    _aiStreamingModel.value = '';
    _aiStreamingFallbackFrom.value = '';
  }

  Future<void> _completeAiTurn({
    required String prompt,
    required Project project,
    required String threadId,
  }) async {
    _update(_resetAiStreaming);
    final thread = project.threads.firstWhere(
      (t) => t.id == threadId,
      orElse: () => ChatThread(id: threadId, title: _chatTitle(prompt), createdAt: DateTime.now().toUtc()),
    );
    final settings = _controller.settings.value;
    var usedModel = '';
    var fallbackFrom = '';
    final compileError = _compileResult.value != null && !_compileResult.value!.success
        ? _compileResult.value!.error
        : null;
    final compileLog = _compileResult.value != null && !_compileResult.value!.success
        ? _compileResult.value!.log
        : null;
    ChatMessage reply;
    if (settings.isAiConfigured) {
      try {
        final messages = buildAiMessages(
          thread,
          project: project,
          activeFile: _activeFile.value,
          compileError: compileError,
          compileLog: compileLog,
        );
        final result = await requestAiCompletionDetailed(
          settings: settings,
          messages: messages,
          sessionId: thread.id,
          proxyOrigin: web.window.location.origin,
          stream: true,
          onModel: (model, fallback) {
            usedModel = model;
            if (fallback) fallbackFrom = settings.aiModel;
            if (!mounted) return;
            _update(() {
              _aiStreamingModel.value = model;
              _aiStreamingFallbackFrom.value = fallback ? settings.aiModel : '';
            });
          },
          onDelta: (delta) {
            _aiStreamingRaw += delta;
            if (!mounted) return;
            _update(() => _aiStreamingText.value = streamingReplyText(_aiStreamingRaw));
            _scrollChatSoon();
          },
        );
        final content = result.content;
        if (result.model.isNotEmpty) usedModel = result.model;
        if (result.fallback) fallbackFrom = settings.aiModel;
        final liveProject = _project.value ?? project;
        var check = checkAiResponse(liveProject, parseAiResponse(content));
        if (!check.valid && liveProject.files.isNotEmpty) {
          // One self-repair pass: send the validation errors back to the model
          // so invalid search fragments or paths become exact, applicable edits.
          _aiStreamingRaw = '';
          if (mounted) {
            _update(() {
              _aiStreamingText.value = '';
              _aiStreamingModel.value = usedModel;
              _aiStreamingFallbackFrom.value = fallbackFrom;
            });
          }
          try {
            final liveNow = _project.value ?? liveProject;
            final repairBase = buildAiMessages(
              thread,
              project: liveNow,
              activeFile: _activeFile.value,
              compileError: compileError,
              compileLog: compileLog,
            );
            final repairMessages = <Map<String, String>>[
              ...repairBase,
              {'role': 'assistant', 'content': content},
              {'role': 'user', 'content': buildEditRepairPrompt(check.issues)},
            ];
            final repair = await requestAiCompletionDetailed(
              settings: settings,
              messages: repairMessages,
              sessionId: thread.id,
              proxyOrigin: web.window.location.origin,
              stream: true,
              onModel: (model, fallback) {
                usedModel = model;
                if (fallback) fallbackFrom = settings.aiModel;
                if (!mounted) return;
                _update(() {
                  _aiStreamingModel.value = model;
                  _aiStreamingFallbackFrom.value = fallback ? settings.aiModel : '';
                });
              },
              onDelta: (delta) {
                _aiStreamingRaw += delta;
                if (!mounted) return;
                _update(() => _aiStreamingText.value = streamingReplyText(_aiStreamingRaw));
                _scrollChatSoon();
              },
            );
            if (repair.model.isNotEmpty) usedModel = repair.model;
            if (repair.fallback) fallbackFrom = settings.aiModel;
            final repaired = checkAiResponse(liveNow, parseAiResponse(repair.content));
            if (repaired.issues.length < check.issues.length ||
                (repaired.issues.length == check.issues.length && repaired.issues.isEmpty) ||
                (repaired.issues.length == check.issues.length &&
                    repaired.response.proposals.length > check.response.proposals.length)) {
              check = repaired;
            }
          } catch (_) {
            // Keep the initial reply and its valid edits when the repair request fails.
          }
        }
        var replyText = check.response.reply;
        if (check.invalidProposals.isNotEmpty) {
          final skippedPaths = check.invalidProposals.map((proposal) => proposal.path).toSet().join(', ');
          final count = check.invalidProposals.length;
          replyText =
              '$replyText\n\n$count suggested ${count == 1 ? 'edit was' : 'edits were'} skipped because ${count == 1 ? 'it did' : 'they did'} not match the current workspace files ($skippedPaths).';
        } else if (check.issues.isNotEmpty) {
          replyText =
              '$replyText\n\nThe response could not be parsed as a valid edit proposal, so no edits were applied. Try Regenerate or rephrase the request.';
        }
        reply = ChatMessage(
          id: newId('msg'),
          role: 'assistant',
          text: replyText,
          createdAt: DateTime.now().toUtc(),
          proposals: check.response.proposals,
          isLocal: false,
          model: usedModel,
          fallbackFrom: fallbackFrom,
        );
      } on AiServiceException catch (error) {
        reply = ChatMessage(
          id: newId('msg'),
          role: 'assistant',
          text: error.message,
          createdAt: DateTime.now().toUtc(),
          isError: true,
        );
      } catch (_) {
        reply = ChatMessage(
          id: newId('msg'),
          role: 'assistant',
          text: 'Something went wrong while contacting the AI provider. Check Settings and try again.',
          createdAt: DateTime.now().toUtc(),
          isError: true,
        );
      }
    } else {
      await Future<void>.delayed(const Duration(milliseconds: 240));
      final local = localAssistantReply(
        project: project,
        activeFile: _activeFile.value ?? project.mainFile,
        prompt: prompt,
        compileError: compileError,
        compileLog: compileLog,
      );
      reply = ChatMessage(
        id: newId('msg'),
        role: 'assistant',
        text: local.text,
        createdAt: DateTime.now().toUtc(),
        proposals: local.proposals,
        isLocal: true,
      );
    }
    if (!mounted) return;
    final current = _project.value;
    if (current != null) {
      final currentThreads = List<ChatThread>.from(current.threads);
      final threadIndex = currentThreads.indexWhere((t) => t.id == threadId);
      if (threadIndex != -1) {
        final currentThread = currentThreads[threadIndex];
        currentThreads[threadIndex] = currentThread.copyWith(messages: [...currentThread.messages, reply]);
        var nextProject = current.copyWith(threads: currentThreads, updatedAt: DateTime.now().toUtc());
        final failures = <String>[];
        final appliedPaths = <String>[];
        final heldPaths = <String>[];
        var appliedCount = 0;
        if (_controller.settings.value.autoApplyAiEdits && reply.proposals.isNotEmpty) {
          final eligible = <String>{};
          for (final proposal in reply.proposals) {
            if (proposalMatchesPromptTarget(
              prompt,
              nextProject,
              activeFile: _activeFile.value,
              proposalPath: proposal.path,
            )) {
              eligible.add(proposal.id);
            } else if (!heldPaths.contains(proposal.path)) {
              heldPaths.add(proposal.path);
            }
          }
          if (eligible.isNotEmpty) {
            final targetPaths = <String>{};
            for (final proposal in reply.proposals) {
              if (eligible.contains(proposal.id)) targetPaths.add(proposal.path);
            }
            // Snapshot the pre-edit files so History → Restore undoes the AI change.
            final snapshot = withVersionSnapshot(nextProject, 'Before AI edit · ${targetPaths.join(', ')}');
            final snapshotId = snapshot.versions.last.id;
            nextProject = pushUndo(snapshot, label: 'AI live edit');
            for (final proposal in reply.proposals) {
              if (!eligible.contains(proposal.id)) continue;
              final result = applyProposal(nextProject, proposal.id);
              if (result.ok) {
                nextProject = result.project;
                appliedCount += 1;
                if (!appliedPaths.contains(proposal.path)) appliedPaths.add(proposal.path);
              } else {
                failures.add(result.error ?? 'Could not apply an edit.');
              }
            }
            if (appliedCount == 0 && nextProject.versions.isNotEmpty && nextProject.versions.last.id == snapshotId) {
              nextProject = nextProject.copyWith(
                versions: nextProject.versions.sublist(0, nextProject.versions.length - 1),
              );
            }
          }
        }
        _update(() {
          _project.value = nextProject;
          _aiBusy.value = false;
          _saving.value = 'saving';
          _resetAiStreaming();
        });
        _scheduleSave(immediate: appliedCount > 0);
        _scheduleBroadcast();
        _scrollChatSoon();
        if (fallbackFrom.isNotEmpty && reply.model.isNotEmpty) {
          if (settings.provider.id == 'opencode-go' && settings.aiModel != reply.model) {
            unawaited(_controller.updateSettings(settings.copyWith(aiModel: reply.model)));
          }
          _controller.showToast('$fallbackFrom was unavailable — switched to ${reply.model}');
        }
        if (appliedCount > 0) {
          Future.microtask(() => _syncEditorDom());
          _recompileAfterAiApply();
          final editedFiles = appliedPaths.join(', ');
          final heldNote = heldPaths.isEmpty
              ? ''
              : ' · ${heldPaths.length} for another file held for review (${heldPaths.join(', ')})';
          _controller.showToast(
            failures.isEmpty
                ? 'AI edited $editedFiles · $appliedCount ${appliedCount == 1 ? 'edit' : 'edits'} applied · snapshot saved to History · Undo is in chat$heldNote'
                : 'Applied $appliedCount AI ${appliedCount == 1 ? 'edit' : 'edits'} to $editedFiles; ${failures.length} need review$heldNote',
          );
        } else if (heldPaths.isNotEmpty) {
          _controller.showToast(
            'Held ${heldPaths.length} AI ${heldPaths.length == 1 ? 'edit' : 'edits'} for review — ${heldPaths.join(', ')} ${heldPaths.length == 1 ? 'is' : 'are'} not the active file (${_activeFile.value ?? nextProject.mainFile})',
          );
        } else if (failures.isNotEmpty) {
          _controller.showToast(failures.first, kind: 'error');
        }
        return;
      }
    }
    _update(() {
      _aiBusy.value = false;
      _resetAiStreaming();
    });
  }

  void _handleAiKeyDown(web.KeyboardEvent event) {
    if (event.key == 'Enter' && !event.shiftKey) {
      event.preventDefault();
      unawaited(_sendPrompt(_aiInput.value));
    }
  }

  void _restoreFromHistory(HistoryResult result, {required bool undoing}) {
    if (!result.ok) {
      _controller.showToast(result.error ?? 'History action failed.', kind: 'error');
      return;
    }
    final next = result.project;
    final active = _activeFile.value;
    final nextActive = active != null && next.files.containsKey(active) ? active : _initialFile(next);
    _update(() {
      _project.value = next;
      _activeFile.value = nextActive;
      _completion.value = null;
      _symbolsOpen.value = false;
      _saving.value = 'saving';
    });
    _scheduleSave(immediate: true);
    _scheduleBroadcast();
    Future.microtask(() => _syncEditorDom());
    _controller.showToast('${undoing ? 'Undid' : 'Redid'}: ${result.label ?? 'edit'}');
  }

  void _undoEdit() {
    final project = _project.value;
    if (project == null) return;
    _restoreFromHistory(undoProject(project), undoing: true);
  }

  void _redoEdit() {
    final project = _project.value;
    if (project == null) return;
    _restoreFromHistory(redoProject(project), undoing: false);
  }

  EditProposal? _proposalById(Project project, String proposalId) {
    for (final thread in project.threads) {
      for (final message in thread.messages) {
        for (final proposal in message.proposals) {
          if (proposal.id == proposalId) return proposal;
        }
      }
    }
    return null;
  }

  void _applyProposal(String proposalId) {
    final project = _project.value;
    if (project == null) return;
    final proposal = _proposalById(project, proposalId);
    final label = 'Before AI edit · ${proposal == null || proposal.path.isEmpty ? 'applied' : proposal.path}';
    // Snapshot the pre-edit files so History → Restore undoes this AI change.
    final before = withVersionSnapshot(project, label);
    final result = applyProposal(pushUndo(before, label: 'AI edit'), proposalId);
    if (!result.ok) {
      _controller.showToast(result.error!, kind: 'error');
      return;
    }
    _commit(result.project, immediate: true);
    Future.microtask(() => _syncEditorDom());
    _recompileAfterAiApply();
    _controller.showToast('Edit applied · pre-edit snapshot saved to History');
  }

  Future<void> _copyAssistantText(String text) async {
    final ok = await copyToClipboard(text);
    if (!mounted) return;
    _controller.showToast(ok ? 'Reply copied' : 'Clipboard is blocked by the browser.', kind: ok ? 'info' : 'error');
  }

  /// After AI edits change files, re-run the last compile automatically if the
  /// author had already compiled. This turns a successful AI compile fix into
  /// a fresh PDF without another manual click.
  void _recompileAfterAiApply() {
    if (!mounted || _compileResult.value == null || _compiling.value) return;
    Future.microtask(() {
      if (!mounted || _compiling.value || _compileResult.value == null) return;
      unawaited(_compile());
    });
  }

  void _undoProposal(String proposalId) {
    final project = _project.value;
    if (project == null) return;
    final result = undoProposal(project, proposalId);
    if (!result.ok) {
      _controller.showToast(result.error!, kind: 'error');
      return;
    }
    _commit(result.project, immediate: true);
    Future.microtask(() => _syncEditorDom());
    _controller.showToast('Edit undone');
  }

  void _dismissProposal(String proposalId) {
    final project = _project.value;
    if (project == null) return;
    final result = dismissProposal(project, proposalId);
    if (!result.ok) {
      _controller.showToast(result.error!, kind: 'error');
      return;
    }
    _commit(result.project, immediate: true);
    _controller.showToast('Suggestion dismissed');
  }

  void _fixWithAi() {
    final compile = _compileResult.value;
    if (compile == null || compile.success) return;
    if (_aiBusy.value) {
      _controller.showToast('Wait for the current assistant response to finish.');
      return;
    }
    _update(() => _aiOpen.value = true);
    final prompt = compile.error.trim().isEmpty
        ? 'Fix my compile error.'
        : 'Fix my compile error.\n${compile.error.trim()}';
    unawaited(_sendPrompt(prompt));
  }

  // ---------------------------------------------------------------------------
  // Compilation
  // ---------------------------------------------------------------------------

  void _installKeyHandler() {
    _docKeyHandler = ((web.KeyboardEvent event) {
      final mod = event.metaKey || event.ctrlKey;
      if (!mod || event.altKey) return;
      final key = event.key.toLowerCase();
      final active = web.document.activeElement;
      final tag = active?.tagName ?? '';
      final typing =
          tag == 'TEXTAREA' || tag == 'INPUT' || tag == 'SELECT' || (asHtmlElement(active)?.isContentEditable ?? false);
      if (key == 'z' && !typing) {
        if (_modal.value != null || _controller.settingsOpen.value) return;
        event.preventDefault();
        if (event.shiftKey) {
          _redoEdit();
        } else {
          _undoEdit();
        }
      } else if (key == 'y' && !typing) {
        if (_modal.value != null || _controller.settingsOpen.value) return;
        event.preventDefault();
        _redoEdit();
      } else if (key == 's' && !event.shiftKey) {
        if (_modal.value != null || _controller.settingsOpen.value) return;
        event.preventDefault();
        _createSnapshot();
      } else if (key == 'enter') {
        if (_modal.value != null || _controller.settingsOpen.value) return;
        event.preventDefault();
        unawaited(_compile());
      }
    }).toJS;
    web.document.addEventListener('keydown', _docKeyHandler!);
  }

  Future<void> _compile() async {
    final project = _project.value;
    if (project == null || _compiling.value) return;
    final started = DateTime.now();
    _update(() {
      _compiling.value = true;
      _compileResultDetail.value = 'Starting the TeX engine…';
      _completion.value = null;
      _symbolsOpen.value = false;
    });
    final outcome = await compileProject(
      project,
      engine: _controller.settings.value.compileEngine,
      onProgress: (stage, detail) {
        if (!mounted) return;
        _update(() => _compileResultDetail.value = detail);
      },
    );
    if (!mounted) return;
    final elapsed = DateTime.now().difference(started);
    final previousUrl = _compileResult.value?.pdfUrl;
    _update(() {
      _compiling.value = false;
      _compileResult.value = outcome;
      if (outcome.success && _layout.value == 'editor') {
        _layout.value = web.window.innerWidth < 860 ? 'preview' : 'split';
      }
    });
    if (outcome.success) {
      if (previousUrl != null && previousUrl != outcome.pdfUrl) {
        Future<void>.delayed(const Duration(seconds: 2), () {
          try {
            web.URL.revokeObjectURL(previousUrl);
          } catch (_) {
            // The URL may already be released.
          }
        });
      }
      _controller.showToast('PDF ready in ${_formatDuration(elapsed)}');
    } else {
      _controller.showToast('Compilation failed — check the log.', kind: 'error');
    }
  }

  String _formatDuration(Duration duration) {
    final seconds = duration.inMilliseconds / 1000;
    return '${seconds.toStringAsFixed(seconds < 10 ? 1 : 0)}s';
  }

  void _downloadPdf() {
    final compile = _compileResult.value;
    if (compile == null || !compile.success || compile.pdfUrl == null) return;
    downloadUrl(compile.pdfUrl!, '${slugify(_p.name)}.pdf');
  }

  // ---------------------------------------------------------------------------
  // Build: page shell
  // ---------------------------------------------------------------------------

  @override
  Component build(BuildContext context) {
    final project = _project.value;
    if (project == null) return _missingProject();
    return div(classes: 'editor-page', [
      _topbar(project),
      div(classes: ['editor-workspace', if (!_sidebarOpen.value) 'no-sidebar', if (!_aiOpen.value) 'no-ai'].join(' '), [
        if (_sidebarOpen.value) _sidebar(project),
        _mainPane(project),
        if (_aiOpen.value) _aiPanel(project),
      ]),
      if (_modal.value != null) _modalContent(project),
    ]);
  }

  Component _missingProject() {
    return div(
      classes: 'notfound-page',
      attributes: {'data-testid': 'project-not-found'},
      [
        div(classes: 'notfound-card', [
          const Icon('file', size: 30),
          h1([Component.text('Project not found')]),
          p([
            Component.text('It may have been deleted from this browser, or this link belongs to a different device.'),
          ]),
          div(classes: 'modal-actions', [
            button(
              classes: 'btn btn-outline',
              attributes: {'type': 'button'},
              onClick: _controller.openLanding,
              [const Icon('arrowLeft', size: 15), Component.text('Back to home')],
            ),
            button(
              classes: 'btn btn-primary',
              attributes: {'type': 'button', 'data-testid': 'project-not-found-workspace'},
              onClick: _controller.openProjects,
              [Component.text('Open workspace'), const Icon('arrowRight', size: 15)],
            ),
          ]),
        ]),
      ],
    );
  }

  Component _topbar(Project project) {
    final settings = _controller.settings.value;
    return header(classes: 'editor-topbar', [
      div(classes: 'editor-topbar-left', [
        button(
          classes: 'icon-btn',
          attributes: {
            'type': 'button',
            'aria-label': _sidebarOpen.value ? 'Hide sidebar' : 'Show sidebar',
            'title': 'Toggle sidebar',
            'data-testid': 'toggle-sidebar',
          },
          onClick: () => _update(() => _sidebarOpen.value = !_sidebarOpen.value),
          [const Icon('panelLeft', size: 17)],
        ),
        Brand(onClick: _controller.openProjects),
        span(classes: 'topbar-divider hide-sm', []),
        button(
          classes: 'project-title-btn',
          attributes: {'type': 'button', 'title': 'Rename project', 'data-testid': 'project-title-button'},
          onClick: () => _openModal('renameProject', initial: project.name),
          [
            span(classes: 'project-title-text', [Component.text(project.name)]),
            const Icon('edit', size: 13),
          ],
        ),
        span(
          classes: 'save-status save-${_saving.value == 'error' ? 'error' : _saving.value}',
          attributes: {'data-testid': 'save-status', 'aria-live': 'polite'},
          [
            Icon(_saving.value == 'error' ? 'alert' : 'circleCheck', size: 13),
            Component.text(_saving.value == 'saving' ? 'Saving…' : (_saving.value == 'error' ? 'Not saved' : 'Saved')),
          ],
        ),
      ]),
      div(classes: 'editor-topbar-right', [
        _presenceWidget(),
        const VersionBadge(),
        button(
          classes: 'btn btn-ghost btn-sm btn-icon-md',
          attributes: {
            'type': 'button',
            'data-testid': 'open-history',
            'title': 'Version history (Ctrl/⌘ + S)',
            'aria-label': 'Version history',
          },
          onClick: () => _openModal('history'),
          [const Icon('history', size: 15), Component.text('History')],
        ),
        button(
          classes: 'btn btn-ghost btn-sm btn-icon-md',
          attributes: {
            'type': 'button',
            'data-testid': 'open-share',
            'title': 'Share project',
            'aria-label': 'Share project',
          },
          onClick: _openShareModal,
          [const Icon('share', size: 15), Component.text('Share')],
        ),
        button(
          classes: 'icon-btn',
          attributes: {
            'type': 'button',
            'aria-label': 'Open settings',
            'title': 'Settings',
            'data-testid': 'open-settings',
          },
          onClick: _controller.openSettings,
          [const Icon('settings', size: 17)],
        ),
        button(
          classes: 'icon-btn',
          attributes: {
            'type': 'button',
            'aria-label': settings.isDark ? 'Switch to light theme' : 'Switch to dark theme',
            'data-testid': 'theme-toggle',
          },
          onClick: () => _controller.updateSettings(settings.copyWith(theme: settings.isDark ? 'light' : 'dark')),
          [Icon(settings.isDark ? 'sun' : 'moon', size: 17)],
        ),
        button(
          classes: 'btn btn-sm btn-ai-toggle ${_aiOpen.value ? 'btn-soft-violet' : 'btn-ghost'}',
          attributes: {
            'type': 'button',
            'data-testid': 'toggle-ai',
            'aria-pressed': '${_aiOpen.value}',
            'aria-label': 'Toggle AI assistant',
            'title': 'Toggle AI assistant',
          },
          onClick: () {
            final opening = !_aiOpen.value;
            _update(() => _aiOpen.value = opening);
            if (opening) _scrollChatSoon();
          },
          [const Icon('sparkles', size: 15), Component.text('AI')],
        ),
        button(
          classes: 'btn btn-primary btn-compile',
          attributes: {'type': 'button', 'data-testid': 'compile-button', if (_compiling.value) 'disabled': 'disabled'},
          onClick: () {
            if (!_compiling.value) unawaited(_compile());
          },
          [
            if (_compiling.value)
              span(classes: 'spinner spinner-sm', attributes: {'aria-hidden': 'true'}, [])
            else
              const Icon('play', size: 14),
            Component.text(_compiling.value ? 'Compiling…' : 'Compile'),
          ],
        ),
      ]),
    ]);
  }

  Component _presenceWidget() {
    final peers = _peers.value.entries.toList();
    final total = peers.length + 1;
    return div(
      classes: 'presence',
      attributes: {
        'data-testid': 'presence',
        'data-peers': '${peers.length}',
        'aria-label': '$total collaborator${total == 1 ? '' : 's'} live in this browser',
      },
      [
        div(classes: 'avatar-stack', [
          div(
            classes: 'avatar avatar-self',
            attributes: {'title': '$_author (you)'},
            [Component.text(initialsFor(_author))],
          ),
          for (final peer in peers.take(3))
            div(
              classes: 'avatar avatar-peer',
              attributes: {'title': peer.value},
              [Component.text(initialsFor(peer.value))],
            ),
          if (peers.length > 3) div(classes: 'avatar avatar-more', [Component.text('+${peers.length - 3}')]),
        ]),
        span(classes: 'presence-label hide-sm', [
          const Component.element(tag: 'span', classes: 'live-dot'),
          Component.text('$total live'),
        ]),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Build: sidebar
  // ---------------------------------------------------------------------------

  Component _sidebar(Project project) {
    final tabs = <({String icon, String label, String testId, int badge})>[
      (icon: 'folder', label: 'Files', testId: 'sidebar-tab-files', badge: 0),
      (icon: 'layers', label: 'Outline', testId: 'sidebar-tab-outline', badge: 0),
      (icon: 'book', label: 'Sources', testId: 'sidebar-tab-sources', badge: 0),
      (icon: 'message', label: 'Notes', testId: 'sidebar-tab-comments', badge: project.openComments),
      (icon: 'shield', label: 'ATS', testId: 'sidebar-tab-ats', badge: 0),
    ];
    return aside(
      classes: 'sidebar',
      attributes: {'data-testid': 'sidebar'},
      [
        div(classes: 'sidebar-top', [
          span(classes: 'sidebar-heading', [Component.text('Project')]),
          button(
            classes: 'icon-btn icon-btn-sm',
            attributes: {'type': 'button', 'aria-label': 'Collapse sidebar', 'data-testid': 'collapse-sidebar'},
            onClick: () => _update(() => _sidebarOpen.value = false),
            [const Icon('panelLeft', size: 15)],
          ),
        ]),
        div(
          classes: 'sidebar-tabs',
          attributes: {'role': 'tablist', 'aria-label': 'Project panels'},
          [
            for (var i = 0; i < tabs.length; i++)
              button(
                classes: 'sidebar-tab ${_sidebarTab.value == i ? 'active' : ''}',
                attributes: {
                  'type': 'button',
                  'role': 'tab',
                  'aria-selected': '${_sidebarTab.value == i}',
                  'data-testid': tabs[i].testId,
                },
                onClick: () => _update(() => _sidebarTab.value = i),
                [
                  Icon(tabs[i].icon, size: 16),
                  span(classes: 'sidebar-tab-label', [Component.text(tabs[i].label)]),
                  if (tabs[i].badge > 0) span(classes: 'tab-badge', [Component.text('${tabs[i].badge}')]),
                ],
              ),
          ],
        ),
        div(classes: 'sidebar-content', [
          if (_sidebarTab.value == 0) _filesPanel(project),
          if (_sidebarTab.value == 1) _outlinePanel(project),
          if (_sidebarTab.value == 2) _sourcesPanel(project),
          if (_sidebarTab.value == 3) _commentsPanel(project),
          if (_sidebarTab.value == 4) _atsPanel(project),
        ]),
      ],
    );
  }

  Component _filesPanel(Project project) {
    final files = project.sortedFiles;
    String? lastDir;
    final rows = <Component>[];
    for (final file in files) {
      final dir = file.path.dirName;
      if (dir.isNotEmpty && dir != lastDir) {
        rows.add(
          div(classes: 'file-folder', [
            const Icon('folder', size: 14),
            Component.text(dir),
          ]),
        );
      }
      lastDir = dir;
      final isActive = file.path == _activeFile.value;
      rows.add(
        div(
          classes: 'file-row ${isActive ? 'active' : ''}',
          attributes: {'data-testid': 'file-row', 'data-file-path': file.path},
          [
            button(
              classes: 'file-row-main',
              attributes: {
                'type': 'button',
                'title': file.path,
                'aria-current': isActive ? 'true' : 'false',
                'data-testid': 'file-open',
              },
              onClick: () => _selectFile(file.path),
              [
                Icon(file.isBinary ? 'image' : (file.path.isBibFile ? 'book' : 'file'), size: 15),
                span(classes: 'file-name', [Component.text(file.path.baseName)]),
                if (file.path == project.mainFile) span(classes: 'mini-badge', [Component.text('MAIN')]),
              ],
            ),
            div(classes: 'file-actions', [
              if (file.path.isTexFile && !file.isBinary && file.path != project.mainFile)
                button(
                  classes: 'file-action',
                  attributes: {
                    'type': 'button',
                    'aria-label': 'Set ${file.path} as main file',
                    'title': 'Set as main file',
                    'data-testid': 'file-set-main',
                  },
                  onClick: () => _setMainFile(file.path),
                  [const Icon('star', size: 13)],
                ),
              button(
                classes: 'file-action',
                attributes: {
                  'type': 'button',
                  'aria-label': 'Rename ${file.path}',
                  'title': 'Rename',
                  'data-testid': 'file-rename',
                },
                onClick: () => _openModal('renameFile', filePath: file.path, initial: file.path),
                [const Icon('edit', size: 13)],
              ),
              button(
                classes: 'file-action file-action-danger',
                attributes: {
                  'type': 'button',
                  'aria-label': 'Delete ${file.path}',
                  'title': 'Delete',
                  'data-testid': 'file-delete',
                },
                onClick: () => _openModal('deleteFile', filePath: file.path, initial: file.path),
                [const Icon('trash', size: 13)],
              ),
            ]),
          ],
        ),
      );
    }
    return div(classes: 'files-panel', [
      div(classes: 'panel-head', [
        div([
          span(classes: 'panel-title', [Component.text('Files')]),
          span(classes: 'panel-count', [Component.text('${files.length}')]),
        ]),
        div(classes: 'panel-actions', [
          button(
            classes: 'icon-btn icon-btn-sm',
            attributes: {
              'type': 'button',
              'aria-label': 'New file',
              'title': 'New file',
              'data-testid': 'new-file-button',
            },
            onClick: () => _openModal('newFile'),
            [const Icon('plus', size: 16)],
          ),
          button(
            classes: 'icon-btn icon-btn-sm',
            attributes: {
              'type': 'button',
              'aria-label': 'Upload file or image',
              'title': 'Upload file or image',
              'data-testid': 'upload-file-button',
            },
            onClick: () => inputElementById('file-upload')?.click(),
            [const Icon('upload', size: 15)],
          ),
        ]),
      ]),
      input(
        type: InputType.file,
        id: 'file-upload',
        classes: 'file-input-hidden',
        attributes: {'multiple': 'multiple', 'aria-label': 'Upload project files', 'data-testid': 'file-upload-input'},
        events: {
          'change': (event) {
            unawaited(_handleUpload(event));
          },
        },
      ),
      div(classes: 'file-list', attributes: {'data-testid': 'file-list'}, rows),
      div(classes: 'files-footer', [
        const Icon('star', size: 12),
        Component.text('Main file: ${project.mainFile}'),
      ]),
    ]);
  }

  Component _outlinePanel(Project project) {
    final active = _activeFileObj;
    final outlineFile = active != null && !active.isBinary && active.path.isTexFile
        ? active
        : project.file(project.mainFile);
    final sections = outlineFile == null ? const <({int level, String title, int line})>[] : _sectionsOf(outlineFile);
    final words = countProjectWords(project);
    final bib = projectBibEntries(project);
    return div(classes: 'outline-panel', [
      div(classes: 'panel-head', [
        div([
          span(classes: 'panel-title', [Component.text('Outline')]),
          span(classes: 'panel-count', [Component.text('${sections.length}')]),
        ]),
      ]),
      if (outlineFile != null) p(classes: 'panel-caption', [Component.text(outlineFile.path)]),
      if (sections.isEmpty)
        div(classes: 'panel-empty', [
          const Icon('layers', size: 22),
          Component.text('No headings yet. Add \\section{...} and they will appear here.'),
        ])
      else
        div(classes: 'outline-list', [
          for (final section in sections)
            button(
              classes: 'outline-item level-${section.level}',
              attributes: {'type': 'button', 'data-testid': 'outline-item', 'data-line': '${section.line}'},
              onClick: () => _jumpToLocation(outlineFile?.path ?? project.mainFile, section.line),
              [
                Icon(section.level == 0 ? 'book' : 'chevronRight', size: section.level == 0 ? 14 : 12),
                span(classes: 'outline-title', [
                  Component.text(section.title.isEmpty ? 'Untitled section' : section.title),
                ]),
                span(classes: 'outline-line', [Component.text('${section.line}')]),
              ],
            ),
        ]),
      div(classes: 'stat-grid', [
        _statTile('Words', '$words'),
        _statTile('Read time', readingTime(words)),
        _statTile('Files', '${project.files.length}'),
        _statTile('Sources', '${bib.length}'),
      ]),
    ]);
  }

  Component _statTile(String label, String value) {
    return div(classes: 'stat-tile', [
      span(classes: 'stat-tile-value', [Component.text(value)]),
      span(classes: 'stat-tile-label', [Component.text(label)]),
    ]);
  }

  Component _sourcesPanel(Project project) {
    final entries = projectBibEntries(project);
    return div(classes: 'sources-panel', [
      div(classes: 'panel-head', [
        div([
          span(classes: 'panel-title', [Component.text('Sources')]),
          span(classes: 'panel-count', [Component.text('${entries.length}')]),
        ]),
      ]),
      p(classes: 'panel-caption', [
        Component.text('Search OpenAlex (Crossref fallback) and turn a paper into BibTeX.'),
      ]),
      div(classes: 'lit-search', [
        const Icon('search', size: 15),
        input<String>(
          classes: 'lit-search-input',
          type: InputType.text,
          id: 'lit-search-input',
          attributes: {
            'placeholder': 'e.g. attention is all you need',
            'aria-label': 'Search literature',
            'data-testid': 'lit-search-input',
            'autocomplete': 'off',
            'spellcheck': 'false',
          },
          onInput: (value) => _litQuery.value = value,
          events: {
            'keydown': (event) {
              if ((event as web.KeyboardEvent).key == 'Enter') {
                event.preventDefault();
                unawaited(_searchLiterature());
              }
            },
          },
        ),
        button(
          classes: 'btn btn-primary btn-sm',
          attributes: {
            'type': 'button',
            'data-testid': 'lit-search-button',
            if (_litLoading.value) 'disabled': 'disabled',
          },
          onClick: () {
            if (!_litLoading.value) unawaited(_searchLiterature());
          },
          [Component.text(_litLoading.value ? 'Searching…' : 'Search')],
        ),
      ]),
      if (_litError.value.isNotEmpty)
        div(
          classes: 'inline-error',
          attributes: {'role': 'alert', 'data-testid': 'lit-error'},
          [
            const Icon('alert', size: 15),
            Component.text(_litError.value),
          ],
        ),
      if (_litLoading.value)
        div(classes: 'panel-loading', [
          span(classes: 'spinner spinner-sm', []),
          Component.text('Searching OpenAlex and Crossref…'),
        ]),
      if (_litNotice.value.isNotEmpty && !_litLoading.value)
        p(classes: 'lit-notice', [Component.text(_litNotice.value)]),
      if (_litResults.value.isNotEmpty && !_litLoading.value) ...[
        div(classes: 'lit-source', [
          Component.text('${_litResults.value.length} results from ${_litSource.value}'),
        ]),
        div(classes: 'lit-results', [
          for (final paper in _litResults.value) _litResultCard(project, paper),
        ]),
      ] else if (_litSearched.value && !_litLoading.value && _litError.value.isEmpty && _litResults.value.isEmpty)
        div(classes: 'panel-empty', [
          const Icon('search', size: 22),
          Component.text('No papers matched that search. Try fewer or broader keywords.'),
        ]),
      div(classes: 'bib-section', [
        div(classes: 'bib-head', [
          const Icon('book', size: 14),
          Component.text('Bibliography'),
          span(classes: 'panel-count', [Component.text('${entries.length}')]),
        ]),
        if (entries.isEmpty)
          div(classes: 'panel-empty', [
            const Icon('book', size: 22),
            Component.text('No entries yet. Search above to add one, or edit your .bib file directly.'),
          ])
        else
          for (final entry in entries) _bibCard(entry),
      ]),
    ]);
  }

  Component _litResultCard(Project project, Paper paper) {
    final exists = _paperInBib(project, paper);
    return div(
      classes: 'lit-card',
      attributes: {'data-testid': 'lit-result'},
      [
        div(classes: 'lit-title', [Component.text(paper.title)]),
        div(classes: 'lit-authors', [Component.text(paper.authorLine)]),
        div(classes: 'lit-meta', [
          if (paper.year != null) span([Component.text('${paper.year}')]),
          if (paper.venue.isNotEmpty) span(classes: 'lit-venue', [Component.text(paper.venue)]),
          span(classes: 'lit-cites', [Component.text('${paper.citedBy} citations')]),
        ]),
        div(classes: 'lit-actions', [
          if (paper.link != null)
            button(
              classes: 'link-btn',
              attributes: {'type': 'button', 'data-testid': 'lit-view', 'title': paper.link!},
              onClick: () => openExternal(paper.link!),
              [Component.text('View paper'), const Icon('external', size: 12)],
            ),
          div(classes: 'topbar-spacer', []),
          if (exists)
            span(
              classes: 'badge badge-green',
              attributes: {'data-testid': 'lit-added-badge'},
              [
                const Icon('check', size: 12),
                Component.text('In bibliography'),
              ],
            )
          else ...[
            button(
              classes: 'btn btn-ghost btn-xs',
              attributes: {'type': 'button', 'data-testid': 'lit-add'},
              onClick: () => _addPaper(paper, cite: false),
              [Component.text('Add')],
            ),
            button(
              classes: 'btn btn-ink btn-xs',
              attributes: {'type': 'button', 'data-testid': 'lit-add-cite'},
              onClick: () => _addPaper(paper, cite: true),
              [const Icon('plus', size: 12), Component.text('Add & cite')],
            ),
          ],
        ]),
      ],
    );
  }

  Component _bibCard(BibEntry entry) {
    return div(
      classes: 'bib-card',
      attributes: {'data-testid': 'bib-entry', 'data-bib-key': entry.key},
      [
        div(classes: 'bib-card-top', [
          span(classes: 'bib-key', [Component.text(entry.key)]),
          button(
            classes: 'btn btn-ghost btn-xs',
            attributes: {
              'type': 'button',
              'data-testid': 'bib-cite-button',
              'title': 'Insert \\cite{${entry.key}} at the cursor',
            },
            onClick: () => _insertTemplateText('\\cite{${entry.key}}'),
            [const Icon('quote', size: 12), Component.text('Cite')],
          ),
        ]),
        if (entry.displayTitle.isNotEmpty) div(classes: 'bib-title', [Component.text(entry.displayTitle)]),
        div(classes: 'bib-meta', [
          Component.text('${entry.displayAuthors}${entry.year.isEmpty ? '' : ' · ${entry.year}'}'),
        ]),
      ],
    );
  }

  Component _commentsPanel(Project project) {
    final comments = List<ProjectComment>.from(project.comments);
    comments.sort((left, right) {
      if (left.resolved != right.resolved) return left.resolved ? 1 : -1;
      return right.createdAt.compareTo(left.createdAt);
    });
    final open = project.openComments;
    return div(classes: 'comments-panel', [
      div(classes: 'panel-head', [
        div([
          span(classes: 'panel-title', [Component.text('Review notes')]),
          span(classes: 'panel-count', [Component.text('$open open')]),
        ]),
        button(
          classes: 'btn btn-outline btn-xs',
          attributes: {'type': 'button', 'data-testid': 'new-comment-button'},
          onClick: _startCommentFromSelection,
          [const Icon('plus', size: 13), Component.text('New comment')],
        ),
      ]),
      p(classes: 'panel-caption', [
        Component.text('Select text in the editor, then add a note. Notes sync across open tabs with the project.'),
      ]),
      if (_commentComposing.value)
        div(
          classes: 'comment-composer',
          attributes: {'data-testid': 'comment-composer'},
          [
            if (_commentQuote.value.isNotEmpty)
              div(classes: 'comment-quote', [
                span(classes: 'comment-quote-line', [
                  Component.text('${_commentTargetFile.value.baseName}:${_commentLine.value}'),
                ]),
                Component.text(_commentQuote.value),
              ]),
            textarea(
              classes: 'input comment-textarea',
              id: 'comment-body-input',
              rows: 3,
              placeholder: 'Write a comment for your co-authors…',
              attributes: {'aria-label': 'Comment text', 'data-testid': 'comment-body-input'},
              onInput: (value) => _commentBody.value = value,
              [],
            ),
            div(classes: 'comment-composer-actions', [
              button(
                classes: 'btn btn-ghost btn-xs',
                attributes: {'type': 'button', 'data-testid': 'comment-cancel'},
                onClick: () => _update(() {
                  _commentComposing.value = false;
                  _commentBody.value = '';
                  _commentQuote.value = '';
                }),
                [Component.text('Cancel')],
              ),
              button(
                classes: 'btn btn-primary btn-xs',
                attributes: {'type': 'button', 'data-testid': 'comment-post'},
                onClick: _postComment,
                [const Icon('send', size: 12), Component.text('Post comment')],
              ),
            ]),
          ],
        ),
      if (comments.isEmpty && !_commentComposing.value)
        div(classes: 'panel-empty', [
          const Icon('message', size: 22),
          Component.text('No review notes yet. Leave feedback on a sentence or an equation.'),
        ])
      else
        for (final comment in comments) _commentCard(comment),
    ]);
  }

  Component _commentCard(ProjectComment comment) {
    return div(
      classes: 'comment-card ${comment.resolved ? 'resolved' : ''}',
      attributes: {'data-testid': 'comment-card', 'data-comment-id': comment.id},
      [
        div(classes: 'comment-head', [
          div(classes: 'avatar avatar-small', [Component.text(initialsFor(comment.author))]),
          div(classes: 'comment-who', [
            span(classes: 'comment-author', [Component.text(comment.author)]),
            span(classes: 'comment-time', [
              Component.text('${timeAgo(comment.createdAt)} · ${comment.filePath.baseName}:${comment.line}'),
            ]),
          ]),
          if (comment.resolved) span(classes: 'badge badge-green', [Component.text('Resolved')]),
        ]),
        if (comment.quote.isNotEmpty)
          div(classes: 'comment-quote', [
            span(classes: 'comment-quote-line', [Component.text('${comment.filePath.baseName}:${comment.line}')]),
            Component.text(comment.quote),
          ]),
        p(classes: 'comment-body', [Component.text(comment.body)]),
        div(classes: 'comment-actions', [
          button(
            classes: 'btn btn-ghost btn-xs',
            attributes: {'type': 'button', 'data-testid': 'comment-jump'},
            onClick: () => _jumpToLocation(comment.filePath, comment.line),
            [const Icon('arrowRight', size: 12), Component.text('Jump to line')],
          ),
          div(classes: 'topbar-spacer', []),
          button(
            classes: 'btn btn-ghost btn-xs',
            attributes: {'type': 'button', 'data-testid': 'comment-resolve'},
            onClick: () => _toggleCommentResolved(comment),
            [
              Icon(comment.resolved ? 'undo' : 'check', size: 12),
              Component.text(comment.resolved ? 'Reopen' : 'Resolve'),
            ],
          ),
          button(
            classes: 'file-action file-action-danger',
            attributes: {'type': 'button', 'aria-label': 'Delete comment', 'data-testid': 'comment-delete'},
            onClick: () => _deleteComment(comment.id),
            [const Icon('trash', size: 13)],
          ),
        ]),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Build: ATS score panel
  // ---------------------------------------------------------------------------

  Component _atsPanel(Project project) {
    final active = _activeFileObj;
    final target = (active != null && !active.isBinary && active.path.isTexFile)
        ? active
        : project.file(project.mainFile);
    if (target == null || target.isBinary) {
      return div(classes: 'sidebar-empty', [
        const Icon('shield', size: 22),
        p([Component.text('Open a .tex file to run the ATS score check.')]),
      ]);
    }
    final report = evaluateResumeAts(target.content);
    final pct = report.percentage;
    final tone = pct >= 90
        ? 'good'
        : pct >= 70
        ? 'warn'
        : 'fail';
    return div(
      classes: 'ats-panel',
      attributes: {'data-testid': 'ats-panel'},
      [
        div(classes: 'ats-hero ats-$tone', [
          div(classes: 'ats-score-row', [
            div(classes: 'ats-score-wrap', [
              span(
                classes: 'ats-score-num',
                attributes: {'data-testid': 'ats-score'},
                [Component.text('$pct')],
              ),
              span(classes: 'ats-score-max', [Component.text('/100')]),
            ]),
            span(
              classes: 'ats-grade ats-grade-$tone',
              attributes: {'data-testid': 'ats-grade'},
              [Component.text(report.grade)],
            ),
          ]),
          div(classes: 'ats-bar', [
            span(
              classes: 'ats-bar-fill ats-bar-$tone',
              styles: Styles(raw: {'width': '$pct%'}),
              const [],
            ),
          ]),
          p(classes: 'ats-summary', [Component.text(report.summary)]),
          p(classes: 'ats-meta', [
            Component.text(
              '${target.path} · ${report.wordCount} words · ${report.bulletCount} bullets · ${report.metricCount} metrics',
            ),
          ]),
        ]),
        div(classes: 'ats-counts', [
          span(classes: 'ats-pill ats-pill-good', [Component.text('${report.passedCount} passed')]),
          if (report.warningCount > 0)
            span(classes: 'ats-pill ats-pill-warn', [Component.text('${report.warningCount} warn')]),
          if (report.failedCount > 0)
            span(classes: 'ats-pill ats-pill-fail', [Component.text('${report.failedCount} fix')]),
        ]),
        div(classes: 'ats-list', [
          for (final item in report.items)
            div(
              classes: 'ats-item ats-item-${item.severity.name}',
              attributes: {'data-testid': 'ats-item-${item.id}', 'data-status': item.severity.name},
              [
                div(classes: 'ats-item-head', [
                  Icon(
                    item.severity == AtsSeverity.pass
                        ? 'circleCheck'
                        : item.severity == AtsSeverity.warn
                        ? 'alert'
                        : 'info',
                    size: 14,
                    classes: 'ats-item-icon',
                  ),
                  span(classes: 'ats-item-label', [Component.text(item.label)]),
                  span(classes: 'ats-item-pts', [Component.text('${item.points}/${item.maxPoints}')]),
                ]),
                p(classes: 'ats-item-detail', [Component.text(item.detail)]),
              ],
            ),
        ]),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Build: main document pane
  // ---------------------------------------------------------------------------

  Component _mainPane(Project project) {
    final file = _activeFileObj;
    final path = file?.path ?? project.mainFile;
    final isBinary = file?.isBinary ?? false;
    return mainEl([
      div(classes: 'doc-toolbar', [
        div(classes: 'doc-file-info', [
          Icon(isBinary ? 'image' : (path.isBibFile ? 'book' : 'file'), size: 15),
          span(classes: 'doc-file-name', attributes: {'data-testid': 'active-file-name'}, [Component.text(path)]),
          if (path == project.mainFile) span(classes: 'mini-badge', [Component.text('MAIN')]),
          if (isBinary) span(classes: 'mini-badge', [Component.text('BINARY')]),
        ]),
        if (!isBinary)
          div(
            classes: 'layout-switch',
            attributes: {'role': 'group', 'aria-label': 'Editor layout'},
            [
              _layoutButton('editor', 'Editor', 'panelLeft'),
              _layoutButton('split', 'Split', 'columns'),
              _layoutButton('preview', 'PDF', 'file'),
            ],
          ),
      ]),
      if (file == null)
        div(classes: 'binary-pane', [
          const Icon('file', size: 32),
          h3([Component.text('Select a file from the sidebar')]),
          p([Component.text('Choose a .tex file to edit, or upload an image to include in your paper.')]),
        ])
      else if (isBinary)
        _binaryPane(file)
      else
        div(classes: 'doc-body layout-${_layout.value}', [
          if (_layout.value != 'preview') _editorPane(file),
          if (_layout.value != 'editor') _previewPane(),
        ]),
    ], classes: 'editor-main');
  }

  Component _layoutButton(String value, String label, String icon) {
    final active = _layout.value == value;
    return button(
      classes: 'layout-btn ${active ? 'active' : ''}',
      attributes: {'type': 'button', 'aria-pressed': '$active', 'data-testid': 'layout-$value', 'title': '$label view'},
      onClick: () => _update(() => _layout.value = value),
      [
        Icon(icon, size: 14),
        span(classes: 'hide-sm', [Component.text(label)]),
      ],
    );
  }

  Component _binaryPane(ProjectFile file) {
    final bytes = base64Decode(file.content);
    final isImage = const {'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'}.contains(file.path.extension);
    return div(
      classes: 'binary-pane',
      attributes: {'data-testid': 'binary-pane'},
      [
        if (isImage)
          div(classes: 'binary-preview', [
            img(
              src: 'data:image/${file.path.extension == 'jpg' ? 'jpeg' : file.path.extension};base64,${file.content}',
              alt: 'Preview of ${file.path}',
            ),
          ])
        else
          div(classes: 'binary-icon', [const Icon('image', size: 32)]),
        h3([Component.text(file.path.baseName)]),
        p(classes: 'binary-path', [Component.text('${file.path} · ${formatBytes(bytes.length)}')]),
        p(classes: 'binary-note', [
          Component.text(
            'Binary assets are included automatically when the project compiles. Reference this file from LaTeX with \\includegraphics{${file.path}} or your package command of choice.',
          ),
        ]),
      ],
    );
  }

  Component _editorToolbar(ProjectFile file) {
    final words = countLatexWords(file.content);
    return div(classes: 'editor-toolbar', [
      div(classes: 'toolbar-group', [
        _toolButton(
          '',
          'Undo (Ctrl/⌘+Z)',
          'editor-undo',
          _undoEdit,
          iconName: 'undo',
          enabled: _project.value?.canUndo ?? false,
        ),
        _toolButton(
          '',
          'Redo (Ctrl/Shift/⌘+Z)',
          'editor-redo',
          _redoEdit,
          iconName: 'redo',
          enabled: _project.value?.canRedo ?? false,
        ),
        span(classes: 'toolbar-divider', []),
        _toolButton('B', 'Bold', 'toolbar-bold', () => _insertSnippet(snippetById['textbf']!.template)),
        _toolButton('I', 'Italic', 'toolbar-italic', () => _insertSnippet(snippetById['emph']!.template)),
        _toolButton('§', 'Section heading', 'toolbar-section', () => _insertSnippet(snippetById['section']!.template)),
        _toolButton(
          '∑',
          'Insert symbol or snippet',
          'symbols-button',
          () => _update(() => _symbolsOpen.value = !_symbolsOpen.value),
        ),
        _toolButton('@', 'Insert citation', 'toolbar-cite', () => _openModal('citations')),
        button(
          classes: 'tool-btn tool-btn-wide',
          attributes: {'type': 'button', 'title': 'Comment on selection', 'data-testid': 'toolbar-comment'},
          onClick: _startCommentFromSelection,
          [
            const Icon('message', size: 14),
            span([Component.text('Comment')]),
          ],
        ),
      ]),
      div(classes: 'topbar-spacer', []),
      span(
        classes: 'word-count',
        attributes: {'data-testid': 'word-count'},
        [Component.text('$words ${words == 1 ? 'word' : 'words'}')],
      ),
    ]);
  }

  Component _toolButton(
    String label,
    String title,
    String testId,
    VoidCallback onClick, {
    String? iconName,
    bool enabled = true,
  }) {
    return button(
      classes: 'tool-btn',
      attributes: {
        'type': 'button',
        'title': title,
        'aria-label': title,
        'data-testid': testId,
        if (!enabled) 'disabled': 'disabled',
      },
      onClick: enabled ? onClick : null,
      [if (iconName != null) Icon(iconName, size: 14) else Component.text(label)],
    );
  }

  Component _editorPane(ProjectFile file) {
    final tokens = highlightLatex(file.content);
    final lineCount = countLines(file.content);
    return section(
      classes: 'editor-pane',
      attributes: {'aria-label': 'LaTeX source editor'},
      [
        _editorToolbar(file),
        div(classes: 'code-editor', [
          div(
            classes: 'code-lines',
            id: 'latex-editor-lines',
            attributes: {'aria-hidden': 'true'},
            [
              for (var i = 1; i <= lineCount; i++) div(classes: 'line-no', [Component.text('$i')]),
            ],
          ),
          div(classes: 'code-area', [
            pre(
              classes: 'code-highlight',
              id: 'latex-editor-highlight',
              attributes: {'aria-hidden': 'true'},
              [
                for (final token in tokens) span(classes: highlightClassFor(token.type), [Component.text(token.text)]),
                if (file.content.endsWith('\n')) Component.text('\n'),
              ],
            ),
            textarea(
              classes: 'code-input',
              id: 'latex-editor-input',
              attributes: {
                'aria-label': 'LaTeX source editor',
                'data-testid': 'latex-editor-input',
                'spellcheck': 'false',
                'autocomplete': 'off',
                'autocorrect': 'off',
                'autocapitalize': 'off',
                'wrap': 'off',
              },
              onInput: _onEditorInput,
              events: {
                'keydown': (event) => _handleEditorKeyDown(event as web.KeyboardEvent),
                'keyup': (event) => _onEditorCursorActivity(event),
                'click': (event) => _onEditorCursorActivity(event),
                'scroll': (event) => _onEditorScroll(event),
              },
              [],
            ),
          ]),
          if (_symbolsOpen.value) _symbolsPopover(),
          if (_completion.value != null) _completionMenu(),
        ]),
      ],
    );
  }

  Component _completionMenu() {
    final context = _completion.value!;
    final kindLabel = switch (context.kind) {
      CompletionKind.command => 'LaTeX commands',
      CompletionKind.citation => 'Citations',
      CompletionKind.reference => 'Labels',
    };
    final index = _completionIndex.value.clamp(0, context.items.length - 1);
    return div(
      classes: 'autocomplete-menu',
      attributes: {'data-testid': 'autocomplete-menu', 'role': 'listbox', 'aria-label': kindLabel},
      [
        div(classes: 'completion-head', [
          span([Component.text(kindLabel)]),
          span(classes: 'completion-hint', [Component.text('↑↓ navigate · ↵ insert · esc close')]),
        ]),
        for (var i = 0; i < context.items.length; i++)
          button(
            classes: 'completion-item ${i == index ? 'active' : ''}',
            attributes: {
              'type': 'button',
              'role': 'option',
              'aria-selected': '${i == index}',
              'data-testid': 'autocomplete-item',
              'data-index': '$i',
              'data-label': context.items[i].label,
            },
            onClick: () => _applyCompletionItem(context.items[i]),
            [
              span(classes: 'completion-label', [Component.text(context.items[i].label)]),
              span(classes: 'completion-detail', [Component.text(context.items[i].detail)]),
              if (i == index) const Icon('arrowRight', size: 13),
            ],
          ),
      ],
    );
  }

  Component _symbolsPopover() {
    return div(
      classes: 'symbol-popover',
      attributes: {'data-testid': 'symbols-popover'},
      [
        div(classes: 'symbol-head', [
          span(classes: 'panel-title', [Component.text('Insert snippet')]),
          button(
            classes: 'icon-btn icon-btn-sm',
            attributes: {'type': 'button', 'aria-label': 'Close snippet palette', 'data-testid': 'symbols-close'},
            onClick: () => _update(() => _symbolsOpen.value = false),
            [const Icon('close', size: 14)],
          ),
        ]),
        for (final group in snippetGroups)
          div(classes: 'snippet-group', [
            div(classes: 'snippet-group-title', [Component.text(group.title)]),
            div(classes: 'snippet-grid', [
              for (final item in group.items)
                button(
                  classes: 'snippet-chip',
                  attributes: {'type': 'button', 'title': item.detail, 'data-testid': 'snippet-${item.id}'},
                  onClick: () => _insertSnippet(item.template),
                  [Component.text(item.label)],
                ),
            ]),
          ]),
      ],
    );
  }

  Component _previewPane() {
    final compile = _compileResult.value;
    final diagnosis = compile != null && !compile.success
        ? diagnoseCompileFailure(error: compile.error, log: compile.log)
        : null;
    final status = _compiling.value
        ? 'Compiling'
        : (compile == null ? 'Not compiled' : (compile.success ? 'Ready' : 'Error'));
    final statusClass = _compiling.value
        ? 'compiling'
        : (compile == null ? 'idle' : (compile.success ? 'ready' : 'error'));
    return section(
      classes: 'preview-pane',
      attributes: {'aria-label': 'Compiled PDF preview'},
      [
        div(classes: 'preview-header', [
          div(classes: 'preview-title', [
            const Icon('file', size: 15),
            span([Component.text('PDF preview')]),
            span(
              classes: 'preview-status status-$statusClass',
              attributes: {'data-testid': 'preview-status'},
              [Component.text(status)],
            ),
          ]),
          div(classes: 'preview-actions', [
            if (compile != null && compile.success) ...[
              span(classes: 'preview-size', [Component.text(formatBytes(compile.bytes))]),
              button(
                classes: 'btn btn-ghost btn-xs',
                attributes: {'type': 'button', 'data-testid': 'open-pdf', 'title': 'Open the PDF in a new tab'},
                onClick: () => openExternal(compile.pdfUrl!),
                [const Icon('external', size: 13), Component.text('Open')],
              ),
              button(
                classes: 'btn btn-ink btn-xs',
                attributes: {'type': 'button', 'data-testid': 'download-pdf'},
                onClick: _downloadPdf,
                [const Icon('download', size: 13), Component.text('Download PDF')],
              ),
            ],
          ]),
        ]),
        if (!_compiling.value && compile != null && compile.success && compile.warning.isNotEmpty)
          div(
            classes: 'compile-warning',
            attributes: {'role': 'status', 'data-testid': 'compile-warning'},
            [
              const Icon('info', size: 15),
              span([Component.text(compile.warning)]),
            ],
          ),
        div(classes: 'preview-body', [
          if (_compiling.value)
            div(
              classes: 'preview-state preview-compiling',
              attributes: {'data-testid': 'compile-progress'},
              [
                div(classes: 'paper-skeleton', [
                  div(classes: 'skeleton-title', []),
                  div(classes: 'skeleton-line w-90', []),
                  div(classes: 'skeleton-line w-75', []),
                  div(classes: 'skeleton-line w-85', []),
                  div(classes: 'skeleton-eq', []),
                  div(classes: 'skeleton-line w-80', []),
                  div(classes: 'skeleton-line w-60', []),
                ]),
                div(classes: 'compile-progress-card', [
                  span(classes: 'spinner', []),
                  h3([Component.text('Compiling your paper…')]),
                  p(
                    attributes: {'data-testid': 'compile-detail'},
                    [
                      Component.text(
                        _compileResultDetail.value.isEmpty ? 'Starting the TeX engine…' : _compileResultDetail.value,
                      ),
                    ],
                  ),
                  span(classes: 'compile-hint', [
                    Component.text(
                      'TeX Live runs locally in your browser. The first build downloads the engine; later builds are much faster.',
                    ),
                  ]),
                ]),
              ],
            )
          else if (compile == null)
            div(classes: 'preview-state preview-empty', [
              div(classes: 'empty-orb', [const RefractMark(size: 42)]),
              h3([Component.text('Compile to see your PDF')]),
              p(classes: 'preview-empty-copy', [
                Component.text(
                  'Refract compiles real LaTeX in a Web Worker — no server, no build queue. Your PDF and log never leave this browser.',
                ),
              ]),
              button(
                classes: 'btn btn-primary',
                attributes: {'type': 'button', 'data-testid': 'compile-empty-button'},
                onClick: () {
                  if (!_compiling.value) unawaited(_compile());
                },
                [const Icon('play', size: 14), Component.text('Compile document')],
              ),
              span(classes: 'kbd-hint', [Component.text('or press Ctrl/⌘ + Enter')]),
            ])
          else if (!compile.success)
            div(
              classes: 'preview-state preview-error',
              attributes: {'data-testid': 'compile-error'},
              [
                div(classes: 'error-card', [
                  div(classes: 'error-head', [
                    span(classes: 'error-icon', [const Icon('alert', size: 18)]),
                    div([
                      h3([Component.text('Compilation failed')]),
                      span(classes: 'error-sub', [Component.text('The TeX engine stopped before producing a PDF.')]),
                    ]),
                  ]),
                  p(
                    classes: 'error-message',
                    attributes: {'data-testid': 'compile-error-message'},
                    [Component.text(compile.error.trim().isEmpty ? 'Unknown LaTeX error.' : compile.error.trim())],
                  ),
                  div(classes: 'error-actions', [
                    button(
                      classes: 'btn btn-primary',
                      attributes: {'type': 'button', 'data-testid': 'fix-with-ai'},
                      onClick: _fixWithAi,
                      [const Icon('sparkles', size: 15), Component.text('Fix with AI')],
                    ),
                    button(
                      classes: 'btn btn-outline',
                      attributes: {'type': 'button', 'data-testid': 'retry-compile'},
                      onClick: () {
                        if (!_compiling.value) unawaited(_compile());
                      },
                      [const Icon('refresh', size: 14), Component.text('Retry')],
                    ),
                  ]),
                  if (diagnosis != null)
                    div(
                      classes: 'compile-diagnosis',
                      attributes: {'data-testid': 'compile-guidance'},
                      [
                        div(classes: 'diagnosis-title', [
                          const Icon('info', size: 14),
                          Component.text('How to fix it'),
                        ]),
                        p(
                          classes: 'diagnosis-summary',
                          attributes: {'data-testid': 'compile-guidance-summary'},
                          [Component.text(diagnosis.summary)],
                        ),
                        ul(classes: 'diagnosis-steps', [
                          for (final step in diagnosis.steps) li([Component.text(step)]),
                        ]),
                      ],
                    ),
                ]),
                div(classes: 'log-card', [
                  div(classes: 'log-head', [
                    const Icon('terminal', size: 14),
                    Component.text('Compile log'),
                    div(classes: 'topbar-spacer', []),
                    span(classes: 'log-meta', [
                      Component.text(
                        compile.log.isEmpty ? 'No log output' : 'tail of ${compile.log.length} characters',
                      ),
                    ]),
                  ]),
                  pre(
                    classes: 'compile-log',
                    attributes: {'data-testid': 'compile-log', 'tabindex': '0'},
                    [
                      Component.text(_logTail(compile.log)),
                    ],
                  ),
                ]),
              ],
            )
          else
            iframe(
              id: 'pdf-preview',
              classes: 'pdf-frame',
              src: '${compile.pdfUrl}#zoom=100&view=FitH&navpanes=0',
              attributes: {'title': 'Compiled PDF preview', 'data-testid': 'pdf-preview'},
              const [],
            ),
        ]),
      ],
    );
  }

  String _logTail(String log) {
    final trimmed = log.trim();
    if (trimmed.isEmpty) return 'The compiler did not return a log.';
    return trimmed.length > 6000 ? trimmed.substring(trimmed.length - 6000) : trimmed;
  }

  // ---------------------------------------------------------------------------
  // Build: AI panel
  // ---------------------------------------------------------------------------

  Component _aiPanel(Project project) {
    final settings = _controller.settings.value;
    final configured = settings.isAiConfigured;
    final threads = project.threads.reversed.toList();
    final activeThread = project.thread(_activeThreadId.value);
    final messages = activeThread?.messages ?? const <ChatMessage>[];
    String? lastAssistantId;
    for (final message in messages) {
      if (!message.isUser) lastAssistantId = message.id;
    }
    final words = countProjectWords(project);
    return aside(
      classes: 'ai-panel',
      attributes: {'data-testid': 'ai-panel'},
      [
        div(classes: 'ai-head', [
          div(classes: 'ai-title', [
            span(classes: 'ai-spark', [const Icon('sparkles', size: 16)]),
            div([
              strong([Component.text('AI assistant')]),
              span(
                classes: 'ai-mode',
                attributes: {'data-testid': 'ai-mode'},
                [Component.text(configured ? settings.aiModel : 'Offline tools')],
              ),
            ]),
          ]),
          div(classes: 'topbar-spacer', []),
          button(
            classes: 'icon-btn icon-btn-sm',
            attributes: {
              'type': 'button',
              'aria-label': 'Start a new chat',
              'title': 'New chat',
              'data-testid': 'ai-new-chat',
            },
            onClick: _newChat,
            [const Icon('plus', size: 16)],
          ),
          button(
            classes: 'icon-btn icon-btn-sm',
            attributes: {
              'type': 'button',
              'aria-label': 'Close assistant',
              'title': 'Close assistant',
              'data-testid': 'ai-close',
            },
            onClick: () => _update(() => _aiOpen.value = false),
            [const Icon('close', size: 16)],
          ),
        ]),
        if (threads.isNotEmpty)
          div(classes: 'ai-thread-bar', [
            const Icon('message', size: 14),
            select(
              classes: 'ai-thread-select',
              id: 'ai-thread-select',
              attributes: {'aria-label': 'Chat thread', 'data-testid': 'ai-thread-select'},
              onChange: (values) {
                if (values.isEmpty) return;
                final value = values.first;
                _selectThread(value.isEmpty ? null : value);
              },
              [
                option(value: '', selected: _activeThreadId.value == null, [Component.text('New chat')]),
                for (final thread in threads)
                  option(value: thread.id, selected: thread.id == _activeThreadId.value, [
                    Component.text(thread.title),
                  ]),
              ],
            ),
            button(
              classes: 'icon-btn icon-btn-sm',
              attributes: {
                'type': 'button',
                'aria-label': 'Delete this chat',
                'title': 'Delete this chat',
                'data-testid': 'ai-delete-chat',
                if (activeThread == null) 'disabled': 'disabled',
              },
              onClick: _deleteActiveThread,
              [const Icon('trash', size: 14)],
            ),
          ]),
        div(classes: 'ai-chat-scroll', id: 'ai-chat-scroll', [
          if (messages.isEmpty && !_aiBusy.value)
            _aiOnboarding()
          else ...[
            for (final message in messages)
              _messageBubble(message, settings, canRegenerate: message.id == lastAssistantId),
            if (_aiBusy.value && _aiStreamingText.value.isEmpty)
              div(
                classes: 'msg-row assistant',
                attributes: {'data-testid': 'ai-thinking'},
                [
                  div(classes: 'msg-avatar', [const Icon('sparkles', size: 14)]),
                  div(classes: 'msg-bubble assistant thinking', [
                    span(classes: 'typing-dots', [
                      span(classes: 'typing-dot', []),
                      span(classes: 'typing-dot', []),
                      span(classes: 'typing-dot', []),
                    ]),
                    Component.text('Reading the whole project…'),
                  ]),
                ],
              )
            else if (_aiBusy.value)
              _aiStreamingBubble(settings),
          ],
        ]),
        div(classes: 'ai-composer', [
          div(classes: 'ai-context-row', [
            div(
              classes: 'ai-context',
              attributes: {'data-testid': 'ai-context'},
              [
                const Icon('layers', size: 13),
                Component.text('Full project in context · ${project.files.length} files · $words words'),
              ],
            ),
            label(
              classes: 'ai-auto-toggle',
              attributes: {
                'title':
                    'When on, AI edits are written straight into your live files as the response arrives. Every edit still has Undo in chat.',
              },
              [
                input<bool>(
                  type: InputType.checkbox,
                  id: 'ai-auto-apply',
                  classes: 'ai-auto-checkbox',
                  checked: settings.autoApplyAiEdits,
                  attributes: {'data-testid': 'ai-auto-apply', 'aria-label': 'Auto-apply AI edits to live files'},
                  onChange: (checked) => _controller.updateSettings(settings.copyWith(autoApplyAiEdits: checked)),
                ),
                span([Component.text('Auto-apply')]),
              ],
            ),
          ]),
          div(classes: 'ai-input-box', [
            textarea(
              classes: 'ai-input',
              id: 'ai-input',
              rows: 2,
              placeholder: 'Ask about your paper, or paste an error…',
              attributes: {'aria-label': 'Message the AI assistant', 'data-testid': 'ai-input'},
              onInput: (value) => _update(() => _aiInput.value = value),
              events: {
                'keydown': (event) => _handleAiKeyDown(event as web.KeyboardEvent),
              },
              [],
            ),
            div(classes: 'ai-input-actions', [
              span(classes: 'ai-input-hint', [Component.text('Enter to send · Shift+Enter for a new line')]),
              div(classes: 'topbar-spacer', []),
              button(
                classes: 'btn btn-primary btn-sm ai-send',
                attributes: {
                  'type': 'button',
                  'aria-label': 'Send message',
                  'data-testid': 'ai-send',
                  if (_aiInput.value.trim().isEmpty || _aiBusy.value) 'disabled': 'disabled',
                },
                onClick: () {
                  unawaited(_sendPrompt(_aiInput.value));
                },
                [const Icon('send', size: 14), Component.text('Send')],
              ),
            ]),
          ]),
          if (!configured)
            button(
              classes: 'ai-connect',
              attributes: {'type': 'button', 'data-testid': 'ai-connect'},
              onClick: _controller.openSettings,
              [
                const Icon('settings', size: 13),
                Component.text('Connect OpenCode Go, ChatGPT, or Claude for free-form drafting'),
              ],
            )
          else
            div(classes: 'ai-connect-note', [
              const Icon('lock', size: 12),
              Component.text('Using ${settings.provider.label} · ${settings.aiModel} · key stays on this device'),
            ]),
          div(
            classes: 'ai-vault-note',
            attributes: {'data-testid': 'chat-encryption-note'},
            [
              const Icon('shield', size: 11),
              Component.text('AI chats encrypted on this device (AES-256-GCM)'),
            ],
          ),
        ]),
      ],
    );
  }

  Component _aiOnboarding() {
    final suggestions = <({String title, String desc, String prompt})>[
      (title: 'Proofread my paper', desc: 'Tighten wording and catch repeated words', prompt: '/proofread'),
      (
        title: 'Fix my compile errors',
        desc: 'Diagnose the latest build and propose a patch',
        prompt: 'Fix my compile errors',
      ),
      (title: 'Outline the document', desc: 'List every section with line numbers', prompt: 'Outline the document'),
      (title: 'Paper stats', desc: 'Words, reading time, sources, and notes', prompt: 'Show stats for this paper'),
    ];
    return div(classes: 'ai-onboarding', [
      div(classes: 'ai-orb', [const RefractMark(size: 34)]),
      h3([Component.text('Your co-author, with the whole paper in view.')]),
      p([
        Component.text(
          'Ask for a proofread, a compile fix, or a structural check. Every suggested change waits for your approval.',
        ),
      ]),
      div(classes: 'ai-suggestions', [
        for (var i = 0; i < suggestions.length; i++)
          button(
            classes: 'ai-suggestion',
            attributes: {'type': 'button', 'data-testid': 'ai-suggestion-$i'},
            onClick: () => unawaited(_sendPrompt(suggestions[i].prompt)),
            [
              div(classes: 'ai-suggestion-title', [
                Component.text(suggestions[i].title),
                const Icon('arrowRight', size: 13),
              ]),
              span(classes: 'ai-suggestion-desc', [Component.text(suggestions[i].desc)]),
            ],
          ),
      ]),
    ]);
  }

  Component _aiStreamingBubble(AppSettings settings) {
    final label = _aiStreamingModel.value.isNotEmpty ? _aiStreamingModel.value : settings.aiModel;
    final fallbackFrom = _aiStreamingFallbackFrom.value;
    final fallback = fallbackFrom.isNotEmpty && fallbackFrom != label;
    return div(
      classes: 'msg-row assistant',
      attributes: {'data-testid': 'ai-streaming'},
      [
        div(classes: 'msg-avatar', [const Icon('sparkles', size: 14)]),
        div(classes: 'msg-stack', [
          div(classes: 'msg-meta', [
            Component.text(label),
            if (fallback)
              span(
                classes: 'mini-badge',
                attributes: {'title': '$fallbackFrom was unavailable; $label is answering'},
                [Component.text('FALLBACK')],
              ),
          ]),
          div(classes: 'msg-bubble assistant streaming', [
            Component.text(_aiStreamingText.value),
            span(classes: 'stream-caret', attributes: {'aria-hidden': 'true'}, []),
          ]),
        ]),
      ],
    );
  }

  Component _messageBubble(ChatMessage message, AppSettings settings, {bool canRegenerate = false}) {
    if (message.isUser) {
      return div(
        classes: 'msg-row user',
        attributes: {'data-testid': 'chat-message-user'},
        [
          div(classes: 'msg-bubble user', [Component.text(message.text)]),
        ],
      );
    }
    final label = message.isLocal ? 'Offline assistant' : (message.model.isNotEmpty ? message.model : settings.aiModel);
    final fallback = message.fallbackFrom.isNotEmpty && message.fallbackFrom != message.model;
    return div(
      classes: 'msg-row assistant',
      attributes: {'data-testid': 'chat-message-assistant'},
      [
        div(classes: 'msg-avatar ${message.isError ? 'error' : ''}', [
          Icon(message.isLocal ? 'shield' : 'sparkles', size: 14),
        ]),
        div(classes: 'msg-stack', [
          div(classes: 'msg-meta', [
            Component.text(label),
            if (message.isLocal) span(classes: 'mini-badge', [Component.text('NO KEY NEEDED')]),
            if (fallback)
              span(
                classes: 'mini-badge',
                attributes: {
                  'data-testid': 'chat-model-fallback',
                  'title': '${message.fallbackFrom} was unavailable; ${message.model} answered instead',
                },
                [Component.text('FALLBACK')],
              ),
          ]),
          div(classes: 'msg-bubble assistant ${message.isError ? 'error' : ''}', [
            if (message.isError) const Icon('alert', size: 15),
            Component.text(message.text),
          ]),
          if (message.isError)
            div(classes: 'msg-retry', [
              button(
                classes: 'btn btn-outline btn-xs',
                attributes: {
                  'type': 'button',
                  'title': 'Try this prompt again',
                  'aria-label': 'Retry AI request',
                  'data-testid': 'ai-retry',
                  if (_aiBusy.value) 'disabled': 'disabled',
                },
                onClick: _aiBusy.value ? null : () => unawaited(_retryAiMessage(message)),
                [const Icon('refresh', size: 12), Component.text('Retry')],
              ),
              button(
                classes: 'btn btn-ghost btn-xs',
                attributes: {
                  'type': 'button',
                  'title': 'Open AI provider settings',
                  'aria-label': 'Open AI provider settings',
                  'data-testid': 'ai-error-settings',
                },
                onClick: _controller.openSettings,
                [const Icon('settings', size: 12), Component.text('Settings')],
              ),
            ]),
          for (final proposal in message.proposals) _proposalCard(proposal),
          if (!message.isError)
            div(classes: 'msg-retry', [
              button(
                classes: 'btn btn-ghost btn-xs',
                attributes: {'type': 'button', 'title': 'Copy reply', 'data-testid': 'ai-copy'},
                onClick: () => unawaited(_copyAssistantText(message.text)),
                [const Icon('copy', size: 12), Component.text('Copy')],
              ),
              if (canRegenerate)
                button(
                  classes: 'btn btn-ghost btn-xs',
                  attributes: {
                    'type': 'button',
                    'title': 'Ask again for a new answer',
                    'data-testid': 'ai-regenerate',
                    if (_aiBusy.value) 'disabled': 'disabled',
                  },
                  onClick: _aiBusy.value ? null : () => unawaited(_retryAiMessage(message)),
                  [const Icon('refresh', size: 12), Component.text('Regenerate')],
                ),
            ]),
        ]),
      ],
    );
  }

  Component _proposalCard(EditProposal proposal) {
    final pending = proposal.status == ProposalStatus.pending;
    final applied = proposal.status == ProposalStatus.applied;
    final dismissed = proposal.status == ProposalStatus.dismissed;
    final before = proposal.search.isEmpty ? '(append to end of file)' : proposal.search;
    final after = proposal.replace.isEmpty ? '(remove this text)' : proposal.replace;
    return div(
      classes: 'proposal-card status-${proposal.status.wire}',
      attributes: {
        'data-testid': 'proposal-card',
        'data-proposal-id': proposal.id,
        'data-status': proposal.status.wire,
      },
      [
        div(classes: 'proposal-head', [
          span(classes: 'proposal-file', [const Icon('file', size: 12), Component.text(proposal.path)]),
          span(classes: 'badge ${applied ? 'badge-green' : (dismissed ? 'badge-neutral' : 'badge-violet')}', [
            Component.text(applied ? 'Applied' : (dismissed ? 'Dismissed' : 'Proposed')),
          ]),
        ]),
        div(classes: 'proposal-summary', [Component.text(proposal.summary)]),
        div(classes: 'proposal-diff', [
          pre(classes: 'diff diff-before', attributes: {'aria-label': 'Before'}, [Component.text(_clipDiff(before))]),
          pre(classes: 'diff diff-after', attributes: {'aria-label': 'After'}, [Component.text(_clipDiff(after))]),
        ]),
        if (pending)
          div(classes: 'proposal-actions', [
            button(
              classes: 'btn btn-ghost btn-xs',
              attributes: {'type': 'button', 'data-testid': 'proposal-dismiss'},
              onClick: () => _dismissProposal(proposal.id),
              [Component.text('Dismiss')],
            ),
            button(
              classes: 'btn btn-primary btn-xs',
              attributes: {'type': 'button', 'data-testid': 'proposal-apply'},
              onClick: () => _applyProposal(proposal.id),
              [const Icon('check', size: 12), Component.text('Apply')],
            ),
          ])
        else if (applied)
          div(classes: 'proposal-actions', [
            span(classes: 'proposal-applied-note', [
              const Icon('circleCheck', size: 13),
              Component.text('In your project'),
            ]),
            button(
              classes: 'btn btn-outline btn-xs',
              attributes: {'type': 'button', 'data-testid': 'proposal-undo'},
              onClick: () => _undoProposal(proposal.id),
              [const Icon('undo', size: 12), Component.text('Undo')],
            ),
          ]),
      ],
    );
  }

  String _clipDiff(String text) {
    final lines = text.trimRight().split('\n');
    if (lines.length <= 5) {
      final joined = lines.join('\n');
      return joined.length > 360 ? '${joined.substring(0, 357)}…' : joined;
    }
    final head = lines.take(5).join('\n');
    final clipped = head.length > 320 ? '${head.substring(0, 317)}…' : head;
    return '$clipped\n… ${lines.length - 5} more lines';
  }

  // ---------------------------------------------------------------------------
  // Build: modals
  // ---------------------------------------------------------------------------

  Component _modalContent(Project project) {
    switch (_modal.value) {
      case 'renameProject':
        return _textPromptModal(
          title: 'Rename project',
          subtitle: 'A clear title makes your workspace easier to scan.',
          fieldLabel: 'Project name',
          placeholder: 'e.g. Attention ablation study',
          submitLabel: 'Save name',
          testId: 'rename-project-modal',
          inputTestId: 'rename-project-input',
          submitTestId: 'rename-project-submit',
          onSubmit: _submitRenameProject,
        );
      case 'newFile':
        return _textPromptModal(
          title: 'New file',
          subtitle: 'Use folders to keep long papers tidy.',
          fieldLabel: 'File path',
          placeholder: 'sections/method.tex',
          hint: 'Letters, numbers, dots, dashes and underscores. The file joins the project immediately.',
          submitLabel: 'Create file',
          testId: 'new-file-modal',
          inputTestId: 'new-file-input',
          submitTestId: 'new-file-submit',
          onSubmit: _submitNewFile,
        );
      case 'renameFile':
        return _textPromptModal(
          title: 'Rename file',
          subtitle: 'Update the path and every reference that points at it inside the app.',
          fieldLabel: 'File path',
          placeholder: 'main.tex',
          submitLabel: 'Rename file',
          testId: 'rename-file-modal',
          inputTestId: 'rename-file-input',
          submitTestId: 'rename-file-submit',
          onSubmit: _submitRenameFile,
        );
      case 'deleteFile':
        final target = _fileTarget.value ?? '';
        final isMain = project.mainFile == target;
        return ModalShell(
          title: 'Delete file?',
          onClose: _closeModal,
          size: 'sm',
          testId: 'delete-file-modal',
          children: [
            if (_modalError.value.isNotEmpty)
              div(
                classes: 'inline-error',
                attributes: {'role': 'alert', 'data-testid': 'modal-error'},
                [
                  const Icon('alert', size: 16),
                  Component.text(_modalError.value),
                ],
              ),
            p(classes: 'modal-copy', [
              Component.text(
                '"$target" will be removed from this project'
                '${isMain ? '. The main file will move to the next available .tex file' : ''}'
                '. Review notes attached to it are removed too. This cannot be undone.',
              ),
            ]),
            div(classes: 'modal-actions', [
              button(
                classes: 'btn btn-outline',
                attributes: {'type': 'button', 'data-testid': 'delete-file-cancel'},
                onClick: _closeModal,
                [Component.text('Cancel')],
              ),
              button(
                classes: 'btn btn-danger',
                attributes: {'type': 'button', 'data-testid': 'delete-file-confirm'},
                onClick: _submitDeleteFile,
                [const Icon('trash', size: 15), Component.text('Delete file')],
              ),
            ]),
          ],
        );
      case 'history':
        return _historyModal(project);
      case 'share':
        return _shareModal();
      case 'citations':
        return _citationModal(project);
      default:
        return const Component.empty();
    }
  }

  Component _textPromptModal({
    required String title,
    String? subtitle,
    required String fieldLabel,
    required String placeholder,
    String hint = '',
    required String submitLabel,
    required String testId,
    required String inputTestId,
    required String submitTestId,
    required VoidCallback onSubmit,
  }) {
    return ModalShell(
      title: title,
      subtitle: subtitle,
      onClose: _closeModal,
      size: 'sm',
      testId: testId,
      children: [
        if (_modalError.value.isNotEmpty)
          div(
            classes: 'inline-error',
            attributes: {'role': 'alert', 'data-testid': 'modal-error'},
            [
              const Icon('alert', size: 16),
              Component.text(_modalError.value),
            ],
          ),
        label(classes: 'field', [
          span(classes: 'field-label', [Component.text(fieldLabel)]),
          input<String>(
            classes: 'input',
            type: InputType.text,
            id: 'modal-text-input',
            attributes: {
              'value': _modalInput.value,
              'placeholder': placeholder,
              'autocomplete': 'off',
              'spellcheck': 'false',
              'data-testid': inputTestId,
              'autofocus': 'autofocus',
            },
            onInput: (value) => _modalInput.value = value,
            events: {
              'keydown': (event) {
                final key = (event as web.KeyboardEvent).key;
                if (key == 'Enter') {
                  event.preventDefault();
                  onSubmit();
                } else if (key == 'Escape') {
                  event.preventDefault();
                  _closeModal();
                }
              },
            },
          ),
          if (hint.isNotEmpty) span(classes: 'field-hint', [Component.text(hint)]),
        ]),
        div(classes: 'modal-actions', [
          button(
            classes: 'btn btn-ghost',
            attributes: {'type': 'button', 'data-testid': 'modal-cancel'},
            onClick: _closeModal,
            [Component.text('Cancel')],
          ),
          button(
            classes: 'btn btn-primary',
            attributes: {'type': 'button', 'data-testid': submitTestId},
            onClick: onSubmit,
            [Component.text(submitLabel)],
          ),
        ]),
      ],
    );
  }

  Component _historyModal(Project project) {
    final versions = project.versions.reversed.toList();
    return ModalShell(
      title: 'Version history',
      subtitle: 'Snapshots live in this browser. Restoring keeps a safety copy of your current files first.',
      onClose: _closeModal,
      size: 'md',
      testId: 'history-modal',
      children: [
        div(classes: 'history-top', [
          button(
            classes: 'btn btn-primary btn-sm',
            attributes: {'type': 'button', 'data-testid': 'history-snapshot'},
            onClick: () => _createSnapshot(),
            [const Icon('history', size: 14), Component.text('Save snapshot now')],
          ),
          span(classes: 'kbd-hint', [Component.text('Shortcut: Ctrl/⌘ + S')]),
        ]),
        if (versions.isEmpty)
          div(classes: 'panel-empty', [
            const Icon('history', size: 24),
            Component.text('No snapshots yet. Save one before a big revision so you can always come back.'),
          ])
        else
          div(classes: 'version-list', [
            for (final version in versions)
              div(
                classes: 'version-row',
                attributes: {'data-testid': 'version-row', 'data-version-id': version.id},
                [
                  span(classes: 'version-icon', [const Icon('history', size: 16)]),
                  div(classes: 'version-info', [
                    div(classes: 'version-label', [Component.text(version.label)]),
                    div(classes: 'version-meta', [
                      Component.text(
                        '${formatDateTime(version.createdAt)} · ${version.files.length} files · main ${version.mainFile}',
                      ),
                    ]),
                  ]),
                  button(
                    classes: 'btn btn-ink btn-xs',
                    attributes: {'type': 'button', 'data-testid': 'version-restore'},
                    onClick: () => _restoreVersion(version),
                    [const Icon('undo', size: 12), Component.text('Restore')],
                  ),
                  button(
                    classes: 'icon-btn icon-btn-sm icon-btn-danger',
                    attributes: {
                      'type': 'button',
                      'aria-label': 'Delete ${version.label}',
                      'title': 'Delete snapshot',
                      'data-testid': 'version-delete',
                    },
                    onClick: () => _deleteVersion(version.id),
                    [const Icon('trash', size: 14)],
                  ),
                ],
              ),
          ]),
      ],
    );
  }

  Component _shareModal() {
    final project = _project.value!;
    final tooLong = _shareLinkLength.value > 20000;
    return ModalShell(
      title: 'Share this project',
      onClose: _closeModal,
      size: 'md',
      testId: 'share-modal',
      children: [
        div(classes: 'share-block', [
          h3(classes: 'settings-heading', [Component.text('Read-only snapshot link')]),
          p(classes: 'settings-copy', [
            Component.text(
              'The whole project is compressed into the link. Anyone who opens it can preview your files and import an editable copy — no account needed.',
            ),
          ]),
          div(classes: 'share-link-row', [
            input(
              classes: 'input share-link-input',
              type: InputType.text,
              id: 'share-link-input',
              attributes: {
                'value': _shareLink.value,
                'readonly': 'readonly',
                'aria-label': 'Snapshot share link',
                'data-testid': 'share-link',
                'spellcheck': 'false',
              },
              events: {
                'click': (event) {
                  asInputTarget(event.target)?.select();
                },
                'focus': (event) {
                  asInputTarget(event.target)?.select();
                },
              },
            ),
            button(
              classes: 'btn btn-primary',
              attributes: {'type': 'button', 'data-testid': 'share-copy-link'},
              onClick: () {
                unawaited(_copyShareLink());
              },
              [const Icon('copy', size: 15), Component.text('Copy link')],
            ),
          ]),
          p(
            classes: 'field-hint ${tooLong ? 'field-hint-warn' : ''}',
            attributes: {'data-testid': 'share-length'},
            [
              Component.text(
                tooLong
                    ? 'This link is ${_shareLinkLength.value} characters — some chat apps truncate long URLs. If it gets cut off, export a .zip from the dashboard instead.'
                    : '${_shareLinkLength.value} characters · only share with people you trust; links contain your source.',
              ),
            ],
          ),
        ]),
        div(classes: 'callout callout-violet', [
          const Icon('users', size: 16),
          Component.text(
            'Live co-editing works across tabs in this browser: open this project in another tab on this device and edits, comments, and presence sync automatically. Cross-device real-time sync is not part of the static build.',
          ),
        ]),
        div(classes: 'share-tab-row', [
          button(
            classes: 'btn btn-outline btn-sm',
            attributes: {'type': 'button', 'data-testid': 'share-open-tab'},
            onClick: () => openExternal('${_baseUrl()}#/project/${project.id}'),
            [const Icon('external', size: 14), Component.text('Open project in another tab')],
          ),
          span(classes: 'kbd-hint', [Component.text('Tip: sign in nowhere. Everything stays in this browser.')]),
        ]),
      ],
    );
  }

  Component _citationModal(Project project) {
    final entries = projectBibEntries(project);
    return ModalShell(
      title: 'Insert a citation',
      subtitle: entries.isEmpty ? 'Your bibliography is empty.' : 'Choose an entry to insert \\cite{…} at the cursor.',
      onClose: _closeModal,
      size: 'sm',
      testId: 'citation-modal',
      children: [
        if (entries.isEmpty)
          div(classes: 'panel-empty', [
            const Icon('book', size: 24),
            Component.text(
              'Add sources from the Sources tab — search OpenAlex or edit a .bib file — then come back to cite them.',
            ),
            button(
              classes: 'btn btn-primary btn-sm',
              attributes: {'type': 'button', 'data-testid': 'citation-open-sources'},
              onClick: () {
                _closeModal();
                _update(() {
                  _sidebarOpen.value = true;
                  _sidebarTab.value = 2;
                });
              },
              [const Icon('book', size: 14), Component.text('Open Sources')],
            ),
          ])
        else
          div(classes: 'citation-list', [
            for (final entry in entries)
              button(
                classes: 'citation-option',
                attributes: {'type': 'button', 'data-testid': 'citation-option-${entry.key}', 'data-key': entry.key},
                onClick: () {
                  _closeModal();
                  _insertTemplateText('\\cite{${entry.key}}');
                },
                [
                  span(classes: 'bib-key', [Component.text(entry.key)]),
                  span(classes: 'citation-title', [
                    Component.text(entry.displayTitle.isEmpty ? entry.key : entry.displayTitle),
                  ]),
                  span(classes: 'bib-meta', [
                    Component.text('${entry.displayAuthors}${entry.year.isEmpty ? '' : ' · ${entry.year}'}'),
                  ]),
                ],
              ),
          ]),
      ],
    );
  }
}
