#!/usr/bin/env python3
"""Guard the device-scoped first-authenticated-session guided tour."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
register = (ROOT / 'apps/student/lib/features/auth/register_screen.dart').read_text()
login = (ROOT / 'apps/student/lib/features/auth/login_screen.dart').read_text()
shell = (ROOT / 'apps/student/lib/shared/widgets/trinex_shell.dart').read_text()
overlay = (ROOT / 'apps/student/lib/features/onboarding/guided_tour_overlay.dart').read_text()
preferences = (ROOT / 'apps/student/lib/core/storage/app_preferences.dart').read_text()
more = (ROOT / 'apps/student/lib/features/more/more_screen.dart').read_text()
test = (ROOT / 'apps/student/test/study_tutorial_trigger_test.dart').read_text()

guest_section = login.split('// Continue as Guest link', 1)[-1]

checks = {
    'ordinary sign-in schedules the first device-scoped tour': 'await prefs.scheduleFirstAuthenticatedGuidedTour();' in login,
    'registration also schedules the first authenticated session': 'await prefs.scheduleFirstAuthenticatedGuidedTour();' in register,
    'guest entry never schedules the tour': 'scheduleFirstAuthenticatedGuidedTour' not in guest_section and 'setGuestModeEnabled(true)' in guest_section,
    'tour completion and pending state are device-scoped preferences': '_guidedTourPendingKey' in preferences and '_guidedTourCompletedKey' in preferences and 'bool get guidedTourPending' in preferences and 'bool get guidedTourCompleted' in preferences,
    'schedule is idempotent after pending or completion': 'if (guidedTourCompleted || guidedTourPending) return;' in preferences,
    'shell requires a real authenticated student before showing the tour': 'if (studentNumber.isEmpty) return; // Guests never see the guided tour.' in shell and 'if (!preferences.guidedTourPending) return;' in shell,
    'tour completion clears pending state and persists completion': 'await preferences.completeGuidedTour();' in shell and 'await _prefs.setBool(_guidedTourCompletedKey, true);' in preferences and 'await _prefs.remove(_guidedTourPendingKey);' in preferences,
    'manual replay remains available only to authenticated students': 'if (studentNumber.isEmpty)' in more and 'await preferences.setGuidedTourPending(true);' in more,
    'tour waits for the real home anchor before displaying': "widget.location != '/home'" in shell and 'guidedTourHomeNavKey.currentContext' in shell,
    'tour remains a spotlight overlay with real navigation and Eino anchors': 'class GuidedTourOverlay' in overlay and 'CustomPaint' in overlay and 'guidedTourMaterialsKey' in overlay and 'guidedTourEinoKey' in overlay,
    'tests cover device-scoped scheduling and manual replay': 'first authenticated login schedules one device-scoped tour' in test and 'manual tour replay can schedule a tour after the first one completed' in test,
}
for name, passed in checks.items():
    print(('PASS' if passed else 'FAIL') + ' ' + name)
failed = [name for name, passed in checks.items() if not passed]
if failed:
    raise SystemExit('Guided tour checks failed: ' + ', '.join(failed))
print(f'GUIDED TOUR CHECK PASSED: {len(checks)} checks')
