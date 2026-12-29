import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:showcaseview/showcaseview.dart';
import '../eino/eino_face.dart';
import '../../core/localization/app_localizations.dart';
import '../../shared/widgets/screen_privacy.dart';
import '../../core/errors/error_message.dart';
import '../../core/storage/auth_storage.dart';
import '../../data/repositories/student_repository.dart';
import '../../core/di/app_dependencies.dart';
import '../../shared/utils/academic_labels.dart';
import '../../shared/widgets/action_feedback.dart';
import '../../shared/widgets/app_feedback.dart';
import '../../shared/widgets/eino_tour_targets.dart';

final GlobalKey _passwordCurrentShowcaseKey = GlobalKey(debugLabel: 'password-current-showcase');
final GlobalKey _passwordNewShowcaseKey = GlobalKey(debugLabel: 'password-new-showcase');
final GlobalKey _passwordConfirmShowcaseKey = GlobalKey(debugLabel: 'password-confirm-showcase');
final GlobalKey _passwordSaveShowcaseKey = GlobalKey(debugLabel: 'password-save-showcase');

class StudentAccountScreen extends StatefulWidget {
  const StudentAccountScreen({super.key, this.passwordTour = false});
  final bool passwordTour;
  @override State<StudentAccountScreen> createState() => _StudentAccountScreenState();
}

class _StudentAccountScreenState extends State<StudentAccountScreen> {
  final _currentPassword = TextEditingController();
  final _newPassword = TextEditingController();
  final _confirmPassword = TextEditingController();
  late final StudentRepository _repo = AppDependencies.instance.student;
  AuthStorage? _storage;
  List<Map<String,dynamic>> _semesters = const [];
  String? _semesterId;
  Map<String,dynamic>? _profile;
  bool _loading = true, _savingSemester = false, _changingPassword = false;
  bool _hideCurrent = true, _hideNew = true, _hideConfirm = true;
  bool _passwordTourStarted = false;
  final ValueNotifier<String> _passwordTourNarration = ValueNotifier<String>('');
  bool _passwordShowcaseRegistered = false;

  @override
  void initState() {
    super.initState();
    _registerPasswordShowcase();
    _load();
  }

  void _registerPasswordShowcase() {
    if (!widget.passwordTour || _passwordShowcaseRegistered) return;
    ShowcaseView.register(
      scope: einoPasswordTourShowcaseScope,
      enableAutoScroll: true,
      disableBarrierInteraction: true,
      blurValue: 0,
      overlayColor: Colors.black,
      overlayOpacity: .68,
      onStart: (index, key) {
        if (!mounted) return;
        final messages = _passwordTourMessages(Localizations.localeOf(context).languageCode);
        final step = (index ?? 0).clamp(0, messages.length - 1).toInt();
        _passwordTourNarration.value = messages[step];
      },
      onFinish: () {
        if (mounted) _passwordTourNarration.value = '';
      },
      onDismiss: (_) {
        if (mounted) _passwordTourNarration.value = '';
      },
      globalFloatingActionWidget: (_) => FloatingActionWidget(
        left: 16,
        bottom: 16,
        child: ValueListenableBuilder<String>(
          valueListenable: _passwordTourNarration,
          builder: (context, text, _) => text.isEmpty
              ? const SizedBox.shrink()
              : EinoTourCoachBubble(text: text),
        ),
      ),
    );
    _passwordShowcaseRegistered = true;
  }

  void _unregisterPasswordShowcase() {
    if (!_passwordShowcaseRegistered) return;
    try {
      final view = ShowcaseView.getNamed(einoPasswordTourShowcaseScope);
      if (view.isShowcaseRunning) view.dismiss();
      view.unregister();
    } catch (error, stackTrace) {
      debugPrint('Could not clean up password showcase scope: $error\n$stackTrace');
    } finally {
      _passwordShowcaseRegistered = false;
      _passwordTourNarration.value = '';
    }
  }

  @override
  void didUpdateWidget(covariant StudentAccountScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.passwordTour == widget.passwordTour) return;
    _passwordTourStarted = false;
    _unregisterPasswordShowcase();
    _registerPasswordShowcase();
  }

  @override
  void dispose() {
    _unregisterPasswordShowcase();
    _currentPassword.dispose();
    _newPassword.dispose();
    _confirmPassword.dispose();
    _passwordTourNarration.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _storage=AppDependencies.instance.authStorage;
      final profile=await _repo.profile();
      final semesters=await _repo.semesters();
      if(!mounted)return;
      setState((){_profile={'name':profile.name,'number':profile.number,'department':profile.departmentName??'—','email':profile.email};_semesterId=profile.semesterId;_semesters=semesters;_loading=false;});
    } catch(e){if(mounted){setState(()=>_loading=false);_message(ErrorMessage.from(context, e, fallbackKey: 'connectionFailed'),true);}}
  }

  Future<void> _saveSemester() async {
    if(_semesterId==null||_savingSemester)return;
    final l10n = AppLocalizations.of(context);
    final languageCode=Localizations.localeOf(context).languageCode;
    setState(()=>_savingSemester=true);
    try {
      await AppDependencies.instance.apiClient.postJson('/api/v1/student/semester',body:{'semesterId':_semesterId});
      final selected=_semesters.firstWhere((x)=>x['id']?.toString()==_semesterId,orElse:()=>{});
      await _storage?.updateCachedSemester(semesterId:_semesterId!,semesterName:AcademicLabels.semester(selected,languageCode));
      if (mounted) _message(l10n.t('semesterSaved'), false);
    } catch(e){
      if (mounted) {
        _message(ErrorMessage.from(context, e, fallbackKey: 'connectionFailed'), true);
      }
    }
    finally{if(mounted)setState(()=>_savingSemester=false);}
  }

  Future<void> _changePassword() async {
    if(_changingPassword)return;
    if(_newPassword.text.length<8){_message(AppLocalizations.of(context).t('passwordTooShortLocal'),true);return;}
    if(_newPassword.text!=_confirmPassword.text){_message(AppLocalizations.of(context).t('passwordMismatchLocal'),true);return;}
    setState(()=>_changingPassword=true);
    try {
      await AppDependencies.instance.apiClient.postJson('/api/v1/auth/change-password',body:{
        'currentPassword':_currentPassword.text,'newPassword':_newPassword.text,'confirmPassword':_confirmPassword.text,
      });
      _currentPassword.clear();_newPassword.clear();_confirmPassword.clear();
      await _storage?.clear();
      if(mounted) context.go('/login');
    } catch(e){
      if (mounted) {
        _message(ErrorMessage.from(context, e, fallbackKey: 'connectionFailed'), true);
      }
    }
    finally{if(mounted)setState(()=>_changingPassword=false);}
  }

  void _message(String text, bool error){
    if(!mounted)return;
    if (!error) {
      ActionFeedback.show(context, type: ActionFeedbackType.success);
      return;
    }
    AppFeedback.show(context, message: text, type: AppFeedbackType.error);
  }
  InputDecoration _dec(String label,IconData icon)=>InputDecoration(labelText:label,prefixIcon:Icon(icon),border:OutlineInputBorder(borderRadius:BorderRadius.circular(12)));

  @override Widget build(BuildContext context){
    final l10n=AppLocalizations.of(context);
    if(_loading)return const Scaffold(body:Center(child:CircularProgressIndicator()));
    if (widget.passwordTour && !_passwordTourStarted) {
      _passwordTourStarted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (!_passwordShowcaseRegistered) return;
        final view = ShowcaseView.getNamed(einoPasswordTourShowcaseScope);
        final keys = [
          _passwordCurrentShowcaseKey,
          _passwordNewShowcaseKey,
          _passwordConfirmShowcaseKey,
          _passwordSaveShowcaseKey,
        ];
        if (keys.every(view.isTargetRendered)) {
          view.startShowCase(keys);
        }
      });
    }
    return ScreenPrivacy(
      enabled: !_hideCurrent || !_hideNew || !_hideConfirm,
      child: Scaffold(
      appBar:AppBar(title:Text(l10n.t('accountSettings'))),
      body:ListView(padding:const EdgeInsets.all(16),children:[
        Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(l10n.t('studentData'),style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w800)),
          const SizedBox(height:12),
          _info('name',_profile?['name']),_info('academicId',_profile?['number']),_info('department',_profile?['department']),_info('email',(_profile?['email'] as String?)?.isNotEmpty==true?_profile!['email']:'—'),
          const SizedBox(height:8),
          DropdownButtonFormField<String>(
            initialValue:_semesters.any((x)=>x['id']?.toString()==_semesterId)?_semesterId:null,
            items:_semesters.map((x)=>DropdownMenuItem(value:x['id']?.toString(),child:Text(AcademicLabels.semester(x,Localizations.localeOf(context).languageCode)))).toList(),
            onChanged:(v)=>setState(()=>_semesterId=v),
            decoration:_dec(l10n.t('semester'),Icons.calendar_month_outlined),
          ),
          const SizedBox(height:10),
          FilledButton.icon(onPressed:_savingSemester?null:_saveSemester,icon:const Icon(Icons.save_outlined),label:Text(_savingSemester?l10n.t('savingSemester'):l10n.t('saveSemester'))),
        ]))),
        const SizedBox(height:12),
        Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(
            children:[
              Expanded(child:Text(l10n.t('changePassword'),style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w800))),
              Icon(Icons.shield_outlined,color:Theme.of(context).colorScheme.primary),
            ],
          ),
          const SizedBox(height:6),
          Text(l10n.t('changePasswordHelp'),style:TextStyle(color:Theme.of(context).colorScheme.onSurfaceVariant,height:1.45)),
          const SizedBox(height:14),
          EinoTourTarget(
            enabled: widget.passwordTour,
            scope: einoPasswordTourShowcaseScope,
            targetKey: _passwordCurrentShowcaseKey,
            title: 'الخطوة 1 من 4',
            description: 'كلمة المرور الحالية',
            child: TextField(controller:_currentPassword,obscureText:_hideCurrent,decoration:_dec(l10n.t('currentPassword'),Icons.lock_outline).copyWith(suffixIcon:IconButton(icon:Icon(_hideCurrent?Icons.visibility:Icons.visibility_off),onPressed:()=>setState(()=>_hideCurrent=!_hideCurrent)))),
          ),
          const SizedBox(height:10),
          EinoTourTarget(
            enabled: widget.passwordTour,
            scope: einoPasswordTourShowcaseScope,
            targetKey: _passwordNewShowcaseKey,
            title: 'الخطوة 2 من 4',
            description: 'كلمة المرور الجديدة',
            child: TextField(controller:_newPassword,obscureText:_hideNew,decoration:_dec(l10n.t('newPassword'),Icons.lock_reset_outlined).copyWith(suffixIcon:IconButton(icon:Icon(_hideNew?Icons.visibility:Icons.visibility_off),onPressed:()=>setState(()=>_hideNew=!_hideNew)))),
          ),
          const SizedBox(height:10),
          EinoTourTarget(
            enabled: widget.passwordTour,
            scope: einoPasswordTourShowcaseScope,
            targetKey: _passwordConfirmShowcaseKey,
            title: 'الخطوة 3 من 4',
            description: 'تأكيد كلمة المرور الجديدة',
            child: TextField(controller:_confirmPassword,obscureText:_hideConfirm,decoration:_dec(l10n.t('confirmPassword'),Icons.lock_reset_outlined).copyWith(suffixIcon:IconButton(icon:Icon(_hideConfirm?Icons.visibility:Icons.visibility_off),onPressed:()=>setState(()=>_hideConfirm=!_hideConfirm)))),
          ),
          const SizedBox(height:14),
          EinoTourTarget(
            enabled: widget.passwordTour,
            scope: einoPasswordTourShowcaseScope,
            targetKey: _passwordSaveShowcaseKey,
            title: 'الخطوة 4 من 4',
            description: 'مراجعة البيانات ثم تنفيذ التغيير بنفسك',
            child: FilledButton.icon(onPressed:_changingPassword?null:_changePassword,icon:const Icon(Icons.password_outlined),label:Text(_changingPassword?l10n.t('changingPassword'):l10n.t('changePassword'))),
          ),
          const SizedBox(height:4),
          TextButton.icon(
            onPressed:_changingPassword?null:(){
              final number=(_profile?['number'] as String?)?.trim() ?? '';
              final query=number.isEmpty?'':'?studentNumber=${Uri.encodeComponent(number)}';
              context.push('/forgot-password$query');
            },
            icon:const Icon(Icons.lock_reset_outlined),
            label:Text(l10n.t('forgotPasswordFromSettings')),
          ),
        ]))),
      ]),
      ),
    );
  }

  Widget _info(String key,dynamic value)=>Padding(padding:const EdgeInsets.only(bottom:8),child:Row(children:[Expanded(child:Text(AppLocalizations.of(context).t(key),style:const TextStyle(fontWeight:FontWeight.w700))),Expanded(flex:2,child:Text('${value??'—'}'))]));
}


List<String> _passwordTourMessages(String languageCode) {
  switch (languageCode) {
    case 'en':
      return const [
        'I brought you to Account Settings. Start here by entering your current password so the app can verify it is you.',
        'Now choose your new password. Use at least 8 characters, and avoid a password that is easy to guess.',
        'Type the new password again. This helps catch typing mistakes before you submit the change.',
        'Review the fields, then press Change Password yourself. I will guide you, but I will never submit or change it for you.',
      ];
    case 'fr':
      return const [
        'Je vous ai ouvert les paramètres du compte. Saisissez d’abord votre mot de passe actuel pour vérifier votre identité.',
        'Choisissez maintenant un nouveau mot de passe d’au moins 8 caractères. Évitez une combinaison facile à deviner.',
        'Saisissez une deuxième fois le nouveau mot de passe afin de vérifier qu’il est identique.',
        'Vérifiez les champs, puis appuyez vous-même sur Modifier le mot de passe. Je vous guide sans effectuer le changement à votre place.',
      ];
    default:
      return const [
        'وصلتك إلى إعدادات الحساب. ابدأ من هنا بإدخال كلمة المرور الحالية حتى يتحقق التطبيق من هويتك.',
        'الآن اختر كلمة مرور جديدة لا تقل عن 8 أحرف. تجنّب الكلمات السهلة أو التي يمكن تخمينها.',
        'أعد كتابة كلمة المرور الجديدة هنا للتأكد من تطابقها، حتى لا يحدث خطأ أثناء الحفظ.',
        'راجع الحقول جيداً، ثم اضغط بنفسك على زر تغيير كلمة المرور. سأرشدك فقط ولن أنفّذ التغيير نيابةً عنك.',
      ];
  }
}

class EinoTourCoachBubble extends StatefulWidget {
  const EinoTourCoachBubble({required this.text, super.key});
  final String text;

  @override
  State<EinoTourCoachBubble> createState() => _EinoTourCoachBubbleState();
}

class _EinoTourCoachBubbleState extends State<EinoTourCoachBubble> {
  Timer? _typingTimer;
  int _visibleCharacters = 0;

  @override
  void initState() {
    super.initState();
    _startTyping();
  }

  @override
  void didUpdateWidget(covariant EinoTourCoachBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _startTyping();
  }

  void _startTyping() {
    _typingTimer?.cancel();
    _visibleCharacters = 0;
    _typingTimer = Timer.periodic(const Duration(milliseconds: 22), (timer) {
      if (!mounted) return timer.cancel();
      if (_visibleCharacters >= widget.text.length) return timer.cancel();
      setState(() => _visibleCharacters = (_visibleCharacters + 2).clamp(0, widget.text.length));
    });
  }

  @override
  void dispose() {
    _typingTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final width = MediaQuery.sizeOf(context).width - 32;
    return Material(
      color: Colors.transparent,
      child: Container(
        width: width,
        constraints: const BoxConstraints(minHeight: 92, maxHeight: 142),
        padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 10, 12),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: colors.primary.withValues(alpha: .55)),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .22), blurRadius: 22, offset: const Offset(0, 7))],
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                widget.text.substring(0, _visibleCharacters),
                textDirection: Directionality.of(context),
                style: TextStyle(color: colors.onSurface, height: 1.45, fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 10),
            EinoFace(size: 48, talking: _visibleCharacters < widget.text.length, mood: EinoMood.talking),
          ],
        ),
      ),
    );
  }
}
