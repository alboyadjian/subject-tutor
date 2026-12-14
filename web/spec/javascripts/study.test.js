import assert from 'node:assert/strict';
import test from 'node:test';
import { submitTurnResponse } from '../../public/javascripts/study.js';

test('submitTurnResponse posts JSON answer and returns evaluation payload', async () => {
  const calls = [];
  const fetchFn = async (url, init) => {
    calls.push({ body: JSON.parse(init.body), method: init.method, url });
    return {
      json: async () => ({
        continue_url: '/modules/m1/study/continue',
        evaluation: { tutor_feedback_html: '<p>Nice work!</p>' },
        ok: true,
      }),
      ok: true,
    };
  };

  const result = await submitTurnResponse({
    csrfToken: 'tok',
    fetchFn,
    notSure: false,
    respondUrl: '/modules/m1/study/respond',
    studentAnswer: '5/6',
    studentWorking: '4/6 + 1/6',
  });

  assert.equal(result.ok, true);
  assert.deepEqual(calls, [
    {
      body: { not_sure: false, student_answer: '5/6', student_working: '4/6 + 1/6' },
      method: 'POST',
      url: '/modules/m1/study/respond',
    },
  ]);
});

test('submitTurnResponse throws server error message on failed response', async () => {
  const fetchFn = async () => ({
    json: async () => ({ error: 'Daily study limit reached.' }),
    ok: false,
  });

  await assert.rejects(
    () => submitTurnResponse({
      csrfToken: 'tok',
      fetchFn,
      notSure: true,
      respondUrl: '/modules/m1/study/respond',
      studentAnswer: '',
      studentWorking: '',
    }),
    /Daily study limit reached/
  );
});
