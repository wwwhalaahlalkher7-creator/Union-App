import 'package:material_ui/material_ui.dart';

import '../../core/theme/design_tokens.dart';
import 'responsive_content.dart';
import 'app_card.dart';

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

/// Skeleton shaped like a downloadable course material row.
class MaterialRowSkeleton extends StatelessWidget {
  const MaterialRowSkeleton({super.key, this.count = 1});

  final int count;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          for (var i = 0; i < count; i++) ...[
            AppCardSkeletonRow(
              leading: const ShimmerBox(width: 42, height: 42, radius: 12),
              lines: const [double.infinity, 150, 92],
              trailing: const ShimmerBox(width: 40, height: 36, radius: 18),
            ),
            if (i != count - 1) const SizedBox(height: DesignTokens.space12),
          ],
        ],
      );
}

/// Skeleton shaped like a day/lecture row in the weekly schedule.
class ScheduleRowSkeleton extends StatelessWidget {
  const ScheduleRowSkeleton({super.key, this.count = 1});

  final int count;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          for (var i = 0; i < count; i++) ...[
            AppCardSkeletonRow(
              leading: const ShimmerBox(width: 52, height: 58, radius: 13),
              lines: const [double.infinity, 180, 120],
              trailing: const ShimmerBox(width: 54, height: 24, radius: 12),
              height: 94,
            ),
            if (i != count - 1) const SizedBox(height: DesignTokens.space10),
          ],
        ],
      );
}

/// Skeleton for news, announcements, achievements and other content cards.
class ContentCardSkeleton extends StatelessWidget {
  const ContentCardSkeleton({super.key, this.count = 1, this.withImage = true});

  final int count;
  final bool withImage;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          for (var i = 0; i < count; i++) ...[
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (withImage) ...[
                    const ShimmerBox(width: double.infinity, height: 148, radius: 13),
                    const SizedBox(height: 12),
                  ],
                  const ShimmerBox(width: double.infinity, height: 15),
                  const SizedBox(height: 9),
                  const ShimmerBox(width: double.infinity, height: 10),
                  const SizedBox(height: 7),
                  const ShimmerBox(width: 190, height: 10),
                  const SizedBox(height: 13),
                  const Row(
                    children: [
                      ShimmerBox(width: 62, height: 24, radius: 12),
                      SizedBox(width: 8),
                      ShimmerBox(width: 62, height: 24, radius: 12),
                    ],
                  ),
                ],
              ),
            ),
            if (i != count - 1) const SizedBox(height: DesignTokens.space12),
          ],
        ],
      );
}

class ProfileHeaderSkeleton extends StatelessWidget {
  const ProfileHeaderSkeleton({super.key});

  @override
  Widget build(BuildContext context) => AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const ShimmerBox(width: 88, height: 88, radius: 44),
            const SizedBox(height: 12),
            const ShimmerBox(width: 176, height: 16),
            const SizedBox(height: 8),
            const ShimmerBox(width: 118, height: 11),
            const SizedBox(height: 16),
            const Row(
              children: [
                Expanded(child: ShimmerBox(width: double.infinity, height: 52)),
                SizedBox(width: 8),
                Expanded(child: ShimmerBox(width: double.infinity, height: 52)),
              ],
            ),
          ],
        ),
      );
}

class SettingsGroupSkeleton extends StatelessWidget {
  const SettingsGroupSkeleton({super.key, this.rows = 4});

  final int rows;

  @override
  Widget build(BuildContext context) => AppCard(
        child: Column(
          children: [
            for (var i = 0; i < rows; i++) ...[
              const Row(
                children: [
                  ShimmerBox(width: 36, height: 36, radius: 10),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ShimmerBox(width: 168, height: 12),
                        SizedBox(height: 7),
                        ShimmerBox(width: 220, height: 9),
                      ],
                    ),
                  ),
                  SizedBox(width: 14),
                  ShimmerBox(width: 38, height: 22, radius: 11),
                ],
              ),
              if (i != rows - 1) const Divider(height: 22),
            ],
          ],
        ),
      );
}

class AppCardSkeletonRow extends StatelessWidget {
  const AppCardSkeletonRow({
    required this.leading,
    required this.lines,
    this.trailing,
    this.height,
    super.key,
  });

  final Widget leading;
  final List<double> lines;
  final Widget? trailing;
  final double? height;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: AppCard(
          child: Row(
            children: [
              leading,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < lines.length; i++) ...[
                      ShimmerBox(width: lines[i], height: i == 0 ? 13 : 9),
                      if (i != lines.length - 1) const SizedBox(height: 7),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 10),
                trailing!,
              ],
            ],
          ),
        ),
      );
}
