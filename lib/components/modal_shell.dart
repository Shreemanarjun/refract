import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import 'icon.dart';

class ModalShell extends StatelessComponent {
  const ModalShell({
    super.key,
    required this.title,
    required this.onClose,
    required this.children,
    this.subtitle,
    this.size = 'md',
    this.testId,
  });

  final String title;
  final String? subtitle;
  final VoidCallback onClose;
  final List<Component> children;
  final String size;
  final String? testId;

  @override
  Component build(BuildContext context) {
    return div([
      div([], classes: 'modal-backdrop', events: {'click': (_) => onClose()}),
      div(
        [
          div([
            div([
              h2([Component.text(title)], classes: 'modal-title'),
              if (subtitle != null) p([Component.text(subtitle!)], classes: 'modal-subtitle'),
            ], classes: 'modal-head-text'),
            button(
              [const Icon('close', size: 18)],
              classes: 'icon-btn',
              attributes: {'type': 'button', 'aria-label': 'Close dialog'},
              onClick: onClose,
            ),
          ], classes: 'modal-head'),
          div(classes: 'modal-body', children),
        ],
        classes: 'modal-panel modal-$size',
        attributes: {
          'role': 'dialog',
          'aria-modal': 'true',
          'aria-label': title,
          if (testId != null) 'data-testid': testId!,
        },
        events: {
          'click': (event) => event.stopPropagation(),
        },
      ),
    ], classes: 'modal-root');
  }
}
