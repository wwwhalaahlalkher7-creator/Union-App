import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:showcaseview/showcaseview.dart';

import '../../features/eino/eino_face.dart';
import 'eino_tour_targets.dart';

/// Runs an Eino spotlight only while the validated tour belongs to the
/// currently displayed route. ShowcaseView owns an OverlayEntry, so its scope
/// must be dismissed and unregistered whenever the route changes.
class EinoFeatureTourHost extends StatefulWidget {
  const EinoFeatureTourHost({
    required this.featureId,
    required this.routePath,
    required this.child,
    super.key,
  });

  final String? featureId;
  final String routePath;
  final Widget child;

  @override
  State<EinoFeatureTourHost> createState() => _EinoFeatureTourHostState();
}

class _EinoFeatureTourHostState extends State<EinoFeatureTourHost> {
  final ValueNotifier<String> _narration = ValueNotifier<String>('');
  bool _registered = false;
  bool _started = false;
  bool _tourCompleted = false;
  bool _cleanupInProgress = false;
  int _generation = 0;
  Timer? _retryTimer;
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

  static const _routeByGuide = <String, String>{
    'home': '/home',
    'schedule': '/schedule',
    'materials': '/materials',
    'downloads': '/downloads',
    'media': '/media',
    'student': '/student',
    'notifications': '/notifications',
    'tools': '/tools',
    'market': '/market',
    'xp': '/xp',
    'more': '/more',
    'settings': '/settings',
    'general-chat': '/general-chat',
    'feedback': '/feedback',
  };

  bool get _hasValidRouteGuide =>
      _guides.containsKey(widget.featureId) &&
      _routeByGuide[widget.featureId] == widget.routePath;

  @override
  void initState() {
    super.initState();
    _registerForCurrentRoute();
  }

  @override
  void didUpdateWidget(covariant EinoFeatureTourHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.featureId == widget.featureId &&
        oldWidget.routePath == widget.routePath) {
      return;
    }

    // A ShellRoute keeps its State while GoRouter swaps the page below it.
    // Tear down the previous OverlayEntry before the new route is painted.
    _stopAndUnregister();
    _started = false;
    _tourCompleted = false;
    _activeSteps = const [];
    _registerForCurrentRoute();
  }

  void _registerForCurrentRoute() {
    if (!_hasValidRouteGuide || _registered) return;

    ShowcaseView.register(
      scope: einoFeatureTourShowcaseScope,
      enableAutoScroll: true,
      disableBarrierInteraction: true,
      skipIfTargetNotPresent: true,
      blurValue: 0,
      overlayColor: Colors.black,
      overlayOpacity: .68,
      onStart: (index, _) {
        if (!mounted) return;
        final steps = _activeSteps;
        if (steps.isEmpty) {
          _narration.value = _guides[widget.featureId]?.$2 ?? '';
          return;
        }
        final current = (index ?? 0).clamp(0, steps.length - 1).toInt();
        _narration.value = steps[current].message;
      },
      onFinish: _handleTourEnded,
      onDismiss: (_) => _handleTourEnded(),
      globalFloatingActionWidget: (_) => FloatingActionWidget(
        left: 16,
        bottom: 18,
        child: ValueListenableBuilder<String>(
          valueListenable: _narration,
          builder: (context, text, _) => text.isEmpty
              ? const SizedBox.shrink()
              : _EinoStreamingCoach(text: text),
        ),
      ),
    );
    _registered = true;
  }

  void _handleTourEnded() {
    if (!mounted || _cleanupInProgress) return;
    _narration.value = '';
    if (_tourCompleted) return;
    setState(() => _tourCompleted = true);
  }

  void _stopAndUnregister() {
    _cleanupInProgress = true;
    _generation++;
    _retryTimer?.cancel();
    _retryTimer = null;
    _narration.value = '';
    _activeSteps = const [];

    if (!_registered) {
      _cleanupInProgress = false;
      return;
    }
    try {
      final view = ShowcaseView.getNamed(einoFeatureTourShowcaseScope);
      if (view.isShowcaseRunning) view.dismiss();
      view.unregister();
    } catch (error, stackTrace) {
      // Keep navigation usable even if the package has already released its
      // scope during a rapid route transition.
      debugPrint('Could not clean up Eino showcase scope: $error\n$stackTrace');
    } finally {
      _registered = false;
      _cleanupInProgress = false;
    }
  }

  void _scheduleTourStart(int generation, int attemptsLeft) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_registered || generation != _generation ||
          !_hasValidRouteGuide) {
        return;
      }

      final configuredSteps = einoTourStepsFor(widget.featureId);
      if (configuredSteps == null || configuredSteps.isEmpty) {
        debugPrint('Eino tour has no target definitions for ${widget.featureId}.');
        return;
      }

      final view = ShowcaseView.getNamed(einoFeatureTourShowcaseScope);
      final visibleSteps = configuredSteps
          .where((step) => view.isTargetRendered(step.key))
          .toList(growable: false);

      if (visibleSteps.isEmpty) {
        if (attemptsLeft > 0) {
          _retryTimer = Timer(const Duration(milliseconds: 150), () {
            _scheduleTourStart(generation, attemptsLeft - 1);
          });
        } else {
          debugPrint('Eino tour targets were not rendered for ${widget.featureId}.');
        }
        return;
      }

      _activeSteps = visibleSteps;
      view.startShowCase(
        visibleSteps.map((step) => step.key).toList(growable: false),
      );
    });
  }

  @override
  void dispose() {
    _stopAndUnregister();
    _narration.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final steps = _hasValidRouteGuide
        ? einoTourStepsFor(widget.featureId)
        : null;
    final tourEnabled =
        _registered && !_tourCompleted && steps != null && steps.isNotEmpty;

    // Keep normal pages completely free of Showcase wrappers. Only the route
    // carrying a validated Eino tour id may attach targets to ShowcaseView.
    if (tourEnabled && !_started) {
      _started = true;
      _scheduleTourStart(_generation, 24);
    }

    return EinoTourVisibility(
      enabled: tourEnabled,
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
  void initState() {
    super.initState();
    _type();
  }

  @override
  void didUpdateWidget(covariant _EinoStreamingCoach oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _type();
  }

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
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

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
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: .24),
              blurRadius: 22,
              offset: const Offset(0, 7),
            ),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                widget.text.substring(0, _visible),
                style: TextStyle(
                  color: colors.onSurface,
                  height: 1.45,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 10),
            EinoFace(
              size: 48,
              talking: _visible < widget.text.length,
              mood: EinoMood.talking,
            ),
          ],
        ),
      ),
    );
  }
}
