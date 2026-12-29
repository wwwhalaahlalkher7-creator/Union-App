import 'package:material_ui/material_ui.dart';
import 'package:showcaseview/showcaseview.dart';

/// Isolates Eino's route-level tours from the account password tour.
const String einoFeatureTourShowcaseScope = 'eino_feature_tour';
const String einoPasswordTourShowcaseScope = 'eino_password_tour';

/// Exposes whether the current route is actively running an Eino feature tour.
/// Targets are not wrapped in Showcase at all during normal navigation; this
/// prevents inactive, unregistered Showcase scopes from affecting rendering.
class EinoTourVisibility extends InheritedWidget {
  const EinoTourVisibility({
    required this.enabled,
    required super.child,
    super.key,
  });

  final bool enabled;

  static bool isEnabled(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EinoTourVisibility>()?.enabled ??
      false;

  @override
  bool updateShouldNotify(EinoTourVisibility oldWidget) =>
      enabled != oldWidget.enabled;
}

/// Conditionally attaches a Showcase target only when its tour is active.
/// Password-change tours can supply [enabled] directly because they are hosted
/// by the account screen rather than by the route-level Eino tour host.
class EinoTourTarget extends StatelessWidget {
  const EinoTourTarget({
    required this.targetKey,
    required this.title,
    required this.description,
    required this.child,
    this.enabled,
    this.scope = einoFeatureTourShowcaseScope,
    super.key,
  });

  final GlobalKey targetKey;
  final String title;
  final String description;
  final Widget child;
  final bool? enabled;
  final String scope;

  @override
  Widget build(BuildContext context) {
    final shouldAttach = enabled ?? EinoTourVisibility.isEnabled(context);
    if (!shouldAttach) return child;

    return Showcase(
      scope: scope,
      key: targetKey,
      title: title,
      description: description,
      child: child,
    );
  }
}

/// Stable anchors for multi-step, element-level Eino tours.
/// Keep each target attached to the real control it describes.
final einoScheduleViewKey = GlobalKey(debugLabel: 'eino-schedule-view');
final einoSchedulePeriodKey = GlobalKey(debugLabel: 'eino-schedule-period');
final einoScheduleDaysKey = GlobalKey(debugLabel: 'eino-schedule-days');
final einoScheduleLecturesKey = GlobalKey(debugLabel: 'eino-schedule-lectures');

final einoMaterialsSemesterKey = GlobalKey(debugLabel: 'eino-materials-semester');
final einoMaterialsSearchKey = GlobalKey(debugLabel: 'eino-materials-search');
final einoMaterialsListKey = GlobalKey(debugLabel: 'eino-materials-list');

final einoDownloadsActiveKey = GlobalKey(debugLabel: 'eino-downloads-active');
final einoDownloadsListKey = GlobalKey(debugLabel: 'eino-downloads-list');

final einoToolsTabsKey = GlobalKey(debugLabel: 'eino-tools-tabs');
final einoToolsInputKey = GlobalKey(debugLabel: 'eino-tools-input');
final einoStudentHeaderKey = GlobalKey(debugLabel: 'eino-student-header');
final einoStudentStatsKey = GlobalKey(debugLabel: 'eino-student-stats');
final einoHomeScheduleKey = GlobalKey(debugLabel: 'eino-home-schedule');
final einoHomeShortcutsKey = GlobalKey(debugLabel: 'eino-home-shortcuts');
final einoHomeNewsKey = GlobalKey(debugLabel: 'eino-home-news');
final einoMarketSearchKey = GlobalKey(debugLabel: 'eino-market-search');
final einoMarketFiltersKey = GlobalKey(debugLabel: 'eino-market-filters');
final einoMarketItemsKey = GlobalKey(debugLabel: 'eino-market-items');
final einoMediaTabsKey = GlobalKey(debugLabel: 'eino-media-tabs');
final einoMediaItemsKey = GlobalKey(debugLabel: 'eino-media-items');

final einoNotificationsSummaryKey = GlobalKey(debugLabel: 'eino-notifications-summary');
final einoNotificationsListKey = GlobalKey(debugLabel: 'eino-notifications-list');
final einoSettingsLanguageKey = GlobalKey(debugLabel: 'eino-settings-language');
final einoSettingsThemeKey = GlobalKey(debugLabel: 'eino-settings-theme');
final einoSettingsNotificationsKey = GlobalKey(debugLabel: 'eino-settings-notifications');
final einoXpProgressKey = GlobalKey(debugLabel: 'eino-xp-progress');
final einoXpBadgesKey = GlobalKey(debugLabel: 'eino-xp-badges');
final einoMoreServicesKey = GlobalKey(debugLabel: 'eino-more-services');
final einoChatTimelineKey = GlobalKey(debugLabel: 'eino-chat-timeline');
final einoChatComposerKey = GlobalKey(debugLabel: 'eino-chat-composer');
final einoFeedbackCategoryKey = GlobalKey(debugLabel: 'eino-feedback-category');
final einoFeedbackDetailsKey = GlobalKey(debugLabel: 'eino-feedback-details');
final einoFeedbackSubmitKey = GlobalKey(debugLabel: 'eino-feedback-submit');

class EinoTourStep {
  const EinoTourStep(this.key, this.title, this.message);
  final GlobalKey key;
  final String title;
  final String message;
}

List<EinoTourStep>? einoTourStepsFor(String? featureId) {
  switch (featureId) {
    case 'notifications':
      return [
        EinoTourStep(einoNotificationsSummaryKey, 'ملخص الإشعارات', 'يعرض عدد الإشعارات غير المقروءة. افتح الإشعار لقراءة تفاصيله.'),
        EinoTourStep(einoNotificationsListKey, 'قائمة الإشعارات', 'اضغط على الإشعار لعرضه، ويمكنك الضغط المطوّل لحذفه.'),
      ];
    case 'settings':
      return [
        EinoTourStep(einoSettingsLanguageKey, 'لغة التطبيق', 'غيّر لغة واجهة التطبيق من هنا.'),
        EinoTourStep(einoSettingsThemeKey, 'المظهر', 'بدّل بين الوضع الفاتح والداكن.'),
        EinoTourStep(einoSettingsNotificationsKey, 'تفضيلات الإشعارات', 'افتح إعدادات أنواع الإشعارات والتذكير بالمحاضرات.'),
      ];
    case 'xp':
      return [
        EinoTourStep(einoXpProgressKey, 'مستواك ونقاطك', 'تابع مستواك الحالي وإجمالي نقاط XP ومدى تقدمك للمستوى التالي.'),
        EinoTourStep(einoXpBadgesKey, 'الشارات', 'استعرض الشارات التي حصلت عليها ومتطلبات الشارات الأخرى.'),
      ];
    case 'more':
      return [
        EinoTourStep(einoMoreServicesKey, 'الخدمات', 'من هنا تصل إلى الإشعارات والمحادثة والتنزيلات والبلاغات والنقاط والأدوات والسوق والإعدادات.'),
      ];
    case 'general-chat':
      return [
        EinoTourStep(einoChatTimelineKey, 'المحادثة العامة', 'هنا تظهر رسائل الطلاب. اضغط مطولاً على رسالة لعرض الخيارات المتاحة.'),
        EinoTourStep(einoChatComposerKey, 'كتابة رسالة', 'اكتب رسالتك ثم اضغط زر الإرسال. راجعها قبل إرسالها.'),
      ];
    case 'feedback':
      return [
        EinoTourStep(einoFeedbackCategoryKey, 'نوع البلاغ', 'حدد إن كانت رسالتك اقتراحاً أو مشكلة تقنية أو مشكلة محتوى أو أمراً آخر.'),
        EinoTourStep(einoFeedbackDetailsKey, 'تفاصيل البلاغ', 'اكتب عنواناً واضحاً واشرح التفاصيل. يمكنك إرفاق صورة اختيارياً.'),
        EinoTourStep(einoFeedbackSubmitKey, 'إرسال للإدارة', 'هذا الزر يرسل البلاغ إلى الإدارة. إينو تشرح الخطوات فقط ولا ترسل البلاغ نيابةً عنك.'),
      ];
    case 'schedule':
      return [
        EinoTourStep(einoScheduleViewKey, 'طريقة العرض', 'بدّل بين عرض الأسبوع والشهر حسب الطريقة التي تناسبك.'),
        EinoTourStep(einoSchedulePeriodKey, 'التنقل بين الفترات', 'استخدم السهمين للانتقال إلى الأسبوع أو الشهر السابق والتالي.'),
        EinoTourStep(einoScheduleDaysKey, 'اختيار اليوم', 'اضغط على يوم لعرض محاضراته ومواعيده.'),
        EinoTourStep(einoScheduleLecturesKey, 'المحاضرات', 'هنا تظهر محاضرات اليوم. ويمكنك فتح المادة المرتبطة بالمحاضرة إذا كانت متاحة.'),
      ];
    case 'downloads':
      return [
        EinoTourStep(einoDownloadsActiveKey, 'التنزيلات الجارية', 'تابع تقدم الملفات الجارية، وأوقف التنزيل أو استأنفه من هنا.'),
        EinoTourStep(einoDownloadsListKey, 'الملفات المحفوظة', 'افتح الملف لقراءته، أو احفظ نسخة منه خارج التطبيق. يمكنك حذف النسخة المحلية بالسحب.'),
      ];
    case 'tools':
      return [
        EinoTourStep(einoToolsTabsKey, 'اختيار الأداة', 'بدّل بين محوّل الوحدات وحاسبة المقاومات والمراجع وأدوات التخصص.'),
        EinoTourStep(einoToolsInputKey, 'إدخال المعطيات', 'ابدأ بإدخال القيم المطلوبة في الأداة المحددة، ثم راجع الوحدات والنتيجة.'),
      ];
    case 'student':
      return [
        EinoTourStep(einoStudentHeaderKey, 'ملفك الطلابي', 'هنا تظهر هويتك الأكاديمية وصورتك وغلاف ملفك. تعديل البيانات يتم من أدوات الملف المتاحة.'),
        EinoTourStep(einoStudentStatsKey, 'مؤشرات التقدم', 'تابع مستواك ونقاط XP والفصل الدراسي، ويمكنك فتح تفاصيل التقدم من بطاقة النقاط.'),
      ];
    case 'home':
      return [
        EinoTourStep(einoHomeScheduleKey, 'ملخص الجدول', 'يعرض لك ملخص محاضراتك، واضغط عليه للانتقال إلى الجدول الكامل.'),
        EinoTourStep(einoHomeShortcutsKey, 'الوصول السريع', 'انتقل مباشرة إلى المواد أو قسم الإعلام من هذه الاختصارات.'),
        EinoTourStep(einoHomeNewsKey, 'آخر الأخبار', 'تابع أحدث الأخبار المنشورة وافتح أي بطاقة لقراءة التفاصيل.'),
      ];
    case 'market':
      return [
        EinoTourStep(einoMarketSearchKey, 'البحث في السوق', 'اكتب اسم خدمة أو أداة للعثور على العروض المنشورة.'),
        EinoTourStep(einoMarketFiltersKey, 'تصنيف العروض', 'ضيّق النتائج باختيار تصنيف محدد أو ارجع إلى عرض الكل.'),
        EinoTourStep(einoMarketItemsKey, 'العروض المنشورة', 'راجع الوصف والسعر والقسم، واستخدم زر التفاصيل أو التواصل عند توفره.'),
      ];
    case 'media':
      return [
        EinoTourStep(einoMediaTabsKey, 'أقسام الإعلام', 'تنقّل بين الأخبار والإنجازات والفعاليات.'),
        EinoTourStep(einoMediaItemsKey, 'المحتوى المنشور', 'افتح البطاقة لقراءة التفاصيل ومتابعة المحتوى.'),
      ];
    case 'materials':
      return [
        EinoTourStep(einoMaterialsSemesterKey, 'الفصل الدراسي', 'اختر الفصل الذي تريد استعراض مواده.'),
        EinoTourStep(einoMaterialsSearchKey, 'البحث', 'استخدم البحث للوصول إلى ملف أو مادة بسرعة.'),
        EinoTourStep(einoMaterialsListKey, 'قائمة المواد والملفات', 'افتح مجموعة المادة لاستعراض ملفاتها. يمكنك فتح الملف أو تنزيله من أزراره المخصصة.'),
      ];
    default:
      return null;
  }
}
