import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Unified transitions: tabs fade, detail pages fade and slide in.
CustomTransitionPage<void> appPage(GoRouterState state, Widget child, {bool tab = false}) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    transitionDuration: Duration(milliseconds: tab ? 220 : 300),
    reverseTransitionDuration: Duration(milliseconds: tab ? 180 : 240),
    child: child,
    transitionsBuilder: (context, animation, _, child) {
      final fade = FadeTransition(
        opacity: animation.drive(CurveTween(curve: Curves.easeOut)),
        child: child,
      );
      if (tab || MediaQuery.disableAnimationsOf(context)) return fade;
      final rtl = Directionality.of(context) == TextDirection.rtl;
      return SlideTransition(
        position: animation.drive(Tween(begin: Offset(rtl ? -0.08 : 0.08, 0), end: Offset.zero)
            .chain(CurveTween(curve: Curves.easeOutCubic))),
        child: fade,
      );
    },
  );
}
