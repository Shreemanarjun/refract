import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import 'components/icon.dart';
import 'components/settings_modal.dart';
import 'pages/editor_page.dart';
import 'pages/landing_page.dart';
import 'pages/projects_page.dart';
import 'pages/share_page.dart';
import 'state/app_controller.dart';

class App extends StatefulComponent {
  const App({super.key});

  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> {
  late final AppController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AppController()..init();
    _controller.addListener(_onControllerChanged);
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Component build(BuildContext context) {
    final controller = _controller;
    final route = controller.route;
    Component page;
    switch (route.page) {
      case 'landing':
        page = LandingPage(
          isDark: controller.settings.isDark,
          hasProjects: controller.projects.isNotEmpty,
          onOpenWorkspace: controller.openProjects,
          onOpenTemplates: controller.openProjects,
          onToggleTheme: () => controller.updateSettings(
            controller.settings.copyWith(theme: controller.settings.isDark ? 'light' : 'dark'),
          ),
        );
      case 'projects':
        page = ProjectsPage(controller: controller);
      case 'project':
        final id = route.projectId;
        page = id == null || id.isEmpty
            ? _NotFound(controller: controller)
            : EditorPage(key: ValueKey('editor-$id'), controller: controller, projectId: id);
      case 'share':
        final code = route.shareCode;
        page = code == null || code.isEmpty
            ? _NotFound(controller: controller)
            : SharePage(key: ValueKey('share-$code'), controller: controller, code: code);
      default:
        page = _NotFound(controller: controller);
    }
    return div(classes: 'app-shell', [
      page,
      if (controller.settingsOpen) SettingsModal(controller: controller),
      if (controller.toast != null) _toast(controller, controller.toast!),
    ]);
  }

  Component _toast(AppController controller, ToastData toast) {
    final icon = switch (toast.kind) {
      'error' => 'alert',
      'success' => 'circleCheck',
      _ => 'info',
    };
    return div(classes: 'toast-host', attributes: {'aria-live': 'polite'}, [
      div(classes: 'toast toast-${toast.kind}', attributes: {'role': 'status', 'data-testid': 'toast'}, [
        Icon(icon, size: 16),
        span(classes: 'toast-text', [Component.text(toast.message)]),
        button(
          classes: 'toast-close',
          attributes: {'type': 'button', 'aria-label': 'Dismiss notification'},
          onClick: controller.dismissToast,
          [const Icon('close', size: 14)],
        ),
      ]),
    ]);
  }
}

class _NotFound extends StatelessComponent {
  const _NotFound({required this.controller});

  final AppController controller;

  @override
  Component build(BuildContext context) {
    return div(classes: 'notfound-page', [
      div(classes: 'notfound-card', [
        const Icon('search', size: 30),
        h1([Component.text('That page drifted out of view')]),
        p([Component.text('The link may be old, or the route does not exist in this workspace.')]),
        div(classes: 'modal-actions', [
          button(
            classes: 'btn btn-outline',
            attributes: {'type': 'button'},
            onClick: controller.openLanding,
            [const Icon('arrowLeft', size: 15), Component.text('Back to home')],
          ),
          button(
            classes: 'btn btn-primary',
            attributes: {'type': 'button'},
            onClick: controller.openProjects,
            [Component.text('Open workspace'), const Icon('arrowRight', size: 15)],
          ),
        ]),
      ]),
    ]);
  }
}
