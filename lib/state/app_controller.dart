import 'dart:async';

import '../domain/models.dart';
import '../domain/routing.dart';
import '../domain/templates.dart';
import '../domain/workspace_codec.dart';
import '../services/browser_service.dart';
import '../services/local_store.dart';

class ToastData {
  const ToastData({required this.id, required this.message, this.kind = 'info'});

  final int id;
  final String message;
  final String kind;
}

class AppController {
  AppController({LocalStore? store}) : _store = store ?? LocalStore();

  final LocalStore _store;
  final List<void Function()> _listeners = [];

  List<Project> projects = [];
  AppSettings settings = const AppSettings();
  AppRoute route = const AppRoute.landing();
  ToastData? toast;
  bool initialized = false;
  bool settingsOpen = false;

  BrowserSubscription? _hashSubscription;
  Timer? _toastTimer;
  int _toastCounter = 0;
  bool _disposed = false;

  void addListener(void Function() listener) => _listeners.add(listener);

  void removeListener(void Function() listener) => _listeners.remove(listener);

  void _notify() {
    if (_disposed) return;
    for (final listener in List<void Function()>.from(_listeners)) {
      listener();
    }
  }

  void init() {
    if (initialized) return;
    initialized = true;
    final raw = _store.read();
    final snapshot = decodeWorkspace(raw);
    if (snapshot == null) {
      projects = [createSeedProject()];
      settings = const AppSettings();
      _persist();
    } else {
      projects = snapshot.projects;
      settings = snapshot.settings;
    }
    applyDocumentTheme(settings.theme);
    route = parseRoute(currentLocationHash());
    _hashSubscription = subscribeHashChange(() {
      final next = parseRoute(currentLocationHash());
      if (next != route) {
        route = next;
        _notify();
      }
    });
  }

  bool _persist() => _store.write(encodeWorkspace(WorkspaceSnapshot(projects: projects, settings: settings)));

  Project? projectById(String? id) {
    if (id == null) return null;
    for (final project in projects) {
      if (project.id == id) return project;
    }
    return null;
  }

  void navigate(AppRoute next) {
    route = next;
    settingsOpen = false;
    _notify();
    setLocationHash(next.hash);
  }

  void openLanding() => navigate(const AppRoute.landing());

  void openProjects() => navigate(const AppRoute.projects());

  void openProject(String id) => navigate(AppRoute.project(id));

  void addProject(Project project) {
    projects = [project, ...projects.where((p) => p.id != project.id)];
    final ok = _persist();
    _notify();
    if (!ok) showToast('Could not save to this browser. Storage may be full.', kind: 'error');
  }

  bool saveProjectSilently(Project project) {
    final index = projects.indexWhere((p) => p.id == project.id);
    if (index == -1) {
      projects = [project, ...projects];
    } else {
      final copy = List<Project>.from(projects);
      copy[index] = project;
      projects = copy;
    }
    return _persist();
  }

  void deleteProject(String id) {
    projects = projects.where((p) => p.id != id).toList();
    _persist();
    _notify();
  }

  void updateSettings(AppSettings next) {
    settings = next.copyWith(authorName: next.authorName.trim().isEmpty ? 'Researcher' : next.authorName.trim());
    applyDocumentTheme(settings.theme);
    final ok = _persist();
    _notify();
    if (!ok) showToast('Could not save settings. Storage may be full.', kind: 'error');
  }

  void openSettings() {
    settingsOpen = true;
    _notify();
  }

  void closeSettings() {
    if (!settingsOpen) return;
    settingsOpen = false;
    _notify();
  }

  void showToast(String message, {String kind = 'info'}) {
    _toastCounter += 1;
    final id = _toastCounter;
    toast = ToastData(id: id, message: message, kind: kind);
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(milliseconds: 3600), () {
      if (toast?.id == id) {
        toast = null;
        _notify();
      }
    });
    _notify();
  }

  void dismissToast() {
    _toastTimer?.cancel();
    if (toast != null) {
      toast = null;
      _notify();
    }
  }

  void dispose() {
    _disposed = true;
    _toastTimer?.cancel();
    _hashSubscription?.cancel();
    _listeners.clear();
  }
}
