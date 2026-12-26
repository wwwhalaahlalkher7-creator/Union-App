import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_waveforms/audio_waveforms.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:go_router/go_router.dart';

import '../../core/localization/app_localizations.dart';
import '../../core/errors/error_message.dart';
import '../../core/errors/app_error.dart';
import '../../data/repositories/eino_repository.dart';
import '../../core/di/app_dependencies.dart';
import 'eino_orb.dart' show EinoMotionSession;
import 'eino_face.dart';
import 'eino_widgets.dart';
import 'eino_vision_optimizer.dart';
import 'eino_interactive_lab.dart';
import 'eino_advanced_engineering_lab.dart';
import '../../shared/widgets/app_feedback.dart';

class EinoScreen extends StatefulWidget {
  const EinoScreen({
    super.key,
    this.source = 'home',
    this.animatedEntrance = false,
    this.initialPrompt,
    this.initialConversationId,
  });
  final String source;
  final bool animatedEntrance;
  final String? initialPrompt;
  final String? initialConversationId;

  @override
  State<EinoScreen> createState() => _EinoScreenState();
}

class _EinoScreenState extends State<EinoScreen> with WidgetsBindingObserver {
  final _controller = TextEditingController();
  final _composerFocus = FocusNode();
  EinoMessage? _replyTo;
  final _scroll = ScrollController();
  final _recorder = RecorderController();
  final _player = AudioPlayer();
  late EinoRepository _repository;
  bool _ready = false;
  bool _loggedIn = false;
  bool _sending = false;
  bool _streamHasContent = false;
  bool _stopRequested = false;
  bool _backgroundJobActive = false;
  String? _backgroundRequestKey;
  String? _backgroundRequestId;
  StreamSubscription<EinoChatStreamEvent>? _chatStreamSubscription;
  Completer<void>? _chatStreamCompleter;
  bool _recording = false;
  bool _uploading = false;
  bool _readerActive = false;
  bool _readerPaused = false;
  bool _successMoodActive = false;
  Timer? _successMoodTimer;
  bool _errorMoodActive = false;
  Timer? _errorMoodTimer;
  EinoCapabilities? _capabilities;
  bool _loadingCapabilities = false;
  final List<EinoMessage> _messages = [];
  final List<EinoConversation> _history = [];
  String? _conversationId;
  final Set<String> _executedActionKeys = <String>{};
  String _historyQuery = '';
  double _pullToNewChat = 0;
  bool _pullTriggered = false;
  bool _networkUnavailable = false;
  bool _quotaExhausted = false;
  String? _pendingNetworkPrompt;
  Timer? _networkRecoveryTimer;
  double? _scrollOffsetBeforeKeyboardResize;
  bool _wasAtBottomBeforeKeyboardResize = true;
  bool _handlingMetricsChange = false;

  EinoMessage? get _latestAssistantMessage {
    for (final message in _messages.reversed) {
      if (!message.user) return message;
    }
    return null;
  }

  EinoMood get _mood {
    if (_recording) return EinoMood.listening;
    if (_sending) return EinoMood.thinking;
    if (_uploading) return EinoMood.focused;
    if (_readerActive && !_readerPaused) return EinoMood.reading;
    if (_successMoodActive) return EinoMood.success;
    if (_errorMoodActive) return EinoMood.concerned;
    return EinoMood.idle;
  }

  void _clearSuccessMood() {
    _successMoodTimer?.cancel();
    _successMoodTimer = null;
    _successMoodActive = false;
  }

  void _clearErrorMood() {
    _errorMoodTimer?.cancel();
    _errorMoodTimer = null;
    _errorMoodActive = false;
  }

  void _clearTransientMoods() {
    _clearSuccessMood();
    _clearErrorMood();
  }

  void _showSuccessMoodBriefly() {
    _errorMoodTimer?.cancel();
    _errorMoodTimer = null;
    _errorMoodActive = false;
    _successMoodTimer?.cancel();
    if (!mounted) return;
    setState(() => _successMoodActive = true);
    _successMoodTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _successMoodActive = false);
    });
  }

  void _showErrorMoodBriefly() {
    _successMoodTimer?.cancel();
    _successMoodTimer = null;
    _successMoodActive = false;
    _errorMoodTimer?.cancel();
    if (!mounted) return;
    setState(() => _errorMoodActive = true);
    _errorMoodTimer = Timer(const Duration(milliseconds: 2400), () {
      if (mounted) setState(() => _errorMoodActive = false);
    });
  }

  @override
  void didUpdateWidget(covariant EinoScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextConversation = widget.initialConversationId?.trim();
    if (nextConversation != null && nextConversation.isNotEmpty &&
        nextConversation != oldWidget.initialConversationId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openConversationById(nextConversation));
      });
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    EinoMotionSession.markChatOpened();
    if (widget.initialPrompt?.trim().isNotEmpty == true) {
      _controller.text = widget.initialPrompt!.trim();
    }
    _init();
  }

  Future<void> _init() async {
    _repository = AppDependencies.instance.eino;
    final loggedIn = await AppDependencies.instance.authStorage.isLoggedIn;
    if (mounted) setState(() { _ready = true; _loggedIn = loggedIn; });
    // Let the route reveal finish before a first-use privacy dialog can appear.
    if (widget.animatedEntrance) {
      await Future<void>.delayed(const Duration(milliseconds: 620));
    }
    if (!mounted) return;
    await _showEinoDataNoticeIfNeeded();
    if (!mounted) return;
    await Future.wait([_loadCapabilities(), _loadHistory()]);
    final initialConversationId = widget.initialConversationId?.trim();
    if (initialConversationId != null && initialConversationId.isNotEmpty) {
      await _openConversationById(initialConversationId);
    }
  }

  Future<void> _showEinoDataNoticeIfNeeded() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('eino_data_notice_seen_v1') == true || !mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تنبيه الخصوصية وتحسين Eino'),
          content: const Text(
            'لتحليل أداء Eino وتطويره وتحسين المزودات، نستخدم بعض البيانات التشغيلية عند استخدامه، مثل نوع الطلب، المزود والنموذج المستخدمين، زمن الاستجابة، حالة النجاح أو الخطأ، واستهلاك وحدات الاستخدام.\n\nلا يتم وضع نصوص محادثاتك أو أرقام الطلاب أو عناوين IP أو محتوى ملفاتك داخل لوحة مراقبة Eino، وسجل المراقبة التشغيلي محدود المدة.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('فهمت، متابعة'),
            ),
          ],
        ),
      ),
    );
    await prefs.setBool('eino_data_notice_seen_v1', true);
  }

  @override
  void dispose() {
    // A route pop must not cancel an in-flight answer. Keep the stream listener
    // alive until its request future completes; UI callbacks already guard mounted.
    _chatStreamSubscription = null;
    _chatStreamCompleter = null;
    WidgetsBinding.instance.removeObserver(this);
    EinoMotionSession.markChatClosed();
    _successMoodTimer?.cancel();
    _errorMoodTimer?.cancel();
    _networkRecoveryTimer?.cancel();
    _controller.dispose();
    _composerFocus.dispose();
    _scroll.dispose();
    _recorder.dispose();
    _player.dispose();
    super.dispose();
  }

  String get _currentScreenId {
    switch (widget.source) {
      case 'materials': return 'materials';
      case 'subject': return 'subject';
      case 'schedule': return 'schedule';
      case 'student': return 'student';
      case 'progress': case 'xp': case 'badges': return 'xp';
      default: return 'home';
    }
  }

  String _sourceLabel(AppLocalizations l10n) {
    switch (widget.source) {
      case 'materials': return l10n.t('sourceMaterials');
      case 'schedule': return l10n.t('sourceSchedule');
      case 'progress': return l10n.t('sourceProgress');
      case 'xp': return l10n.t('sourceXp');
      case 'badges': return l10n.t('sourceBadges');
      case 'student': return l10n.t('sourceStudent');
      case 'subject': return l10n.t('subjectPageTitle');
      default: return l10n.t('sourceHome');
    }
  }


  // Create a short, topic-oriented title from the first user question rather than
  // storing the whole first message verbatim. Assistant replies never influence it.
  String _conversationTitle(String question) {
    var value = einoPlainText(question).replaceAll(RegExp(r'\s+'), ' ').trim();
    value = value.replaceFirst(RegExp(r'^(?:من فضلك\s+|لو سمحت\s+|ممكن\s+|هل يمكنك\s+|أريد منك\s+|عايزك\s+|اشرح لي\s+|اشرح\s+|حل لي\s+|حل\s+|ما هو\s+|ما هي\s+|كيف يمكنني\s+)', caseSensitive: false), '');
    value = value.replaceAll(RegExp(r'[؟?!。，،؛:]+$'), '').trim();
    if (value.isEmpty) value = einoPlainText(question).trim();
    final words = value.split(RegExp(r'\s+'));
    if (words.length > 7) value = '${words.take(7).join(' ')}…';
    if (value.length > 52) value = '${value.substring(0, 49).trimRight()}…';
    return value.isEmpty ? 'محادثة جديدة' : value;
  }

  Future<void> _send() async {
    if (!_ready || _sending || _uploading || _quotaExhausted || _networkUnavailable) return;
    final draft = _controller.text.trim();
    if (draft.isEmpty) return;
    final reply = _replyTo;
    final quotedText = reply?.text.trim() ?? '';
    final boundedQuote = quotedText.length > 1200 ? quotedText.substring(0, 1200) : quotedText;
    final prompt = reply == null
        ? draft
        : 'رسالة مقتبس منها للرد (${reply.user ? 'المستخدم' : 'إينو'}):\n$boundedQuote\n\nرد المستخدم: $draft';
    _controller.clear();
    _composerFocus.unfocus();
    setState(() => _replyTo = null);
    if (_conversationId == null && await AppDependencies.instance.authStorage.isLoggedIn) {
      try {
        _conversationId = await _repository.createConversation(title: _conversationTitle(prompt));
        await _loadHistory();
      } catch (_) {
        // The chat endpoint can still create the conversation server-side.
      }
    }
    _clearTransientMoods();
    setState(() {
      _messages.add(EinoMessage(true, draft, replyToText: reply?.text, replyToUser: reply?.user));
      _sending = true;
    });
    _scrollToBottom();
    await _requestAnswer(prompt, visiblePrompt: draft);
  }

  Future<void> _loadHistory() async {
    try {
      if (!await AppDependencies.instance.authStorage.isLoggedIn) return;
      final chats = await _repository.conversations(limit: 30);
      if (mounted) setState(() { _history..clear()..addAll(chats); });
    } catch (_) {}
  }

  Future<void> _openConversationById(String id) async {
    try {
      final detail = await _repository.conversation(id);
      if (!mounted) return;
      setState(() {
        _conversationId = id;
        _replyTo = null;
        _messages..clear()..addAll(detail.messages.map((m) => EinoMessage(m.user, m.content)));
      });
      _scrollToBottom();
    } catch (_) {
      if (mounted) AppFeedback.show(context, message: 'تعذر فتح محادثة إينو المطلوبة.', type: AppFeedbackType.error);
    }
  }

  Future<void> _openConversation(EinoConversation conversation) async {
    if (_sending || _uploading) return;
    try {
      final detail = await _repository.conversation(conversation.id);
      if (!mounted) return;
      setState(() {
        _conversationId = conversation.id;
        _replyTo = null;
        _messages..clear()..addAll(detail.messages.map((m) => EinoMessage(m.user, m.content)));
      });
      Navigator.of(context).pop();
      _scrollToBottom();
    } catch (e) {
      if (mounted) AppFeedback.show(context, message: ErrorMessage.from(context, e, fallbackKey: 'einoGenericError'), type: AppFeedbackType.error);
    }
  }

  Future<void> _retry(String prompt) async {
    if (!_ready || _sending || prompt.trim().isEmpty) return;
    _clearTransientMoods();
    setState(() {
      final index = _messages.lastIndexWhere((m) => m.isError && m.retryPrompt == prompt);
      if (index >= 0) _messages.removeAt(index);
      _sending = true;
    });
    await _requestAnswer(prompt);
  }

  EinoMessage _assistantMessageFromResponse(EinoChatResponse response) {
    return EinoMessage(
      false,
      response.message,
      sourceTitle: response.sources.isNotEmpty ? response.sources.first.title : null,
      sourceCitations: response.sources.map((source) {
        final title = source.title?.trim().isNotEmpty == true ? source.title!.trim() : 'ملف أكاديمي';
        final subject = source.subjectName?.trim().isNotEmpty == true ? ' • ${source.subjectName!.trim()}' : '';
        final page = source.pageNumber != null ? ' • الصفحة ${source.pageNumber}' : '';
        final year = source.year != null ? ' • ${source.year}' : '';
        final url = source.url?.trim().isNotEmpty == true ? '\n${source.url}' : '';
        return '$title$subject$page$year$url';
      }).toList(growable: false),
      actions: response.actions,
    );
  }

  Future<void> _persistTextTurn(String prompt, String answer) async {
    if (_conversationId == null || !await AppDependencies.instance.authStorage.isLoggedIn) return;
    try {
      await _repository.appendConversationMessage(conversationId: _conversationId!, user: true, content: prompt);
      await _repository.appendConversationMessage(conversationId: _conversationId!, user: false, content: answer);
    } catch (_) {
      // Persistence must not discard a response already shown to the student.
    }
    await _loadHistory();
  }

  Future<void> _requestAnswer(String prompt, {String? visiblePrompt}) async {
    var streamedText = '';
    _stopRequested = false;
    var lastStreamScroll = DateTime.fromMillisecondsSinceEpoch(0);
    int? streamedAssistantIndex;
    Timer? streamPaintTimer;
    var hasUnpaintedStreamText = false;
    EinoChatResponse? finalResponse;
    var serverPersistedTurn = false;

    void flushStreamText() {
      streamPaintTimer?.cancel();
      streamPaintTimer = null;
      if (!hasUnpaintedStreamText || !mounted) return;
      hasUnpaintedStreamText = false;
      setState(() {
        _streamHasContent = true;
        if (streamedAssistantIndex == null) {
          streamedAssistantIndex = _messages.length;
          _messages.add(EinoMessage(false, streamedText));
        } else {
          _messages[streamedAssistantIndex!] = EinoMessage(false, streamedText);
        }
      });
      final now = DateTime.now();
      if (now.difference(lastStreamScroll) >= const Duration(milliseconds: 140)) {
        lastStreamScroll = now;
        _scrollToBottom();
      }
    }
    if (mounted) setState(() => _streamHasContent = false);
    try {
      final l10n = AppLocalizations.of(context);
      final history = _messages.length > 10 ? _messages.sublist(_messages.length - 10) : List<EinoMessage>.from(_messages);
      var historyText = history.where((m) => !m.isError && m.text != (visiblePrompt ?? prompt)).map((m) => '${m.user ? 'المستخدم' : 'إينو'}: ${m.text}').join('\n');
      // Keep the app context safely below the Worker limit even when earlier
      // turns contain long code blocks or detailed explanations.
      if (historyText.length > 3600) historyText = historyText.substring(historyText.length - 3600);
      final contextPayload = [
        'current_screen: $_currentScreenId',
        'صفحة المستخدم الحالية: ${_sourceLabel(l10n)}.',
        'وقت الجهاز المحلي: ${DateTime.now().toIso8601String()}.',
        if (historyText.isNotEmpty) 'سياق المحادثة السابق:\n$historyText',
      ].join('\n');

      try {
        if (_loggedIn && _conversationId != null) {
          // Authenticated turns run in the durable Worker queue. Closing the app
          // no longer cancels provider generation or loses the final answer.
          final backgroundStop = Completer<void>();
          final requestKey = '${_conversationId!}:$prompt';
          if (_backgroundRequestKey != requestKey || _backgroundRequestId == null) {
            _backgroundRequestKey = requestKey;
            _backgroundRequestId = '${DateTime.now().microsecondsSinceEpoch}-${DateTime.now().millisecondsSinceEpoch}';
          }
          _chatStreamCompleter = backgroundStop;
          _backgroundJobActive = true;
          finalResponse = await _repository.chatInBackground(
            prompt: prompt,
            context: contextPayload,
            conversationId: _conversationId!,
            clientRequestId: _backgroundRequestId!,
            shouldStop: () => _stopRequested,
          );
          _chatStreamCompleter = null;
          _backgroundJobActive = false;
          if (_stopRequested || backgroundStop.isCompleted) return;
          if (finalResponse == null) throw const ApiException('لم تكتمل إجابة إينو.', retryable: true);
          _backgroundRequestKey = null;
          _backgroundRequestId = null;
          serverPersistedTurn = true;
        } else {
        try {
        final streamCompleted = Completer<void>();
        _chatStreamCompleter = streamCompleted;
        _chatStreamSubscription = _repository.chatStream(
          prompt: prompt,
          context: contextPayload,
          conversationId: _conversationId,
        ).listen((event) {
          if (event.type == 'delta' && event.text.isNotEmpty) {
            streamedText += event.text;
            hasUnpaintedStreamText = true;
            // Coalesce rapid SSE chunks into ~25fps UI updates. This keeps
            // streaming visibly fluid without rebuilding rich-text widgets
            // for every tiny token emitted by the provider.
            streamPaintTimer ??= Timer(const Duration(milliseconds: 40), flushStreamText);
          } else if (event.type == 'done') {
            flushStreamText();
            finalResponse = event.response;
          }
        }, onError: (Object error, StackTrace stackTrace) {
          if (!streamCompleted.isCompleted) streamCompleted.completeError(error, stackTrace);
        }, onDone: () {
          if (!streamCompleted.isCompleted) streamCompleted.complete();
        }, cancelOnError: true);
        await streamCompleted.future;
        flushStreamText();
        _chatStreamSubscription = null;
        _chatStreamCompleter = null;
        // Stopped by the student: keep the partial answer and end the turn.
        if (_stopRequested) return;
        if (finalResponse == null) {
          throw const ApiException('لم تكتمل إجابة Eino.', retryable: true);
        }
      } catch (streamError) {
        flushStreamText();
        // Older deployed Workers do not yet expose the SSE route. Keep the
        // established JSON endpoint as a compatibility path only for 404;
        // never issue a second generation after a partial streamed answer.
        final isMissingStreamRoute = streamError is ApiException && streamError.statusCode == 404 && streamedText.isEmpty;
        if (!isMissingStreamRoute) rethrow;
        finalResponse = await _repository.chat(
          prompt: prompt,
          context: contextPayload,
          conversationId: _conversationId,
        );
      }
      }

      final response = finalResponse;
      if (response == null) return;
      // Persist even if the student left the Eino route while generation was running.
      if (!serverPersistedTurn) {
        await _persistTextTurn(prompt, response.message);
      } else {
        await _loadHistory();
      }
      if (!mounted) return;
      final assistantMessage = _assistantMessageFromResponse(response);
      setState(() {
        if (streamedAssistantIndex == null) {
          _messages.add(assistantMessage);
        } else if (streamedAssistantIndex! < _messages.length) {
          _messages[streamedAssistantIndex!] = assistantMessage;
        }
        _streamHasContent = false;
      });
      EinoSuggestedAction? guidedNavigation;
      for (final action in response.actions) {
        if ((action.type == 'navigate' && action.guide) || action.type == 'show_feature_guide') {
          guidedNavigation = action;
          break;
        }
      }
      if (guidedNavigation != null) {
        final action = guidedNavigation;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && action != null) _executeSuggestedAction(action);
        });
      }
    } catch (onlineError) {
      if (mounted) {
        if (streamedAssistantIndex != null && streamedAssistantIndex! < _messages.length) {
          _messages.removeAt(streamedAssistantIndex!);
        }
        final apiError = onlineError is ApiException ? onlineError : null;
        final code = apiError?.code ?? '';
        if (code == 'EINO_JOB_INTERRUPTED' || code == 'EINO_PROVIDER_ERROR' || code == 'EINO_TIMEOUT' || code == 'EINO_JOB_ALREADY_RUNNING') {
          _backgroundRequestKey = null;
          _backgroundRequestId = null;
        }
        final quotaError = code == 'EINO_DAILY_LIMITED' || code == 'EINO_GLOBAL_LIMITED' || code == 'EINO_RATE_LIMITED';
        final networkError = apiError?.isOffline == true;
        setState(() {
          _streamHasContent = false;
          _quotaExhausted = quotaError;
          _networkUnavailable = networkError;
          if (networkError) _pendingNetworkPrompt = prompt;
          if (!networkError && !quotaError) {
            _messages.add(EinoMessage(false, ErrorMessage.from(context, onlineError, fallbackKey: 'einoGenericError'), isError: true, retryPrompt: prompt));
          }
        });
        if (networkError) _watchForNetworkRecovery();
        _showErrorMoodBriefly();
      }
    } finally {
      streamPaintTimer?.cancel();
      if (mounted) {
        final latestAssistant = _latestAssistantMessage;
        setState(() {
          _sending = false;
          _backgroundJobActive = false;
          _chatStreamCompleter = null;
          _streamHasContent = false;
        });
        if (latestAssistant != null && !latestAssistant.isError) {
          _showSuccessMoodBriefly();
        }
      }
      _scrollToBottom();
    }
  }

  void _watchForNetworkRecovery() {
    _networkRecoveryTimer?.cancel();
    _networkRecoveryTimer = Timer.periodic(const Duration(seconds: 4), (timer) async {
      if (!mounted || !_networkUnavailable) { timer.cancel(); return; }
      try {
        final socket = await Socket.connect('1.1.1.1', 53, timeout: const Duration(seconds: 2));
        socket.destroy();
        timer.cancel();
        final prompt = _pendingNetworkPrompt;
        if (!mounted || prompt == null || prompt.isEmpty) return;
        setState(() { _networkUnavailable = false; _pendingNetworkPrompt = null; _sending = true; });
        await _requestAnswer(prompt);
      } catch (_) {
        // Keep probing without disturbing the draft or the visible conversation.
      }
    });
  }

  void _stopStreaming() {
    final completer = _chatStreamCompleter;
    if (completer == null || completer.isCompleted) return;
    if (_backgroundJobActive) {
      _stopRequested = true;
      completer.complete();
      AppFeedback.show(context, message: 'أوقفت الانتظار فقط؛ ستواصل إينو العمل في الخلفية وستصلك إشعار عند اكتمالها.', type: AppFeedbackType.info);
      return;
    }
    _stopRequested = true;
    final subscription = _chatStreamSubscription;
    if (subscription != null) unawaited(subscription.cancel());
    completer.complete();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
    });
  }

  Future<void> _pickMedia() async {
    if (_sending || _uploading) return;
    final l10n = AppLocalizations.of(context);
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Wrap(children: [
          ListTile(leading: const Icon(Icons.image_outlined), title: Text(l10n.t('einoAttachImage')), subtitle: Text(l10n.t('einoVisionSubtitle')), onTap: () => Navigator.pop(context, 'image')),
          ListTile(leading: const Icon(Icons.description_outlined), title: Text(l10n.t('einoAttachDocument')), subtitle: Text(l10n.t('einoDocumentSubtitle')), onTap: () => Navigator.pop(context, 'document')),
        ]),
      ),
    );
    if (!mounted || choice == null) return;
    final result = await FilePicker.platform.pickFiles(withData: true, type: choice == 'image' ? FileType.image : FileType.custom, allowedExtensions: choice == 'document' ? ['pdf', 'docx', 'txt', 'md', 'csv', 'xlsx', 'pptx'] : null);
    if (result == null || result.files.isEmpty) return;
    final file = result.files.single;
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) return;
    if (bytes.length > 20 * 1024 * 1024) {
      if (mounted) {
        AppFeedback.show(context, message: AppLocalizations.of(context).t('einoFileTooLarge'), type: AppFeedbackType.warning);
      }
      return;
    }
    _clearTransientMoods();
    setState(() => _uploading = true);
    var operationSucceeded = false;
    try {
      final name = file.name;
      if (_conversationId == null && await AppDependencies.instance.authStorage.isLoggedIn) {
        _conversationId = await _repository.createConversation(title: name);
        await _loadHistory();
      }
      if (choice == 'image') {
        final request = await _askImagePrompt();
        if (!mounted || request == null) return;
        final optimized = await EinoVisionOptimizer.optimize(
          original: bytes,
          contentType: _mime(name),
          highDetail: request.highDetail,
        );
        final dataUrl = await EinoVisionOptimizer.toDataUrl(
          bytes: optimized.bytes,
          contentType: optimized.contentType,
        );
        final text = await _repository.imageAnalysis(
          imageDataUrl: dataUrl,
          prompt: request.prompt,
          conversationId: _conversationId,
          attachmentName: name,
        );
        if (mounted) {
          setState(() {
            _messages.add(EinoMessage(true, '🖼️ $name\n${request.prompt}'));
            _messages.add(EinoMessage(false, text));
          });
          operationSucceeded = true;
        }
        if (_conversationId != null) await _loadHistory();
      } else {
        final text = await _repository.fileAnalysis(
          bytes: bytes,
          filename: name,
          contentType: _mime(name),
          conversationId: _conversationId,
          prompt: 'حلل هذا الملف بدقة، استخرج أهم المعلومات منه، ثم قدم ملخصًا واضحًا ومنظمًا بالعربية. إذا كان الملف أكاديميًا، ركز على المفاهيم والقوانين والنقاط المهمة للمذاكرة ولا تضف معلومات غير موجودة فيه.',
        );
        if (mounted) {
          setState(() {
            _messages.add(EinoMessage(true, '📄 $name'));
            _messages.add(EinoMessage(false, text));
          });
          operationSucceeded = true;
        }
        if (_conversationId != null) await _loadHistory();
      }
      _scrollToBottom();
    } catch (e) {
      if (mounted) {
        setState(() => _messages.add(EinoMessage(false, ErrorMessage.from(context, e, fallbackKey: 'einoGenericError'), isError: true)));
        _showErrorMoodBriefly();
      }
    } finally {
      if (mounted) {
        setState(() => _uploading = false);
        if (operationSucceeded) _showSuccessMoodBriefly();
      }
    }
  }

  Future<_EinoVisionPrompt?> _askImagePrompt() async {
    final l10n = AppLocalizations.of(context);
    final controller = TextEditingController(
      text: 'حلل هذه الصورة بدقة، واقرأ النصوص والمخططات والعناصر المهمة فيها. إذا كانت أكاديمية فاشرح ما يظهر فيها دون اختلاق معلومات.',
    );
    var highDetail = false;
    try {
      final request = await showDialog<_EinoVisionPrompt>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: Text(l10n.t('einoVisionDialogTitle')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: controller,
                    minLines: 3,
                    maxLines: 7,
                    autofocus: true,
                    textDirection: TextDirection.rtl,
                    decoration: InputDecoration(
                      hintText: l10n.t('einoVisionPromptHint'),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(l10n.t('einoVisionQualityLabel'), style: Theme.of(dialogContext).textTheme.titleSmall),
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: Text(l10n.t('einoVisionQualityBalanced')),
                        selected: !highDetail,
                        onSelected: (_) => setDialogState(() => highDetail = false),
                      ),
                      ChoiceChip(
                        label: Text(l10n.t('einoVisionQualityHighDetail')),
                        selected: highDetail,
                        onSelected: (_) => setDialogState(() => highDetail = true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l10n.t('einoVisionQualityHint'),
                    style: Theme.of(dialogContext).textTheme.bodySmall?.copyWith(
                      color: Theme.of(dialogContext).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(l10n.t('cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(
                  dialogContext,
                  _EinoVisionPrompt(controller.text.trim(), highDetail: highDetail),
                ),
                child: Text(l10n.t('einoVisionAnalyze')),
              ),
            ],
          ),
        ),
      );
      if (request == null || request.prompt.trim().isEmpty) return null;
      return request;
    } finally {
      controller.dispose();
    }
  }

  String _mime(String name) {
    switch (name.toLowerCase().split('.').last) {
      case 'jpg': case 'jpeg': return 'image/jpeg';
      case 'png': return 'image/png';
      case 'webp': return 'image/webp';
      case 'pdf': return 'application/pdf';
      case 'docx': return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      case 'txt': return 'text/plain';
      case 'm4a': return 'audio/mp4';
      case 'mp3': return 'audio/mpeg';
      case 'wav': return 'audio/wav';
      default: return 'application/octet-stream';
    }
  }

  Future<void> _toggleRecording() async {
    if (_sending || _uploading) return;
    if (_recording) {
      final locale = Localizations.localeOf(context).languageCode;
      String? path;
      try {
        path = await _recorder.stop();
      } catch (error) {
        if (mounted) {
          setState(() => _messages.add(EinoMessage(
                false,
                ErrorMessage.from(context, error, fallbackKey: 'einoGenericError'),
                isError: true,
              )));
          _showErrorMoodBriefly();
        }
      }
      if (mounted) setState(() => _recording = false);
      _recorder.reset();
      if (path == null || path.isEmpty) return;
      if (mounted) setState(() => _uploading = true);
      try {
        final file = File(path);
        final language = const {'ar', 'en', 'fr'}.contains(locale) ? locale : 'ar';
        final text = await _repository.stt(
          bytes: await file.readAsBytes(),
          filename: 'eino_recording.m4a',
          contentType: 'audio/mp4',
          language: language,
        );
        if (text.trim().isNotEmpty && mounted) {
          _controller.text = text.trim();
          _controller.selection = TextSelection.collapsed(offset: _controller.text.length);
        }
      } catch (error) {
        if (mounted) {
          setState(() => _messages.add(EinoMessage(
                false,
                ErrorMessage.from(context, error, fallbackKey: 'einoGenericError'),
                isError: true,
              )));
          _showErrorMoodBriefly();
        }
      } finally {
        if (mounted) setState(() => _uploading = false);
        try { await File(path).delete(); } catch (_) {}
      }
      return;
    }

    _clearTransientMoods();
    try {
      await _recorder.checkPermission();
      if (!_recorder.hasPermission) {
        if (mounted) {
          AppFeedback.show(context, message: AppLocalizations.of(context).t('einoMicPermission'), type: AppFeedbackType.warning);
        }
        return;
      }
      final path = '${Directory.systemTemp.path}/eino_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.record(
        path: path,
        recorderSettings: const RecorderSettings(
          sampleRate: 44100,
          bitRate: 128000,
          androidEncoderSettings: AndroidEncoderSettings(
            androidEncoder: AndroidEncoder.aacLc,
          ),
          iosEncoderSettings: IosEncoderSetting(
            iosEncoder: IosEncoder.kAudioFormatMPEG4AAC,
          ),
        ),
      );
      if (mounted) setState(() => _recording = true);
    } catch (error) {
      if (mounted) {
        setState(() => _messages.add(EinoMessage(
              false,
              ErrorMessage.from(context, error, fallbackKey: 'einoGenericError'),
              isError: true,
            )));
        _showErrorMoodBriefly();
      }
    }
  }


  Future<void> _showMessageMenu(EinoMessage message) async {
    final l10n = AppLocalizations.of(context);
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (!message.isError && message.text.trim().isNotEmpty) ListTile(leading: const Icon(Icons.reply_rounded), title: Text(l10n.t('einoReply')), onTap: () => Navigator.pop(sheetContext, 'reply')),
        ListTile(leading: const Icon(Icons.content_copy_rounded), title: Text(l10n.t('copy')), onTap: () => Navigator.pop(sheetContext, 'copy')),
        if (!message.user && !message.isError && message.text.trim().isNotEmpty) ListTile(leading: const Icon(Icons.volume_up_outlined), title: Text(l10n.t('einoListen')), onTap: () => Navigator.pop(sheetContext, 'listen')),
        const SizedBox(height: 8),
      ])),
    );
    if (!mounted || action == null) return;
    if (action == 'copy') await _copyMessage(message);
    if (action == 'listen') await _speak(message);
    if (action == 'reply') {
      setState(() => _replyTo = message);
      _composerFocus.requestFocus();
    }
  }

  Future<void> _copyMessage(EinoMessage message) async {
    if (message.text.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: einoPlainText(message.text)));
    if (!mounted) return;
    AppFeedback.show(context, message: AppLocalizations.of(context).t('copied'), type: AppFeedbackType.success);
  }

  Future<void> _speak(EinoMessage message) async {
    if (message.user || message.text.trim().isEmpty) return;
    try {
      await _player.stop();
      if (mounted) setState(() { _readerActive = true; _readerPaused = false; });
      for (final chunk in _ttsChunks(einoPlainText(message.text, forSpeech: true))) {
        if (!mounted) return;
        final audio = await _repository.tts(text: chunk);
        if (audio == null) continue;
        // Subscribe before starting playback so short clips cannot finish before
        // the completion listener is attached.
        final completed = _player.onPlayerComplete.first;
        if (audio.base64 != null && audio.base64!.isNotEmpty) {
          await _player.play(BytesSource(base64Decode(audio.base64!)));
        } else if (audio.url != null && audio.url!.isNotEmpty) {
          await _player.play(UrlSource(audio.url!));
        } else {
          continue;
        }
        await completed;
      }
    } catch (e) {
      if (mounted) {
        AppFeedback.show(context, message: ErrorMessage.from(context, e, fallbackKey: 'einoGenericError'), type: AppFeedbackType.error);
        _showErrorMoodBriefly();
      }
    } finally {
      if (mounted) setState(() { _readerActive = false; _readerPaused = false; });
    }
  }

  Future<void> _toggleReaderPlayback() async {
    if (!_readerActive) return;
    if (_readerPaused) {
      await _player.resume();
      if (mounted) setState(() => _readerPaused = false);
    } else {
      await _player.pause();
      if (mounted) setState(() => _readerPaused = true);
    }
  }

  List<String> _ttsChunks(String value) {
    final clean = value
        .replaceAll(RegExp(r'```[\s\S]*?```'), ' ')
        .replaceAll(RegExp(r'[*_#`>]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.isEmpty) return const [];
    final chunks = <String>[];
    var remaining = clean;
    while (remaining.length > 190) {
      var cut = remaining.lastIndexOf(RegExp(r'[.!?؟،؛]'), 190);
      if (cut < 100) cut = remaining.lastIndexOf(' ', 190);
      if (cut < 1) cut = 190;
      chunks.add(remaining.substring(0, cut + (remaining[cut] == ' ' ? 0 : 1)).trim());
      remaining = remaining.substring(cut + 1).trimLeft();
    }
    if (remaining.isNotEmpty) chunks.add(remaining);
    return chunks;
  }

  void _newChat({bool closeDrawer = false}) {
    if (_sending || _uploading) return;
    setState(() {
      _messages.clear();
      _conversationId = null;
      _replyTo = null;
    });
    if (closeDrawer && mounted) Navigator.of(context).pop();
  }


  Future<void> _loadCapabilities() async {
    if (!_ready || _loadingCapabilities) return;
    setState(() => _loadingCapabilities = true);
    try {
      final capabilities = await _repository.capabilities();
      if (mounted) setState(() => _capabilities = capabilities);
    } catch (_) {
      if (mounted) setState(() => _capabilities = null);
    } finally {
      if (mounted) setState(() => _loadingCapabilities = false);
    }
  }

  Future<void> _openLearningHub() async {
    if (!_loggedIn) {
      AppFeedback.show(context, message: 'سجّل الدخول لاستخدام أدوات التعلم وحفظ تقدمك.', type: AppFeedbackType.info);
      return;
    }
    Map<String, dynamic> progress = <String, dynamic>{};
    List<Map<String, dynamic>> quizzes = <Map<String, dynamic>>[];
    var loading = true;
    String? error;
    try {
      final values = await Future.wait([_repository.learningProgress(), _repository.quizzes()]);
      progress = values[0] as Map<String, dynamic>;
      quizzes = values[1] as List<Map<String, dynamic>>;
    } catch (e) { error = e.toString(); }
    loading = false;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, setDialogState) {
        Future<void> refresh() async {
          setDialogState(() { loading = true; error = null; });
          try {
            final values = await Future.wait([_repository.learningProgress(), _repository.quizzes()]);
            progress = values[0] as Map<String, dynamic>;
            quizzes = values[1] as List<Map<String, dynamic>>;
          } catch (e) { error = e.toString(); }
          if (context.mounted) setDialogState(() => loading = false);
        }
        final summary = progress['summary'] is Map ? Map<String, dynamic>.from(progress['summary']) : <String, dynamic>{};
        final topics = progress['topics'] is List ? (progress['topics'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];
        final insights = progress['insights'] is Map ? Map<String, dynamic>.from(progress['insights']) : <String, dynamic>{};
        final weakTopics = insights['weakTopics'] is List ? (insights['weakTopics'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];
        final recommendations = insights['recommendations'] is List ? (insights['recommendations'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];
        final studyPlan = progress['studyPlan'] is List ? (progress['studyPlan'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];
        final adaptive = progress['adaptiveDifficulty'] is Map ? Map<String, dynamic>.from(progress['adaptiveDifficulty']) : <String, dynamic>{};
        return AlertDialog(
          title: const Row(children: [Icon(Icons.school_outlined), SizedBox(width: 9), Text('مركز التعلم')]),
          content: SizedBox(width: double.maxFinite, height: 430, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (loading) const LinearProgressIndicator(),
            if (error != null) Text(error!, style: const TextStyle(color: Colors.red)),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _learningStat('ساعات الدراسة', '${((num.tryParse('${summary['totalMinutes']}') ?? 0) / 60).toStringAsFixed(1)}', Icons.schedule),
              _learningStat('الموضوعات', '${summary['topicCount'] ?? 0}', Icons.menu_book_outlined),
              _learningStat('الأنشطة', '${summary['eventCount'] ?? 0}', Icons.insights_outlined),
              _learningStat('متوسط النتائج', summary['averageScore'] == null ? '—' : '${(num.tryParse('${summary['averageScore']}') ?? 0).toStringAsFixed(1)}%', Icons.trending_up),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: FilledButton.icon(onPressed: () async { await _recordStudyActivity(); await refresh(); }, icon: const Icon(Icons.add_task), label: const Text('تسجيل مذاكرة'))),
              const SizedBox(width: 8),
              Expanded(child: OutlinedButton.icon(onPressed: _createInteractiveQuiz, icon: const Icon(Icons.quiz_outlined), label: const Text('إنشاء اختبار'))),
            ]),
            const SizedBox(height: 7),
            OutlinedButton.icon(onPressed: _generateQuizFromPdf, icon: const Icon(Icons.picture_as_pdf_outlined), label: const Text('إنشاء اختبار من محاضرة PDF')),
            const SizedBox(height: 8),
            Row(children: [Expanded(child: OutlinedButton.icon(onPressed: _openMathVerifier, icon: const Icon(Icons.calculate_outlined), label: const Text('الحساب الرياضي'))), const SizedBox(width: 8), Expanded(child: OutlinedButton.icon(onPressed: _openEngineeringLab, icon: const Icon(Icons.engineering_outlined), label: const Text('المختبر الهندسي')))]),
            const SizedBox(height: 7),
            OutlinedButton.icon(onPressed: _openAdvancedMathLab, icon: const Icon(Icons.functions_outlined), label: const Text('مختبر الرياضيات المتقدمة')) ,
            const SizedBox(height: 7),
            OutlinedButton.icon(onPressed: _openInteractiveLab, icon: const Icon(Icons.science_outlined), label: const Text('المختبر التفاعلي: رسوم ومحاكاة')),
            const SizedBox(height: 7),
            OutlinedButton.icon(onPressed: _openAdvancedEngineeringLab, icon: const Icon(Icons.precision_manufacturing_outlined), label: const Text('المختبر الهندسي المتقدم')),
            const SizedBox(height: 7),
            OutlinedButton.icon(onPressed: _openInteractiveTutor, icon: const Icon(Icons.record_voice_over_outlined), label: const Text('جلسة المعلم التفاعلي')) ,
            const Divider(height: 20),
            const Text('اختباراتك المحفوظة', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            if (quizzes.isEmpty) const Text('لم تنشئ اختبارات بعد.', style: TextStyle(fontSize: 12)),
            if (quizzes.isNotEmpty) SizedBox(height: 82, child: ListView.builder(scrollDirection: Axis.horizontal, itemCount: quizzes.length, itemBuilder: (_, i) {
              final quiz = quizzes[i];
              return SizedBox(width: 205, child: Card(child: Padding(padding: const EdgeInsets.all(9), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(quiz['title']?.toString() ?? 'اختبار', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                const Spacer(),
                Text('${quiz['questionCount'] ?? 0} سؤال • ${quiz['attempts'] ?? 0} محاولة', style: const TextStyle(fontSize: 11)),
              ]))));
            })),
            const Divider(height: 20),
            Row(children: [const Icon(Icons.insights_outlined, size: 18), const SizedBox(width: 7), const Expanded(child: Text('تحليل مستواك الدراسي', style: TextStyle(fontWeight: FontWeight.w800))), Text(_learningTrendLabel(insights['trend']?.toString()), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700))]),
            if (adaptive.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5), child: Text('الصعوبة التكيفية التالية: ${_difficultyLabel(adaptive['difficulty']?.toString())} — ${adaptive['reason'] ?? ''}', style: const TextStyle(fontSize: 11))),
            if (studyPlan.isNotEmpty) ...[const SizedBox(height: 8), const Text('مسارك التعليمي المقترح', style: TextStyle(fontWeight: FontWeight.w800)), ...studyPlan.take(3).map((item) => ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.route_outlined), title: Text('${item['topic']}'), subtitle: Text('${item['nextAction']} • ${item['completedSteps']}/${item['totalSteps']} خطوات'), trailing: Text(item['averageScore'] == null ? 'جديد' : '${item['averageScore']}%')))],
            if (recommendations.isNotEmpty) ...recommendations.take(3).map((item) => Padding(padding: const EdgeInsets.only(top: 6), child: Container(width: double.infinity, padding: const EdgeInsets.all(9), decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(10)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(item['reason']?.toString() ?? '', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)), const SizedBox(height: 3), Text(item['action']?.toString() ?? '', style: const TextStyle(fontSize: 11))])))),
            if (weakTopics.isNotEmpty) ...[
              const SizedBox(height: 5),
              const Text('موضوعات تحتاج إلى مراجعة', style: TextStyle(fontWeight: FontWeight.w800, color: Colors.deepOrange)),
              ...weakTopics.take(3).map((item) => ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text('${item['topic']}'), subtitle: Text('متوسط الأداء: ${item['averageScore']}%'), trailing: IconButton(tooltip: 'اختبار علاجي', icon: const Icon(Icons.replay_circle_filled_outlined), onPressed: () => _createRemedialQuiz(item['topic']?.toString())))),
            ],
            const Divider(height: 20),
            const Text('الموضوعات الأخيرة', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 5),
            Expanded(child: topics.isEmpty ? const Center(child: Text('لم تسجل أنشطة دراسية بعد. ابدأ بتسجيل أول جلسة مذاكرة.')) : ListView.separated(
              itemCount: topics.length, separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) { final item = topics[i]; final score = item['averageScore']; return ListTile(dense: true, contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.auto_stories_outlined), title: Text('${item['topic'] ?? 'موضوع'}'),
                subtitle: Text('${item['activities'] ?? 0} نشاط • ${item['minutes'] ?? 0} دقيقة'),
                trailing: score == null ? null : Text('${(num.tryParse('$score') ?? 0).toStringAsFixed(0)}%'),
              ); },
            )),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إغلاق'))],
        );
      }),
    );
  }

  String _difficultyLabel(String? value) => switch (value) { 'easy' => 'سهل', 'medium' => 'متوسط', 'hard' => 'صعب', 'mixed' => 'متدرج', _ => 'متوسط' };

  String _learningTrendLabel(String? trend) => switch (trend) {
    'improving' => 'في تحسن ↗', 'declining' => 'يحتاج انتباهاً ↘', 'stable' => 'مستقر', _ => 'بيانات غير كافية',
  };

  Future<void> _createRemedialQuiz(String? topic) async {
    try {
      final generated = await _repository.createRemedialQuiz(topic: topic);
      final id = generated['id']?.toString();
      final questions = generated['questions'] is List ? (generated['questions'] as List).whereType<Map>().map((q) => Map<String, dynamic>.from(q)).toList() : <Map<String, dynamic>>[];
      if (id == null || id.isEmpty || questions.isEmpty) throw StateError('لا توجد أسئلة علاجية متاحة حالياً.');
      if (!mounted) return;
      await _runInteractiveQuiz(id: id, title: generated['title']?.toString() ?? 'اختبار علاجي', questions: questions);
    } catch (e) {
      if (mounted) AppFeedback.show(context, message: e.toString(), type: AppFeedbackType.info);
    }
  }

  Widget _learningStat(String label, String value, IconData icon) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 17), const SizedBox(width: 6), Text('$label: $value', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))]),
  );

  Future<void> _recordStudyActivity() async {
    final topic = TextEditingController();
    final minutes = TextEditingController(text: '25');
    final notes = TextEditingController();
    final accepted = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('تسجيل جلسة مذاكرة'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: topic, autofocus: true, decoration: const InputDecoration(labelText: 'المادة أو الموضوع')),
        TextField(controller: minutes, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'المدة بالدقائق')),
        TextField(controller: notes, maxLines: 2, decoration: const InputDecoration(labelText: 'ملاحظات (اختياري)')),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تسجيل'))],
    ));
    if (accepted == true && topic.text.trim().isNotEmpty) {
      final value = int.tryParse(minutes.text.trim()) ?? 0;
      try {
        await _repository.recordLearningEvent(topic: topic.text.trim(), eventType: 'study', minutes: value.clamp(0, 600).toInt(), notes: notes.text.trim());
        if (mounted) AppFeedback.show(context, message: 'تم تسجيل جلسة المذاكرة.', type: AppFeedbackType.success);
      } catch (e) { if (mounted) AppFeedback.show(context, message: e.toString(), type: AppFeedbackType.error); }
    }
    topic.dispose(); minutes.dispose(); notes.dispose();
  }

  Future<void> _openMathVerifier() async {
    final expression = TextEditingController();
    double? result;
    String? error;
    var checking = false;
    await showDialog<void>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setStateDialog) => AlertDialog(
      title: const Text('التحقق الحسابي'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('أدخل تعبيراً حسابياً للتحقق منه بمحرك مستقل.'),
        const SizedBox(height: 10),
        TextField(controller: expression, textDirection: TextDirection.ltr, decoration: const InputDecoration(hintText: '(180 × 3 × 10) + (240 × 4 × 10)', border: OutlineInputBorder())),
        if (checking) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
        if (result != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text('النتيجة المتحقق منها: $result', style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.green))),
        if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: const TextStyle(color: Colors.red))),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')), FilledButton(onPressed: checking ? null : () async {
        setStateDialog(() { checking = true; result = null; error = null; });
        try { final value = await _repository.verifyArithmetic(expression.text); if (ctx.mounted) setStateDialog(() => result = value); }
        catch (e) { if (ctx.mounted) setStateDialog(() => error = e.toString()); }
        if (ctx.mounted) setStateDialog(() => checking = false);
      }, child: const Text('تحقق'))],
    )));
    expression.dispose();
  }

  Future<void> _openAdvancedMathLab() async {
    var operation = 'polynomial_derivative';
    final coefficients = TextEditingController(text: '3,2,4');
    final a = TextEditingController(text: '1');
    final b = TextEditingController(text: '-3');
    final c = TextEditingController(text: '2');
    Map<String, dynamic>? result;
    String? failure;
    var busy = false;
    await showDialog<void>(context: context, builder: (dialogContext) => StatefulBuilder(builder: (ctx, setMathState) => AlertDialog(
      title: const Row(children: [Icon(Icons.functions_outlined), SizedBox(width: 8), Text('مختبر الرياضيات المتقدمة')]),
      content: SizedBox(width: double.maxFinite, child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        const Text('عمليات رمزية وحلول جبرية حتمية. معاملات كثيرة الحدود مرتبة من الحد الثابت إلى أعلى قوة.'),
        DropdownButton<String>(value: operation, isExpanded: true, items: const [DropdownMenuItem(value:'polynomial_derivative',child:Text('اشتقاق كثيرة حدود')),DropdownMenuItem(value:'polynomial_integral',child:Text('تكامل كثيرة حدود')),DropdownMenuItem(value:'quadratic_roots',child:Text('حل معادلة تربيعية'))], onChanged:busy?null:(v)=>setMathState(() { operation=v??operation; result=null; failure=null; })),
        if (operation.startsWith('polynomial_')) TextField(controller:coefficients,textDirection:TextDirection.ltr,decoration:const InputDecoration(labelText:'المعاملات مثال: 3,2,4',helperText:'تمثل 3 + 2x + 4x²')),
        if (operation == 'quadratic_roots') ...[
          TextField(controller:a,textDirection:TextDirection.ltr,keyboardType:const TextInputType.numberWithOptions(signed:true,decimal:true),decoration:const InputDecoration(labelText:'المعامل a')),
          TextField(controller:b,textDirection:TextDirection.ltr,keyboardType:const TextInputType.numberWithOptions(signed:true,decimal:true),decoration:const InputDecoration(labelText:'المعامل b')),
          TextField(controller:c,textDirection:TextDirection.ltr,keyboardType:const TextInputType.numberWithOptions(signed:true,decimal:true),decoration:const InputDecoration(labelText:'المعامل c')),
        ],
        if (busy) const LinearProgressIndicator(),
        if (result != null) Padding(padding:const EdgeInsets.only(top:10),child:Text('${result!['representation']?.toString() ?? 'الجذور: ${(result!['roots'] as List? ?? const []).join(' ، ')}'}${operation == 'polynomial_integral' ? ' + C' : ''}',style:const TextStyle(fontWeight:FontWeight.w800))),
        if (failure != null) Text(failure!,style:const TextStyle(color:Colors.red)),
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('إغلاق')),FilledButton.icon(onPressed:busy?null:()async{
        setMathState(() { busy=true; result=null; failure=null; });
        try {
          Map<String,dynamic> payload;
          if(operation.startsWith('polynomial_')) {
            final values=coefficients.text.split(',').map((v)=>double.tryParse(v.trim())).toList();
            if(values.isEmpty||values.length>6||values.any((v)=>v==null)) throw const FormatException('أدخل من 1 إلى 6 معاملات رقمية مفصولة بفواصل.');
            payload={'operation':operation,'coefficients':values};
          } else {
            final av=double.tryParse(a.text),bv=double.tryParse(b.text),cv=double.tryParse(c.text);
            if(av==null||bv==null||cv==null) throw const FormatException('أدخل معاملات صحيحة.');
            payload={'operation':operation,'a':av,'b':bv,'c':cv};
          }
          final value=await _repository.advancedMath(payload);
          if(ctx.mounted)setMathState(()=>result=value);
        } catch(e) { if(ctx.mounted)setMathState(()=>failure=e is FormatException?e.message:e.toString()); }
        if(ctx.mounted)setMathState(()=>busy=false);
      },icon:const Icon(Icons.calculate),label:const Text('تنفيذ'))]
    )));
    coefficients.dispose();a.dispose();b.dispose();c.dispose();
  }

  Future<void> _openInteractiveTutor() async {
    if (!_loggedIn) {
      AppFeedback.show(context, message: 'سجّل الدخول لحفظ جلستك التعليمية.', type: AppFeedbackType.info);
      return;
    }
    final topic = TextEditingController();
    final question = TextEditingController();
    final transcript = <String>[];
    String level = 'beginner';
    var busy = false;
    String? failure;
    String? conversationId;
    await showDialog<void>(context: context, builder: (dialogContext) => StatefulBuilder(builder: (ctx, setTutorState) {
      Future<void> sendTurn() async {
        final text = question.text.trim();
        if (text.isEmpty || busy) return;
        setTutorState(() { busy = true; failure = null; });
        try {
          conversationId ??= await _repository.createConversation(title: 'درس تفاعلي: ${topic.text.trim().isEmpty ? 'جلسة تعليمية' : topic.text.trim()}');
          final prompt = 'أنت معلم إينو التفاعلي. اشرح بأسلوب حواري تدريجي، اسأل سؤال تحقق واحداً في نهاية كل رد، ولا تكشف الحل الكامل قبل محاولة الطالب. إذا أخطأ فاشرح موضع الخطأ بلطف. مستوى الطالب: ${level == 'beginner' ? 'مبتدئ' : level == 'intermediate' ? 'متوسط' : 'متقدم'}. الموضوع: ${topic.text.trim().isEmpty ? 'حدده من الحوار' : topic.text.trim()}. رسالة الطالب: $text';
          final contextText = transcript.take(12).join('\n');
          final response = await _repository.chat(prompt: prompt, context: contextText, conversationId: conversationId);
          transcript.add('الطالب: $text');
          transcript.add('إينو: ${response.message}');
          await _repository.appendConversationMessage(conversationId: conversationId!, user: true, content: text);
          await _repository.appendConversationMessage(conversationId: conversationId!, user: false, content: response.message);
          question.clear();
        } catch (e) { failure = e.toString(); }
        if (ctx.mounted) setTutorState(() => busy = false);
      }
      return AlertDialog(
        title: const Row(children: [Icon(Icons.record_voice_over_outlined), SizedBox(width: 8), Text('المعلم التفاعلي')]),
        content: SizedBox(width: double.maxFinite, height: 440, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('تعلّم بالحوار: تشرح إينو المفهوم، ثم تسألك سؤالاً قصيراً لتتأكد من فهمك.'),
          const SizedBox(height: 8),
          TextField(controller: topic, decoration: const InputDecoration(labelText: 'الموضوع أو المادة')),
          DropdownButton<String>(value: level, isExpanded: true, items: const [DropdownMenuItem(value:'beginner',child:Text('مبتدئ')),DropdownMenuItem(value:'intermediate',child:Text('متوسط')),DropdownMenuItem(value:'advanced',child:Text('متقدم'))], onChanged: busy ? null : (v)=>setTutorState(()=>level=v??level)),
          const Divider(),
          Expanded(child: transcript.isEmpty ? const Center(child: Text('ابدأ بطرح سؤال أو اطلب شرح المفهوم من الصفر.')) : ListView.builder(itemCount: transcript.length,itemBuilder:(_,i)=>Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Align(alignment:i.isEven?Alignment.centerRight:Alignment.centerLeft,child:Container(padding:const EdgeInsets.all(10),decoration:BoxDecoration(color:i.isEven?Theme.of(ctx).colorScheme.primaryContainer:Theme.of(ctx).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(12)),child:Text(transcript[i])))))),
          TextField(controller: question, minLines: 1, maxLines: 3, decoration: const InputDecoration(hintText: 'اكتب سؤالك أو إجابتك...', border: OutlineInputBorder()), onSubmitted: (_) => sendTurn()),
          if (failure != null) Text(failure!, style: const TextStyle(color: Colors.red, fontSize: 11)),
          if (busy) const LinearProgressIndicator(),
        ])),
        actions: [TextButton(onPressed: busy?null:()=>Navigator.pop(ctx),child:const Text('إنهاء الجلسة')),FilledButton.icon(onPressed:busy?null:sendTurn,icon:const Icon(Icons.send),label:const Text('إرسال'))],
      );
    }));
    topic.dispose(); question.dispose();
  }

  Future<void> _openInteractiveLab() async {
    await showDialog<void>(context: context, builder: (_) => const EinoInteractiveLab());
  }

  Future<void> _openAdvancedEngineeringLab() async {
    await showDialog<void>(context: context, builder: (_) => const EinoAdvancedEngineeringLab());
  }

  Future<void> _openEngineeringLab() async {
    const modes = <String, String>{'newton_second_law':'قانون نيوتن الثاني (القوة)', 'ohms_law':'قانون أوم (الجهد)', 'density':'الكثافة', 'kinematics':'الحركة بتسارع ثابت', 'vector_2d':'محصلة متجهين ثنائيي الأبعاد', 'unit_conversion':'تحويل الوحدات', 'electrical_power':'القدرة الكهربائية', 'series_resistance':'مقاومات على التوالي', 'parallel_resistance':'مقاومات على التوازي', 'normal_stress':'الإجهاد الطبيعي', 'axial_strain':'الانفعال المحوري', 'moment':'عزم القوة', 'rectangle':'مساحة ومحيط مستطيل', 'concrete_volume':'حجم الخرسانة'};
    const fields = <String, List<String>>{'newton_second_law':['mass','acceleration'], 'ohms_law':['current','resistance'], 'density':['mass','volume'], 'kinematics':['initialVelocity','acceleration','time'], 'vector_2d':['x1','y1','x2','y2'], 'unit_conversion':['value'], 'electrical_power':['voltage','current'], 'series_resistance':['resistance1','resistance2'], 'parallel_resistance':['resistance1','resistance2'], 'normal_stress':['force','area'], 'axial_strain':['changeLength','originalLength'], 'moment':['force','arm'], 'rectangle':['length','width'], 'concrete_volume':['length','width','height']};
    const labels = <String, String>{'mass':'الكتلة (kg)','acceleration':'التسارع (m/s²)','current':'التيار (A)','resistance':'المقاومة (Ω)','volume':'الحجم (m³)','initialVelocity':'السرعة الابتدائية (m/s)','time':'الزمن (s)','x1':'المتجه الأول X','y1':'المتجه الأول Y','x2':'المتجه الثاني X','y2':'المتجه الثاني Y','value':'القيمة','voltage':'الجهد (V)','resistance1':'المقاومة الأولى (Ω)','resistance2':'المقاومة الثانية (Ω)','force':'القوة (N)','area':'المساحة (m²)','changeLength':'التغير في الطول (m)','originalLength':'الطول الأصلي (m)','arm':'ذراع القوة (m)','length':'الطول (m)','width':'العرض (m)','height':'الارتفاع (m)'};
    var mode = 'newton_second_law';
    final controllers = <String, TextEditingController>{for (final key in ['mass','acceleration','current','resistance','volume','initialVelocity','time','x1','y1','x2','y2','value','voltage','resistance1','resistance2','force','area','changeLength','originalLength','arm','length','width','height']) key: TextEditingController()};
    final from = TextEditingController(text: 'km'); final to = TextEditingController(text: 'm');
    Map<String, dynamic>? output; String? failure; var busy = false;
    await showDialog<void>(context: context, builder: (dialogContext) => StatefulBuilder(builder: (ctx, setDialogState) => AlertDialog(
      title: const Row(children: [Icon(Icons.engineering_outlined), SizedBox(width: 8), Text('المختبر الهندسي')]),
      content: SizedBox(width: double.maxFinite, child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        const Text('حسابات هندسية وفيزيائية حتمية مع إظهار القانون المستخدم.'), const SizedBox(height: 10),
        DropdownButton<String>(value: mode, isExpanded: true, items: modes.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(), onChanged: busy ? null : (v) => setDialogState(() { mode = v ?? mode; output = null; failure = null; })),
        ...fields[mode]!.map((key) => Padding(padding: const EdgeInsets.only(top: 8), child: TextField(controller: controllers[key], keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true), decoration: InputDecoration(labelText: labels[key], border: const OutlineInputBorder())))),
        if (mode == 'unit_conversion') Row(children: [Expanded(child: TextField(controller: from, decoration: const InputDecoration(labelText: 'من (km, m, cm...)'))), const SizedBox(width: 8), Expanded(child: TextField(controller: to, decoration: const InputDecoration(labelText: 'إلى (m, cm...)')))]),
        if (busy) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
        if (output != null) Padding(padding: const EdgeInsets.only(top: 12), child: DecoratedBox(decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)), child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('النتيجة: ${output!['value']} ${output!['unit']}', style: const TextStyle(fontWeight: FontWeight.w800)), const SizedBox(height: 4), Text('القانون: ${output!['formula']}'), if (output!['angleDegrees'] != null) Text('زاوية المحصلة: ${output!['angleDegrees']}°'), const SizedBox(height: 4), const Text('تم التحقق بواسطة محرك الحساب الهندسي.', style: TextStyle(fontSize: 11, color: Colors.green))])))),
        if (failure != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(failure!, style: const TextStyle(color: Colors.red))),
      ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')), FilledButton.icon(onPressed: busy ? null : () async {
        setDialogState(() { busy = true; output = null; failure = null; });
        try { final payload = <String, dynamic>{'mode':mode}; for (final key in fields[mode]!) { final value = double.tryParse(controllers[key]!.text.trim()); if (value == null) throw const FormatException('أدخل قيماً رقمية صحيحة لكل الحقول.'); payload[key] = value; } if (mode == 'unit_conversion') { payload['from'] = from.text.trim(); payload['to'] = to.text.trim(); } final result = await _repository.calculateEngineering(payload); if (ctx.mounted) setDialogState(() => output = result); }
        catch (e) { if (ctx.mounted) setDialogState(() => failure = e is FormatException ? e.message : e.toString()); }
        if (ctx.mounted) setDialogState(() => busy = false);
      }, icon: const Icon(Icons.calculate), label: const Text('احسب'))],
    )));
    for (final controller in controllers.values) { controller.dispose(); } from.dispose(); to.dispose();
  }

  Future<void> _generateQuizFromPdf() async {
    if (!_loggedIn) {
      AppFeedback.show(context, message: 'سجّل الدخول لإنشاء الاختبارات وحفظها.', type: AppFeedbackType.info);
      return;
    }
    final settings = await showDialog<Map<String, dynamic>>(context: context, builder: (ctx) {
      var count = 10;
      var difficulty = 'mixed';
      final subject = TextEditingController();
      return StatefulBuilder(builder: (ctx, setDialogState) => AlertDialog(
        title: const Text('اختبار من محاضرة PDF'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('ستقرأ إينو محتوى المحاضرة ثم تنشئ أسئلة من المعلومات الواردة فيها فقط.'),
          const SizedBox(height: 12),
          TextField(controller: subject, decoration: const InputDecoration(labelText: 'المادة أو الموضوع (اختياري)')),
          const SizedBox(height: 10),
          const Text('عدد الأسئلة'),
          DropdownButton<int>(value: count, isExpanded: true, items: [5, 10, 15, 20].map((v) => DropdownMenuItem(value: v, child: Text('$v أسئلة'))).toList(), onChanged: (v) => setDialogState(() => count = v ?? 10)),
          const SizedBox(height: 6),
          const Text('مستوى الصعوبة'),
          DropdownButton<String>(value: difficulty, isExpanded: true, items: const [DropdownMenuItem(value: 'easy', child: Text('سهل')), DropdownMenuItem(value: 'medium', child: Text('متوسط')), DropdownMenuItem(value: 'hard', child: Text('صعب')), DropdownMenuItem(value: 'mixed', child: Text('متدرج ومتنوع')), DropdownMenuItem(value: 'adaptive', child: Text('يتكيف مع مستواي'))], onChanged: (v) => setDialogState(() => difficulty = v ?? 'mixed')),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(ctx, {'count': count, 'difficulty': difficulty, 'subject': subject.text.trim()}), child: const Text('اختيار المحاضرة'))],
      ));
    });
    if (settings == null || !mounted) return;
    final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf'], withData: true);
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) return;
    if (bytes.length > 20 * 1024 * 1024) {
      AppFeedback.show(context, message: 'حجم المحاضرة يتجاوز الحد المسموح (20MB).', type: AppFeedbackType.warning);
      return;
    }
    setState(() => _uploading = true);
    try {
      final generated = await _repository.generateQuizFromPdf(
        bytes: bytes,
        filename: file.name,
        questionCount: settings['count'] as int,
        difficulty: settings['difficulty'] as String,
        subject: (settings['subject'] as String).isEmpty ? null : settings['subject'] as String,
      );
      final id = generated['id']?.toString();
      final questions = generated['questions'] is List
          ? (generated['questions'] as List).whereType<Map>().map((q) => Map<String, dynamic>.from(q)).toList()
          : <Map<String, dynamic>>[];
      if (id == null || id.isEmpty || questions.isEmpty) throw StateError('لم يرجع الخادم اختباراً صالحاً.');
      if (!mounted) return;
      AppFeedback.show(context, message: 'تم إنشاء ${questions.length} سؤالاً وحفظ الاختبار.', type: AppFeedbackType.success);
      await _runInteractiveQuiz(id: id, title: generated['title']?.toString() ?? 'اختبار من ${file.name}', questions: questions);
    } catch (e) {
      if (mounted) AppFeedback.show(context, message: e.toString(), type: AppFeedbackType.error);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _createInteractiveQuiz() async {
    final title = TextEditingController();
    final subject = TextEditingController();
    final drafts = <_EinoQuizDraft>[_EinoQuizDraft()];
    try {
      final accepted = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setDialogState) => AlertDialog(
        title: const Text('إنشاء اختبار تفاعلي'),
        content: SizedBox(width: double.maxFinite, height: 520, child: Column(children: [
          TextField(controller: title, decoration: const InputDecoration(labelText: 'عنوان الاختبار')),
          TextField(controller: subject, decoration: const InputDecoration(labelText: 'المادة أو الموضوع')),
          const SizedBox(height: 8),
          Expanded(child: ListView.builder(itemCount: drafts.length, itemBuilder: (_, index) {
            final q = drafts[index];
            return Card(margin: const EdgeInsets.only(bottom: 10), child: Padding(padding: const EdgeInsets.all(10), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [Expanded(child: Text('السؤال ${index + 1}', style: const TextStyle(fontWeight: FontWeight.w800))), if (drafts.length > 1) IconButton(onPressed: () { setDialogState(() { drafts.removeAt(index).dispose(); }); }, icon: const Icon(Icons.delete_outline))]),
              TextField(controller: q.prompt, maxLines: 2, decoration: const InputDecoration(labelText: 'نص السؤال')),
              RadioGroup<int>(groupValue: q.correctIndex, onChanged: (v) => setDialogState(() => q.correctIndex = v ?? 0), child: Column(children: [
                for (var option = 0; option < 4; option++) Row(children: [Radio<int>(value: option), Expanded(child: TextField(controller: q.options[option], decoration: InputDecoration(labelText: 'الخيار ${option + 1}')))]),
              ])),
              TextField(controller: q.explanation, decoration: const InputDecoration(labelText: 'تفسير الإجابة (اختياري)')),
              const Text('حدد الإجابة الصحيحة من أزرار الاختيار.', style: TextStyle(fontSize: 11)),
            ])));
          })),
          Align(alignment: AlignmentDirectional.centerStart, child: TextButton.icon(onPressed: drafts.length >= 40 ? null : () => setDialogState(() => drafts.add(_EinoQuizDraft())), icon: const Icon(Icons.add), label: const Text('إضافة سؤال'))),
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ الاختبار'))],
      )));
      if (accepted != true) return;
      if (title.text.trim().isEmpty || drafts.any((q) => q.prompt.text.trim().isEmpty || q.options.any((o) => o.text.trim().isEmpty))) {
        if (mounted) AppFeedback.show(context, message: 'أكمل عنوان الاختبار ونص كل سؤال وخياراته الأربعة.', type: AppFeedbackType.warning);
        return;
      }
      final questions = drafts.map((q) => <String, dynamic>{
        'prompt': q.prompt.text.trim(), 'options': q.options.map((o) => o.text.trim()).toList(),
        'correctIndex': q.correctIndex, 'explanation': q.explanation.text.trim(),
      }).toList();
      final saved = await _repository.createQuiz(title: title.text.trim(), subject: subject.text.trim().isEmpty ? null : subject.text.trim(), questions: questions);
      final id = saved['id']?.toString();
      if (id == null || id.isEmpty) throw StateError('لم يُرجع الخادم معرّف الاختبار.');
      if (mounted) await _runInteractiveQuiz(id: id, title: title.text.trim(), questions: questions);
    } catch (e) {
      if (mounted) AppFeedback.show(context, message: e.toString(), type: AppFeedbackType.error);
    } finally {
      title.dispose(); subject.dispose(); for (final q in drafts) { q.dispose(); }
    }
  }

  Future<void> _runInteractiveQuiz({required String id, required String title, required List<Map<String, dynamic>> questions}) async {
    final answers = List<int?>.filled(questions.length, null);
    var submitting = false;
    Map<String, dynamic>? result;
    await showDialog<void>(context: context, barrierDismissible: false, builder: (ctx) => StatefulBuilder(builder: (ctx, setDialogState) => AlertDialog(
      title: Text(title),
      content: SizedBox(width: double.maxFinite, height: 500, child: result == null ? Column(children: [
        Text('أجب عن ${questions.length} سؤالاً ثم أرسل إجاباتك للتصحيح.'), const SizedBox(height: 8),
        Expanded(child: ListView.builder(itemCount: questions.length, itemBuilder: (_, index) {
          final q = questions[index]; final options = (q['options'] as List).map((e) => e.toString()).toList();
          return Card(child: Padding(padding: const EdgeInsets.all(10), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${index + 1}. ${q['prompt']}', style: const TextStyle(fontWeight: FontWeight.w700)),
            RadioGroup<int>(groupValue: answers[index], onChanged: (v) => setDialogState(() => answers[index] = v), child: Column(children: [
              for (var option = 0; option < options.length; option++) RadioListTile<int>(dense: true, contentPadding: EdgeInsets.zero, value: option, title: Text(options[option])),
            ])),
          ])));
        })),
      ]) : _quizResultView(result!, questions)),
      actions: result == null ? [TextButton(onPressed: submitting ? null : () => Navigator.pop(ctx), child: const Text('إغلاق')), FilledButton(onPressed: submitting || answers.any((a) => a == null) ? null : () async {
        setDialogState(() => submitting = true);
        try { final response = await _repository.submitQuiz(quizId: id, answers: answers); if (ctx.mounted) setDialogState(() { result = response; submitting = false; }); }
        catch (e) { if (ctx.mounted) { setDialogState(() => submitting = false); AppFeedback.show(ctx, message: e.toString(), type: AppFeedbackType.error); } }
      }, child: submitting ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('تصحيح الاختبار'))] : [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('إنهاء'))],
    )));
  }

  Widget _quizResultView(Map<String, dynamic> result, List<Map<String, dynamic>> questions) {
    final score = result['score'] ?? 0;
    final review = result['review'] is List ? result['review'] as List : const [];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Center(child: Text('$score%', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900))),
      Center(child: Text('الإجابات الصحيحة: ${result['correctCount'] ?? 0} من ${result['totalCount'] ?? review.length}')),
      const Divider(),
      Expanded(child: ListView.builder(itemCount: review.length, itemBuilder: (_, i) {
        final item = review[i] is Map ? Map<String, dynamic>.from(review[i]) : <String, dynamic>{};
        final question = i < questions.length ? questions[i] : <String, dynamic>{};
        final options = question['options'] is List ? (question['options'] as List).map((v) => v.toString()).toList() : <String>[];
        final correctIndex = int.tryParse('${item['correctIndex'] ?? -1}') ?? -1;
        final correctAnswer = correctIndex >= 0 && correctIndex < options.length ? options[correctIndex] : 'غير متاح';
        return ListTile(dense: true, leading: Icon(item['isCorrect'] == true ? Icons.check_circle : Icons.cancel, color: item['isCorrect'] == true ? Colors.green : Colors.red), title: Text('${item['question'] ?? ''}'), subtitle: Text(item['explanation']?.toString().isNotEmpty == true ? '${item['explanation']}\nالإجابة الصحيحة: $correctAnswer' : 'الإجابة الصحيحة: $correctAnswer'));
      })),
    ]);
  }

  @override
  void didChangeMetrics() {
    if (!mounted || _handlingMetricsChange || !_scroll.hasClients) return;
    _handlingMetricsChange = true;
    final position = _scroll.position;
    _wasAtBottomBeforeKeyboardResize = position.maxScrollExtent - position.pixels < 72;
    _scrollOffsetBeforeKeyboardResize = position.pixels;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) { _handlingMetricsChange = false; return; }
      final next = _scroll.position;
      final target = _wasAtBottomBeforeKeyboardResize
          ? next.maxScrollExtent
          : (_scrollOffsetBeforeKeyboardResize ?? next.pixels).clamp(0.0, next.maxScrollExtent);
      _scroll.jumpTo(target);
      _handlingMetricsChange = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    if (!_ready) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return Scaffold(
      drawer: _drawer(cs, l10n),
      appBar: AppBar(
        leading: Builder(builder: (context) => IconButton(icon: const Icon(Icons.menu_rounded), tooltip: l10n.t('einoHistory'), onPressed: () => Scaffold.of(context).openDrawer())),
        titleSpacing: 4,
        title: Row(children: [EinoFace(size: 32, mood: _mood), const SizedBox(width: 8), Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(l10n.t('einoTitle'), style: const TextStyle(fontWeight: FontWeight.w800)), Text(_capabilities?.online == true ? l10n.t('einoOnlineReady') : l10n.t('einoOfflineMode'), style: TextStyle(fontSize: 10.1, color: _capabilities?.online == true ? cs.primary : cs.onSurfaceVariant, fontWeight: FontWeight.w700))])]),
        actions: const [SizedBox(width: 8)],
      ),
      body: Column(children: [
        Expanded(child: _messages.isEmpty ? _welcome(cs, l10n) : NotificationListener<ScrollNotification>(onNotification: (notification) {
          if (notification is ScrollStartNotification) { _pullToNewChat = 0; _pullTriggered = false; }
          if (notification is OverscrollNotification && notification.metrics.axis == Axis.vertical && notification.metrics.pixels >= notification.metrics.maxScrollExtent && notification.overscroll > 0 && !_sending && !_uploading && !_pullTriggered) {
            _pullToNewChat += notification.overscroll;
            if (_pullToNewChat >= 76) { _pullTriggered = true; HapticFeedback.mediumImpact(); _newChat(); }
          }
          if (notification is ScrollEndNotification) { _pullToNewChat = 0; _pullTriggered = false; }
          return false;
        }, child: ListView.builder(controller: _scroll, physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()), padding: const EdgeInsetsDirectional.fromSTEB(12.88, 11.04, 12.88, 22.08), itemCount: _messages.length + ((_uploading || (_sending && !_streamHasContent)) ? 1 : 0), itemBuilder: (_, i) {
          if (i == _messages.length) return _typingBubble(cs, uploading: _uploading);
          final message = _messages[i];
          // Keep message identity stable while streamed text is replaced with each delta.
          return EinoAnimatedEntry(key: ValueKey('eino-message-$i'), child: _bubble(context, message));
        }))),
        SafeArea(top: false, child: Padding(padding: const EdgeInsetsDirectional.fromSTEB(9.2, 3.68, 9.2, 9.2), child: _composer(cs, l10n))),
      ]),
    );
  }

  Future<void> _manageMemories() async {
    if (!await AppDependencies.instance.authStorage.isLoggedIn || !mounted) return;
    var memories = <EinoMemory>[];
    var loading = true;
    String? loadError;
    try { memories = await _repository.memories(limit: 100); } catch (e) { loadError = e.toString(); }
    loading = false;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, setDialogState) {
        Future<void> refresh() async {
          setDialogState(() { loading = true; loadError = null; });
          try { memories = await _repository.memories(limit: 100); }
          catch (e) { loadError = e.toString(); }
          if (context.mounted) setDialogState(() => loading = false);
        }
        Future<void> edit([EinoMemory? memory]) async {
          final content = TextEditingController(text: memory?.content ?? '');
          final category = TextEditingController(text: memory?.category ?? 'general');
          final accepted = await showDialog<bool>(context: context, builder: (editContext) => AlertDialog(
            title: Text(memory == null ? 'إضافة ذكرى' : 'تعديل الذكرى'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: content, maxLines: 4, maxLength: 1200, decoration: const InputDecoration(labelText: 'المحتوى')),
              const SizedBox(height: 8),
              TextField(controller: category, maxLength: 32, decoration: const InputDecoration(labelText: 'التصنيف (بالإنجليزية)')),
            ]),
            actions: [TextButton(onPressed: () => Navigator.pop(editContext, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(editContext, true), child: const Text('حفظ'))],
          ));
          if (accepted == true && content.text.trim().isNotEmpty) {
            try {
              if (memory == null) { await _repository.remember(content: content.text.trim(), category: category.text.trim().isEmpty ? 'general' : category.text.trim()); }
              else { await _repository.updateMemory(id: memory.id, content: content.text.trim(), category: category.text.trim().isEmpty ? 'general' : category.text.trim()); }
              await refresh();
            } catch (e) { if (context.mounted) AppFeedback.show(context, message: e.toString(), type: AppFeedbackType.error); }
          }
          content.dispose(); category.dispose();
        }
        return AlertDialog(
          title: const Text('ذاكرة إينو'),
          content: SizedBox(width: 440, height: 420, child: Column(children: [
            Align(alignment: AlignmentDirectional.centerEnd, child: TextButton.icon(onPressed: () => edit(), icon: const Icon(Icons.add), label: const Text('إضافة ذكرى'))),
            if (loading) const LinearProgressIndicator(),
            if (loadError != null) Text(loadError!, style: const TextStyle(color: Colors.red)),
            Expanded(child: memories.isEmpty ? const Center(child: Text('لا توجد ذكريات محفوظة بعد.')) : ListView.builder(
              itemCount: memories.length, itemBuilder: (_, i) { final item = memories[i]; return ListTile(
                title: Text(item.content, maxLines: 3, overflow: TextOverflow.ellipsis),
                subtitle: Text(item.category),
                trailing: Wrap(children: [
                  IconButton(tooltip: 'تعديل', onPressed: () => edit(item), icon: const Icon(Icons.edit_outlined)),
                  IconButton(tooltip: 'حذف', onPressed: () async { await _repository.forgetMemory(item.id); await refresh(); }, icon: const Icon(Icons.delete_outline)),
                ]),
              ); },
            )),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إغلاق'))],
        );
      }),
    );
  }

  Widget _drawer(ColorScheme cs, AppLocalizations l10n) {
    return Drawer(
      width: 264,
      child: SafeArea(
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(14, 15, 14, 12),
                  child: Row(children: [
                    const EinoFace(size: 42, mood: EinoMood.happy),
                    const SizedBox(width: 10),
                    Expanded(child: Text(l10n.t('einoHistory'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
                  ]),
                ),
                const Divider(height: 1),
                Expanded(
                  child: _history.isEmpty
                      ? Center(child: Text(l10n.t('einoNoHistory'), style: TextStyle(color: cs.onSurfaceVariant)))
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(7, 8, 7, 76),
                          itemCount: _history.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 2),
                          itemBuilder: (_, i) {
                            final chat = _history[i];
                            return ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 9),
                              leading: const Icon(Icons.chat_bubble_outline_rounded, size: 19),
                              title: Text(chat.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                              onTap: () => _openConversation(chat),
                              trailing: IconButton(
                                tooltip: l10n.t('delete'),
                                icon: const Icon(Icons.delete_outline_rounded, size: 19),
                                onPressed: () async {
                                  final confirmed = await showDialog<bool>(
                                    context: context,
                                    builder: (dialogContext) => AlertDialog(
                                      title: Text(l10n.t('einoDeleteChatTitle')),
                                      content: Text(chat.title),
                                      actions: [
                                        TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: Text(l10n.t('cancel'))),
                                        FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: Text(l10n.t('delete'))),
                                      ],
                                    ),
                                  );
                                  if (confirmed != true || !mounted) return;
                                  try {
                                    await _repository.deleteConversation(chat.id);
                                    if (!mounted) return;
                                    setState(() {
                                      if (_conversationId == chat.id) { _conversationId = null; _messages.clear(); _replyTo = null; }
                                      _history.removeWhere((item) => item.id == chat.id);
                                    });
                                  } catch (e) {
                                    if (mounted) AppFeedback.show(context, message: ErrorMessage.from(context, e, fallbackKey: 'einoGenericError'), type: AppFeedbackType.error);
                                  }
                                },
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
            PositionedDirectional(
              start: 14,
              bottom: 12,
              child: FloatingActionButton.small(
                heroTag: 'eino-drawer-new-chat',
                tooltip: l10n.t('newChat'),
                onPressed: () => _newChat(closeDrawer: true),
                child: const Icon(Icons.add_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _welcome(ColorScheme cs, AppLocalizations l10n) {
    return ListView(
      padding: const EdgeInsetsDirectional.fromSTEB(16.56, 20.24, 16.56, 18.4),
      children: [
        Center(
          child: Container(
            padding: const EdgeInsets.all(14.72),
            decoration: BoxDecoration(
              color: cs.primaryContainer.withValues(alpha: .45),
              shape: BoxShape.circle,
            ),
            child: EinoFace(size: 116, mood: _mood),
          ),
        ),
        const SizedBox(height: 14),
        Center(
          child: Text(
            l10n.t('einoGreeting'),
            style: const TextStyle(fontSize: 25.8, fontWeight: FontWeight.w800),
          ),
        ),
        const SizedBox(height: 6),
        Center(
          child: Text(
            l10n.t('withYou', {'section': _sourceLabel(l10n)}),
            textAlign: TextAlign.center,
            style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          l10n.t('einoWelcome'),
          textAlign: TextAlign.center,
          style: TextStyle(color: cs.onSurfaceVariant, height: 1.5),
        ),
      ],
    );
  }

  Widget _bubble(BuildContext context, EinoMessage m) {
    final cs = Theme.of(context).colorScheme;

    if (m.isError) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 460),
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsetsDirectional.fromSTEB(12.88, 11.96, 11.04, 8.28),
          decoration: BoxDecoration(
            color: cs.errorContainer,
            borderRadius: BorderRadius.circular(18).copyWith(
              bottomLeft: const Radius.circular(5),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const EinoFace(size: 34, mood: EinoMood.error),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      m.text,
                      style: TextStyle(color: cs.onErrorContainer, height: 1.5, fontSize: 16),
                    ),
                  ),
                ],
              ),
              if (m.retryPrompt != null)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    onPressed: _sending ? null : () => _retry(m.retryPrompt!),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(AppLocalizations.of(context).t('einoRetry')),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return GestureDetector(
      onLongPress: () => _showMessageMenu(m),
      child: Align(
      alignment: m.user
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 620),
        margin: const EdgeInsets.only(bottom: 12),
        padding: m.user
            ? const EdgeInsets.symmetric(horizontal: 13.8, vertical: 11.04)
            : const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        decoration: m.user
            ? BoxDecoration(
                color: cs.primary,
                borderRadius: const BorderRadiusDirectional.only(
                  topStart: Radius.circular(18),
                  topEnd: Radius.circular(18),
                  bottomStart: Radius.circular(18),
                  bottomEnd: Radius.circular(5),
                ),
              )
            : const BoxDecoration(),
        child: m.user
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (m.replyToText != null) Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 7),
                    padding: const EdgeInsetsDirectional.fromSTEB(9, 6, 8, 6),
                    decoration: BoxDecoration(color: cs.onPrimary.withValues(alpha: .13), borderRadius: BorderRadius.circular(9), border: BorderDirectional(start: BorderSide(color: cs.onPrimary.withValues(alpha: .7), width: 2))),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(m.replyToUser == true ? AppLocalizations.of(context).t('einoYourPreviousMessage') : AppLocalizations.of(context).t('einoAssistantMessage'), style: TextStyle(color: cs.onPrimary.withValues(alpha: .85), fontSize: 11, fontWeight: FontWeight.w700)),
                      Text(einoPlainText(m.replyToText!), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: cs.onPrimary.withValues(alpha: .9), fontSize: 12)),
                    ]),
                  ),
                  Text(m.text, style: TextStyle(color: cs.onPrimary, height: 1.55, fontSize: 16)),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const EinoFace(size: 31, mood: EinoMood.happy),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (m.imageBase64 != null) ...[
                              ClipRRect(
                                borderRadius: BorderRadius.circular(14),
                                child: Image.memory(base64Decode(m.imageBase64!), fit: BoxFit.contain),
                              ),
                              const SizedBox(height: 8),
                            ],
                            EinoMathText(
                              m.text,
                              style: TextStyle(color: cs.onSurface, height: 1.6, fontSize: 16),
                            ),
                          ],
                        ),
                      ),
                      if (!m.user && !m.isError && m.text.trim().isNotEmpty)
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                          padding: EdgeInsets.zero,
                          onPressed: () => _showMessageMenu(m),
                          icon: const Icon(Icons.more_horiz_rounded, size: 18),
                        ),
                    ],
                  ),
                  if (m.sourceCitations.isNotEmpty || (m.sourceTitle != null && m.sourceTitle!.trim().isNotEmpty))
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 40, top: 6, bottom: 2),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: (m.sourceCitations.isNotEmpty
                            ? m.sourceCitations.take(4).toList(growable: false)
                            : <String>['المصدر: ${m.sourceTitle}']).map((citation) => Container(
                          constraints: const BoxConstraints(maxWidth: 300),
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                          decoration: BoxDecoration(
                            color: cs.primaryContainer.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Icons.menu_book_outlined, size: 14, color: cs.primary),
                            const SizedBox(width: 5),
                            Flexible(child: Text(citation, maxLines: 2, overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11.5, color: cs.primary, fontWeight: FontWeight.w700))),
                          ]),
                        )).toList(growable: false),
                      ),
                    ),
                  if (m.actions.isNotEmpty)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 40, top: 8, bottom: 4),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: m.actions.map((action) => _actionProposal(context, action)).toList(growable: false),
                      ),
                    ),
                  const SizedBox(height: 5),
                ],
              ),
      ),
      ),
    );
  }

  String _actionTargetLabel(AppLocalizations l10n, String target) {
    switch (target) {
      case 'home': return l10n.t('navHome');
      case 'schedule': return l10n.t('navSchedule');
      case 'materials': return l10n.t('navMaterials');
      case 'downloads': return l10n.t('downloadsTitle');
      case 'media': return l10n.t('navMedia');
      case 'student': return l10n.t('navStudent');
      case 'notifications': return l10n.t('notifications');
      case 'tools': return l10n.t('engineeringTools');
      case 'market': return l10n.t('market');
      case 'xp': return l10n.t('viewXp');
      case 'more': return l10n.t('navMore');
      case 'settings': return l10n.t('settings');
      case 'general-chat': return l10n.t('generalChat');
      case 'feedback': return l10n.t('feedbackReports');
      case 'account-settings': return l10n.t('accountSettings');
      default: return l10n.t('einoActionOpen');
    }
  }

  String? _routeForSuggestedAction(EinoSuggestedAction action) {
    if (action.type != 'navigate') return null;
    const routes = <String, String>{
      'home': '/home', 'schedule': '/schedule', 'materials': '/materials',
      'downloads': '/downloads', 'media': '/media', 'student': '/student',
      'notifications': '/notifications', 'tools': '/tools', 'market': '/market',
      'xp': '/xp', 'more': '/more', 'settings': '/settings',
      'general-chat': '/general-chat', 'feedback': '/feedback', 'account-settings': '/account-settings',
    };
    final route = routes[action.target];
    if (route == null) return null;
    if (action.guide) {
      final tourId = action.target == 'account-settings' ? 'password' : action.target;
      return '$route?tour=${Uri.encodeQueryComponent(tourId ?? '')}';
    }
    return route;
  }

  Widget _actionProposal(BuildContext context, EinoSuggestedAction action) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final executed = _executedActionKeys.contains(action.key);
    final label = action.type == 'navigate'
        ? (action.target == 'account-settings' && action.guide
            ? 'فتح إعدادات الحساب وشرح تغيير كلمة المرور'
            : '${l10n.t('einoActionOpen')}: ${_actionTargetLabel(l10n, action.target ?? '')}')
        : action.type == 'show_feature_guide'
            ? (action.label.isNotEmpty ? action.label : 'عرض دليل الميزة')
            : l10n.t('einoActionReadNotifications');
    return OutlinedButton.icon(
      onPressed: executed || _sending || _uploading ? null : () => _executeSuggestedAction(action),
      icon: Icon(executed ? Icons.check_circle_rounded : Icons.play_arrow_rounded, size: 17),
      label: Text(executed ? l10n.t('einoActionDone') : label),
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        foregroundColor: executed ? cs.onSurfaceVariant : cs.primary,
        side: BorderSide(color: executed ? cs.outlineVariant : cs.primary.withValues(alpha: .55)),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      ),
    );
  }

  Future<void> _executeSuggestedAction(EinoSuggestedAction action) async {
    if (!action.isValid || !mounted) return;
    final l10n = AppLocalizations.of(context);
    if (action.type == 'show_feature_guide') {
      final featureRoutes = <String, String>{'password':'/account-settings','schedule':'/schedule','downloads':'/downloads','materials':'/materials','home':'/home','media':'/media','student':'/student','notifications':'/notifications','tools':'/tools','market':'/market','xp':'/xp','more':'/more','settings':'/settings'};
      final route = featureRoutes[action.featureId];
      if (route == null) return;
      final tourId = action.featureId == 'password' ? 'password' : action.featureId!;
      context.go('$route?tour=${Uri.encodeQueryComponent(tourId)}');
      return;
    }
    final isNavigation = action.type == 'navigate';
    final route = _routeForSuggestedAction(action);
    if (isNavigation && route == null) return;
    if (isNavigation && action.guide) {
      context.go(route!);
      return;
    }
    final description = isNavigation
        ? '${l10n.t('einoActionOpen')}: ${_actionTargetLabel(l10n, action.target ?? '')}'
        : '${l10n.t('einoActionReadNotifications')}\n${l10n.t('einoActionCount', {'count': action.ids.length.toString()})}';
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.t('einoActionConfirmTitle')),
        content: Text('${l10n.t('einoActionConfirmBody')}\n\n$description'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: Text(l10n.t('cancel'))),
          FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: Text(l10n.t('einoActionExecute'))),
        ],
      ),
    );
    if (approved != true || !mounted) return;

    if (isNavigation) {
      context.go(route!);
      return;
    }

    if (action.type == 'mark_notifications_read') {
      try {
        await AppDependencies.instance.notifications.markRead(action.ids);
        if (!mounted) return;
        setState(() => _executedActionKeys.add(action.key));
        AppFeedback.show(context, message: l10n.t('einoActionDone'), type: AppFeedbackType.success);
      } catch (e) {
        if (mounted) {
          AppFeedback.show(context, message: ErrorMessage.from(context, e, fallbackKey: 'einoGenericError'), type: AppFeedbackType.error);
        }
      }
    }
  }


  Widget _typingBubble(ColorScheme cs, {required bool uploading}) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 14.72, vertical: 12.88),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(18).copyWith(
            bottomLeft: const Radius.circular(5),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const EinoFace(size: 30, mood: EinoMood.thinking),
            const SizedBox(width: 9),
            uploading
                ? Text(
                    AppLocalizations.of(context).t('einoProcessing'),
                    style: TextStyle(color: cs.onSurfaceVariant),
                  )
                : EinoTypingDots(color: cs.onSurfaceVariant),
          ],
        ),
      ),
    );
  }

  Widget _replyPreview(ColorScheme cs, EinoMessage message) {
    final l10n = AppLocalizations.of(context);
    final quote = einoPlainText(message.text).replaceAll(RegExp(r'\s+'), ' ').trim();
    final preview = quote.length > 150 ? '${quote.substring(0, 147)}…' : quote;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 6, 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
        border: BorderDirectional(start: BorderSide(color: cs.primary, width: 3)),
      ),
      child: Row(children: [
        Icon(Icons.reply_rounded, color: cs.primary, size: 19),
        const SizedBox(width: 8),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(message.user ? l10n.t('einoReplyToYou') : l10n.t('einoReplyToAssistant'), style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700, fontSize: 12)),
          const SizedBox(height: 2),
          Text(preview, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5)),
        ])),
        IconButton(tooltip: l10n.t('einoCancelReply'), visualDensity: VisualDensity.compact, onPressed: () => setState(() => _replyTo = null), icon: const Icon(Icons.close_rounded, size: 19)),
      ]),
    );
  }

  Widget _composer(ColorScheme cs, AppLocalizations l10n) {
    final hasText = _controller.text.trim().isNotEmpty;
    final busy = _sending || _uploading;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_networkUnavailable)
          Container(width: double.infinity, margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
            decoration: BoxDecoration(color: const Color(0xFF8A4B16).withValues(alpha: .18), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE69A45).withValues(alpha: .55))),
            child: const Row(children: [Icon(Icons.wifi_off_rounded, color: Color(0xFFE69A45), size: 19), SizedBox(width: 9), Expanded(child: Text('لا يوجد اتصال بالإنترنت. ستعيد Eino إرسال طلبك تلقائياً عند عودة الاتصال.', style: TextStyle(color: Color(0xFFE6B77F), fontSize: 13)) )]),
          ),
        if (_quotaExhausted)
          Container(width: double.infinity, margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
            decoration: BoxDecoration(color: cs.errorContainer.withValues(alpha: .72), borderRadius: BorderRadius.circular(14)),
            child: Row(children: [Icon(Icons.hourglass_empty_rounded, color: cs.onErrorContainer, size: 19), const SizedBox(width: 9), Expanded(child: Text('انتهت حصة الاستخدام المتاحة حالياً. سيتاح الإرسال مجدداً عند تجدد الحصة.', style: TextStyle(color: cs.onErrorContainer, fontSize: 13)))]),
          ),
        if (_replyTo != null)
          _replyPreview(cs, _replyTo!),
        if (_readerActive)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(22)),
            child: Row(children: [
              Icon(Icons.volume_up_rounded, color: cs.primary),
              const SizedBox(width: 10),
              const Expanded(child: Text('Eino تقرأ الإجابة…', maxLines: 1, overflow: TextOverflow.ellipsis)),
              IconButton(tooltip: _readerPaused ? 'متابعة القراءة' : 'إيقاف مؤقت', onPressed: _toggleReaderPlayback, icon: Icon(_readerPaused ? Icons.play_arrow_rounded : Icons.pause_rounded)),
            ]),
          ),
        Container(
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: cs.outlineVariant.withValues(alpha: .45)),
          ),
          padding: const EdgeInsetsDirectional.fromSTEB(6, 5, 6, 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                tooltip: l10n.t('einoAttach'),
                onPressed: busy ? null : _pickMedia,
                icon: const Icon(Icons.add_rounded, size: 27),
              ),
              Expanded(
                child: TextField(
                  controller: _controller,
                  focusNode: _composerFocus,
                  minLines: 1,
                  maxLines: 6,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) { if (!busy && !_quotaExhausted && !_networkUnavailable && hasText) _send(); },
                  decoration: InputDecoration(
                    hintText: l10n.t('einoHint'),
                    border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, filled: false,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 5, vertical: 12),
                  ),
                ),
              ),
              if (!hasText && !busy)
                IconButton(
                  tooltip: _recording ? l10n.t('einoStopRecording') : l10n.t('einoVoice'),
                  onPressed: _toggleRecording,
                  color: _recording ? cs.error : null,
                  icon: Icon(_recording ? Icons.stop_circle_rounded : Icons.mic_none_rounded, size: 25),
                )
              else
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 3, bottom: 2),
                  child: IconButton.filled(
                    tooltip: _sending ? l10n.t('einoStop') : l10n.t('send'),
                    onPressed: _sending
                        ? _stopStreaming
                        : (busy || _quotaExhausted || _networkUnavailable || !hasText ? null : _send),
                    style: IconButton.styleFrom(shape: const CircleBorder(), padding: const EdgeInsets.all(12)),
                    icon: _sending
                        ? const Icon(Icons.stop_rounded, size: 23)
                        : busy
                            ? const SizedBox(width: 21, height: 21, child: CircularProgressIndicator(strokeWidth: 2.2))
                            : const Icon(Icons.arrow_upward_rounded, size: 23),
                  ),
                ),
            ],
          ),
        ),
        if (_recording) ...[
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(
              'جارٍ الاستماع… اضغط الميكروفون لإنهاء التسجيل وتحويله إلى نص',
              style: TextStyle(fontSize: 12, color: cs.primary),
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(6, 7, 6, 2),
            child: SizedBox(
              height: 36,
              width: MediaQuery.sizeOf(context).width - 48,
              child: AudioWaveforms(
                recorderController: _recorder,
                size: Size(MediaQuery.sizeOf(context).width - 48, 36),
                waveStyle: WaveStyle(
                  waveColor: cs.primary,
                  waveThickness: 2.2,
                  spacing: 3,
                  showMiddleLine: false,
                  extendWaveform: true,
                  waveformRenderMode: Localizations.localeOf(context).languageCode == 'ar'
                      ? WaveformRenderMode.rtl
                      : WaveformRenderMode.ltr,
                ),
              ),
            ),
          ),
        ],
        if (_uploading)
          Padding(padding: const EdgeInsets.only(top: 5), child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [const SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 1.8)), const SizedBox(width: 8), Text('جارٍ تحويل الصوت إلى نص…', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant))])),
      ],
    );
  }
}


class _EinoVisionPrompt {
  const _EinoVisionPrompt(this.prompt, {required this.highDetail});

  final String prompt;
  final bool highDetail;
}


class _EinoQuizDraft {
  final TextEditingController prompt = TextEditingController();
  final List<TextEditingController> options = List.generate(4, (_) => TextEditingController());
  final TextEditingController explanation = TextEditingController();
  int correctIndex = 0;
  void dispose() { prompt.dispose(); for (final option in options) { option.dispose(); } explanation.dispose(); }
}
