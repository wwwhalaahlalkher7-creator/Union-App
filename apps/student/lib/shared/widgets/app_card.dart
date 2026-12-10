import 'package:material_ui/material_ui.dart';

import '../../core/theme/design_tokens.dart';
import 'app_haptics.dart';

/// Shared surface primitive used throughout the app.
///
/// Interactive cards intentionally expose one clear tap target and provide
/// pressed feedback without introducing custom shadows or gradients.
class AppCard extends StatefulWidget {
  const AppCard({
    required this.child,
    this.padding,
    this.onTap,
    this.margin,
    this.semanticLabel,
    this.borderColor,
    this.hapticOnTap = false,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? margin;
  final String? semanticLabel;
  final Color? borderColor;
  final bool hapticOnTap;

  @override
  State<AppCard> createState() => _AppCardState();
}

class _AppCardState extends State<AppCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final card = Card(
      margin: widget.margin ?? EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      color: context.colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignTokens.radius16),
        side: BorderSide(
          color: widget.borderColor ?? context.colors.outlineVariant.withValues(alpha: .82),
        ),
      ),
      child: Padding(
        padding: widget.padding ?? const EdgeInsets.all(DesignTokens.space16),
        child: widget.child,
      ),
    );

    if (widget.onTap == null) return card;

    return Semantics(
      button: true,
      label: widget.semanticLabel,
      child: AnimatedScale(
        scale: _pressed ? (reduceMotion ? .996 : .985) : 1,
        duration: reduceMotion ? const Duration(milliseconds: 180) : DesignTokens.fast,
        curve: Curves.easeOut,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () {
              if (widget.hapticOnTap) AppHaptics.selection();
              widget.onTap?.call();
            },
            onHighlightChanged: (value) {
              if (mounted) setState(() => _pressed = value);
            },
            child: card,
          ),
        ),
      ),
    );
  }
}
