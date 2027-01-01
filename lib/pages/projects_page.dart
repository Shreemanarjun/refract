import 'dart:async';

import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:signals_core/signals_core.dart';
import 'package:web/web.dart' as web;

import '../components/brand.dart';
import '../components/version_badge.dart';
import '../components/icon.dart';
import '../components/modal_shell.dart';
import '../components/ui_helpers.dart';
import '../domain/file_utils.dart';
import '../domain/models.dart';
import '../domain/templates.dart';
import '../domain/text_stats.dart';
import '../services/browser_service.dart';
import '../state/app_controller.dart';
import '../state/signal_state.dart';

class ProjectsPage extends StatefulComponent {
  const ProjectsPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends SignalState<ProjectsPage> {
  final _query = signal('');
  final _deleteTarget = signal<Project?>(null);
  final _importing = signal(false);

  @override
  void trackSignals() {
    _controller.projects.value;
    _controller.settings.value;
    _query.value;
    _deleteTarget.value;
    _importing.value;
  }

  AppController get _controller => component.controller;

  String _uniqueName(String base) {
    final taken = _controller.projects.value.map((project) => project.name.toLowerCase()).toSet();
    if (!taken.contains(base.toLowerCase())) return base;
    for (var i = 2; i < 1000; i++) {
      final candidate = '$base $i';
      if (!taken.contains(candidate.toLowerCase())) return candidate;
    }
    return '$base ${newId('p')}';
  }

  void _createFromTemplate(ProjectTemplate template, {String? name}) {
    final project = template.createProject(name: name ?? _uniqueName(template.name));
    _controller.addProject(project);
    _controller.openProject(project.id);
  }

  void _newBlank() {
    final template = templateById('blank')!;
    _createFromTemplate(template, name: _uniqueName('Untitled project'));
  }

  void _duplicate(Project project) {
    final now = DateTime.now().toUtc();
    final copy = Project(
      id: newId('prj'),
      name: _uniqueName('${project.name} copy'),
      createdAt: now,
      updatedAt: now,
      mainFile: project.mainFile,
      files: Map<String, ProjectFile>.from(project.files),
      templateId: project.templateId,
      threads: project.threads,
      comments: project.comments,
      versions: project.versions,
    );
    _controller.addProject(copy);
    _controller.showToast('Duplicated "${project.name}"');
  }

  void _export(Project project) {
    try {
      final bytes = exportProjectZip(project);
      downloadBytes(bytes, '${slugify(project.name)}.zip', mime: 'application/zip');
      _controller.showToast('Exported ${slugify(project.name)}.zip');
    } catch (_) {
      _controller.showToast('Could not export this project.', kind: 'error');
    }
  }

  Future<void> _handleImport(web.Event event) async {
    final input = event.target as web.HTMLInputElement?;
    final files = input?.files;
    if (input == null || files == null || files.length == 0) return;
    final file = files.item(0)!;
    _importing.value = true;
    try {
      final bytes = await readBrowserFile(file);
      final data = importProjectZip(archiveName: file.name, bytes: bytes);
      final project = projectFromImport(data);
      if (_controller.projects.value.any((existing) => existing.id == project.id)) return;
      _controller.addProject(project);
      _controller.showToast('Imported "${project.name}"');
      _controller.openProject(project.id);
    } on FormatException catch (error) {
      _controller.showToast(error.message, kind: 'error');
    } catch (_) {
      _controller.showToast('Could not read that zip file.', kind: 'error');
    } finally {
      input.value = '';
      if (mounted) _importing.value = false;
    }
  }

  void _scrollToTemplates() {
    scrollToId('templates');
  }

  List<Project> get _filteredProjects {
    final query = _query.value.trim().toLowerCase();
    final sorted = List<Project>.from(_controller.projects.value)
      ..sort((left, right) => right.updatedAt.compareTo(left.updatedAt));
    if (query.isEmpty) return sorted;
    return sorted.where((project) {
      if (project.name.toLowerCase().contains(query)) return true;
      for (final file in project.files.values) {
        if (file.path.toLowerCase().contains(query)) return true;
        if (!file.isBinary && file.path.isTexFile && file.content.toLowerCase().contains(query)) return true;
      }
      return false;
    }).toList();
  }

  @override
  Component build(BuildContext context) {
    final controller = _controller;
    final settings = controller.settings.value;
    final filtered = _filteredProjects;
    final totalWords = controller.projects.value.fold<int>(0, (sum, project) => sum + countProjectWords(project));
    return div(classes: 'projects-page', [
      header(classes: 'projects-topbar', [
        div(classes: 'topbar-inner', [
          Brand(onClick: controller.openLanding),
          div(classes: 'topbar-crumb', [
            span(classes: 'crumb-sep', [const Icon('chevronRight', size: 14)]),
            span(classes: 'crumb-current', [Component.text('Workspace')]),
          ]),
          div(classes: 'topbar-spacer', []),
          nav(classes: 'topbar-actions', [
            const VersionBadge(),
            button(
              classes: 'btn btn-ghost btn-sm hide-sm',
              attributes: {'type': 'button', 'data-testid': 'projects-templates-link'},
              onClick: _scrollToTemplates,
              [const Icon('layers', size: 15), Component.text('Templates')],
            ),
            button(
              classes: 'icon-btn',
              attributes: {
                'type': 'button',
                'aria-label': settings.isDark ? 'Switch to light theme' : 'Switch to dark theme',
                'data-testid': 'theme-toggle',
              },
              onClick: () => controller.updateSettings(settings.copyWith(theme: settings.isDark ? 'light' : 'dark')),
              [Icon(settings.isDark ? 'sun' : 'moon', size: 17)],
            ),
            button(
              classes: 'icon-btn',
              attributes: {'type': 'button', 'aria-label': 'Open settings', 'data-testid': 'open-settings'},
              onClick: controller.openSettings,
              [const Icon('settings', size: 17)],
            ),
          ]),
        ]),
      ]),
      mainEl([
        section(classes: 'projects-hero', [
          div(classes: 'hero-copy', [
            div(classes: 'eyebrow', [const Icon('sparkles', size: 14), Component.text('Your workspace')]),
            h1(classes: 'display-title', [
              Component.text('Your research desk, '),
              span(classes: 'accent-italic', [Component.text('refracted.')]),
            ]),
            p(classes: 'hero-sub', [
              Component.text(
                'Draft, compile, and refine LaTeX papers in one calm place. Every file stays in this browser until you choose to share it.',
              ),
            ]),
          ]),
          div(classes: 'hero-actions', [
            button(
              classes: 'btn btn-outline',
              attributes: {'type': 'button', 'data-testid': 'import-zip-button'},
              onClick: () {
                inputElementById('project-import-input')?.click();
              },
              [const Icon('upload', size: 16), Component.text(_importing.value ? 'Importing…' : 'Import .zip')],
            ),
            button(
              classes: 'btn btn-primary',
              attributes: {'type': 'button', 'data-testid': 'new-project-button'},
              onClick: _newBlank,
              [const Icon('plus', size: 16), Component.text('New project')],
            ),
          ]),
        ]),
        div(classes: 'workspace-stats', [
          _statPill(
            'projects',
            '${controller.projects.value.length}',
            controller.projects.value.length == 1 ? 'project' : 'projects',
          ),
          _statPill('file', '$totalWords', 'words drafted'),
          _statPill('shield', 'On device', 'stored locally'),
          _statPill(
            'sparkles',
            settings.isAiConfigured ? 'AI ready' : 'Local AI',
            settings.isAiConfigured ? settings.aiModel : 'no key needed',
          ),
        ]),
        section(classes: 'projects-section', [
          div(classes: 'section-head', [
            div([
              h2(classes: 'section-title', [Component.text('Projects')]),
              p(classes: 'section-sub', [
                Component.text(
                  controller.projects.value.isEmpty
                      ? 'Create a project to get started.'
                      : '${controller.projects.value.length} saved in this browser',
                ),
              ]),
            ]),
            div(classes: 'project-search', [
              const Icon('search', size: 16),
              input<String>(
                classes: 'project-search-input',
                type: InputType.text,
                id: 'project-search-input',
                attributes: {
                  'placeholder': 'Search projects and sources…',
                  'aria-label': 'Search projects',
                  'data-testid': 'project-search',
                  'autocomplete': 'off',
                },
                onInput: (value) {
                  _query.value = value;
                },
              ),
              if (_query.value.isNotEmpty)
                button(
                  classes: 'icon-btn icon-btn-sm',
                  attributes: {'type': 'button', 'aria-label': 'Clear search', 'data-testid': 'project-search-clear'},
                  onClick: () {
                    _query.value = '';
                    setInputValue('project-search-input', '');
                  },
                  [const Icon('close', size: 14)],
                ),
            ]),
          ]),
          if (controller.projects.value.isEmpty)
            div(classes: 'projects-empty', [
              const Icon('book', size: 30),
              h3([Component.text('No projects yet')]),
              p([Component.text('Start from a template below, or create a blank article and compile it in seconds.')]),
              button(
                classes: 'btn btn-primary',
                attributes: {'type': 'button', 'data-testid': 'empty-new-project'},
                onClick: _newBlank,
                [const Icon('plus', size: 16), Component.text('Create a blank article')],
              ),
            ])
          else if (filtered.isEmpty)
            div(classes: 'projects-empty', [
              const Icon('search', size: 28),
              h3([Component.text('No projects match "${_query.value}"')]),
              p([Component.text('Try a project name, a file name, or a phrase from your source.')]),
              button(
                classes: 'btn btn-outline',
                attributes: {'type': 'button'},
                onClick: () {
                  _query.value = '';
                  setInputValue('project-search-input', '');
                },
                [Component.text('Clear search')],
              ),
            ])
          else
            div(classes: 'projects-grid', [for (final project in filtered) _projectCard(project)]),
        ]),
        section(classes: 'templates-section', id: 'templates', [
          div(classes: 'section-head', [
            div([
              div(classes: 'eyebrow', [const Icon('layers', size: 14), Component.text('Templates')]),
              h2(classes: 'section-title', [Component.text('Start from a strong first draft')]),
              p(classes: 'section-sub', [
                Component.text('Every template compiles in your browser and is yours to edit.'),
              ]),
            ]),
          ]),
          div(classes: 'templates-grid', [
            for (final template in projectTemplates) _templateCard(template),
          ]),
        ]),
        footer(classes: 'projects-footer', [
          div(classes: 'footer-brand', [const RefractMark(size: 22), Component.text('Refract')]),
          p([
            Component.text('Open-source LaTeX workspace · v0.1.0 · TeX Live runs locally through Siglum (MIT).'),
          ]),
          button(
            classes: 'link-btn',
            attributes: {'type': 'button'},
            onClick: controller.openLanding,
            [Component.text('Back to home'), const Icon('arrowRight', size: 14)],
          ),
        ]),
      ], classes: 'projects-main'),
      input(
        type: InputType.file,
        id: 'project-import-input',
        classes: 'file-input-hidden',
        attributes: {
          'accept': '.zip,application/zip',
          'aria-label': 'Import project zip',
          'data-testid': 'project-import-input',
        },
        events: {
          'change': (event) {
            unawaited(_handleImport(event));
          },
        },
      ),
      if (_deleteTarget.value != null) _deleteModal(_deleteTarget.value!),
    ]);
  }

  Component _statPill(String icon, String value, String label) {
    return div(classes: 'stat-pill', [
      span(classes: 'stat-pill-icon', [Icon(icon, size: 16)]),
      span(classes: 'stat-pill-value', [Component.text(value)]),
      span(classes: 'stat-pill-label', [Component.text(label)]),
    ]);
  }

  Component _projectCard(Project project) {
    final template = templateById(project.templateId);
    final tile = _tileClass(project.templateId);
    final words = countProjectWords(project);
    final snippet = _projectSnippet(project);
    return article(
      classes: 'project-card',
      attributes: {'data-testid': 'project-card', 'data-project-id': project.id},
      [
        div(
          classes: 'project-card-main',
          attributes: {'role': 'button', 'tabindex': '0', 'data-testid': 'project-open'},
          events: {
            'click': (_) => _controller.openProject(project.id),
            'keydown': (event) {
              final key = (event as web.KeyboardEvent).key;
              if (key == 'Enter' || key == ' ') {
                event.preventDefault();
                _controller.openProject(project.id);
              }
            },
          },
          [
            div(classes: 'project-card-top', [
              div(classes: 'project-tile $tile', [
                Icon(
                  project.templateId == 'sample'
                      ? 'sparkles'
                      : template?.icon ??
                            (project.templateId == 'imported'
                                ? 'upload'
                                : project.templateId == 'shared'
                                ? 'users'
                                : 'file'),
                  size: 20,
                ),
              ]),
              div(classes: 'project-title-wrap', [
                h3(classes: 'project-name', [Component.text(project.name)]),
                div(classes: 'project-meta', [
                  Component.text(
                    template?.name ??
                        (project.templateId == 'shared'
                            ? 'Shared snapshot'
                            : project.templateId == 'imported'
                            ? 'Imported project'
                            : 'Project'),
                  ),
                  Component.text(' · Updated ${timeAgo(project.updatedAt)}'),
                ]),
              ]),
            ]),
            p(classes: 'project-snippet', [Component.text(snippet)]),
            div(classes: 'project-stats', [
              span([
                const Icon('file', size: 13),
                Component.text('${project.files.length} ${project.files.length == 1 ? 'file' : 'files'}'),
              ]),
              span([const Icon('sigma', size: 13), Component.text('$words words')]),
              if (project.versions.isNotEmpty)
                span([const Icon('history', size: 13), Component.text('${project.versions.length} snapshots')]),
              if (project.threads.isNotEmpty)
                span([
                  const Icon('sparkles', size: 13),
                  Component.text('${project.threads.length} ${project.threads.length == 1 ? 'chat' : 'chats'}'),
                ]),
            ]),
          ],
        ),
        div(classes: 'project-card-actions', [
          button(
            classes: 'btn btn-ink btn-sm',
            attributes: {'type': 'button', 'data-testid': 'project-open-button'},
            onClick: () => _controller.openProject(project.id),
            [Component.text('Open'), const Icon('arrowRight', size: 14)],
          ),
          div(classes: 'topbar-spacer', []),
          button(
            classes: 'icon-btn',
            attributes: {
              'type': 'button',
              'aria-label': 'Duplicate ${project.name}',
              'title': 'Duplicate',
              'data-testid': 'project-duplicate',
            },
            onClick: () => _duplicate(project),
            [const Icon('copy', size: 15)],
          ),
          button(
            classes: 'icon-btn',
            attributes: {
              'type': 'button',
              'aria-label': 'Export ${project.name} as zip',
              'title': 'Export .zip',
              'data-testid': 'project-export',
            },
            onClick: () => _export(project),
            [const Icon('download', size: 15)],
          ),
          button(
            classes: 'icon-btn icon-btn-danger',
            attributes: {
              'type': 'button',
              'aria-label': 'Delete ${project.name}',
              'title': 'Delete',
              'data-testid': 'project-delete',
            },
            onClick: () {
              _deleteTarget.value = project;
            },
            [const Icon('trash', size: 15)],
          ),
        ]),
      ],
    );
  }

  String _tileClass(String templateId) {
    switch (templateId) {
      case 'research':
      case 'sample':
        return 'tile-violet';
      case 'two-column':
        return 'tile-teal';
      case 'letter':
        return 'tile-coral';
      case 'problemset':
        return 'tile-amber';
      case 'resume':
        return 'tile-rose';
      case 'shared':
        return 'tile-rose';
      case 'imported':
        return 'tile-ink';
      default:
        return 'tile-paper';
    }
  }

  String _projectSnippet(Project project) {
    final main = project.file(project.mainFile);
    if (main == null || main.isBinary) return 'No readable main file.';
    final lines = main.content.split('\n').map((rawLine) => rawLine.trim()).where((rawLine) => rawLine.isNotEmpty);
    final prose = <String>[];
    for (final rawLine in lines) {
      if (rawLine.startsWith(r'\') || rawLine.startsWith('%') || rawLine.startsWith('}')) continue;
      final cleaned = rawLine
          .replaceAll(RegExp(r'\$[^$]*\$'), '')
          .replaceAll(RegExp(r'\\[A-Za-z]+\*?(?:\[[^\]]*\])?\{([^}]*)\}'), r'$1')
          .replaceAll(RegExp(r'\\[A-Za-z]+'), '')
          .replaceAll(RegExp(r'[{}~]'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (cleaned.length >= 24) prose.add(cleaned);
      if (prose.length >= 2) break;
    }
    if (prose.isEmpty) return 'A clean LaTeX source, ready for your first sentence.';
    final text = prose.join(' ');
    return text.length > 170 ? '${text.substring(0, 167)}…' : text;
  }

  Component _templateCard(ProjectTemplate template) {
    final tile = _tileClass(template.id);
    return article(
      classes: 'template-card',
      attributes: {'data-testid': 'template-card-${template.id}'},
      [
        div(classes: 'template-preview template-preview-${template.id}', [
          div(classes: 'template-paper', [
            div(classes: 'template-paper-band $tile', []),
            if (template.id == 'two-column')
              div(classes: 'tp-columns', [
                for (var col = 0; col < 2; col++)
                  div(classes: 'tp-col', [
                    const Component.element(tag: 'div', classes: 'tp-title'),
                    const Component.element(tag: 'div', classes: 'tp-line w-90'),
                    const Component.element(tag: 'div', classes: 'tp-line w-70'),
                    const Component.element(tag: 'div', classes: 'tp-line w-80'),
                    const Component.element(tag: 'div', classes: 'tp-line w-60'),
                    const Component.element(tag: 'div', classes: 'tp-eq'),
                    const Component.element(tag: 'div', classes: 'tp-line w-90'),
                    const Component.element(tag: 'div', classes: 'tp-line w-75'),
                  ]),
              ])
            else ...[
              if (template.id == 'letter') const Component.element(tag: 'div', classes: 'tp-address'),
              const Component.element(tag: 'div', classes: 'tp-title'),
              const Component.element(tag: 'div', classes: 'tp-line w-90'),
              const Component.element(tag: 'div', classes: 'tp-line w-75'),
              const Component.element(tag: 'div', classes: 'tp-line w-85'),
              if (template.id == 'research' || template.id == 'sample')
                const Component.element(tag: 'div', classes: 'tp-figure'),
              if (template.id == 'problemset') const Component.element(tag: 'div', classes: 'tp-eq'),
              if (template.id == 'resume') ...[
                const Component.element(tag: 'div', classes: 'tp-rule'),
                const Component.element(tag: 'div', classes: 'tp-line w-90'),
                const Component.element(tag: 'div', classes: 'tp-line w-80'),
                const Component.element(tag: 'div', classes: 'tp-rule'),
                const Component.element(tag: 'div', classes: 'tp-line w-75'),
                const Component.element(tag: 'div', classes: 'tp-line w-85'),
              ],
              const Component.element(tag: 'div', classes: 'tp-line w-80'),
              const Component.element(tag: 'div', classes: 'tp-line w-60'),
            ],
          ]),
          span(classes: 'template-tagline', [Component.text(template.tagline)]),
        ]),
        div(classes: 'template-body', [
          div(classes: 'template-title-row', [
            span(classes: 'template-icon $tile', [Icon(template.icon, size: 15)]),
            h3([Component.text(template.name)]),
          ]),
          p(classes: 'template-desc', [Component.text(template.description)]),
          button(
            classes: 'btn btn-outline btn-sm template-use',
            attributes: {
              'type': 'button',
              'data-testid': 'template-use-${template.id}',
              'aria-label': 'Use ${template.name} template',
            },
            onClick: () => _createFromTemplate(template),
            [Component.text('Use template'), const Icon('arrowRight', size: 14)],
          ),
        ]),
      ],
    );
  }

  Component _deleteModal(Project project) {
    return ModalShell(
      title: 'Delete project?',
      onClose: () {
        _deleteTarget.value = null;
      },
      size: 'sm',
      testId: 'delete-project-modal',
      children: [
        p(classes: 'modal-copy', [
          Component.text(
            '"${project.name}" and its files, chats, and snapshots will be removed from this browser. This cannot be undone.',
          ),
        ]),
        div(classes: 'modal-actions', [
          button(
            classes: 'btn btn-outline',
            attributes: {'type': 'button', 'data-testid': 'cancel-delete-project'},
            onClick: () {
              _deleteTarget.value = null;
            },
            [Component.text('Cancel')],
          ),
          button(
            classes: 'btn btn-danger',
            attributes: {'type': 'button', 'data-testid': 'confirm-delete-project'},
            onClick: () {
              final name = project.name;
              _controller.deleteProject(project.id);
              _deleteTarget.value = null;
              _controller.showToast('Deleted "$name"');
            },
            [const Icon('trash', size: 15), Component.text('Delete project')],
          ),
        ]),
      ],
    );
  }
}
