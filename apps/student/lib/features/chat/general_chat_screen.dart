import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:showcaseview/showcaseview.dart';

import '../../shared/widgets/trinex_refresh.dart';
import '../../core/di/app_dependencies.dart';
import '../../core/localization/app_localizations.dart';
import '../../data/models/student_profile.dart';
import '../../data/repositories/general_chat_repository.dart';
import '../../shared/widgets/app_card.dart';
import '../../shared/widgets/app_feedback.dart';
import '../../shared/widgets/eino_tour_targets.dart';

class GeneralChatScreen extends StatefulWidget {
  const GeneralChatScreen({this.highlightMessageId, super.key});
  final String? highlightMessageId;

  @override
  State<GeneralChatScreen> createState() => _GeneralChatScreenState();
}

class _GeneralChatScreenState extends State<GeneralChatScreen> with TickerProviderStateMixin {
  final GeneralChatRepository _repository = AppDependencies.instance.generalChat;
  final TextEditingController _composer = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _focusNode = FocusNode();
  final List<Map<String, dynamic>> _messages = [];
  final Map<String, GlobalKey> _messageKeys = <String, GlobalKey>{};
  final Set<String> _animateOutgoingIds = <String>{};
  Timer? _pollTimer;
  Timer? _sendDebounceTimer;
  final List<Map<String, dynamic>> _outgoingQueue = <Map<String, dynamic>>[];
  late final AnimationController _pendingClockController;
  int _localMessageOrder = 0;
  bool _flushingSendQueue = false;
  late final AnimationController _highlightController;
  late final Animation<double> _highlightOpacity;
  String? _highlightedMessageId;
  final Set<String> _deletingMessageIds = <String>{};
  String? _studentId;
  String? _studentName;
  String? _studentAvatarUrl;
  String? _studentDepartmentName;
  String? _studentSemesterName;
  bool _isModerator = false;
  bool _loading = true;
  bool _refreshing = false;
  String? _loadError;
  Map<String, dynamic>? _replyingTo;

  @override
  void initState() {
    super.initState();
    _highlightController = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000));
    _pendingClockController = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
    _highlightOpacity = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 0, end: .30).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 18,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: .30, end: 0).chain(CurveTween(curve: Curves.easeInOutCubic)),
        weight: 82,
      ),
    ]).animate(_highlightController);
    _highlightController.addListener(_onHighlightTick);
    _highlightController.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted && _highlightedMessageId != null) {
        setState(() => _highlightedMessageId = null);
      }
    });
    _initialLoad();
    _pollTimer = Timer.periodic(const Duration(seconds: 8), (_) => _refreshMessages(silent: true));
  }

  void _onHighlightTick() {
    if (mounted && _highlightedMessageId != null) setState(() {});
  }

  Future<void> _initialLoad() async {
    if (mounted) setState(() { _loading = true; _loadError = null; });
    try {
      final StudentProfile profile = await AppDependencies.instance.student.profile();
      _studentId = profile.id;
      _studentName = profile.name;
      _studentAvatarUrl = profile.avatarUrl;
      _studentDepartmentName = profile.departmentName;
      _studentSemesterName = profile.semesterName;
      _isModerator = profile.isModerator;
      final messages = await _repository.messages(aroundMessageId: widget.highlightMessageId);
      if (!mounted) return;
      setState(() {
        _messages
          ..clear()
          ..addAll(messages);
        _loading = false;
        _loadError = null;
      });
      if (widget.highlightMessageId?.isNotEmpty == true) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToMessage(widget.highlightMessageId!));
      } else {
        _scrollToBottom(jump: true);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = AppLocalizations.of(context).t('chatLoadFailed');
      });
    }
  }

  String? get _lastServerMessageId {
    for (final message in _messages.reversed) {
      if (message['_localSendState'] == null) {
        final id = '${message['id'] ?? ''}'.trim();
        if (id.isNotEmpty) return id;
      }
    }
    return null;
  }

  Future<void> _refreshMessages({bool silent = false}) async {
    if (_refreshing || _loading || !mounted) return;
    // Automatic refreshes use a sequence cursor and only download messages
    // newer than the last server-confirmed row. Manual refresh still reloads
    // the latest window so moderation/deletion changes are reconciled.
    final cursor = silent ? _lastServerMessageId : null;
    _refreshing = true;
    final wasNearBottom = !_scrollController.hasClients ||
        _scrollController.position.maxScrollExtent - _scrollController.position.pixels < 100;
    try {
      final messages = await _repository.messages(
        limit: 50,
        afterMessageId: cursor,
        aroundMessageId: silent ? null : widget.highlightMessageId,
      );
      if (!mounted) return;
      setState(() {
        _mergeServerMessages(messages, replaceWindow: !silent);
        _loadError = null;
      });
      _syncPendingClock();
      if (wasNearBottom && messages.isNotEmpty) _scrollToBottom();
      if (_outgoingQueue.isNotEmpty && !_messages.any((message) => message['_localSendState'] == 'failed')) {
        _scheduleQueueFlush(delay: const Duration(milliseconds: 80));
      }
    } catch (error) {
      // A cursor can disappear if its author account is deleted and its rows
      // cascade away. Recover only for that explicit API response, never for
      // ordinary offline failures (which should not trigger another request).
      if (silent && cursor != null && error.toString().contains('CHAT_CURSOR_INVALID') && mounted) {
        try {
          final latest = await _repository.messages(limit: 50);
          if (mounted) {
            setState(() => _mergeServerMessages(latest, replaceWindow: true));
            _syncPendingClock();
            if (wasNearBottom && latest.isNotEmpty) _scrollToBottom();
            if (_outgoingQueue.isNotEmpty && !_messages.any((message) => message['_localSendState'] == 'failed')) {
              _scheduleQueueFlush(delay: const Duration(milliseconds: 80));
            }
          }
        } catch (_) { /* Keep the already rendered timeline. */ }
      } else if (!silent && mounted) {
        _showSnack(AppLocalizations.of(context).t('chatLoadFailed'));
      }
    } finally {
      _refreshing = false;
    }
  }

  void _mergeServerMessages(List<Map<String, dynamic>> incoming, {bool replaceWindow = false}) {
    final pending = <String, Map<String, dynamic>>{};
    final merged = <String, Map<String, dynamic>>{};
    for (final current in _messages) {
      final id = '${current['id'] ?? ''}';
      if (current['_localSendState'] != null) {
        pending[id] = current;
      } else if (!replaceWindow && id.isNotEmpty) {
        merged[id] = current;
      }
    }
    final acknowledgedIds = <String>{};
    for (final message in incoming) {
      final id = '${message['id'] ?? ''}';
      if (id.isEmpty) continue;
      pending.remove(id); // A poll can acknowledge a send before POST returns.
      acknowledgedIds.add(id);
      _animateOutgoingIds.remove(id);
      merged[id] = Map<String, dynamic>.from(message);
    }
    if (acknowledgedIds.isNotEmpty) {
      _outgoingQueue.removeWhere((item) => acknowledgedIds.contains('${item['id']}'));
    }
    // Keep not-yet-confirmed bubbles visible across refreshes.
    merged.addAll(pending);
    _messages
      ..clear()
      ..addAll(merged.values);
    _sortMessages();
  }

  void _syncPendingClock() {
    final shouldAnimate = _messages.any((message) =>
        message['_localSendState'] != null && message['_localSendState'] != 'failed');
    if (shouldAnimate && !_pendingClockController.isAnimating) {
      _pendingClockController.repeat();
    } else if (!shouldAnimate && _pendingClockController.isAnimating) {
      _pendingClockController.stop();
      _pendingClockController.value = 0;
    }
  }

  void _sortMessages() {
    _messages.sort((a, b) {
      final aPending = a['_localSendState'] != null;
      final bPending = b['_localSendState'] != null;
      if (aPending && bPending) {
        return (a['_localOrder'] as int? ?? 0).compareTo(b['_localOrder'] as int? ?? 0);
      }
      if (aPending) return 1;
      if (bPending) return -1;
      final aSequence = int.tryParse('${a['sequence'] ?? ''}') ?? 0;
      final bSequence = int.tryParse('${b['sequence'] ?? ''}') ?? 0;
      final bySequence = aSequence.compareTo(bSequence);
      if (bySequence != 0) return bySequence;
      return '${a['id'] ?? ''}'.compareTo('${b['id'] ?? ''}');
    });
    // Keep the live timeline bounded while polling incrementally. Pending
    // bubbles remain at the end and are never discarded by this window.
    final confirmed = _messages.where((message) => message['_localSendState'] == null).toList();
    if (confirmed.length > 100) {
      final removedIds = confirmed.take(confirmed.length - 100).map((message) => '${message['id']}').toSet();
      _messages.removeWhere((message) => removedIds.contains('${message['id']}'));
      _messageKeys.removeWhere((id, _) => removedIds.contains(id));
    }
  }

  String _newClientMessageId() {
    final random = math.Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<void> _sendMessage() async {
    final text = _composer.text.trim();
    if (text.isEmpty) return;
    if (_studentId == null || _loading) {
      _showSnack(AppLocalizations.of(context).t('chatLoadFailed'));
      return;
    }
    final l10n = AppLocalizations.of(context);
    if (_outgoingQueue.length >= 10) {
      _showSnack(l10n.t('chatSlowDown'));
      return;
    }
    final target = _replyingTo;
    final id = _newClientMessageId();
    final createdAt = DateTime.now().toUtc().toIso8601String();
    final pending = <String, dynamic>{
      'id': id,
      'studentId': _studentId ?? '',
      'fullName': _studentName ?? l10n.t('studentFallback'),
      'avatarUrl': _studentAvatarUrl,
      'departmentName': _studentDepartmentName,
      'semesterName': _studentSemesterName,
      'body': text,
      'createdAt': createdAt,
      'replyToMessageId': target == null ? null : '${target['id']}',
      'replyToBody': target?['body'],
      'replyToFullName': target?['fullName'] ?? target?['full_name'],
      '_localSendState': 'queued',
      '_localOrder': ++_localMessageOrder,
    };
    setState(() {
      _outgoingQueue.add({
        'id': id,
        'body': text,
        if (target != null) 'replyToMessageId': '${target['id']}',
      });
      _messages.add(pending);
      _animateOutgoingIds.add(id);
      _replyingTo = null;
      _composer.clear();
      _sortMessages();
      _loadError = null;
    });
    _syncPendingClock();
    _scrollToBottom();
    _focusNode.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_animateOutgoingIds.remove(id)) return;
      setState(() {});
    });
    _scheduleQueueFlush();
  }

  void _scheduleQueueFlush({Duration delay = const Duration(milliseconds: 280)}) {
    if (_flushingSendQueue || _outgoingQueue.isEmpty || !mounted) return;
    _sendDebounceTimer?.cancel();
    _sendDebounceTimer = Timer(delay, _flushSendQueue);
  }

  Future<void> _flushSendQueue() async {
    if (_flushingSendQueue || _outgoingQueue.isEmpty || !mounted) return;
    final l10n = AppLocalizations.of(context);
    _sendDebounceTimer?.cancel();
    _sendDebounceTimer = null;
    final failedExists = _messages.any((message) => message['_localSendState'] == 'failed');
    if (failedExists) return; // Preserve FIFO order until the failed head is retried.
    final now = DateTime.now();
    final recentOwnTimes = _messages
        .where((message) => message['_localSendState'] == null &&
            '${message['studentId'] ?? message['student_id'] ?? ''}' == _studentId)
        .map((message) => _parseChatDate('${message['createdAt'] ?? message['created_at'] ?? ''}'))
        .whereType<DateTime>()
        .where((created) => !now.difference(created).isNegative &&
            now.difference(created) < const Duration(seconds: 15))
        .toList()
      ..sort();
    final availableSlots = 5 - recentOwnTimes.length;
    if (availableSlots <= 0) {
      final wait = const Duration(seconds: 15) - now.difference(recentOwnTimes.first) + const Duration(milliseconds: 1100);
      _scheduleQueueFlush(delay: wait.isNegative ? Duration.zero : wait);
      return;
    }
    final batch = _outgoingQueue.take(math.min(5, availableSlots))
        .map((item) => Map<String, dynamic>.from(item)).toList();
    final ids = batch.map((item) => '${item['id']}').toSet();
    _flushingSendQueue = true;
    if (mounted) {
      setState(() {
        for (final message in _messages) {
          if (ids.contains('${message['id']}')) message['_localSendState'] = 'sending';
        }
      });
    }
    try {
      final sent = await _repository.sendBatch(batch);
      if (sent.length != batch.length) throw StateError('The chat server returned an incomplete batch.');
      if (!mounted) return;
      setState(() {
        _outgoingQueue.removeWhere((item) => ids.contains('${item['id']}'));
        _mergeServerMessages(sent);
        _loadError = null;
      });
      _syncPendingClock();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        for (final message in _messages) {
          if (ids.contains('${message['id']}')) message['_localSendState'] = 'failed';
        }
      });
      _syncPendingClock();
      final errorText = error.toString();
      final message = errorText.contains('CHAT_RATE_LIMITED')
          ? l10n.t('chatSlowDown')
          : errorText.contains('CHAT_MESSAGE_TOO_LONG') || errorText.contains('CHAT_MESSAGE_INVALID')
              ? l10n.t('chatMessageTooLong')
              : l10n.t('chatSendFailed');
      _showSnack(message);
    } finally {
      _flushingSendQueue = false;
      if (mounted && _outgoingQueue.isNotEmpty && !_messages.any((message) => message['_localSendState'] == 'failed')) {
        _scheduleQueueFlush(delay: const Duration(milliseconds: 80));
      }
    }
  }

  void _retryOutgoingMessages() {
    if (_flushingSendQueue || _outgoingQueue.isEmpty) return;
    setState(() {
      for (final message in _messages) {
        if (message['_localSendState'] == 'failed') message['_localSendState'] = 'queued';
      }
    });
    _syncPendingClock();
    _scheduleQueueFlush(delay: Duration.zero);
  }


  Future<void> _showMessageMenu(Map<String, dynamic> message, {required bool mine}) async {
    final l10n = AppLocalizations.of(context);
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.reply_rounded), title: Text(l10n.t('reply')), onTap: () => Navigator.pop(sheetContext, 'reply')),
          ListTile(leading: const Icon(Icons.content_copy_rounded), title: Text(l10n.t('copy')), onTap: () => Navigator.pop(sheetContext, 'copy')),
          if (_canDeleteMessage(message, mine: mine)) ListTile(leading: const Icon(Icons.delete_outline_rounded), title: Text(mine ? l10n.t('delete') : 'حذف الرسالة (إشراف)'), iconColor: Theme.of(sheetContext).colorScheme.error, textColor: Theme.of(sheetContext).colorScheme.error, onTap: () => Navigator.pop(sheetContext, 'delete')),
          if (!mine) ListTile(leading: const Icon(Icons.flag_outlined), title: Text(l10n.t('chatReport')), onTap: () => Navigator.pop(sheetContext, 'report')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'reply') { _startReply(message); return; }
    if (action == 'delete') { await _deleteMessage(message); return; }
    if (action == 'report') { await _reportMessage(message); return; }
    if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text: '${message['body'] ?? ''}'));
      if (mounted) _showSnack(l10n.t('copied'));
    }
  }

  void _startReply(Map<String, dynamic> message) {
    if ('${message['id'] ?? ''}'.isEmpty) return;
    setState(() => _replyingTo = Map<String, dynamic>.from(message));
    _focusNode.requestFocus();
  }

  void _cancelReply() {
    setState(() => _replyingTo = null);
  }

  Future<void> _deleteMessage(Map<String, dynamic> message) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.t('chatDeleteTitle')),
        content: Text(l10n.t('chatDeleteConfirm')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(l10n.t('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(l10n.t('delete'))),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _repository.delete('${message['id']}');
      if (!mounted) return;
      final id = '${message['id']}';
      setState(() => _deletingMessageIds.add(id));
      await Future<void>.delayed(const Duration(milliseconds: 460));
      if (!mounted) return;
      setState(() { _messages.removeWhere((m) => m['id'] == id); _deletingMessageIds.remove(id); _messageKeys.remove(id); });
      _showSnack(l10n.t('chatMessageDeleted'));
    } catch (_) {
      if (mounted) _showSnack(l10n.t('chatActionFailed'));
    }
  }

  Future<void> _reportMessage(Map<String, dynamic> message) async {
    final l10n = AppLocalizations.of(context);
    const reasons = <String, String>{
      'spam': 'chatReportSpam',
      'harassment': 'chatReportHarassment',
      'inappropriate': 'chatReportInappropriate',
      'other': 'chatReportOther',
    };
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(l10n.t('chatReportTitle')),
        children: reasons.entries.map((entry) => SimpleDialogOption(
          onPressed: () => Navigator.pop(dialogContext, entry.key),
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Text(l10n.t(entry.value))),
        )).toList(),
      ),
    );
    if (reason == null) return;
    try {
      await _repository.report('${message['id']}', reason: reason);
      if (mounted) _showSnack(l10n.t('chatReportSent'));
    } catch (e) {
      if (!mounted) return;
      _showSnack(e.toString().contains('CHAT_ALREADY_REPORTED') ? l10n.t('chatAlreadyReported') : l10n.t('chatActionFailed'));
    }
  }

  void _openStudent(Map<String, dynamic> message) {
    final id = '${message['studentId'] ?? message['student_id'] ?? message['authorStudentId'] ?? message['author_student_id'] ?? message['userId'] ?? message['user_id'] ?? ''}'.trim();
    if (id.isEmpty) {
      _showSnack(AppLocalizations.of(context).t('studentProfileUnavailable'));
      return;
    }
    if (id == _studentId) {
      context.push('/student');
      return;
    }
    final name = '${message['fullName'] ?? message['full_name'] ?? message['studentName'] ?? message['student_name'] ?? ''}'.trim();
    final department = '${message['departmentName'] ?? message['department_name'] ?? ''}'.trim();
    final semester = '${message['semesterName'] ?? message['semester_name'] ?? ''}'.trim();
    context.push('/student/profile/${Uri.encodeComponent(id)}?name=${Uri.encodeQueryComponent(name)}&department=${Uri.encodeQueryComponent(department)}&semester=${Uri.encodeQueryComponent(semester)}');
  }

  Future<void> _jumpToMessage(String id) async {
    var target = _messageKeys[id]?.currentContext;
    if (target == null) {
      try {
        final messages = await _repository.messages(aroundMessageId: id);
        if (!mounted || messages.isEmpty) return;
        setState(() { _messages..clear()..addAll(messages); });
        await WidgetsBinding.instance.endOfFrame;
        target = _messageKeys[id]?.currentContext;
      } catch (_) { /* The existing timeline remains usable. */ }
    }
    if (!mounted) return;
    if (target == null) {
      _showSnack(AppLocalizations.of(context).t('messageUnavailable'));
      return;
    }
    setState(() => _highlightedMessageId = id);
    _highlightController.forward(from: 0);
    if (!target.mounted) return;
    await Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 360), curve: Curves.easeOutCubic, alignment: .35);
  }

  bool _canDeleteMessage(Map<String, dynamic> message, {required bool mine}) {
    if (_isModerator) return true;
    if (!mine) return false;
    final created = _parseChatDate('${message['createdAt'] ?? message['created_at'] ?? ''}');
    if (created == null) return false;
    final age = DateTime.now().difference(created);
    return !age.isNegative && age <= const Duration(hours: 12);
  }

  void _scrollToBottom({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      final end = _scrollController.position.maxScrollExtent;
      if (jump) {
        _scrollController.jumpTo(end);
      } else {
        _scrollController.animateTo(end, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
      }
    });
  }

  void _showSnack(String text) {
    if (!mounted) return;
    AppFeedback.show(context, message: text, type: AppFeedbackType.info);
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _sendDebounceTimer?.cancel();
    _pendingClockController.dispose();
    _highlightController.removeListener(_onHighlightTick);
    _highlightController.dispose();
    _composer.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l10n.t('generalChat')),
          Text(l10n.t('chatOnlineSpace'), style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
        ]),
        actions: [
          IconButton(tooltip: l10n.t('chatSafetyNotice'), onPressed: _showPrivacyNotice, icon: const Icon(Icons.shield_outlined)),
          IconButton(tooltip: l10n.t('refresh'), onPressed: () => _refreshMessages(), icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      body: Column(children: [
        Expanded(child: _buildMessageArea(context)),
        SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 7),
            decoration: BoxDecoration(color: scheme.surface, border: Border(top: BorderSide(color: scheme.outlineVariant.withValues(alpha: .6)))),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (_replyingTo != null) _buildReplyComposerPreview(context, _replyingTo!),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: Showcase(
                  key: einoChatComposerKey,
                  title: 'كتابة رسالة',
                  description: 'اكتب رسالتك هنا ثم اضغط زر الإرسال.',
                  child: TextField(
                  controller: _composer,
                  focusNode: _focusNode,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 1000,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.newline,
                  decoration: InputDecoration(
                    hintText: l10n.t('chatInputHint'),
                    counterText: '',
                    filled: true,
                    fillColor: scheme.surfaceContainerHighest.withValues(alpha: .45),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                  ),
                  onSubmitted: (_) {},
                ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 44,
                width: 44,
                child: FilledButton(
                  onPressed: _sendMessage,
                  style: FilledButton.styleFrom(shape: const CircleBorder(), padding: EdgeInsets.zero),
                  child: const Icon(Icons.send_rounded),
                ),
              ),
            ]),
            ]),
          ),
        ),
      ]),
    );
  }

  Future<void> _showPrivacyNotice() async {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.shield_outlined, color: scheme.primary, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  l10n.t('chatSafetyNotice'),
                  style: Theme.of(sheetContext).textTheme.bodyMedium?.copyWith(height: 1.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMessageArea(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_loadError != null && _messages.isEmpty) {
      return Center(child: Padding(padding: const EdgeInsets.all(24), child: AppCard(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.cloud_off_outlined, size: 38, color: scheme.onSurfaceVariant),
        const SizedBox(height: 12),
        Text(_loadError!, textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurface)),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: _initialLoad, icon: const Icon(Icons.refresh_rounded), label: Text(l10n.t('retry'))),
      ]))));
    }
    if (_messages.isEmpty) {
      return Center(child: Padding(padding: const EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 76, height: 76, decoration: BoxDecoration(color: scheme.primaryContainer, shape: BoxShape.circle), child: Icon(Icons.forum_outlined, size: 38, color: scheme.onPrimaryContainer)),
        const SizedBox(height: 14),
        Text(l10n.t('chatEmptyTitle'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800), textAlign: TextAlign.center),
        const SizedBox(height: 6),
        Text(l10n.t('chatEmptySubtitle'), style: TextStyle(color: scheme.onSurfaceVariant), textAlign: TextAlign.center),
      ])));
    }
    return TrinexRefresh(
      onRefresh: () => _refreshMessages(),
      child: Showcase(
        key: einoChatTimelineKey,
        title: 'المحادثة العامة',
        description: 'هنا تظهر رسائل الطلاب ويمكنك فتح خيارات الرسالة بالضغط المطوّل.',
        child: ListView(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
        children: _buildTimelineChildren(context),
      ),
      ),
    );
  }

  List<Widget> _buildTimelineChildren(BuildContext context) {
    final children = <Widget>[];
    for (var index = 0; index < _messages.length; index++) {
      final message = _messages[index];
      final date = _parseChatDate('${message['createdAt'] ?? message['created_at'] ?? ''}');
      final previous = index > 0 ? _messages[index - 1] : null;
      final next = index + 1 < _messages.length ? _messages[index + 1] : null;
      final previousDate = previous == null ? null : _parseChatDate('${previous['createdAt'] ?? previous['created_at'] ?? ''}');
      if (date != null && (previousDate == null || !_sameCalendarDay(date, previousDate))) {
        children.add(_buildDateSeparator(context, _dateSeparatorLabel(context, date)));
      }
      final senderId = '${message['studentId'] ?? message['student_id'] ?? ''}';
      final previousSender = '${previous?['studentId'] ?? previous?['student_id'] ?? ''}';
      final nextSender = '${next?['studentId'] ?? next?['student_id'] ?? ''}';
      final previousTime = previous == null ? null : _parseChatDate('${previous['createdAt'] ?? previous['created_at'] ?? ''}');
      final nextTime = next == null ? null : _parseChatDate('${next['createdAt'] ?? next['created_at'] ?? ''}');
      final groupedWithPrevious = previous != null && senderId.isNotEmpty && senderId == previousSender && date != null && previousTime != null && _sameCalendarDay(date, previousTime) && date.difference(previousTime).abs() <= const Duration(minutes: 5);
      final groupedWithNext = next != null && senderId.isNotEmpty && senderId == nextSender && date != null && nextTime != null && _sameCalendarDay(date, nextTime) && nextTime.difference(date).abs() <= const Duration(minutes: 5);
      children.add(_messageBubble(context, message, groupedWithPrevious: groupedWithPrevious, groupedWithNext: groupedWithNext));
    }
    return children;
  }

  Widget _buildDateSeparator(BuildContext context, String label) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Center(child: DecoratedBox(
      decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(20)),
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5), child: Text(label, style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w800))),
    )),
  );

  bool _sameCalendarDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  DateTime? _parseChatDate(String value) {
    var normalized = value.trim().replaceFirst(' ', 'T');
    if (normalized.isEmpty) return null;
    if (!normalized.endsWith('Z') && !RegExp(r'[+-]\d{2}:?\d{2}$').hasMatch(normalized)) normalized = '${normalized}Z';
    return DateTime.tryParse(normalized)?.toLocal();
  }

  String _dateSeparatorLabel(BuildContext context, DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(date.year, date.month, date.day);
    final difference = today.difference(day).inDays;
    final lang = AppLocalizations.of(context).locale.languageCode;
    if (difference == 0) return AppLocalizations.of(context).t('chatToday');
    if (difference == 1) return AppLocalizations.of(context).t('chatYesterday');
    const weekdays = {
      'ar': ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'],
      'en': ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'],
      'fr': ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'],
    };
    const months = {
      'ar': ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'],
      'en': ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'],
      'fr': ['janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre'],
    };
    final weekdayNames = weekdays[lang] ?? weekdays['en']!;
    final monthNames = months[lang] ?? months['en']!;
    if (difference >= 2 && difference < 7) return weekdayNames[(date.weekday + 6) % 7];
    final base = '${date.day} ${monthNames[date.month - 1]}';
    final oneYearAgo = DateTime(now.year - 1, now.month, now.day);
    return date.isAfter(oneYearAgo) ? base : '$base ${date.year}';
  }

  Widget _messageBubble(BuildContext context, Map<String, dynamic> message, {bool groupedWithPrevious = false, bool groupedWithNext = false}) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final senderId = '${message['studentId'] ?? message['student_id'] ?? ''}';
    final mine = senderId.isNotEmpty && senderId == _studentId;
    final name = '${message['fullName'] ?? message['full_name'] ?? l10n.t('studentFallback')}'.trim();
    final time = _formatTime('${message['createdAt'] ?? ''}');
    final avatarUrl = '${message['avatarUrl'] ?? message['avatar_url'] ?? ''}'.trim();
    final messageId = '${message['id'] ?? ''}';
    final sendState = message['_localSendState']?.toString();
    final isPending = mine && sendState != null;
    final isSendFailed = sendState == 'failed';
    final messageKey = _messageKeys.putIfAbsent(messageId, () => GlobalKey());
    return KeyedSubtree(
      key: messageKey,
      child: AnimatedSlide(
        offset: _animateOutgoingIds.contains(messageId) ? const Offset(0, .28) : Offset.zero,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        child: Padding(
      padding: EdgeInsets.only(top: groupedWithPrevious ? 1 : 5, bottom: groupedWithNext ? 1 : 5),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start, children: [
        if (!mine) ...[
          if (!groupedWithPrevious)
            InkWell(
              onTap: () => _openStudent(message),
              borderRadius: BorderRadius.circular(22),
              child: CircleAvatar(
                radius: 17,
                backgroundColor: scheme.tertiaryContainer,
                backgroundImage: avatarUrl.startsWith('https://')
                    ? ResizeImage(NetworkImage(avatarUrl), width: 96, height: 96)
                    : null,
                child: avatarUrl.startsWith('https://') ? null : Text(_initial(name), style: TextStyle(color: scheme.onTertiaryContainer, fontWeight: FontWeight.w800)),
              ),
            )
          else
            const SizedBox(width: 34),
          const SizedBox(width: 7),
        ],
        Flexible(
          child: Align(
            alignment: mine
                ? AlignmentDirectional.centerEnd
                : AlignmentDirectional.centerStart,
            widthFactor: 1,
            child: _SwipeToReplyBubble(
              mine: mine,
              rtl: Directionality.of(context) == TextDirection.rtl,
              onReply: () => _startReply(message),
              child: _MessageShatterEffect(
                active: _deletingMessageIds.contains(messageId),
                color: mine ? scheme.primaryContainer : scheme.surfaceContainerHighest,
                child: Container(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * .70,
                  ),
                  padding: const EdgeInsets.fromLTRB(10, 6, 9, 5),
                  decoration: BoxDecoration(
                    color: mine
                        ? scheme.primaryContainer.withValues(alpha: .92)
                        : scheme.surfaceContainerHighest.withValues(alpha: .58),
                    borderRadius: BorderRadiusDirectional.only(
                      topStart: Radius.circular(groupedWithPrevious ? 5 : 16),
                      topEnd: Radius.circular(groupedWithPrevious ? 5 : 16),
                      bottomStart: Radius.circular(
                        groupedWithNext ? 5 : (mine ? 16 : 4),
                      ),
                      bottomEnd: Radius.circular(
                        groupedWithNext ? 5 : (mine ? 4 : 16),
                      ),
                    ),
                    border: Border.all(
                      color: (mine ? scheme.primary : scheme.outlineVariant)
                          .withValues(alpha: .22),
                    ),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: _highlightedMessageId == messageId
                          ? scheme.tertiaryContainer.withValues(
                              alpha: _highlightOpacity.value,
                            )
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: _highlightedMessageId == messageId &&
                              _highlightOpacity.value > 0
                          ? [
                              BoxShadow(
                                color: scheme.tertiary.withValues(
                                  alpha: _highlightOpacity.value * .75,
                                ),
                                blurRadius: 14,
                                spreadRadius: 1,
                              ),
                            ]
                          : const [],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if ('${message['replyToMessageId'] ?? ''}'.isNotEmpty)
                          _buildQuotedMessagePreview(context, message),
                        if (!groupedWithPrevious)
                          InkWell(
                            onTap: () => _openStudent(message),
                            borderRadius: BorderRadius.circular(5),
                            child: Padding(
                              padding: const EdgeInsets.only(top: 1, bottom: 2),
                              child: Text(
                                name.isEmpty
                                    ? l10n.t('studentFallback')
                                    : name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: mine
                                      ? scheme.onPrimaryContainer
                                      : scheme.primary,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onLongPress: isPending ? null : () => _showMessageMenu(message, mine: mine),
                          child: Padding(
                            padding: const EdgeInsetsDirectional.only(top: 1),
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: '${message['body'] ?? ''}',
                                    style: TextStyle(
                                      color: mine
                                          ? scheme.onPrimaryContainer
                                          : scheme.onSurface,
                                      fontSize: 14,
                                      height: 1.35,
                                    ),
                                  ),
                                  if (time.isNotEmpty)
                                    WidgetSpan(
                                      alignment: PlaceholderAlignment.baseline,
                                      baseline: TextBaseline.alphabetic,
                                      child: Padding(
                                        padding:
                                            const EdgeInsetsDirectional.only(
                                          start: 7,
                                        ),
                                        child: Text(
                                          time,
                                          style: TextStyle(
                                            color: mine
                                                ? scheme.onPrimaryContainer
                                                    .withValues(alpha: .62)
                                                : scheme.onSurfaceVariant
                                                    .withValues(alpha: .82),
                                            fontSize: 9,
                                            height: 1,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (mine && isPending) ...[
          const SizedBox(width: 6),
          Tooltip(
            message: isSendFailed ? l10n.t('retry') : l10n.t('chatSending'),
            child: InkWell(
              onTap: isSendFailed ? _retryOutgoingMessages : null,
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: isSendFailed
                    ? Icon(Icons.refresh_rounded, size: 17, color: scheme.error)
                    : RotationTransition(
                        turns: _pendingClockController,
                        child: Icon(Icons.schedule_rounded, size: 16, color: scheme.onSurfaceVariant),
                      ),
              ),
            ),
          ),
        ] else if (mine)
          const SizedBox(width: 4),
      ]),
        ),
      ),
    );
  }

  Widget _buildReplyComposerPreview(BuildContext context, Map<String, dynamic> target) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final name = '${target['fullName'] ?? target['full_name'] ?? l10n.t('studentFallback')}';
    final body = '${target['body'] ?? ''}';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsetsDirectional.only(start: 10, end: 4, top: 7, bottom: 7),
      decoration: BoxDecoration(color: scheme.surfaceContainerHighest.withValues(alpha: .6), borderRadius: BorderRadius.circular(12), border: BorderDirectional(start: BorderSide(color: scheme.primary, width: 3))),
      child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${l10n.t('replyingTo')} $name', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: scheme.primary)),
          const SizedBox(height: 2),
          Text(body, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
        ])),
        IconButton(tooltip: l10n.t('cancel'), visualDensity: VisualDensity.compact, onPressed: _cancelReply, icon: const Icon(Icons.close_rounded, size: 18)),
      ]),
    );
  }

  Widget _buildQuotedMessagePreview(BuildContext context, Map<String, dynamic> message) {
    final scheme = Theme.of(context).colorScheme;
    final name = '${message['replyToFullName'] ?? ''}'.trim();
    final body = '${message['replyToBody'] ?? ''}'.trim();
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .66),
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsetsDirectional.only(start: 7, end: 5, top: 4, bottom: 4),
        decoration: BoxDecoration(
          color: scheme.surface.withValues(alpha: .32),
          borderRadius: BorderRadius.circular(8),
          border: BorderDirectional(start: BorderSide(color: scheme.primary, width: 3)),
        ),
        child: InkWell(
          onTap: () {
            final targetId = '${message['replyToMessageId'] ?? ''}';
            if (targetId.isNotEmpty) _jumpToMessage(targetId);
          },
          borderRadius: BorderRadius.circular(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name.isEmpty ? AppLocalizations.of(context).t('messageUnavailable') : name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: scheme.primary),
              ),
              Text(
                body.isEmpty ? AppLocalizations.of(context).t('messageUnavailable') : body,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _initial(String name) => name.trim().isEmpty ? '؟' : String.fromCharCode(name.trim().runes.first);

  String _formatTime(String value) {
    final date = _parseChatDate(value);
    if (date == null) return '';
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }
}



/// A brief, lightweight shard breakup used only after a message has been
/// successfully removed by the API. It keeps the visual effect local to the
/// message instead of animating anything in the middle of the screen.
class _MessageShatterEffect extends StatefulWidget {
  const _MessageShatterEffect({required this.active, required this.color, required this.child});
  final bool active;
  final Color color;
  final Widget child;

  @override
  State<_MessageShatterEffect> createState() => _MessageShatterEffectState();
}

class _MessageShatterEffectState extends State<_MessageShatterEffect> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 440),
  );

  @override
  void didUpdateWidget(covariant _MessageShatterEffect oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.active && widget.active) _controller.forward(from: 0);
    if (oldWidget.active && !widget.active) _controller.reset();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active && !_controller.isAnimating && _controller.value == 0) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final progress = Curves.easeInCubic.transform(_controller.value);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Opacity(
              opacity: 1 - progress,
              child: Transform.translate(
                offset: Offset(0, -progress * 7),
                child: child,
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _MessageShatterPainter(progress: progress, color: widget.color),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MessageShatterPainter extends CustomPainter {
  const _MessageShatterPainter({required this.progress, required this.color});
  final double progress;
  final Color color;

  static const _triangles = <List<Offset>>[
    [Offset(0, 0), Offset(.25, 0), Offset(0, .5)],
    [Offset(.25, 0), Offset(.25, .5), Offset(0, .5)],
    [Offset(.25, 0), Offset(.5, 0), Offset(.25, .5)],
    [Offset(.5, 0), Offset(.5, .5), Offset(.25, .5)],
    [Offset(.5, 0), Offset(.75, 0), Offset(.5, .5)],
    [Offset(.75, 0), Offset(.75, .5), Offset(.5, .5)],
    [Offset(.75, 0), Offset(1, 0), Offset(.75, .5)],
    [Offset(1, 0), Offset(1, .5), Offset(.75, .5)],
    [Offset(0, .5), Offset(.25, .5), Offset(0, 1)],
    [Offset(.25, .5), Offset(.25, 1), Offset(0, 1)],
    [Offset(.25, .5), Offset(.5, .5), Offset(.25, 1)],
    [Offset(.5, .5), Offset(.5, 1), Offset(.25, 1)],
    [Offset(.5, .5), Offset(.75, .5), Offset(.5, 1)],
    [Offset(.75, .5), Offset(.75, 1), Offset(.5, 1)],
    [Offset(.75, .5), Offset(1, .5), Offset(.75, 1)],
    [Offset(1, .5), Offset(1, 1), Offset(.75, 1)],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    final paint = Paint()
      ..color = color.withValues(alpha: (1 - progress) * .92)
      ..style = PaintingStyle.fill;
    final edgePaint = Paint()
      ..color = Colors.white.withValues(alpha: (1 - progress) * .22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .7;
    final center = Offset(size.width / 2, size.height / 2);
    for (var i = 0; i < _triangles.length; i++) {
      final points = _triangles[i].map((point) => Offset(point.dx * size.width, point.dy * size.height)).toList();
      final centroid = Offset(
        points.fold<double>(0, (sum, point) => sum + point.dx) / points.length,
        points.fold<double>(0, (sum, point) => sum + point.dy) / points.length,
      );
      var direction = centroid - center;
      final distance = direction.distance;
      if (distance < 1) direction = Offset(i.isEven ? -1 : 1, -1);
      direction = direction / (distance < 1 ? 1 : distance);
      final travel = 12 + (i % 4) * 4;
      final rotation = (i.isEven ? 1 : -1) * progress * .28;
      canvas.save();
      canvas.translate(centroid.dx + direction.dx * travel * progress, centroid.dy + direction.dy * travel * progress);
      canvas.rotate(rotation);
      final path = Path()..moveTo(points[0].dx - centroid.dx, points[0].dy - centroid.dy);
      for (final point in points.skip(1)) {
        path.lineTo(point.dx - centroid.dx, point.dy - centroid.dy);
      }
      path.close();
      canvas.drawPath(path, paint);
      canvas.drawPath(path, edgePaint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _MessageShatterPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

/// A chat-native swipe-to-reply interaction. Flutter's horizontal drag
/// recognizer wins only when horizontal movement dominates vertical movement,
/// so ordinary vertical list scrolling remains the natural gesture.
class _SwipeToReplyBubble extends StatefulWidget {
  const _SwipeToReplyBubble({
    required this.mine,
    required this.rtl,
    required this.onReply,
    required this.child,
  });

  final bool mine;
  final bool rtl;
  final VoidCallback onReply;
  final Widget child;

  @override
  State<_SwipeToReplyBubble> createState() => _SwipeToReplyBubbleState();
}

class _SwipeToReplyBubbleState extends State<_SwipeToReplyBubble> {
  static const double _replyThreshold = 48;
  static const double _maxDrag = 64;
  double _distance = 0;
  bool _dragging = false;

  // Move toward the center of the conversation regardless of locale.
  // The bubble is aligned to Row's start/end, which is direction-aware.
  double get _inwardSign => widget.mine
      ? (widget.rtl ? 1 : -1)
      : (widget.rtl ? -1 : 1);

  void _finishDrag({required bool allowReply}) {
    final shouldReply = allowReply && _distance >= _replyThreshold;
    setState(() {
      _dragging = false;
      _distance = 0;
    });
    if (shouldReply) widget.onReply();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (_) => setState(() {
        _dragging = true;
        _distance = 0;
      }),
      onHorizontalDragUpdate: (details) {
        final towardCenter = details.delta.dx * _inwardSign;
        setState(() {
          _distance = (_distance + towardCenter).clamp(0.0, _maxDrag).toDouble();
        });
      },
      onHorizontalDragEnd: (_) => _finishDrag(allowReply: true),
      onHorizontalDragCancel: () => _finishDrag(allowReply: false),
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: _dragging ? _distance : 0),
        duration: _dragging ? Duration.zero : const Duration(milliseconds: 190),
        curve: Curves.easeOutCubic,
        builder: (context, animatedDistance, child) => Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: Align(
                alignment: widget.mine
                    ? AlignmentDirectional.centerEnd
                    : AlignmentDirectional.centerStart,
                child: Opacity(
                  opacity: (animatedDistance / _replyThreshold).clamp(0.0, 1.0).toDouble(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: Icon(
                      Icons.reply_rounded,
                      size: 19,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ),
            Transform.translate(
              offset: Offset(_inwardSign * animatedDistance, 0),
              child: child,
            ),
          ],
        ),
        child: widget.child,
      ),
    );
  }
}
