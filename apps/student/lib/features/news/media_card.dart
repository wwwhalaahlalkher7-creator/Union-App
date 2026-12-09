import 'package:material_ui/material_ui.dart';

import '../../core/errors/error_message.dart';
import '../../core/localization/app_localizations.dart';
import '../../shared/widgets/app_state_view.dart';
import '../../data/models/content_item.dart';
import '../../core/di/app_dependencies.dart';
import '../../shared/widgets/action_feedback.dart';
import '../../shared/widgets/app_feedback.dart';
import '../../shared/widgets/app_card.dart';
import '../../shared/widgets/app_network_image.dart';
import 'content_detail_screen.dart';
import 'media_hero.dart';

class MediaCard extends StatefulWidget {
  const MediaCard({super.key, required this.item, required this.type, required this.label, required this.onDetails});
  final ContentItem item; final String type; final String label; final VoidCallback onDetails;
  @override State<MediaCard> createState() => _MediaCardState();
}
class _MediaCardState extends State<MediaCard> {
  late bool _liked = widget.item.myReaction == 'like';
  late int _likeCount = widget.item.likeCount;
  late int _commentCount = widget.item.commentCount;
  bool _busy = false;

  @override
  void didUpdateWidget(covariant MediaCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id || oldWidget.item.likeCount != widget.item.likeCount || oldWidget.item.myReaction != widget.item.myReaction) {
      _liked = widget.item.myReaction == 'like';
      _likeCount = widget.item.likeCount;
      _commentCount = widget.item.commentCount;
    }
  }

  Future<void> _like({bool likeOnly = false}) async {
    if (_busy || (likeOnly && _liked)) return;
    setState(() => _busy = true);
    try {
      final repo = AppDependencies.instance.interactions;
      if (_liked && !likeOnly) {
        await repo.unreact(widget.type, widget.item.id);
        if (mounted) {
          setState(() { _liked = false; _likeCount = _likeCount > 0 ? _likeCount - 1 : 0; });
          ActionFeedback.show(context, type: ActionFeedbackType.unlike);
        }
      } else {
        await repo.react(widget.type, widget.item.id, 'like');
        if (mounted) {
          setState(() { _liked = true; _likeCount += 1; });
          ActionFeedback.show(context, type: ActionFeedbackType.like);
        }
      }
    } catch (e) {
      if (mounted) AppFeedback.show(context, message: ErrorMessage.from(context, e, fallbackKey: 'likeFailed'), type: AppFeedbackType.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
  @override Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme; final image = widget.item.images.isNotEmpty ? widget.item.images.first : widget.item.imageUrl;
    final eventStatus = widget.type == 'activity' ? _eventStatus(widget.item.eventAt, widget.item.endAt, Theme.of(context).colorScheme) : null;
    return AppCard(padding: EdgeInsets.zero, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Stack(children: [
        Tooltip(
          message: AppLocalizations.of(context).t('mediaImageTapHint'),
          child: Semantics(
            button: true,
            hint: AppLocalizations.of(context).t('mediaImageTapHint'),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onDetails,
              onDoubleTap: () => _like(likeOnly: true),
              child: _MediaImage(
                url: image,
                label: widget.label,
                icon: widget.type == 'news'
                    ? Icons.article_rounded
                    : (widget.type == 'achievement'
                        ? Icons.emoji_events_rounded
                        : Icons.groups_rounded),
                heroTag: image?.trim().isNotEmpty == true &&
                        !MediaQuery.of(context).disableAnimations
                    ? contentMediaHeroTag(widget.type, widget.item.id)
                    : null,
              ),
            ),
          ),
        ),
        PositionedDirectional(top: 10, start: 10, child: IgnorePointer(child: Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(8)), child: Text((widget.type == 'achievement' && widget.item.badge?.trim().isNotEmpty == true) ? widget.item.badge! : (widget.item.category?.trim().isNotEmpty == true ? widget.item.category! : widget.label), style: TextStyle(color: cs.onPrimaryContainer, fontSize: 9, fontWeight: FontWeight.w800))))),
      ]),
      Padding(padding: const EdgeInsets.fromLTRB(13, 11, 13, 9), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GestureDetector(
          onTap: widget.onDetails,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, height: 1.35)),
              if (widget.item.summary?.trim().isNotEmpty == true || widget.item.body?.trim().isNotEmpty == true) ...[
                const SizedBox(height: 5),
                Text(widget.item.summary?.trim().isNotEmpty == true ? widget.item.summary! : widget.item.body!, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, height: 1.6, color: cs.onSurfaceVariant)),
              ],
              if (eventStatus != null) ...[
                const SizedBox(height: 4),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(eventStatus.icon, size: 16, color: eventStatus.color),
                    label: Text(eventStatus.label, style: TextStyle(color: eventStatus.color, fontWeight: FontWeight.w800)),
                    side: BorderSide(color: eventStatus.color.withValues(alpha: 0.35)),
                    backgroundColor: eventStatus.color.withValues(alpha: 0.10),
                  ),
                ),
              ],
              if (widget.type == 'activity' && (widget.item.location?.trim().isNotEmpty == true || widget.item.eventAt != null || widget.item.endAt != null)) ...[
                const SizedBox(height: 7),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    if (widget.item.eventAt != null) _Meta(icon: Icons.schedule_rounded, text: '${AppLocalizations.of(context).t('eventStart')}: ${_date(widget.item.eventAt)}'),
                    _Meta(icon: Icons.event_available_rounded, text: '${AppLocalizations.of(context).t('eventEnd')}: ${widget.item.endAt != null ? _date(widget.item.endAt) : AppLocalizations.of(context).t('eventEndNotSet')}'),
                    if (widget.item.location?.trim().isNotEmpty == true) _Meta(icon: Icons.location_on_outlined, text: widget.item.location!),
                  ],
                ),
              ],
              if (widget.type == 'achievement' && widget.item.publisher?.trim().isNotEmpty == true) ...[
                const SizedBox(height: 6),
                _Meta(icon: Icons.workspace_premium_outlined, text: widget.item.publisher!),
              ],
            ],
          ),
        ),
        const SizedBox(height: 9),
        Row(children: [if (widget.type != 'activity') Text(_date(widget.item.eventAt ?? widget.item.createdAt), style: TextStyle(fontSize: 9, color: cs.onSurfaceVariant)), const Spacer(), IconButton(visualDensity: VisualDensity.compact, onPressed: _busy ? null : _like, icon: Icon(_liked ? Icons.thumb_up_rounded : Icons.thumb_up_alt_outlined, size: 18, color: _liked ? cs.primary : cs.onSurfaceVariant)), Text('$_likeCount', style: TextStyle(fontSize: 9.5, color: cs.onSurfaceVariant)), const SizedBox(width: 4), IconButton(visualDensity: VisualDensity.compact, onPressed: () => _openComments(context), icon: Icon(Icons.chat_bubble_outline_rounded, size: 18, color: cs.onSurfaceVariant)), Text('$_commentCount', style: TextStyle(fontSize: 9.5, color: cs.onSurfaceVariant))])
      ]))
    ]));
  }
  void _openComments(BuildContext context) async {
    await showModalBottomSheet<void>(context: context, useSafeArea: true, isScrollControlled: true, backgroundColor: Colors.transparent, builder: (_) => ContentCommentsSheet(item: widget.item, type: widget.type, onCommentCountChanged: (count) { if (mounted) setState(() => _commentCount = count); }));
  }

}
({String label, IconData icon, Color color})? _eventStatus(DateTime? start, DateTime? end, ColorScheme colors) {
  final now = DateTime.now();
  if (start == null && end == null) return null;
  if (start != null && now.isBefore(start)) {
    return (label: 'قريبًا', icon: Icons.schedule_rounded, color: colors.tertiary);
  }
  // An end value exactly at midnight is treated as an inclusive calendar day,
  // matching the admin/backend convention (e.g. 2026-10-20T00:00:00).
  final effectiveEnd = end != null && end.hour == 0 && end.minute == 0 && end.second == 0
      ? DateTime(end.year, end.month, end.day, 23, 59, 59, 999)
      : end;
  if (effectiveEnd != null && now.isAfter(effectiveEnd)) {
    return (label: 'انتهى', icon: Icons.check_circle_outline_rounded, color: colors.onSurfaceVariant);
  }
  return (label: 'جارٍ الآن', icon: Icons.play_circle_outline_rounded, color: colors.primary);
}

String _date(DateTime? d) {
  if (d == null) return '';
  final sudan = DateTime.fromMillisecondsSinceEpoch(
    d.millisecondsSinceEpoch + const Duration(hours: 2).inMilliseconds,
    isUtc: true,
  );
  return '${sudan.year.toString().padLeft(4, '0')}-${sudan.month.toString().padLeft(2, '0')}-${sudan.day.toString().padLeft(2, '0')}';
}
class _MediaImage extends StatelessWidget {
  const _MediaImage({
    this.url,
    required this.label,
    required this.icon,
    this.heroTag,
  });
  final String? url;
  final String label;
  final IconData icon;
  final String? heroTag;

  @override
  Widget build(BuildContext context) {
    if (url?.trim().isNotEmpty == true) {
      final image = Material(
        color: Colors.transparent,
        child: AppNetworkImage(
          url!,
          fit: BoxFit.cover,
          placeholderBuilder: (_) => _fallback(context),
          errorBuilder: (_) => _fallback(context),
        ),
      );
      return AspectRatio(
        aspectRatio: 16 / 7,
        child: heroTag == null ? image : Hero(tag: heroTag!, child: image),
      );
    }
    return AspectRatio(aspectRatio: 16 / 7, child: _fallback(context));
  }

  Widget _fallback(BuildContext context) => Container(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 34, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 6),
              Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: Theme.of(context).colorScheme.primary)),
            ],
          ),
        ),
      );
}

class _Meta extends StatelessWidget {
  const _Meta({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 3),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 9.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
        ],
      );
}

class MediaState extends StatelessWidget {
  const MediaState({
    required this.icon,
    required this.message,
    this.retry,
    this.compact = false,
    super.key,
  });

  final IconData icon;
  final String message;
  final VoidCallback? retry;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (retry != null) {
      return AppStateView.error(
        icon: icon,
        message: message,
        retry: retry,
        compact: compact,
      );
    }
    return AppStateView.empty(
      icon: icon,
      message: message,
      compact: compact,
    );
  }
}
