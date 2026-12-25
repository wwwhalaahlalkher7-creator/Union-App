import test from 'node:test';
import assert from 'node:assert/strict';
import { chooseEinoAdaptiveDifficulty, buildEinoStudyPlan, calculateEinoEngineering, analyzeEinoMath } from '../src/eino.js';

test('adaptive difficulty responds conservatively to recent scores', () => {
  assert.equal(chooseEinoAdaptiveDifficulty([40, 50, 45]).difficulty, 'easy');
  assert.equal(chooseEinoAdaptiveDifficulty([65, 70, 72]).difficulty, 'medium');
  assert.equal(chooseEinoAdaptiveDifficulty([90, 92, 88]).difficulty, 'hard');
  assert.equal(chooseEinoAdaptiveDifficulty([80, 82, 78]).difficulty, 'mixed');
  assert.equal(chooseEinoAdaptiveDifficulty([100]).difficulty, 'medium');
});

test('personal study plan provides transparent steps based on recorded mastery', () => {
  const plan = buildEinoStudyPlan([
    { topic: 'تفاضل', averageScore: 42 },
    { topic: 'فيزياء', averageScore: 68 },
    { topic: 'برمجة', averageScore: 91 },
    { topic: 'جبر', averageScore: null },
  ]);
  assert.deepEqual(plan.map((x) => x.status), ['foundation', 'guided_practice', 'mastery', 'start']);
  assert.equal(plan[0].totalSteps, 3);
  assert.ok(plan[0].nextAction.length > 0);
});

test('engineering lab calculates deterministic physics and engineering values', () => {
  assert.equal(calculateEinoEngineering({ mode: 'newton_second_law', mass: 4, acceleration: 3 }).value, 12);
  assert.equal(calculateEinoEngineering({ mode: 'ohms_law', current: 2, resistance: 6 }).value, 12);
  assert.equal(calculateEinoEngineering({ mode: 'density', mass: 10, volume: 2 }).value, 5);
  assert.equal(calculateEinoEngineering({ mode: 'kinematics', initialVelocity: 2, acceleration: 3, time: 4 }).value, 32);
  const vector = calculateEinoEngineering({ mode: 'vector_2d', x1: 3, y1: 0, x2: 0, y2: 4 });
  assert.equal(vector.value, 5);
  assert.equal(vector.angleDegrees, 53.130102);
  assert.equal(calculateEinoEngineering({ mode: 'unit_conversion', value: 2, from: 'km', to: 'm' }).value, 2000);
});

test('engineering lab rejects invalid, incompatible and unsafe calculations', () => {
  assert.throws(() => calculateEinoEngineering({ mode: 'density', mass: 1, volume: 0 }), /ENGINEERING_DIVIDE_BY_ZERO/);
  assert.throws(() => calculateEinoEngineering({ mode: 'unit_conversion', value: 1, from: 'kg', to: 'm' }), /ENGINEERING_UNIT_MISMATCH/);
  assert.throws(() => calculateEinoEngineering({ mode: 'newton_second_law', mass: 'x', acceleration: 2 }), /ENGINEERING_INPUT_INVALID/);
  assert.throws(() => calculateEinoEngineering({ mode: 'arbitrary', value: 1 }), /ENGINEERING_MODE_UNSUPPORTED/);
});


test('advanced math differentiates and integrates polynomials deterministically', () => {
  assert.deepEqual(analyzeEinoMath({operation:'polynomial_derivative',coefficients:[3,2,4]}).coefficients,[2,8]);
  assert.deepEqual(analyzeEinoMath({operation:'polynomial_integral',coefficients:[2,4]}).coefficients,[0,2,2]);
});

test('advanced math solves quadratic equations and computes 2x2/3x3 determinants', () => {
  const roots=analyzeEinoMath({operation:'quadratic_roots',a:1,b:-3,c:2});
  assert.deepEqual(roots.roots,[2,1]);
  assert.equal(analyzeEinoMath({operation:'matrix_determinant',matrix:[[1,2],[3,4]]}).determinant,-2);
  assert.equal(analyzeEinoMath({operation:'matrix_determinant',matrix:[[1,2,3],[0,1,4],[5,6,0]]}).determinant,1);
});

test('advanced math rejects malformed matrices and unsupported operations', () => {
  assert.throws(()=>analyzeEinoMath({operation:'matrix_determinant',matrix:[[1,2,3],[4,5,6]]}),/MATH_MATRIX_INVALID/);
  assert.throws(()=>analyzeEinoMath({operation:'eval',expression:'process.exit()'}),/MATH_OPERATION_UNSUPPORTED/);
});

test('expanded engineering lab calculates electrical, mechanics and geometry tools', () => {
  assert.equal(calculateEinoEngineering({mode:'electrical_power',voltage:12,current:2}).value,24);
  assert.equal(calculateEinoEngineering({mode:'parallel_resistance',resistance1:6,resistance2:3}).value,2);
  assert.equal(calculateEinoEngineering({mode:'normal_stress',force:1000,area:0.01}).value,100000);
  assert.equal(calculateEinoEngineering({mode:'moment',force:10,arm:2}).value,20);
  assert.equal(calculateEinoEngineering({mode:'concrete_volume',length:2,width:3,height:4}).value,24);
});
