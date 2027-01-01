import 'dart:async';

import 'package:signals_core/signals_core.dart';

import '../domain/models.dart';
import '../domain/routing.dart';
import '../domain/templates.dart';
import '../domain/workspace_codec.dart';
import '../services/browser_service.dart';
import '../services/chat_crypto.dart';
import '../services/local_store.dart';

class ToastData {
  const ToastData({required this.id, required this.message, this.kind = 'info'});

  final int id;
  final String message;
  final String kind;
}

/// Shared application state. Every field is a Signals signal or computed.
///
/// Persistence encrypts AI chat threads with AES-256-GCM (see [ChatCipher]) and
/// never writes chat plaintext to localStorage. Writes are serialized so a
/// rapid burst of saves cannot reorder older state over newer state.
class AppController {
  AppController({LocalStore? store, ChatCipher? cipher})
    : _store = store ?? LocalStore(),
      _cipher = cipher ?? ChatCipher();

  final LocalStore _store;
  final ChatCipher _cipher;

  late final Signal<List<Project>> projects = signal<List<Project>>(const []);
  late final Signal<AppSettings> settings = signal<AppSettings>(const AppSettings());
  late final Signal<AppRoute> route = signal<AppRoute>(const AppRoute.landing());
  late final Signal<ToastData?> toast = signal<ToastData?>(null);
  late final Signal<bool> settingsOpen = signal<bool>(false);
  late final Signal<bool> ready = signal<bool>(false);
  late final Computed<bool> hasProjects = computed(() => projects.value.isNotEmpty);

  bool initialized = false;
  Future<void> _writeChain = Future<void>.value();
  BrowserSubscription? _hashSubscription;
  Timer? _toastTimer;
  int _toastCounter = 0;

  Future<void> init() async {
    if (initialized) return;
    initialized = true;
    await _cipher.init();
    final raw = _store.read();
    WorkspaceSnapshot? snapshot;
    if (raw != null) {
      if (_cipher.isReady) {
        snapshot = await decodeWorkspaceEncrypted(raw, _cipher.decryptThreads);
      } else {
        snapshot = decodeWorkspace(raw);
      }
    }
    if (snapshot == null) {
      projects.value = [createSeedProject()];
      settings.value = const AppSettings();
      await _persist();
    } else {
      projects.value = snapshot.projects;
      settings.value = snapshot.settings;
      // Re-save immediately so legacy plaintext threads are replaced by ciphertext.
      unawaited(_persist());
    }
    applyDocumentTheme(settings.value.theme);
    route.value = parseRoute(currentLocationHash());
    _hashSubscription = subscribeHashChange(() {
      final next = parseRoute(currentLocationHash());
      if (next != route.value) route.value = next;
    });
    ready.value = true;
  }

  Future<bool> _persist() {
    final snapshot = WorkspaceSnapshot(projects: projects.value, settings: settings.value);
    final completer = Completer<bool>();
    _writeChain = _writeChain.then((_) async {
      try {
        final String encoded;
        if (_cipher.isReady) {
          encoded = await encodeWorkspaceEncrypted(snapshot, _cipher.encryptThreads);
        } else {
          // Never fall back to plaintext chats: persist files/settings only.
          encoded = encodeWorkspace(
            WorkspaceSnapshot(
              projects: [for (final project in snapshot.projects) project.copyWith(threads: const [])],
              settings: snapshot.settings,
            ),
          );
        }
        completer.complete(_store.write(encoded));
      } catch (_) {
        completer.complete(false);
      }
    });
    return completer.future;
  }

  Project? projectById(String? id) {
    if (id == null) return null;
    for (final project in projects.value) {
      if (project.id == id) return project;
    }
    return null;
  }

  void navigate(AppRoute next) {
    route.value = next;
    settingsOpen.value = false;
    setLocationHash(next.hash);
  }

  void openLanding() => navigate(const AppRoute.landing());

  void openProjects() => navigate(const AppRoute.projects());

  void openProject(String id) => navigate(AppRoute.project(id));

  void addProject(Project project) {
    projects.value = [project, ...projects.value.where((p) => p.id != project.id)];
    unawaited(
      _persist().then((ok) {
        if (!ok) showToast('Could not save to this browser. Storage may be full.', kind: 'error');
      }),
    );
  }

  /// Called by the editor autosave. The returned future completes once the
  /// encrypted snapshot is durably written to localStorage.
  Future<bool> saveProjectSilently(Project project) {
    final current = projects.value;
    final index = current.indexWhere((p) => p.id == project.id);
    if (index == -1) {
      projects.value = [project, ...current];
    } else {
      final copy = List<Project>.from(current);
      copy[index] = project;
      projects.value = copy;
    }
    return _persist();
  }

  void deleteProject(String id) {
    projects.value = projects.value.where((p) => p.id != id).toList();
    unawaited(_persist());
  }

  Future<bool> updateSettings(AppSettings next) {
    settings.value = next.copyWith(authorName: next.authorName.trim().isEmpty ? 'Researcher' : next.authorName.trim());
    applyDocumentTheme(settings.value.theme);
    final future = _persist();
    unawaited(
      future.then((ok) {
        if (!ok) showToast('Could not save settings. Storage may be full.', kind: 'error');
      }),
    );
    return future;
  }

  void openSettings() => settingsOpen.value = true;

  void closeSettings() => settingsOpen.value = false;

  void showToast(String message, {String kind = 'info'}) {
    _toastCounter += 1;
    final id = _toastCounter;
    toast.value = ToastData(id: id, message: message, kind: kind);
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(milliseconds: 3600), () {
      if (toast.value?.id == id) toast.value = null;
    });
  }

  void dismissToast() {
    _toastTimer?.cancel();
    toast.value = null;
  }

  void dispose() {
    _toastTimer?.cancel();
    _hashSubscription?.cancel();
  }
}
