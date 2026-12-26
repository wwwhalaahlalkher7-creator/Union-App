/** Canonical, versioned-in-code guide for student app navigation and supported help topics.
 * Keep IDs aligned with the GoRouter route registry and the student UI.
 */
export const EINO_APP_GUIDE_VERSION = 3;

export const EINO_APP_SCREENS = Object.freeze({
  home: { label: 'الرئيسية', route: '/home' },
  schedule: { label: 'الجدول الدراسي', route: '/schedule' },
  materials: { label: 'المواد الدراسية', route: '/materials' },
  subject: { label: 'صفحة المادة', route: null },
  downloads: { label: 'التنزيلات', route: '/downloads' },
  media: { label: 'الإعلام', route: '/media' },
  student: { label: 'صفحة الطالب', route: '/student' },
  notifications: { label: 'الإشعارات', route: '/notifications' },
  tools: { label: 'الأدوات الهندسية', route: '/tools' },
  market: { label: 'السوق', route: '/market' },
  xp: { label: 'التقدم و XP', route: '/xp' },
  more: { label: 'المزيد', route: '/more' },
  settings: { label: 'الإعدادات', route: '/settings' },
  'general-chat': { label: 'المحادثة العامة', route: '/general-chat' },
  feedback: { label: 'الملاحظات', route: '/feedback' },
  'account-settings': { label: 'إعدادات الحساب', route: '/account-settings' },
});

export const EINO_APP_FEATURES = Object.freeze({
  downloads: {
    title: 'تنزيل المواد الدراسية',
    steps: ['افتح شاشة المواد الدراسية.', 'اختر المادة المطلوبة.', 'افتح ملفات المادة واضغط تنزيل.', 'تابع حالة الملف من شاشة التنزيلات.'],
    screen: 'materials',
  },
  schedule: {
    title: 'عرض الجدول الدراسي',
    steps: ['افتح الجدول الدراسي من التنقل الرئيسي.', 'استعرض محاضرات الفصل والأيام المتاحة.'],
    screen: 'schedule',
  },
  password: {
    title: 'شرح تغيير كلمة المرور',
    steps: ['افتح إعدادات الحساب.', 'اختر قسم كلمة المرور.', 'اقرأ متطلبات كلمة المرور وأدخل بياناتك بنفسك.', 'راجع البيانات ثم نفّذ التغيير من واجهة التطبيق.'],
    screen: 'account-settings',
  },
  notifications: {
    title: 'إدارة الإشعارات',
    steps: ['افتح شاشة الإشعارات.', 'استعرض الإشعارات الخاصة بحسابك.', 'استخدم عناصر التحكم المتاحة داخل الشاشة.'],
    screen: 'notifications',
  },
  home: {
    title: 'التعرّف على الصفحة الرئيسية',
    steps: ['افتح الصفحة الرئيسية من شريط التنقل.', 'استعرض الملخصات والاختصارات الظاهرة في الصفحة.', 'استخدم الاختصار المطلوب للانتقال إلى القسم المرتبط به.'],
    screen: 'home',
  },
  media: {
    title: 'تصفح الإعلام والمحتوى',
    steps: ['افتح قسم الإعلام.', 'استعرض المحتوى المتاح.', 'افتح العنصر الذي تريد قراءة تفاصيله.'],
    screen: 'media',
  },
  student: {
    title: 'عرض صفحة الطالب',
    steps: ['افتح صفحة الطالب.', 'راجع المعلومات والأنشطة الظاهرة في ملفك.', 'استخدم أدوات تعديل الملف المتاحة داخل الصفحة عند الحاجة.'],
    screen: 'student',
  },
  tools: {
    title: 'الأدوات الهندسية',
    steps: ['افتح قسم الأدوات الهندسية.', 'اختر الأداة المتاحة التي تناسب المسألة.', 'أدخل المعطيات المطلوبة وراجع الوحدات قبل الحساب.'],
    screen: 'tools',
  },
  market: {
    title: 'السوق الطلابي',
    steps: ['افتح السوق الطلابي.', 'تصفح العناصر المعروضة.', 'افتح العنصر لمراجعة تفاصيله قبل اتخاذ أي إجراء.'],
    screen: 'market',
  },
  xp: {
    title: 'متابعة التقدم والنقاط',
    steps: ['افتح صفحة التقدم وXP.', 'راجع مستوى حسابك والنقاط المعروضة.', 'استعرض تقدمك في الأنشطة التعليمية المتاحة.'],
    screen: 'xp',
  },
  materials: {
    title: 'استعراض المواد الدراسية',
    steps: ['افتح قائمة المواد الدراسية.', 'اختر الفصل الدراسي والمادة المطلوبة.', 'افتح صفحة المادة لمراجعة ملفاتها ومحتواها.'],
    screen: 'materials',
  },
  more: {
    title: 'الخدمات الإضافية',
    steps: ['افتح قسم المزيد.', 'استعرض الخدمات والاختصارات المتاحة.', 'اختر الخدمة التي تريد استخدامها.'],
    screen: 'more',
  },
  settings: {
    title: 'إعدادات التطبيق',
    steps: ['افتح الإعدادات.', 'راجع خيارات المظهر واللغة والتفضيلات.', 'عدّل الخيار المطلوب ثم احفظه إذا تطلب الأمر.'],
    screen: 'settings',
  },
  'general-chat': {
    title: 'المحادثة العامة',
    steps: ['افتح المحادثة العامة.', 'اقرأ الرسائل المتاحة في المساحة الطلابية.', 'اكتب رسالتك والتزم بإرشادات المجتمع قبل الإرسال.'],
    screen: 'general-chat',
  },
  feedback: {
    title: 'إرسال الملاحظات والبلاغات',
    steps: ['افتح صفحة الملاحظات والبلاغات.', 'اختر نوع الملاحظة واكتب التفاصيل اللازمة.', 'راجع ما أدخلته ثم أرسل البلاغ بنفسك.'],
    screen: 'feedback',
  },
});

export function getEinoAppGuideContext(currentScreen = '') {
  const screen = EINO_APP_SCREENS[String(currentScreen)] || null;
  return {
    version: EINO_APP_GUIDE_VERSION,
    currentScreen: screen ? { id: currentScreen, label: screen.label } : null,
    screens: Object.entries(EINO_APP_SCREENS).map(([id, value]) => ({ id, label: value.label })),
    features: Object.entries(EINO_APP_FEATURES).map(([id, value]) => ({ id, title: value.title, screen: value.screen, steps: value.steps.slice(0, 8) })),
  };
}
