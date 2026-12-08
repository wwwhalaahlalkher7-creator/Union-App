import 'package:material_ui/material_ui.dart';

import '../../core/localization/app_localizations.dart';
import '../../core/theme/design_tokens.dart';

/// Consistent loading, empty, and recoverable error presentation for screens.
class AppStateView extends StatelessWidget {
  const AppStateView.loading({
    this.message,
    this.compact = false,
    super.key,
  })  : kind = AppStateViewKind.loading,
        icon = null,
        title = null,
        retry = null;

  const AppStateView.empty({
    required this.icon,
    required this.message,
    this.title,
    this.compact = false,
    super.key,
  })  : kind = AppStateViewKind.empty,
        retry = null;

  const AppStateView.error({
    required this.icon,
    required this.message,
    this.title,
    this.retry,
    this.compact = false,
    super.key,
  }) : kind = AppStateViewKind.error;

  final AppStateViewKind kind;
  final IconData? icon;
  final String? title;
  final String? message;
  final VoidCallback? retry;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isError = kind == AppStateViewKind.error;

    final Widget content;
    if (kind == AppStateViewKind.loading) {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          if (message != null) ...[
            const SizedBox(height: DesignTokens.space16),
            Text(message!, textAlign: TextAlign.center),
          ],
        ],
      );
    } else {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon ?? Icons.info_outline_rounded,
            size: 48,
            color: isError ? colors.error : colors.primary,
          ),
          if (title != null) ...[
            const SizedBox(height: DesignTokens.space12),
            Text(
              title!,
              textAlign: TextAlign.center,
              style: textTheme.titleMedium,
            ),
          ],
          if (message != null) ...[
            SizedBox(
              height: title == null
                  ? DesignTokens.space12
                  : DesignTokens.space8,
            ),
            Text(
              message!,
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
          if (retry != null) ...[
            const SizedBox(height: DesignTokens.space16),
            FilledButton.icon(
              onPressed: retry,
              icon: const Icon(Icons.refresh_rounded),
              label: Text(AppLocalizations.of(context).t('retry')),
            ),
          ],
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final padding = EdgeInsets.all(
          compact ? DesignTokens.space16 : DesignTokens.space24,
        );
        final constrainedContent = ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(padding: padding, child: content),
        );

        return Semantics(
          liveRegion: isError,
          child: Center(
            child: constraints.maxHeight.isFinite
                ? SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    child: constrainedContent,
                  )
                : constrainedContent,
          ),
        );
      },
    );
  }
}

enum AppStateViewKind { loading, empty, error }
