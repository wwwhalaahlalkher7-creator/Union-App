import 'package:flutter/widgets.dart';

class EinoImmersiveSurfaces {
  EinoImmersiveSurfaces._();

  static final ValueNotifier<int> activeCount = ValueNotifier<int>(0);

  static void enter() => activeCount.value = activeCount.value + 1;
  static void leave() => activeCount.value = (activeCount.value - 1).clamp(0, 20).toInt();
}

typedef EinoNavigationHandler = Future<void> Function({
  BuildContext? sourceContext,
  required String source,
});

/// Gives pages inside TrinexShell access to the same animated Eino launcher
/// used by the floating assistant button.
class EinoNavigationScope extends InheritedWidget {
  const EinoNavigationScope({
    required this.onOpen,
    required super.child,
    super.key,
  });

  final EinoNavigationHandler onOpen;

  static EinoNavigationScope? maybeOf(BuildContext context) =>
      context.getElementForInheritedWidgetOfExactType<EinoNavigationScope>()
          ?.widget as EinoNavigationScope?;

  Future<void> open({BuildContext? sourceContext, required String source}) =>
      onOpen(sourceContext: sourceContext, source: source);

  @override
  bool updateShouldNotify(EinoNavigationScope oldWidget) =>
      onOpen != oldWidget.onOpen;
}
