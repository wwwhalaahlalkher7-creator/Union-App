import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:showcaseview/showcaseview.dart';

import '../../features/eino/eino_face.dart';
import 'eino_tour_targets.dart';

/// Starts a conversational Eino spotlight when navigation carries a validated
/// `tour` id. The route and narration are selected locally from this allowlist.
class EinoFeatureTourHost extends StatefulWidget {
  const EinoFeatureTourHost({required this.featureId, required this.child, super.key});

  final String? featureId;
  final Widget child;

  @override
  State<EinoFeatureTourHost> createState() => _EinoFeatureTourHostState();
}

class _EinoFeatureTourHostState extends State<EinoFeatureTourHost> {
  final GlobalKey _focusKey = GlobalKey(debugLabel: 'eino-feature-tour-focus');
  final ValueNotifier<String> _narration = ValueNotifier<String>('');
  bool _started = false;
  List<EinoTourStep>? _steps;
  List<EinoTourStep> _activeSteps = const [];

  static const _guides = <String, (String, String)>{
    'home': ('الرئيسية', 'هذه هي واجهتك الرئيسية. من هنا تتابع الملخصات والاختصارات، ويمكنك فتح القسم الذي تحتاجه مباشرة.'),
    'schedule': ('الجدول الدراسي', 'هنا تجد جدولك ومحاضراتك. استعرض الأيام والمحاضرات، وتحقق من تفاصيل كل موعد قبل التخطيط ليومك.'),
    'materials': ('المواد الدراسية', 'من هنا تصل إلى موادك حسب الفصل والمادة. افتح المادة المطلوبة لتصفح ملفاتها ومحتواها الدراسي.'),
    'downloads': ('التنزيلات', 'هذه مكتبة الملفات التي حفظتها. يمكنك متابعة التنزيلات الجارية، ومعرفة حالتها، ثم فتح الملفات المكتملة.'),
    'media': ('الإعلام', 'هنا تظهر الأخبار والإنجازات والفعاليات. افتح أي عنصر لقراءة تفاصيله ومتابعة مستجداته.'),
    'student': ('صفحة الطالب', 'هذه صفحة ملفك الطلابي. راجع المعلومات والأنشطة الظاهرة، واستخدم أدوات الملف المتاحة عند الحاجة.'),
    'notifications': ('الإشعارات', 'هنا تصلك تحديثات حسابك والجامعة. افتح الإشعار لقراءة تفاصيله، واستخدم عناصر التحكم المتاحة لإدارته.'),
    'tools': ('الأدوات الهندسية', 'اختر الأداة التي تناسب مسألتك من التبويبات، ثم أدخل المعطيات والوحدات المطلوبة وراجع الناتج.'),
    'market': ('السوق الطلابي', 'تصفح العناصر المنشورة في السوق. افتح أي عنصر لمراجعة وصفه وتفاصيله قبل اتخاذ قرارك.'),
    'xp': ('التقدم والنقاط', 'من هنا تتابع نقاط XP ومستواك وإنجازاتك التعليمية، وتراجع تقدمك في الأنشطة المتاحة.'),
    'more': ('المزيد', 'هذا القسم يجمع روابط وخدمات إضافية في التطبيق. اختر الخدمة التي تريد الوصول إليها من العناصر المعروضة.'),
    'settings': ('الإعدادات', 'من هذه الصفحة يمكنك تخصيص تجربة التطبيق، مثل المظهر واللغة والخيارات المتاحة لحسابك.'),
    'general-chat': ('المحادثة العامة', 'هذه مساحة التواصل الطلابي. اقرأ سياق النقاش، واكتب رسالتك بوضوح، وتأكد من محتواها قبل الإرسال.'),
    'feedback': ('الملاحظات والبلاغات', 'من هنا يمكنك إرسال ملاحظة أو بلاغ. اختر التصنيف المناسب، واشرح المشكلة، ثم راجع التفاصيل وأرسلها بنفسك.'),
  };

  @override
  void initState() {
    super.initState();
    if (_guides.containsKey(widget.featureId)) {
      ShowcaseView.register(
        enableAutoScroll: true,
        disableBarrierInteraction: true,
        // Avoid BackdropFilter blur: some Android GPU/compositor combinations
        // render the blurred layer as a solid grey rectangle over the page.
        // The dimmed Showcase barrier is enough to focus the highlighted target.
        blurValue: 0,
        onStart: (index, _) {
          final guide = _guides[widget.featureId];
          if (guide == null) return;
          final steps = _activeSteps;
          final current = (index ?? 0).clamp(0, (steps.isEmpty ? 1 : steps.length) - 1);
          _narration.value = steps.isEmpty ? guide.$2 : steps[current].message;
        },
        onFinish: () => _narration.value = '',
        onDismiss: (_) => _narration.value = '',
        globalFloatingActionWidget: (_) => FloatingActionWidget(
          left: 16,
          bottom: 18,
          child: ValueListenableBuilder<String>(
            valueListenable: _narration,
            builder: (context, text, _) => text.isEmpty ? const SizedBox.shrink() : _EinoStreamingCoach(text: text),
          ),
        ),
      );
    }
  }

  @override
  void didUpdateWidget(covariant EinoFeatureTourHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.featureId != widget.featureId) _started = false;
  }

  @override
  void dispose() {
    if (_guides.containsKey(widget.featureId)) ShowcaseView.get().unregister();
    _narration.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final guide = _guides[widget.featureId];
    if (guide == null) return widget.child;
    _steps = einoTourStepsFor(widget.featureId);
    if (!_started) {
      _started = true;
      void startWhenTargetsAreReady(int attemptsLeft) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final configuredSteps = _steps;
          _activeSteps = configuredSteps == null
              ? const []
              : configuredSteps.where((step) => ShowcaseView.get().isTargetRendered(step.key)).toList(growable: false);
          if (configuredSteps != null && _activeSteps.isEmpty) {
            if (attemptsLeft > 0) {
              Future<void>.delayed(const Duration(milliseconds: 150), () {
                if (mounted) startWhenTargetsAreReady(attemptsLeft - 1);
              });
            }
            return;
          }
          final keys = configuredSteps == null
              ? [_focusKey]
              : _activeSteps.map((step) => step.key).toList(growable: false);
          ShowcaseView.get().startShowCase(keys);
        });
      }
      startWhenTargetsAreReady(24);
    }
    if (_steps != null) return widget.child;
    return Showcase(
      key: _focusKey,
      title: guide.$1,
      description: 'دعني أشرح لك هذا القسم.',
      targetPadding: const EdgeInsets.all(8),
      child: widget.child,
    );
  }
}

class _EinoStreamingCoach extends StatefulWidget {
  const _EinoStreamingCoach({required this.text});
  final String text;
  @override
  State<_EinoStreamingCoach> createState() => _EinoStreamingCoachState();
}

class _EinoStreamingCoachState extends State<_EinoStreamingCoach> {
  Timer? _timer;
  int _visible = 0;

  @override
  void initState() { super.initState(); _type(); }
  @override
  void didUpdateWidget(covariant _EinoStreamingCoach oldWidget) { super.didUpdateWidget(oldWidget); if (oldWidget.text != widget.text) _type(); }
  void _type() {
    _timer?.cancel();
    _visible = 0;
    _timer = Timer.periodic(const Duration(milliseconds: 24), (timer) {
      if (!mounted) return timer.cancel();
      if (_visible >= widget.text.length) return timer.cancel();
      setState(() => _visible = (_visible + 2).clamp(0, widget.text.length));
    });
  }
  @override
  void dispose() { _timer?.cancel(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: Container(
        width: MediaQuery.sizeOf(context).width - 32,
        constraints: const BoxConstraints(minHeight: 86, maxHeight: 150),
        padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 10, 12),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: colors.primary.withValues(alpha: .6)),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .24), blurRadius: 22, offset: const Offset(0, 7))],
        ),
        child: Row(children: [
          Expanded(child: Text(widget.text.substring(0, _visible), style: TextStyle(color: colors.onSurface, height: 1.45, fontSize: 13.5, fontWeight: FontWeight.w600))),
          const SizedBox(width: 10),
          EinoFace(size: 48, talking: _visible < widget.text.length, mood: EinoMood.talking),
        ]),
      ),
    );
  }
}
