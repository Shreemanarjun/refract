import 'package:jaspr/jaspr.dart';
import 'package:signals_core/signals_core.dart';

/// Jaspr [State] whose rebuilds are driven by Signals.
///
/// Subclasses keep mutable state in [Signal] fields, read every signal that
/// affects rendering inside [trackSignals], and never call `setState` directly.
abstract class SignalState<T extends StatefulComponent> extends State<T> {
  void Function()? _renderEffect;
  bool _firstEffectRun = true;

  /// Initialize signals and kick off loading before the first build.
  void initSignalState() {}

  /// Read every signal that should trigger a rebuild.
  void trackSignals();

  /// Release timers, channels, and other resources.
  void disposeSignalState() {}

  @override
  void initState() {
    super.initState();
    initSignalState();
    _renderEffect = effect(() {
      trackSignals();
      if (!_firstEffectRun && mounted) setState(() {});
      _firstEffectRun = false;
    });
  }

  @override
  void dispose() {
    _renderEffect?.call();
    _renderEffect = null;
    disposeSignalState();
    super.dispose();
  }
}
