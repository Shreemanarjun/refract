import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

Component mainEl(List<Component> children, {String? id, String? classes}) =>
    Component.element(tag: 'main', id: id, classes: classes, children: children);
