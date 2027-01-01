import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

class RefractMark extends StatelessComponent {
  const RefractMark({super.key, this.size = 32});

  final double size;

  @override
  Component build(BuildContext context) {
    return Component.element(
      tag: 'svg',
      classes: 'brand-mark',
      attributes: {
        'viewBox': '0 0 36 36',
        'width': size.toStringAsFixed(1),
        'height': size.toStringAsFixed(1),
        'fill': 'none',
        'aria-hidden': 'true',
      },
      children: [
        Component.element(
          tag: 'path',
          attributes: {
            'd': 'M17.5 4.5 31.5 30H3.5L17.5 4.5Z',
            'stroke': 'currentColor',
            'stroke-width': '2.1',
            'stroke-linejoin': 'round',
          },
        ),
        Component.element(
          tag: 'path',
          attributes: {
            'd': 'M0 18.5h13.4',
            'stroke': '#ff7a59',
            'stroke-width': '2.2',
            'stroke-linecap': 'round',
          },
        ),
        Component.element(
          tag: 'path',
          attributes: {
            'd': 'M13.4 18.5 25 18.5',
            'stroke': '#ffd166',
            'stroke-width': '2.2',
            'stroke-linecap': 'round',
          },
        ),
        Component.element(
          tag: 'path',
          attributes: {
            'd': 'M25 18.5 36 11',
            'stroke': '#ff7a59',
            'stroke-width': '2.2',
            'stroke-linecap': 'round',
          },
        ),
        Component.element(
          tag: 'path',
          attributes: {
            'd': 'M25 18.5h11',
            'stroke': '#2dd4bf',
            'stroke-width': '2.2',
            'stroke-linecap': 'round',
          },
        ),
        Component.element(
          tag: 'path',
          attributes: {
            'd': 'M25 18.5 36 26',
            'stroke': '#6d5efc',
            'stroke-width': '2.2',
            'stroke-linecap': 'round',
          },
        ),
      ],
    );
  }
}

class Brand extends StatelessComponent {
  const Brand({super.key, this.onClick, this.compact = false, this.light = false});

  final void Function()? onClick;
  final bool compact;
  final bool light;

  @override
  Component build(BuildContext context) {
    final content = [
      const RefractMark(size: 30),
      if (!compact) Component.text('Refract'),
    ];
    final classes = ['brand', if (light) 'brand-light'];
    if (onClick == null) {
      return div(classes: classes.join(' '), content);
    }
    return Component.element(
      tag: 'button',
      classes: classes.join(' '),
      attributes: {'type': 'button', 'aria-label': 'Refract home'},
      events: {
        'click': (_) => onClick!(),
      },
      children: content,
    );
  }
}
