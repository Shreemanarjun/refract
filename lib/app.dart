import 'dart:async';

import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import 'components/brand.dart';
import 'components/icon.dart';
import 'components/version_badge.dart';
import 'components/settings_modal.dart';
import 'pages/editor_page.dart';
import 'pages/landing_page.dart';
import 'pages/projects_page.dart';
import 'pages/share_page.dart';
import 'state/app_controller.dart';
import 'state/signal_state.dart';

class App extends StatefulComponent {
  const App({super.key});

  @override
  State<App> createState() => _AppState();
}

class _AppState extends SignalState<App> {
  final AppController _controller = AppController();

  @override
  void initSignalState() {
    unawaited(_controller.init());
  }

  @override
  void trackSignals() {
    _controller.ready.value;
    _controller.route.value;
    _controller.settings.value;
    _controller.settingsOpen.value;
    _controller.toast.value;
    _controller.hasProjects.value;
  }

  @override
  void disposeSignalState() {
    _controller.dispose();
  }

  @override
  Component build(BuildContext context) {
    final controller = _controller;
    if (!controller.ready.value) {
      return div(classes: 'app-boot', [
        const RefractMark(size: 44),
        p([Component.text('Unlocking your encrypted workspace…')]),
        const VersionBadge(),
      ]);
    }
    final route = controller.route.value;
    final settings = controller.settings.value;
    Component page;
    switch (route.page) {
      case 'landing':
        page = LandingPage(
          isDark: settings.isDark,
          hasProjects: controller.hasProjects.value,
          onOpenWorkspace: controller.openProjects,
          onOpenTemplates: controller.openProjects,
          onToggleTheme: () => controller.updateSettings(
            settings.copyWith(theme: settings.isDark ? 'light' : 'dark'),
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
      if (controller.settingsOpen.value) SettingsModal(controller: controller),
      if (controller.toast.value != null) _toast(controller, controller.toast.value!),
    ]);
  }

  Component _toast(AppController controller, ToastData toast) {
    final icon = switch (toast.kind) {
      'error' => 'alert',
      'success' => 'circleCheck',
      _ => 'info',
    };
    return div(
      classes: 'toast-host',
      attributes: {'aria-live': 'polite'},
      [
        div(
          classes: 'toast toast-${toast.kind}',
          attributes: {'role': 'status', 'data-testid': 'toast'},
          [
            Icon(icon, size: 16),
            span(classes: 'toast-text', [Component.text(toast.message)]),
            button(
              classes: 'toast-close',
              attributes: {'type': 'button', 'aria-label': 'Dismiss notification'},
              onClick: controller.dismissToast,
              [const Icon('close', size: 14)],
            ),
          ],
        ),
      ],
    );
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
