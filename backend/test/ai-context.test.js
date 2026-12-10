import assert from 'node:assert/strict';
import test from 'node:test';
import { AI_CONTEXT_CHARACTERS, AI_HISTORY_CHARACTERS,
  loadAiHistory, loadAiUserContext } from '../src/modules/communication/ai-context.js';

test('AI memory keeps recent complete turns in chronological order within its budget', async () => {
  const turns = Array.from({ length: 10 }, (_, index) => ({
    question: `${index}:` + 'q'.repeat(3998), answer: 'a'.repeat(6000),
  }));
  const history = await loadAiHistory({ query: async () => ({ rows: turns }) },
    { conversationId: 'conversation', userId: 'owner' });
  assert.equal(history.length, 4);
  assert.equal(history[0].content.slice(0, 2), '1:');
  assert.equal(history[2].content.slice(0, 2), '0:');
  assert.ok(history.reduce((total, item) => total + item.content.length, 0) <= AI_HISTORY_CHARACTERS);
});

test('AI context retains health notes and bounds large schedules without forwarding credentials', async () => {
  const database = { query: async (sql) => {
    if (sql.includes('FROM training_plans WHERE')) return { rows: [{ id: 'plan', title: 'Plan' }] };
    if (sql.includes('FROM training_plan_days')) return { rows: Array.from({ length: 14 }, () => ({
      exercises: Array.from({ length: 20 }, () => ({ name: 'Squat', notes: 'a'.repeat(500) })),
    })) };
    if (sql.includes('FROM member_self_training_days')) return { rows: Array.from({ length: 21 }, () => ({
      title: 'Tập', notes: 'a'.repeat(500), exercises: [{ id: 'private-id', name: 'Squat', sets: 3 }],
    })) };
    return { rows: [] };
  } };
  const context = await loadAiUserContext(database, { id: 'member', role: 'MEMBER',
    date_of_birth: '2000-12-11', injury_notes: 'Đau đầu gối',
    email: 'secret@example.com', phone: 'private-phone', session_version: 42,
  }, new Date('2026-12-10T18:00:00Z'));
  assert.equal(context.today, '2026-12-11');
  assert.equal(context.profile.age, 26);
  assert.equal(context.profile.injuryNotes, 'Đau đầu gối');
  const serialized = JSON.stringify(context);
  assert.ok(serialized.length <= AI_CONTEXT_CHARACTERS);
  assert.doesNotMatch(serialized, /secret@example|private-phone|private-id|session_version/);
});

test('AI coach context never loads member schedules or includes student data', async () => {
  const context = await loadAiUserContext({ query: () => { throw new Error('Unexpected member query'); } },
    { id: 'coach', role: 'COACH', specialties: ['Strength'], experience_years: 4,
      email: 'secret@example.com' });
  assert.deepEqual(context.profile, { specialties: ['Strength'], qualifications: null, experienceYears: 4 });
  assert.equal(context.activePlan, undefined);
  assert.equal(context.email, undefined);
});
