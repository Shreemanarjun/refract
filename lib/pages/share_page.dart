import 'dart:convert';

import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:signals_core/signals_core.dart';

import '../components/brand.dart';
import '../components/version_badge.dart';
import '../components/icon.dart';
import '../components/ui_helpers.dart';
import '../domain/highlight.dart';
import '../domain/models.dart';
import '../domain/share_code.dart';
import '../domain/text_stats.dart';
import '../state/app_controller.dart';
import '../state/signal_state.dart';

class SharePage extends StatefulComponent {
  const SharePage({super.key, required this.controller, required this.code});

  final AppController controller;
  final String code;

  @override
  State<SharePage> createState() => _SharePageState();
}

class _SharePageState extends SignalState<SharePage> {
  ShareSnapshot? _snapshot;
  String? _error;
  final _selectedFile = signal<String?>(null);

  AppController get _controller => component.controller;

  @override
  void initSignalState() {
    try {
      final snapshot = decodeShareCode(component.code);
      _snapshot = snapshot;
      _selectedFile.value = snapshot.files.containsKey(snapshot.mainFile)
          ? snapshot.mainFile
          : snapshot.files.keys.first;
    } on FormatException catch (error) {
      _error = error.message;
    } catch (_) {
      _error = 'This share link could not be opened. Ask the author to copy it again.';
    }
  }

  @override
  void trackSignals() {
    _controller.settings.value;
    _selectedFile.value;
  }

  void _toggleTheme() {
    final settings = _controller.settings.value;
    _controller.updateSettings(settings.copyWith(theme: settings.isDark ? 'light' : 'dark'));
  }

  void _import() {
    final snapshot = _snapshot;
    if (snapshot == null) return;
    final project = snapshot.toImportedProject();
    _controller.addProject(project);
    _controller.showToast('Imported "${project.name}"');
    _controller.openProject(project.id);
  }

  int _wordCount(ShareSnapshot snapshot) {
    final project = Project(
      id: 'preview',
      name: snapshot.name,
      createdAt: DateTime.now().toUtc(),
      updatedAt: DateTime.now().toUtc(),
      mainFile: snapshot.mainFile,
      files: snapshot.files,
    );
    return countProjectWords(project);
  }

  @override
  Component build(BuildContext context) {
    final controller = _controller;
    final settings = controller.settings.value;
    final snapshot = _snapshot;
    return div(classes: 'share-page', [
      header(classes: 'share-topbar', [
        div(classes: 'topbar-inner', [
          Brand(onClick: controller.openLanding),
          span(classes: 'crumb-sep', [const Icon('chevronRight', size: 14)]),
          span(classes: 'crumb-current', [Component.text('Shared snapshot')]),
          div(classes: 'topbar-spacer', []),
          const VersionBadge(),
          button(
            classes: 'icon-btn',
            attributes: {
              'type': 'button',
              'aria-label': settings.isDark ? 'Switch to light theme' : 'Switch to dark theme',
              'data-testid': 'theme-toggle',
            },
            onClick: _toggleTheme,
            [Icon(settings.isDark ? 'sun' : 'moon', size: 17)],
          ),
          button(
            classes: 'btn btn-outline btn-sm',
            attributes: {'type': 'button', 'data-testid': 'share-open-workspace'},
            onClick: controller.openProjects,
            [Component.text('Open workspace')],
          ),
        ]),
      ]),
      mainEl([
        if (_error != null)
          div(
            classes: 'share-error',
            attributes: {'data-testid': 'share-error'},
            [
              div(classes: 'share-error-icon', [const Icon('alert', size: 26)]),
              h1([Component.text('This share link is not readable')]),
              p([Component.text(_error!)]),
              p(classes: 'muted', [
                Component.text(
                  'Snapshot links carry the whole project inside the URL. If it was split across lines or shortened by a chat app, ask the author to copy it again or send an exported .zip.',
                ),
              ]),
              div(classes: 'share-error-actions', [
                button(
                  classes: 'btn btn-primary',
                  attributes: {'type': 'button', 'data-testid': 'share-error-home'},
                  onClick: controller.openLanding,
                  [const Icon('arrowLeft', size: 15), Component.text('Back to home')],
                ),
                button(
                  classes: 'btn btn-outline',
                  attributes: {'type': 'button', 'data-testid': 'share-error-workspace'},
                  onClick: controller.openProjects,
                  [Component.text('Open workspace')],
                ),
              ]),
            ],
          )
        else if (snapshot != null)
          _buildSnapshot(snapshot),
      ], classes: 'share-main'),
    ]);
  }

  Component _buildSnapshot(ShareSnapshot snapshot) {
    final files = snapshot.files.values.toList()..sort((left, right) => left.path.compareTo(right.path));
    final selected = snapshot.files[_selectedFile.value] ?? files.first;
    final words = _wordCount(snapshot);
    return div([
      div(classes: 'share-hero', [
        div([
          div(classes: 'eyebrow', [const Icon('share', size: 14), Component.text('Read-only snapshot')]),
          h1(classes: 'display-title', [Component.text(snapshot.name)]),
          p(classes: 'hero-sub', [
            Component.text(
              '${files.length} ${files.length == 1 ? 'file' : 'files'} · $words words · main file ${snapshot.mainFile} · shared with Refract',
            ),
          ]),
        ]),
        div(classes: 'share-hero-actions', [
          button(
            classes: 'btn btn-primary',
            attributes: {'type': 'button', 'data-testid': 'share-import'},
            onClick: _import,
            [const Icon('download', size: 16), Component.text('Import a copy')],
          ),
        ]),
      ]),
      div(classes: 'callout callout-violet share-note', [
        const Icon('info', size: 16),
        Component.text(
          'This page is a read-only preview. Import a copy to edit the files, compile the PDF, and chat with the assistant in your own workspace.',
        ),
      ]),
      div(classes: 'share-preview', [
        aside(classes: 'share-files', [
          div(classes: 'share-files-head', [Component.text('Files')]),
          for (final file in files)
            button(
              classes: 'share-file ${file.path == selected.path ? 'active' : ''}',
              attributes: {'type': 'button', 'data-testid': 'share-file-${file.path}'},
              onClick: () {
                _selectedFile.value = file.path;
              },
              [
                Icon(file.isBinary ? 'image' : (file.path.isBibFile ? 'book' : 'file'), size: 15),
                span(classes: 'share-file-name', [Component.text(file.path)]),
                if (file.path == snapshot.mainFile) span(classes: 'mini-badge', [Component.text('MAIN')]),
              ],
            ),
        ]),
        section(classes: 'share-code', [
          div(classes: 'share-code-head', [
            const Icon('code', size: 15),
            span([Component.text(selected.path)]),
            div(classes: 'topbar-spacer', []),
            span(classes: 'mini-badge', [Component.text('READ ONLY')]),
          ]),
          if (selected.isBinary && selected.path.extension == 'png')
            div(classes: 'share-binary', [
              img(src: 'data:image/png;base64,${selected.content}', alt: 'Binary asset ${selected.path}'),
              p([Component.text('${selected.path} · image asset')]),
            ])
          else if (selected.isBinary)
            div(classes: 'share-binary', [
              const Icon('image', size: 32),
              p([
                Component.text(
                  '${selected.path} · binary asset (${formatBytes(base64Decode(selected.content).length)})',
                ),
              ]),
            ])
          else
            pre(
              classes: 'readonly-code',
              attributes: {'data-testid': 'share-code-preview', 'tabindex': '0'},
              [
                for (final token in highlightLatex(selected.content))
                  span(classes: highlightClassFor(token.type), [Component.text(token.text)]),
              ],
            ),
        ]),
      ]),
    ]);
  }
}
