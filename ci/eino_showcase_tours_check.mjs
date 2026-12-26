import fs from 'node:fs';
import assert from 'node:assert/strict';

const tools = fs.readFileSync('apps/student/lib/features/tools/tools_screen.dart', 'utf8');
const downloads = fs.readFileSync('apps/student/lib/features/materials/downloads_screen.dart', 'utf8');
const account = fs.readFileSync('apps/student/lib/features/settings/student_account_screen.dart', 'utf8');
const guide = fs.readFileSync('apps/student/lib/features/eino/eino_screen.dart', 'utf8');
const worker = fs.readFileSync('services/api/src/eino.js', 'utf8');
const shell = fs.readFileSync('apps/student/lib/shared/widgets/trinex_shell.dart', 'utf8');
const tourHost = fs.readFileSync('apps/student/lib/shared/widgets/eino_feature_tour_host.dart', 'utf8');
const router = fs.readFileSync('apps/student/lib/app/router.dart', 'utf8');

assert.doesNotMatch(tools, /help_outline_rounded|ShowCaseWidget\(/, 'tools screen must not expose a manual help-tour button');
assert.doesNotMatch(downloads, /help_outline_rounded|ShowCaseWidget\(/, 'downloads screen must not expose a manual help-tour button');
assert.match(account, /globalFloatingActionWidget:/, 'password tour must show Eino coach bubble above the showcase overlay');
assert.match(account, /EinoTourCoachBubble\(text: text\)/, 'tour narration must be streamed in the Eino bubble');
assert.match(account, /EinoFace\(size: 48, talking:/, 'Eino face must accompany the narration');
assert.match(account, /ShowcaseView\.register\(/, 'password tour must register the current ShowcaseView API');
assert.match(account, /ShowcaseView\.get\(\)\.startShowCase\(/, 'password showcase must start when Eino navigates to the screen');
assert.match(guide, /action\.type == 'navigate' && action\.guide/, 'Eino must automatically follow guided navigation for all allow-listed screens');
assert.match(guide, /action\.type == 'show_feature_guide'/, 'feature guide proposals must launch their destination tour rather than a detached dialog');
assert.match(shell, /EinoFeatureTourHost\(featureId: widget\.featureTourId/, 'the shell must host tours on supported screens');
assert.match(tourHost, /ShowcaseView\.register\(/);
assert.match(tourHost, /Showcase\(/);
assert.match(tourHost, /Timer\.periodic/);
assert.match(tourHost, /EinoFace\(size: 48/);
assert.match(router, /featureTourId: state\.uri\.queryParameters\['tour'\]/);
assert.match(worker, /passwordChangeIntent/, 'Worker must recognize explicit password-change intent deterministically');
console.log('Eino conversational ShowcaseView flow passed (no manual tour buttons; automatic navigation + Eino streaming coach).');
