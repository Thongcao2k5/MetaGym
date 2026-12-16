import assert from 'node:assert/strict';
import test from 'node:test';
import { createAiPlanDrafterFromEnv } from '../src/config/providers.js';

export const draftFixture = {
  scope: 'GYM', answer: 'Bản nháp theo mục tiêu, Coach cần xem lại.',
  plan: { title: 'Tăng cơ 3 buổi', goal: 'Tăng cơ', days: [{ dayNumber: 1,
    title: 'Toàn thân', notes: 'Khởi động nhẹ', exercises: [{
      exerciseId: '11111111-1111-4111-8111-111111111111', sets: 3,
      reps: '10', restSeconds: 60, notes: 'Giữ đúng kỹ thuật',
    }] }] },
};

for (const provider of ['gemini', 'openai']) {
  test(`${provider} generates a structured Coach draft with a dedicated contract`, async () => {
    let sent;
    const responder = createAiPlanDrafterFromEnv({ AI_PROVIDER: provider,
      GEMINI_API_KEY: 'fake', OPENAI_API_KEY: 'fake', OPENAI_MODEL: 'fixture' }, async (_url, options) => {
      sent = JSON.parse(options.body);
      return new Response(JSON.stringify(provider === 'gemini' ? {
        candidates: [{ finishReason: 'STOP', content: { parts: [{ text: JSON.stringify(draftFixture) }] } }],
      } : { status: 'completed', output: [{ type: 'message', content: [
        { type: 'output_text', text: JSON.stringify(draftFixture) },
      ] }] }), { status: 200 });
    });
    const result = await responder({ content: 'Tạo giáo án 3 buổi', context: { student: { profile: { weightKg: 72 } } } });
    assert.deepEqual(result.plan, draftFixture.plan);
    assert.match(provider === 'gemini' ? sent.systemInstruction.parts[0].text : sent.instructions, /student/);
    assert.ok(provider === 'gemini' ? sent.generationConfig.responseSchema.properties.plan : sent.text.format.schema.properties.plan);
  });
}

test('Coach drafting stays disabled without a configured selected provider', () => {
  assert.equal(createAiPlanDrafterFromEnv({ AI_PROVIDER: 'gemini' }), undefined);
});
