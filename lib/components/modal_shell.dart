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
    return div(classes: 'modal-root', [
      div(classes: 'modal-backdrop', events: {'click': (_) => onClose()}, []),
      div(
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
        [
          div(classes: 'modal-head', [
            div(classes: 'modal-head-text', [
              h2(classes: 'modal-title', [Component.text(title)]),
              if (subtitle != null) p(classes: 'modal-subtitle', [Component.text(subtitle!)]),
            ]),
            button(
              classes: 'icon-btn',
              attributes: {'type': 'button', 'aria-label': 'Close dialog'},
              onClick: onClose,
              [const Icon('close', size: 18)],
            ),
          ]),
          div(classes: 'modal-body', children),
        ],
      ),
    ]);
  }
}
