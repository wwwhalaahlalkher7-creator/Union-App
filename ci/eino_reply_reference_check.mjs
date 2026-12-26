import fs from 'node:fs';
import assert from 'node:assert/strict';

const read = (path) => fs.readFileSync(new URL(`../${path}`, import.meta.url), 'utf8');
const screen = read('apps/student/lib/features/eino/eino_screen.dart');
const widgets = read('apps/student/lib/features/eino/eino_widgets.dart');
const localization = read('apps/student/lib/core/localization/app_localizations.dart');

assert.match(widgets, /final String\? replyToText;/);
assert.match(widgets, /final bool\? replyToUser;/);
assert.match(screen, /final _composerFocus = FocusNode\(\);/);
assert.match(screen, /_composerFocus\.requestFocus\(\)/);
assert.match(screen, /l10n\.t\('einoReply'\)/);
assert.match(screen, /رسالة مقتبس منها للرد/);
assert.match(screen, /quotedText\.length > 1200[\s\S]*substring\(0, 1200\)/);
assert.match(screen, /replyToText: reply\?\.text, replyToUser: reply\?\.user/);
assert.match(screen, /if \(_replyTo != null\)\s+_replyPreview\(cs, _replyTo!\)/);
assert.match(screen, /focusNode: _composerFocus/);
assert.match(screen, /if \(m\.replyToText != null\)/);
for (const locale of ['ar', 'en', 'fr']) {
  const localeStart = localization.indexOf(`'${locale}': {`);
  assert.ok(localeStart >= 0);
  const localeEnd = localization.indexOf('    },', localeStart);
  const localeText = localization.slice(localeStart, localeEnd);
  for (const key of ['einoReply', 'einoReplyToYou', 'einoReplyToAssistant', 'einoYourPreviousMessage', 'einoAssistantMessage', 'einoCancelReply']) {
    assert.match(localeText, new RegExp(`'${key}':`), `${locale} missing ${key}`);
  }
}
assert.match(screen, /onLongPress: \(\) => _showMessageMenu\(m\)/);
assert.match(screen, /_replyTo = null/);
assert.match(screen, /_composerFocus\.dispose\(\)/);

const previewIndex = screen.indexOf('_replyPreview(cs, _replyTo!)');
const textFieldIndex = screen.indexOf('focusNode: _composerFocus');
assert.ok(previewIndex >= 0 && textFieldIndex > previewIndex,
  'Reply preview must be part of the composer and remain directly above the focused input.');

console.log('Eino reply/reference preview contract checks passed.');
