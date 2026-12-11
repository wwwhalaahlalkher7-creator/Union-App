import 'package:material_ui/material_ui.dart';

import '../../core/localization/app_localizations.dart';

@immutable
class ProfileCoverOption {
  const ProfileCoverOption({required this.id, required this.asset, required this.labelKey});

  final String id;
  final String asset;
  final String labelKey;
}

/// Stable cover identifiers are stored in D1; the actual artwork is bundled
/// with every app build so profile headers never consume per-student R2 space.
abstract final class ProfileCovers {
  static const List<ProfileCoverOption> options = [
    ProfileCoverOption(id: 'blueprint', asset: 'assets/images/profile_covers/blueprint.webp', labelKey: 'profileCoverBlueprint'),
    ProfileCoverOption(id: 'emerald', asset: 'assets/images/profile_covers/emerald.webp', labelKey: 'profileCoverEmerald'),
    ProfileCoverOption(id: 'sunset', asset: 'assets/images/profile_covers/sunset.webp', labelKey: 'profileCoverSunset'),
    ProfileCoverOption(id: 'violet', asset: 'assets/images/profile_covers/violet.webp', labelKey: 'profileCoverViolet'),
    ProfileCoverOption(id: 'sand', asset: 'assets/images/profile_covers/sand.webp', labelKey: 'profileCoverSand'),
    ProfileCoverOption(id: 'ocean', asset: 'assets/images/profile_covers/ocean.webp', labelKey: 'profileCoverOcean'),
    ProfileCoverOption(id: 'graphite', asset: 'assets/images/profile_covers/graphite.webp', labelKey: 'profileCoverGraphite'),
    ProfileCoverOption(id: 'olive', asset: 'assets/images/profile_covers/olive.webp', labelKey: 'profileCoverOlive'),
  ];

  static ProfileCoverOption byId(String? id) {
    return options.firstWhere(
      (option) => option.id == id,
      orElse: () => options.first,
    );
  }
}

class ProfileCoverImage extends StatelessWidget {
  const ProfileCoverImage({super.key, required this.coverId, this.fit = BoxFit.cover});

  final String coverId;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final cover = ProfileCovers.byId(coverId);
    return Image.asset(
      cover.asset,
      fit: fit,
      errorBuilder: (context, error, stackTrace) => ColoredBox(
        color: Theme.of(context).colorScheme.primaryContainer,
        child: Center(
          child: Icon(
            Icons.landscape_rounded,
            size: 42,
            color: Theme.of(context).colorScheme.onPrimaryContainer,
          ),
        ),
      ),
    );
  }
}

class ProfileCoverPicker extends StatelessWidget {
  const ProfileCoverPicker({super.key, required this.selectedId});

  final String selectedId;

  static Future<String?> show(BuildContext context, String selectedId) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ProfileCoverPicker(selectedId: selectedId),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.t('profileChooseCover'),
              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 14),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: ProfileCovers.options.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 2.1,
              ),
              itemBuilder: (context, index) {
                final option = ProfileCovers.options[index];
                final selected = option.id == selectedId;
                return Semantics(
                  button: true,
                  selected: selected,
                  label: l10n.t(option.labelKey),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(15),
                    onTap: () => Navigator.of(context).pop(option.id),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(15),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ProfileCoverImage(coverId: option.id),
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: Container(
                              height: 34,
                              color: Colors.black.withValues(alpha: .42),
                              alignment: Alignment.center,
                              child: Text(
                                l10n.t(option.labelKey),
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12),
                              ),
                            ),
                          ),
                          if (selected)
                            PositionedDirectional(
                              top: 7,
                              end: 7,
                              child: DecoratedBox(
                                decoration: BoxDecoration(color: colors.primary, shape: BoxShape.circle),
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Icon(Icons.check_rounded, size: 16, color: colors.onPrimary),
                                ),
                              ),
                            ),
                          if (selected)
                            DecoratedBox(
                              decoration: BoxDecoration(
                                border: Border.all(color: colors.primary, width: 3),
                                borderRadius: BorderRadius.circular(15),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
