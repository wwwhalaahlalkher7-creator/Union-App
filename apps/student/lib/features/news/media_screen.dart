import 'package:material_ui/material_ui.dart';
import 'package:showcaseview/showcaseview.dart';
import '../../shared/widgets/eino_tour_targets.dart';
import 'package:go_router/go_router.dart';
import 'package:skeletonizer/skeletonizer.dart';
import '../../shared/widgets/trinex_refresh.dart';
import '../../core/errors/error_message.dart';
import '../../core/localization/app_localizations.dart';
import '../../data/models/content_item.dart';
import '../../data/repositories/content_repository.dart';
import '../../core/di/app_dependencies.dart';
import '../../shared/widgets/trinex_skeleton.dart';
import '../../shared/widgets/lightweight_entry.dart';
import 'media_card.dart';

class MediaScreen extends StatefulWidget {
  const MediaScreen({this.initialTab = 0, super.key});
  final int initialTab;

  @override
  State<MediaScreen> createState() => _MediaScreenState();
}

class _MediaScreenState extends State<MediaScreen> with SingleTickerProviderStateMixin {
  late final ContentRepository _repo = AppDependencies.instance.content;
  late final TabController _tabs = TabController(
    length: 3,
    initialIndex: widget.initialTab.clamp(0, 2),
    vsync: this,
  );

  late int _index = widget.initialTab.clamp(0, 2);
  final Map<int, List<ContentItem>> _items = <int, List<ContentItem>>{};
  final Set<int> _loadingTabs = <int>{};
  final Set<int> _loadedTabs = <int>{};
  final Set<int> _failedTabs = <int>{};
  final Map<int, String> _errors = <int, String>{};
  final Map<int, int> _offsets = <int, int>{};
  final Map<int, int> _generations = <int, int>{};
  final Set<int> _hasMoreTabs = <int>{};
  final Set<int> _loadingMoreTabs = <int>{};
  final Set<int> _moreFailedTabs = <int>{};

  @override
  void initState() {
    super.initState();
    _tabs.addListener(_onTabChanged);
    _loadTab(_index);
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTabChanged);
    _tabs.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (_tabs.indexIsChanging || _index == _tabs.index) return;
    setState(() => _index = _tabs.index);
    _loadTab(_index);
  }

  Future<List<ContentItem>> _fetch(int index, {int offset = 0, bool forceRefresh = false}) {
    const paths = [
      ContentRepository.newsPath,
      ContentRepository.achievementsPath,
      ContentRepository.activitiesPath,
    ];
    return _repo.page(paths[index], offset: offset, forceRefresh: forceRefresh);
  }

  Future<void> _loadMore(int index) async {
    if (!_hasMoreTabs.contains(index) ||
        _loadingTabs.contains(index) ||
        _loadingMoreTabs.contains(index)) {
      return;
    }
    final generation = _generations[index];
    final offset = _offsets[index] ?? 0;
    setState(() {
      _loadingMoreTabs.add(index);
      _moreFailedTabs.remove(index);
    });
    try {
      final page = await _fetch(index, offset: offset);
      // A refresh that happened meanwhile makes this page stale.
      if (!mounted || generation != _generations[index]) return;
      final current = _items[index] ?? const <ContentItem>[];
      final seen = {for (final item in current) item.id};
      final fresh = page.where((item) => seen.add(item.id)).toList();
      setState(() {
        _items[index] = [...current, ...fresh];
        _offsets[index] = offset + page.length;
        if (page.length < ContentRepository.pageSize || fresh.isEmpty) {
          _hasMoreTabs.remove(index);
        }
      });
    } catch (_) {
      if (mounted && generation == _generations[index]) {
        setState(() => _moreFailedTabs.add(index));
      }
    } finally {
      if (mounted) setState(() => _loadingMoreTabs.remove(index));
    }
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth == 0 &&
        notification is ScrollUpdateNotification &&
        notification.metrics.extentAfter < 600 &&
        !_moreFailedTabs.contains(_index)) {
      _loadMore(_index);
    }
    return false; // The shell still needs this to hide its navigation bar.
  }

  Future<void> _loadTab(int index, {bool forceRefresh = false}) async {
    if (_loadingTabs.contains(index)) return;
    if (!forceRefresh && _loadedTabs.contains(index)) return;

    if (mounted) {
      setState(() {
        _loadingTabs.add(index);
        _failedTabs.remove(index);
        _errors.remove(index);
      });
    }
    try {
      final items = await _fetch(index, forceRefresh: forceRefresh);
      if (!mounted) return;
      setState(() {
        _items[index] = items;
        _offsets[index] = items.length;
        _generations[index] = (_generations[index] ?? 0) + 1;
        _moreFailedTabs.remove(index);
        if (items.length < ContentRepository.pageSize) {
          _hasMoreTabs.remove(index);
        } else {
          _hasMoreTabs.add(index);
        }
        _loadedTabs.add(index);
        _failedTabs.remove(index);
        _errors.remove(index);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _failedTabs.add(index);
        _errors[index] = ErrorMessage.from(context, error, fallbackKey: 'connectionFailed');
      });
    } finally {
      if (mounted) setState(() => _loadingTabs.remove(index));
    }
  }

  Future<void> _refresh() async {
    await _loadTab(_index, forceRefresh: true);
  }

  Future<void> _openDetail(ContentItem item) async {
    await context.push(
      '/media/detail?type=${Uri.encodeQueryComponent(_type())}&id=${Uri.encodeQueryComponent(item.id)}',
    );
  }

  String _type() => switch (_index) {
    0 => 'news',
    1 => 'achievement',
    _ => 'activity',
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final labels = [l10n.t('news'), l10n.t('achievements'), l10n.t('activities')];
    final icons = [Icons.article_outlined, Icons.emoji_events_outlined, Icons.groups_rounded];
    final loading = _loadingTabs.contains(_index);
    final failed = _failedTabs.contains(_index);
    final items = _items[_index] ?? const <ContentItem>[];

    return TrinexRefresh(
      onRefresh: _refresh,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 96),
        children: [
          Text(
            l10n.t('media'),
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 3),
          Text(
            l10n.t('mediaSubtitle'),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          Showcase(
            key: einoMediaTabsKey,
            title: 'أقسام الإعلام',
            description: 'تنقّل بين الأخبار والإنجازات والفعاليات.',
            child: Container(
            height: 46,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(15),
            ),
            child: TabBar(
              controller: _tabs,
              indicatorSize: TabBarIndicatorSize.tab,
              dividerColor: Colors.transparent,
              indicator: BoxDecoration(
                color: Theme.of(context).colorScheme.primary,
                borderRadius: BorderRadius.circular(12),
              ),
              labelColor: Theme.of(context).colorScheme.onPrimary,
              unselectedLabelColor: Theme.of(context).colorScheme.onSurfaceVariant,
              labelStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
              tabs: [
                for (var i = 0; i < 3; i++)
                  Tab(icon: Icon(icons[i], size: 17), text: labels[i]),
              ],
            ),
          ),
          ),
          const SizedBox(height: 12),
          if (items.isEmpty)
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: loading
                  ? TrinexSkeleton(
                      key: ValueKey('skeleton-$_index'),
                      // The real card with placeholder data keeps sizes exact.
                      child: Column(
                        children: [
                          for (var i = 0; i < 2; i++)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 11),
                              child: MediaCard(
                                item: ContentItem(
                                  id: 'skeleton-$i',
                                  title: BoneMock.words(5),
                                  summary: BoneMock.words(18),
                                ),
                                type: _type(),
                                label: labels[_index],
                                onDetails: () {},
                              ),
                            ),
                        ],
                      ),
                    )
                  : failed
                      ? MediaState(
                          key: ValueKey('error-$_index'),
                          icon: Icons.cloud_off_outlined,
                          message: _errors[_index] ?? l10n.t('connectionFailed'),
                          retry: () => _loadTab(_index, forceRefresh: true),
                        )
                      : MediaState(
                          key: ValueKey('empty-$_index'),
                          icon: icons[_index],
                          message: l10n.t('noData'),
                          compact: true,
                        ),
            )
          else ...[
            if (loading) const LinearProgressIndicator(minHeight: 2),
            for (var itemIndex = 0; itemIndex < items.length; itemIndex++)
              LightweightEntry(
                key: ValueKey('media-entry-$_index-${items[itemIndex].id}'),
                order: itemIndex,
                child: Padding(
                key: ValueKey('$_index-${items[itemIndex].id}'),
                padding: const EdgeInsets.only(bottom: 11),
                child: itemIndex == 0
                    ? Showcase(
                        key: einoMediaItemsKey,
                        title: 'المحتوى المنشور',
                        description: 'افتح البطاقة لقراءة تفاصيلها.',
                        child: MediaCard(
                  item: items[itemIndex],
                  type: _type(),
                  label: labels[_index],
                  onDetails: () => _openDetail(items[itemIndex]),
                ),
                      )
                    : MediaCard(
                        item: items[itemIndex],
                        type: _type(),
                        label: labels[_index],
                        onDetails: () => _openDetail(items[itemIndex]),
                      ),
              ),
              ),
            if (_loadingMoreTabs.contains(_index))
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_moreFailedTabs.contains(_index))
              MediaState(
                icon: Icons.cloud_off_outlined,
                message: l10n.t('connectionFailed'),
                retry: () => _loadMore(_index),
                compact: true,
              ),
          ],
        ],
        ),
      ),
    );
  }
}
