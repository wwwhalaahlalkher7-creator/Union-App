import 'package:material_ui/material_ui.dart';

/// Lightweight placeholders that preserve list geometry while data loads.
/// Static blocks deliberately avoid extra animation work on admin screens.
class AdminListSkeleton extends StatelessWidget {
  const AdminListSkeleton({super.key, this.count = 4, this.withLeading = true});

  final int count;
  final bool withLeading;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          for (var index = 0; index < count; index++) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    if (withLeading) ...[
                      const _Block(width: 42, height: 42, radius: 14),
                      const SizedBox(width: 12),
                    ],
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _Block(width: 190, height: 13),
                          SizedBox(height: 9),
                          _Block(width: 260, height: 9),
                          SizedBox(height: 7),
                          _Block(width: 130, height: 9),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    const _Block(width: 28, height: 28, radius: 14),
                  ],
                ),
              ),
            ),
            if (index != count - 1) const SizedBox(height: 10),
          ],
        ],
      );
}

class AdminTableSkeleton extends StatelessWidget {
  const AdminTableSkeleton({super.key, this.rows = 5});

  final int rows;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 14),
            child: Row(
              children: [
                Expanded(child: _Block(width: double.infinity, height: 13)),
                SizedBox(width: 16),
                _Block(width: 64, height: 13),
              ],
            ),
          ),
          for (var index = 0; index < rows; index++) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(13),
                child: Row(
                  children: [
                    const _Block(width: 36, height: 36, radius: 10),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _Block(width: 170, height: 12),
                          SizedBox(height: 8),
                          _Block(width: 110, height: 9),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    const _Block(width: 58, height: 24, radius: 12),
                  ],
                ),
              ),
            ),
            if (index != rows - 1) const SizedBox(height: 8),
          ],
        ],
      );
}

class _Block extends StatelessWidget {
  const _Block({required this.width, required this.height, this.radius = 7});

  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(radius),
        ),
      );
}
