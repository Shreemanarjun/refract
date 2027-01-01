import 'package:jaspr/client.dart';
import 'package:web/web.dart' as web;

import 'app.dart';

void main() {
  runApp(const App());
  web.document.getElementById('boot-splash')?.remove();
}
