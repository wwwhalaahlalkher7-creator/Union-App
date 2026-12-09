import 'package:material_ui/material_ui.dart';

import '../../core/di/app_dependencies.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/design_tokens.dart';
import '../../data/models/content_item.dart';
import '../../data/repositories/content_repository.dart';
import '../../shared/widgets/app_card.dart';
import '../../shared/widgets/app_section.dart';
import '../../shared/widgets/app_state_view.dart';
import '../../shared/widgets/responsive_content.dart';
import '../../shared/widgets/list_skeleton.dart';

class ContentListScreen extends StatefulWidget {
  const ContentListScreen({
    required this.titleKey,
    required this.loader,
    required this.icon,
    super.key,
  });

  final String titleKey;
  final Future<List<ContentItem>> Function(ContentRepository) loader;
  final IconData icon;

  @override
  State<ContentListScreen> createState() => _ContentListScreenState();
}

class _ContentListScreenState extends State<ContentListScreen> {
  late final ContentRepository _repository = AppDependencies.instance.content;
  late Future<List<ContentItem>> _future = widget.loader(_repository);

  void _retry() => setState(() => _future = widget.loader(_repository));

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.t(widget.titleKey)),
        actions: [
          IconButton(
            tooltip: l10n.t('refresh'),
            onPressed: _retry,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ResponsiveContent(
        padding: EdgeInsets.zero,
        child: FutureBuilder<List<ContentItem>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsetsDirectional.fromSTEB(14, 14, 14, 30),
                children: const [ContentCardSkeleton(count: 3)],
              );
            }

            if (snapshot.hasError) {
              final error = snapshot.error;
              final retryable = error is ApiException ? error.retryable : true;
              return AppStateView.error(
                icon: error is ApiException && error.kind == ApiErrorKind.server
                    ? Icons.cloud_off_outlined
                    : Icons.wifi_off_outlined,
                message: error is ApiException
                    ? error.message
                    : l10n.t('connectionFailed'),
                retry: retryable ? _retry : null,
              );
            }

            final items = snapshot.data ?? const <ContentItem>[];
            if (items.isEmpty) {
              return AppStateView.empty(
                icon: widget.icon,
                message: l10n.t('noData'),
              );
            }

            return RefreshIndicator(
              onRefresh: () async {
                final future = widget.loader(_repository);
                setState(() => _future = future);
                await future;
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsetsDirectional.fromSTEB(
                  DesignTokens.space16,
                  DesignTokens.space12,
                  DesignTokens.space16,
                  DesignTokens.space32,
                ),
                children: [
                  AppSection(
                    title: l10n.t(widget.titleKey),
                    subtitle: l10n.t('publishedByAssociation'),
                    child: Column(
                      children: [
                        for (final item in items)
                          Padding(
                            padding: const EdgeInsets.only(bottom: DesignTokens.space12),
                            child: AppCard(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  CircleAvatar(
                                    backgroundColor: Theme.of(context)
                                        .colorScheme
                                        .primaryContainer,
                                    child: Icon(
                                      widget.icon,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onPrimaryContainer,
                                    ),
                                  ),
                                  const SizedBox(width: DesignTokens.space12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.title.isEmpty
                                              ? l10n.t('noData')
                                              : item.title,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        if (item.summary?.isNotEmpty == true) ...[
                                          const SizedBox(height: DesignTokens.space6),
                                          Text(
                                            item.summary!,
                                            maxLines: 5,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
