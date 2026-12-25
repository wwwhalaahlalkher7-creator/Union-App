import test from 'node:test';
import assert from 'node:assert/strict';
import { buildEinoLearningInsights } from '../src/eino.js';

test('learning insights identify weak topics and provide focused actions', () => {
  const result = buildEinoLearningInsights([
    { topic: 'تفاضل', activities: 4, minutes: 90, averageScore: 48 },
    { topic: 'فيزياء', activities: 3, minutes: 60, averageScore: 92 },
    { topic: 'برمجة', activities: 1, minutes: 20, averageScore: null },
  ], []);
  assert.deepEqual(result.weakTopics.map((x) => x.topic), ['تفاضل']);
  assert.equal(result.topics.find((x) => x.topic === 'فيزياء').status, 'strong');
  assert.ok(result.recommendations.some((x) => x.topic === 'تفاضل' && x.priority === 'high'));
});

test('learning insights detect improvement, decline and insufficient history', () => {
  const topics = [];
  const improving = buildEinoLearningInsights(topics, [95, 90, 92, 88, 91, 60, 65, 62, 58, 61].map(score => ({ score })));
  assert.equal(improving.trend, 'improving');
  const declining = buildEinoLearningInsights(topics, [50, 55, 52, 48, 51, 85, 80, 82, 88, 84].map(score => ({ score })));
  assert.equal(declining.trend, 'declining');
  assert.equal(buildEinoLearningInsights([], []).trend, 'insufficient_data');
});

test('remedial question collection includes unanswered items and filters by topic', async () => {
  const { collectMissedEinoQuestions } = await import('../src/eino.js');
  const rows = [{ subject: 'تفاضل', title: 'اختبار', questions_json: JSON.stringify([
    { prompt: 'سؤال 1', options: ['أ','ب','ج','د'], correctIndex: 0, explanation: 'شرح' },
    { prompt: 'سؤال 2', options: ['أ','ب','ج','د'], correctIndex: 2 },
  ]), answers_json: JSON.stringify([null, 1]) }];
  assert.deepEqual(collectMissedEinoQuestions(rows, 'تفاضل').map(q => q.prompt), ['سؤال 1', 'سؤال 2']);
  assert.equal(collectMissedEinoQuestions(rows, 'فيزياء').length, 0);
});
