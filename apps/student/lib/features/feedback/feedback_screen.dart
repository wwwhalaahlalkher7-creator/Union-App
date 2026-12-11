import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'dart:typed_data';
import 'dart:math' as math;

import 'package:path_provider/path_provider.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/di/app_dependencies.dart';
import '../../core/storage/app_preferences.dart';
import '../../data/repositories/feedback_repository.dart';
import '../../shared/widgets/app_card.dart';
import '../../shared/widgets/app_feedback.dart';

class FeedbackScreen extends StatefulWidget {
  const FeedbackScreen({
    this.openedByShake = false,
    this.initialCategory,
    this.initialAttachmentPath,
    super.key,
  });

  final bool openedByShake;
  final String? initialCategory;
  final String? initialAttachmentPath;

  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> with WidgetsBindingObserver {
  static const int _maxImageBytes = 850 * 1024;

  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _detailsController = TextEditingController();
  String _category = 'suggestion';
  bool _sending = false;
  bool _loadingAttachment = false;
  Uint8List? _attachmentBytes;
  String? _attachmentCachePath;
  String _attachmentMimeType = 'image/png';
  late final FeedbackRepository _feedbackRepository;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _feedbackRepository = FeedbackRepository(AppDependencies.instance.apiClient);
    _initializeAttachmentCache();
    final category = widget.initialCategory;
    if (category != null && {'suggestion', 'bug', 'content', 'other'}.contains(category)) {
      _category = category;
    }
    if (widget.openedByShake) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showShakeHintOnce());
    }
  }


  Future<void> _initializeAttachmentCache() async {
    final initialPath = widget.initialAttachmentPath;
    await _cleanupStaleAttachmentCache(preservePath: initialPath);
    if (!mounted || initialPath == null) return;
    await _loadAttachmentFromPath(initialPath, isAutomatic: true);
  }

  Future<void> _cleanupStaleAttachmentCache({String? preservePath}) async {
    try {
      final directory = await getTemporaryDirectory();
      final cache = Directory('${directory.path}/trinex_feedback_attachments');
      if (!await cache.exists()) return;
      // This screen is the sole owner of this temporary attachment folder.
      // Clear files left behind if Android terminated the app before lifecycle
      // callbacks had a chance to remove them.
      final preserved = preservePath == null ? null : File(preservePath).absolute.path;
      await for (final entity in cache.list(followLinks: false)) {
        if (entity is File && entity.absolute.path != preserved) {
          try { await entity.delete(); } catch (_) {}
        }
      }
    } catch (_) { /* Temporary-cache cleanup must never block the form. */ }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      _deleteCachedAttachment();
    }
  }

  Future<void> _deleteFileAtPath(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) { /* Best-effort temporary file cleanup. */ }
  }

  Future<void> _deleteCachedAttachment() async {
    final path = _attachmentCachePath;
    _attachmentCachePath = null;
    await _deleteFileAtPath(path);
  }

  Future<void> _storeAttachment(Uint8List bytes, {required String mimeType}) async {
    await _deleteCachedAttachment();
    final directory = await getTemporaryDirectory();
    final cache = Directory('${directory.path}/trinex_feedback_attachments');
    if (!await cache.exists()) await cache.create(recursive: true);
    final nonce = math.Random.secure().nextInt(1 << 32);
    final file = File('${cache.path}/attachment-${DateTime.now().microsecondsSinceEpoch}-$nonce.tmp');
    await file.writeAsBytes(bytes, flush: true);
    _attachmentCachePath = file.path;
    if (mounted) {
      setState(() {
        _attachmentBytes = bytes;
        _attachmentMimeType = mimeType;
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _deleteCachedAttachment();
    _deleteFileAtPath(widget.initialAttachmentPath);
    _titleController.dispose();
    _detailsController.dispose();
    super.dispose();
  }

  Future<void> _showShakeHintOnce() async {
    if (!mounted) return;
    final preferences = AppPreferences();
    await preferences.init();
    if (preferences.shakeFeedbackHintShown || !mounted) return;
    await preferences.setShakeFeedbackHintShown();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.vibration_rounded),
        title: const Text('وصلت إلى البلاغات عن طريق هز الهاتف'),
        content: const Text(
          'تم فتح هذه الصفحة لأنك هززت هاتفك. يمكنك استخدام الهز مرة أخرى من أي صفحة لالتقاط صورة للشاشة وبدء بلاغ تقني مباشرة.',
          textAlign: TextAlign.center,
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('فهمت'),
          ),
        ],
      ),
    );
  }

  Future<void> _loadAttachmentFromPath(String path, {bool isAutomatic = false}) async {
    if (_loadingAttachment) return;
    setState(() => _loadingAttachment = true);
    try {
      final file = File(path);
      final bytes = await file.readAsBytes();
      if (bytes.length > _maxImageBytes) {
        if (mounted) {
          AppFeedback.show(
            context,
            message: 'الصورة أكبر من الحد المسموح (850 كيلوبايت). اختر صورة أصغر.',
            type: AppFeedbackType.warning,
          );
        }
        return;
      }
      if (!mounted) return;
      await _storeAttachment(bytes, mimeType: isAutomatic ? 'image/png' : _mimeForName(file.uri.pathSegments.last));
    } catch (error) {
      if (mounted && !isAutomatic) {
        AppFeedback.show(context, message: 'تعذر قراءة الصورة المختارة: $error', type: AppFeedbackType.error);
      }
    } finally {
      if (isAutomatic) await _deleteFileAtPath(path);
      if (mounted) setState(() => _loadingAttachment = false);
    }
  }

  Future<void> _pickImage() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: false,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.single;
      final bytes = file.bytes ?? (file.path == null ? null : await File(file.path!).readAsBytes());
      if (bytes == null) throw StateError('لم يمكن قراءة الصورة.');
      if (bytes.length > _maxImageBytes) {
        if (mounted) AppFeedback.show(context, message: 'حجم الصورة يجب ألا يتجاوز 850 كيلوبايت.', type: AppFeedbackType.warning);
        return;
      }
      if (!mounted) return;
      await _storeAttachment(bytes, mimeType: _mimeForName(file.name));
    } catch (error) {
      if (mounted) AppFeedback.show(context, message: 'تعذر اختيار الصورة: $error', type: AppFeedbackType.error);
    }
  }

  String _mimeForName(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.webp')) return 'image/webp';
    return 'image/png';
  }

  Future<void> _removeImage() async {
    await _deleteCachedAttachment();
    if (!mounted) return;
    setState(() {
      _attachmentBytes = null;
      _attachmentMimeType = 'image/png';
    });
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _sending) return;
    setState(() => _sending = true);
    try {
      final dataUrl = _attachmentBytes == null
          ? null
          : 'data:$_attachmentMimeType;base64,${base64Encode(_attachmentBytes!)}';
      await _feedbackRepository.submit(
        category: _category,
        title: _titleController.text,
        details: _detailsController.text,
        screen: 'تطبيق TRINEX للطلاب',
        attachmentDataUrl: dataUrl,
      );
      if (!mounted) return;
      await _deleteCachedAttachment();
      if (!mounted) return;
      _titleController.clear();
      _detailsController.clear();
      setState(() {
        _category = 'suggestion';
        _attachmentBytes = null;
        _attachmentMimeType = 'image/png';
      });
      AppFeedback.show(context, message: 'تم إرسال المقترح أو البلاغ للإدارة بنجاح. شكرًا لمساعدتنا في تحسين TRINEX.', type: AppFeedbackType.success);
    } catch (error) {
      if (!mounted) return;
      AppFeedback.show(context, message: 'تعذر الإرسال. تحقق من الاتصال ثم أعد المحاولة.\n$error', type: AppFeedbackType.error);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 18, 14, 30),
      children: [
        Text('المقترحات والبلاغات', textAlign: TextAlign.end,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
        const SizedBox(height: 10),
        AppCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Icon(Icons.feedback_outlined, size: 34),
          const SizedBox(height: 8),
          const Text('شاركنا اقتراحك أو أبلغ عن مشكلة', textAlign: TextAlign.center,
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
          const SizedBox(height: 5),
          Text('سيصل البلاغ إلى لوحة الإدارة. يمكنك إرفاق صورة لتوضيح المشكلة.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ])),
        const SizedBox(height: 12),
        Form(key: _formKey, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DropdownButtonFormField<String>(
            initialValue: _category,
            decoration: const InputDecoration(labelText: 'نوع الرسالة'),
            items: const [
              DropdownMenuItem(value: 'suggestion', child: Text('مقترح أو تحسين')),
              DropdownMenuItem(value: 'bug', child: Text('مشكلة تقنية')),
              DropdownMenuItem(value: 'content', child: Text('مشكلة في مادة أو محتوى')),
              DropdownMenuItem(value: 'other', child: Text('أخرى')),
            ],
            onChanged: _sending ? null : (value) { if (value != null) setState(() => _category = value); },
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _titleController,
            maxLength: 120,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'عنوان مختصر', hintText: 'أذكر مشكلتك أو اقتراحك بإختصار'),
            validator: (value) => (value ?? '').trim().length < 3 ? 'أدخل عنوانًا واضحًا.' : null,
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: _detailsController,
            minLines: 5,
            maxLines: 9,
            maxLength: 3000,
            decoration: const InputDecoration(labelText: 'التفاصيل', hintText: 'اشرح الفكرة أو خطوات ظهور المشكلة.'),
            validator: (value) => (value ?? '').trim().length < 10 ? 'اكتب تفاصيل لا تقل عن 10 أحرف.' : null,
          ),
          const SizedBox(height: 12),
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Icon(Icons.image_outlined),
                const SizedBox(width: 8),
                const Expanded(child: Text('صورة مرفقة (اختيارية)', style: TextStyle(fontWeight: FontWeight.w800))),
                TextButton.icon(
                  onPressed: _sending || _loadingAttachment ? null : _pickImage,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: Text(_attachmentBytes == null ? 'إضافة صورة' : 'استبدال الصورة'),
                ),
              ]),
              if (_loadingAttachment)
                const LinearProgressIndicator()
              else if (_attachmentBytes != null) ...[
                const SizedBox(height: 8),
                Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(_attachmentBytes!, width: double.infinity, height: 190, fit: BoxFit.contain),
                    ),
                    Positioned(
                      top: 7,
                      left: 7,
                      child: Material(
                        color: Theme.of(context).colorScheme.surface.withValues(alpha: .92),
                        shape: const CircleBorder(),
                        child: IconButton(
                          onPressed: _sending ? null : _removeImage,
                          tooltip: 'إزالة الصورة',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ),
                    ),
                  ],
                ),
              ] else
                Text('يمكن إرفاق لقطة الشاشة تلقائياً عند فتح البلاغ بهز الهاتف، أو اختيار صورة من جهازك.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ]),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _sending ? null : _submit,
            icon: _sending
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.send_rounded),
            label: Text(_sending ? 'جارٍ الإرسال...' : 'إرسال إلى الإدارة'),
          ),
        ])),
      ],
    );
  }
}
