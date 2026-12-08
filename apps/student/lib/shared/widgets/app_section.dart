import 'package:material_ui/material_ui.dart';

import '../../core/theme/design_tokens.dart';

class AppSection extends StatelessWidget {
  const AppSection({
    required this.title,
    this.subtitle,
    this.action,
    required this.child,
    super.key,
  });

  final String title;
  final String? subtitle;
  final Widget? action;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    Widget heading() => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: text.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -.2,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: DesignTokens.space4),
              Text(
                subtitle!,
                style: text.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
            ],
          ],
        );

    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < DesignTokens.compactWidth;
        final header = action == null
            ? heading()
            : narrow
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      heading(),
                      const SizedBox(height: DesignTokens.space8),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: action!,
                      ),
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(child: heading()),
                      const SizedBox(width: DesignTokens.space12),
                      action!,
                    ],
                  );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: DesignTokens.space12),
            child,
          ],
        );
      },
    );
  }
}
