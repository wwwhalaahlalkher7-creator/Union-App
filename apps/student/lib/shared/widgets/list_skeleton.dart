import 'package:material_ui/material_ui.dart';

import '../../core/theme/design_tokens.dart';
import 'responsive_content.dart';

class ListSkeleton extends StatelessWidget {
  const ListSkeleton({super.key, this.count = 4});

  final int count;

  @override
  Widget build(BuildContext context) {
    return ResponsiveContent(
      padding: const EdgeInsetsDirectional.fromSTEB(
        DesignTokens.space16,
        DesignTokens.space12,
        DesignTokens.space16,
        DesignTokens.space32,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ShimmerBox(width: double.infinity, height: 50),
          const SizedBox(height: DesignTokens.space16),
          for (var i = 0; i < count; i++) ...[
            const ShimmerBox(
              width: double.infinity,
              height: 96,
              radius: DesignTokens.radius16,
            ),
            if (i != count - 1)
              const SizedBox(height: DesignTokens.space12),
          ],
        ],
      ),
    );
  }
}
