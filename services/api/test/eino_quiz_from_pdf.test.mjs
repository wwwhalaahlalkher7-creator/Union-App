import test from 'node:test';
import assert from 'node:assert/strict';
import { parseGeneratedEinoQuiz } from '../src/eino.js';

const questions = Array.from({ length: 6 }, (_, i) => ({
  prompt: `سؤال ${i + 1}`,
  options: ['أ', 'ب', 'ج', 'د'],
  correctIndex: i % 4,
  explanation: 'تفسير مستند إلى المحاضرة',
}));

test('PDF quiz parser accepts fenced JSON and sanitizes generated questions', () => {
  const result = parseGeneratedEinoQuiz(`\`\`\`json\n${JSON.stringify({ title: 'اختبار المحاضرة', subject: 'رياضيات', questions })}\n\`\`\``);
  assert.equal(result.title, 'اختبار المحاضرة');
  assert.equal(result.subject, 'رياضيات');
  assert.equal(result.questions.length, 6);
  assert.equal(result.questions[0].correctIndex, 0);
});

test('PDF quiz parser rejects insufficient or malformed questions', () => {
  assert.throws(() => parseGeneratedEinoQuiz('not json'));
  assert.throws(() => parseGeneratedEinoQuiz(JSON.stringify({ questions: questions.slice(0, 4) })));
  const invalid = questions.map(q => ({ ...q, options: ['مكرر', 'مكرر', 'ج', 'د'] }));
  assert.throws(() => parseGeneratedEinoQuiz(JSON.stringify({ questions: invalid })));
});
