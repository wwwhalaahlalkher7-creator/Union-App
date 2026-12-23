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
import '../../shared/widgets/app_feedback.dart';

class EinoScreen extends StatefulWidget {
  const EinoScreen({
    super.key,
    this.source = 'home',
    this.animatedEntrance = false,
    this.initialPrompt,
  });
  final String source;
  final bool animatedEntrance;
  final String? initialPrompt;

  @override
  State<EinoScreen> createState() => _EinoScreenState();
}

class _EinoScreenState extends State<EinoScreen> {
  final _controller = TextEditingController();
  final _scroll = ScrollController();
  final _recorder = RecorderController();
  final _player = AudioPlayer();
  late EinoRepository _repository;
  bool _ready = false;
  bool _sending = false;
  bool _streamHasContent = false;
  bool _stopRequested = false;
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
  void initState() {
    super.initState();
    EinoMotionSession.markChatOpened();
    if (widget.initialPrompt?.trim().isNotEmpty == true) {
      _controller.text = widget.initialPrompt!.trim();
    }
    _init();
  }

  Future<void> _init() async {
    _repository = AppDependencies.instance.eino;
    if (mounted) setState(() => _ready = true);
    // Let the route reveal finish before a first-use privacy dialog can appear.
    if (widget.animatedEntrance) {
      await Future<void>.delayed(const Duration(milliseconds: 620));
    }
    if (!mounted) return;
    await _showEinoDataNoticeIfNeeded();
    if (!mounted) return;
    await Future.wait([_loadCapabilities(), _loadHistory()]);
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
    final activeSubscription = _chatStreamSubscription;
    _chatStreamSubscription = null;
    if (activeSubscription != null) unawaited(activeSubscription.cancel());
    final activeCompleter = _chatStreamCompleter;
    _chatStreamCompleter = null;
    if (activeCompleter != null && !activeCompleter.isCompleted) activeCompleter.complete();
    EinoMotionSession.markChatClosed();
    _successMoodTimer?.cancel();
    _errorMoodTimer?.cancel();
    _controller.dispose();
    _scroll.dispose();
    _recorder.dispose();
    _player.dispose();
    super.dispose();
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
    if (!_ready || _sending || _uploading) return;
    final prompt = _controller.text.trim();
    if (prompt.isEmpty) return;
    _controller.clear();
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
      _messages.add(EinoMessage(true, prompt));
      _sending = true;
    });
    _scrollToBottom();
    await _requestAnswer(prompt);
  }

  Future<void> _loadHistory() async {
    try {
      if (!await AppDependencies.instance.authStorage.isLoggedIn) return;
      final chats = await _repository.conversations(limit: 30);
      if (mounted) setState(() { _history..clear()..addAll(chats); });
    } catch (_) {}
  }

  Future<void> _openConversation(EinoConversation conversation) async {
    if (_sending || _uploading) return;
    try {
      final detail = await _repository.conversation(conversation.id);
      if (!mounted) return;
      setState(() {
        _conversationId = conversation.id;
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
        final page = source.pageNumber != null ? ' • الصفحة ${source.pageNumber}' : ' • رقم الصفحة غير متاح';
        return '$title$subject$page';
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

  Future<void> _requestAnswer(String prompt) async {
    var streamedText = '';
    _stopRequested = false;
    var lastStreamScroll = DateTime.fromMillisecondsSinceEpoch(0);
    int? streamedAssistantIndex;
    EinoChatResponse? finalResponse;
    if (mounted) setState(() => _streamHasContent = false);
    try {
      final l10n = AppLocalizations.of(context);
      final history = _messages.length > 10 ? _messages.sublist(_messages.length - 10) : List<EinoMessage>.from(_messages);
      var historyText = history.where((m) => !m.isError && m.text != prompt).map((m) => '${m.user ? 'المستخدم' : 'إينو'}: ${m.text}').join('\n');
      // Keep the app context safely below the Worker limit even when earlier
      // turns contain long code blocks or detailed explanations.
      if (historyText.length > 4200) historyText = historyText.substring(historyText.length - 4200);
      final contextPayload = [
        'صفحة المستخدم الحالية: ${_sourceLabel(l10n)}.',
        'وقت الجهاز المحلي: ${DateTime.now().toIso8601String()}.',
        if (historyText.isNotEmpty) 'سياق المحادثة السابق:\n$historyText',
      ].join('\n');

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
            if (mounted) {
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
          } else if (event.type == 'done') {
            finalResponse = event.response;
          }
        }, onError: (Object error, StackTrace stackTrace) {
          if (!streamCompleted.isCompleted) streamCompleted.completeError(error, stackTrace);
        }, onDone: () {
          if (!streamCompleted.isCompleted) streamCompleted.complete();
        }, cancelOnError: true);
        await streamCompleted.future;
        _chatStreamSubscription = null;
        _chatStreamCompleter = null;
        // Stopped by the student: keep the partial answer and end the turn.
        if (_stopRequested) return;
        if (finalResponse == null) {
          throw const ApiException('لم تكتمل إجابة Eino.', retryable: true);
        }
      } catch (streamError) {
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

      final response = finalResponse;
      if (!mounted || response == null) return;
      final assistantMessage = _assistantMessageFromResponse(response);
      setState(() {
        if (streamedAssistantIndex == null) {
          _messages.add(assistantMessage);
        } else if (streamedAssistantIndex! < _messages.length) {
          _messages[streamedAssistantIndex!] = assistantMessage;
        }
        _streamHasContent = false;
      });
      await _persistTextTurn(prompt, response.message);
    } catch (onlineError) {
      if (mounted) {
        // Remove an incomplete streamed bubble; the retry should use the
        // previous complete conversation context, not a truncated assistant turn.
        if (streamedAssistantIndex != null && streamedAssistantIndex! < _messages.length) {
          _messages.removeAt(streamedAssistantIndex!);
        }
        setState(() {
          _streamHasContent = false;
          _messages.add(EinoMessage(
            false,
            ErrorMessage.from(context, onlineError, fallbackKey: 'einoGenericError'),
            isError: true,
            retryPrompt: prompt,
          ));
        });
        _showErrorMoodBriefly();
      }
    } finally {
      if (mounted) {
        final latestAssistant = _latestAssistantMessage;
        setState(() {
          _sending = false;
          _streamHasContent = false;
        });
        if (latestAssistant != null && !latestAssistant.isError) {
          _showSuccessMoodBriefly();
        }
      }
      _scrollToBottom();
    }
  }

  void _stopStreaming() {
    final completer = _chatStreamCompleter;
    if (completer == null || completer.isCompleted) return;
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
          ListTile(leading: const Icon(Icons.auto_awesome_outlined), title: const Text('توليد صورة'), subtitle: const Text('أنشئ صورة جديدة من وصفك'), onTap: () => Navigator.pop(context, 'generate')),
          ListTile(leading: const Icon(Icons.image_outlined), title: Text(l10n.t('einoAttachImage')), subtitle: Text(l10n.t('einoVisionSubtitle')), onTap: () => Navigator.pop(context, 'image')),
          ListTile(leading: const Icon(Icons.description_outlined), title: Text(l10n.t('einoAttachDocument')), subtitle: Text(l10n.t('einoDocumentSubtitle')), onTap: () => Navigator.pop(context, 'document')),
        ]),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'generate') {
      await _generateImage();
      return;
    }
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

  Future<void> _generateImage() async {
    final prompt = await _askImageGenerationPrompt();
    if (!mounted || prompt == null || prompt.trim().isEmpty) return;
    if (_conversationId == null && await AppDependencies.instance.authStorage.isLoggedIn) {
      _conversationId = await _repository.createConversation(title: 'توليد صورة: ${prompt.length > 55 ? '${prompt.substring(0, 55)}…' : prompt}');
      await _loadHistory();
    }
    _clearTransientMoods();
    setState(() => _uploading = true);
    var operationSucceeded = false;
    try {
      final result = await _repository.generateImage(prompt: prompt);
      if (!mounted) return;
      setState(() {
        _messages.add(EinoMessage(true, '🎨 $prompt'));
        _messages.add(EinoMessage(false, 'تم إنشاء الصورة بناءً على وصفك.', imageBase64: result.base64, imageContentType: result.contentType));
      });
      operationSucceeded = true;
      if (_conversationId != null) {
        await _repository.appendConversationMessage(conversationId: _conversationId!, user: true, content: '🎨 $prompt');
        await _repository.appendConversationMessage(conversationId: _conversationId!, user: false, content: 'تم إنشاء صورة بواسطة Eino.');
        await _loadHistory();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _messages.add(EinoMessage(false, ErrorMessage.from(context, e, fallbackKey: 'einoGenericError'), isError: true, retryPrompt: prompt)));
        _showErrorMoodBriefly();
      }
    } finally {
      if (mounted) {
        setState(() => _uploading = false);
        if (operationSucceeded) _showSuccessMoodBriefly();
      }
      _scrollToBottom();
    }
  }

  Future<String?> _askImageGenerationPrompt() async {
    final controller = TextEditingController();
    try {
      return await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('توليد صورة'),
          content: TextField(
            controller: controller,
            autofocus: true,
            minLines: 3,
            maxLines: 6,
            textDirection: TextDirection.rtl,
            decoration: const InputDecoration(
              hintText: 'اكتب وصف الصورة التي تريدها…',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('توليد')),
          ],
        ),
      );
    } finally {
      controller.dispose();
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
        ListTile(leading: const Icon(Icons.content_copy_rounded), title: Text(l10n.t('copy')), onTap: () => Navigator.pop(sheetContext, 'copy')),
        if (!message.user && !message.isError && message.text.trim().isNotEmpty) ListTile(leading: const Icon(Icons.volume_up_outlined), title: Text(l10n.t('einoListen')), onTap: () => Navigator.pop(sheetContext, 'listen')),
        const SizedBox(height: 8),
      ])),
    );
    if (!mounted || action == null) return;
    if (action == 'copy') await _copyMessage(message);
    if (action == 'listen') await _speak(message);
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
        actions: [IconButton(tooltip: l10n.t('newChat'), onPressed: _messages.isEmpty || _sending || _uploading ? null : _newChat, icon: const Icon(Icons.edit_square)), const SizedBox(width: 4)],
      ),
      body: Column(children: [
        Expanded(child: _messages.isEmpty ? _welcome(cs, l10n) : ListView.builder(controller: _scroll, padding: const EdgeInsetsDirectional.fromSTEB(12.88, 11.04, 12.88, 22.08), itemCount: _messages.length + ((_uploading || (_sending && !_streamHasContent)) ? 1 : 0), itemBuilder: (_, i) {
          if (i == _messages.length) return _typingBubble(cs, uploading: _uploading);
          final message = _messages[i];
          // Keep message identity stable while streamed text is replaced with each delta.
          return EinoAnimatedEntry(key: ValueKey('eino-message-$i'), child: _bubble(context, message));
        })),
        SafeArea(top: false, child: Padding(padding: const EdgeInsetsDirectional.fromSTEB(9.2, 3.68, 9.2, 9.2), child: _composer(cs, l10n))),
      ]),
    );
  }

  Widget _drawer(ColorScheme cs, AppLocalizations l10n) {
    return Drawer(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16.56, 16.56, 16.56, 11.04),
              child: Row(
                children: [
                  const EinoFace(size: 48, mood: EinoMood.happy),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      l10n.t('einoHistory'),
                      style: const TextStyle(
                        fontSize: 18.4,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11.04),
              child: FilledButton.icon(
                onPressed: () => _newChat(closeDrawer: true),
                icon: const Icon(Icons.add_rounded),
                label: Text(l10n.t('newChat')),
              ),
            ),
            const SizedBox(height: 10),
            const Divider(height: 1),
            const SizedBox(height: 6),
            if (_history.isEmpty)
              Expanded(
                child: Center(
                  child: Text(
                    l10n.t('einoNoHistory'),
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                ),
              )
            else
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 7.36),
                  itemCount: _history.length,
                  separatorBuilder: (context, index) => const SizedBox(height: 2),
                  itemBuilder: (_, i) => ListTile(
                    leading: const Icon(Icons.chat_bubble_outline_rounded, size: 20),
                    title: Text(
                      _history[i].title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => _openConversation(_history[i]),
                    trailing: IconButton(
                      tooltip: l10n.t('delete'),
                      icon: const Icon(Icons.delete_outline_rounded),
                      onPressed: () async {
                        final chat = _history[i];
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
                            if (_conversationId == chat.id) { _conversationId = null; _messages.clear(); }
                            _history.removeWhere((item) => item.id == chat.id);
                          });
                        } catch (e) {
                          if (mounted) AppFeedback.show(context, message: ErrorMessage.from(context, e, fallbackKey: 'einoGenericError'), type: AppFeedbackType.error);
                        }
                      },
                    ),
                  ),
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
                      style: TextStyle(color: cs.onErrorContainer, height: 1.45),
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
      onLongPress: m.user ? () => _showMessageMenu(m) : null,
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
            ? Text(
                m.text,
                style: TextStyle(color: cs.onPrimary, height: 1.5),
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
                              style: TextStyle(color: cs.onSurface, height: 1.55),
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
      'general-chat': '/general-chat', 'feedback': '/feedback',
    };
    return routes[action.target];
  }

  Widget _actionProposal(BuildContext context, EinoSuggestedAction action) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final executed = _executedActionKeys.contains(action.key);
    final label = action.type == 'navigate'
        ? '${l10n.t('einoActionOpen')}: ${_actionTargetLabel(l10n, action.target ?? '')}'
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
    final isNavigation = action.type == 'navigate';
    final route = _routeForSuggestedAction(action);
    if (isNavigation && route == null) return;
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

  Widget _composer(ColorScheme cs, AppLocalizations l10n) {
    final hasText = _controller.text.trim().isNotEmpty;
    final busy = _sending || _uploading;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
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
                  minLines: 1,
                  maxLines: 6,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) { if (!busy && hasText) _send(); },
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
                        : (busy || !hasText ? null : _send),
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
