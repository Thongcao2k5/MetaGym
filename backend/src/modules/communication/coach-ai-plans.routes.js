import { Router } from 'express';
import { isTransientAiError } from '../../config/ai-retry.js';
import { z } from 'zod';
import { createAuthentication } from '../users/users.routes.js';
import { loadPlan } from '../training/training.routes.js';
import { parseCoachAiPlanResponse } from './coach-ai-plan-contract.js';
import { planAiWebQuery, formatAiWebReply } from './ai-web-research.js';

const inputSchema = z.strictObject({
  mode: z.enum(['CREATE', 'REVISE']), instruction: z.string().trim().min(3).max(2000),
  useWebResearch: z.boolean().optional().default(false),
});
function fail(res, status, code, message) {
  return res.status(status).json({ error: { code, message, details: {} } });
}

export function createCoachAiPlansRouter({ database, jwtSecret, aiPlanDrafter, aiWebSearcher }) {
  const router = Router();
  router.use('/coach/members/:memberId/ai-plan-drafts', createAuthentication({ database, jwtSecret }));
  router.post('/coach/members/:memberId/ai-plan-drafts', async (req, res) => {
    if (req.authUser.role !== 'COACH') return fail(res, 403, 'FORBIDDEN', 'Chỉ Coach được tạo giáo án AI cho học viên.');
    const parsed = inputSchema.safeParse(req.body);
    if (!z.uuid().safeParse(req.params.memberId).success || !parsed.success) {
      return fail(res, 422, 'VALIDATION_ERROR', 'Chọn học viên và nhập yêu cầu hợp lệ.');
    }
    const related = () => database.query(`SELECT r.id, m.fitness_goal, m.height_cm, m.weight_kg,
        m.body_fat_percent, m.health_notes, m.injury_notes
      FROM coach_relationships r JOIN users u ON u.id=r.member_id AND u.status='ACTIVE'
      JOIN member_profiles m ON m.user_id=r.member_id
      WHERE r.coach_id=$1 AND r.member_id=$2 AND r.status='ACTIVE'`, [req.authUser.id, req.params.memberId]);
    let relationship, context, catalog;
    try {
      relationship = (await related()).rows[0];
      if (!relationship) return fail(res, 403, 'RELATIONSHIP_REQUIRED', 'Chỉ chọn học viên đang được bạn phụ trách.');
      if (!aiPlanDrafter) return fail(res, 503, 'SERVICE_UNAVAILABLE', 'Dịch vụ tạo giáo án AI chưa được cấu hình.');
      const { rows: [current] } = await database.query(`SELECT id FROM training_plans
        WHERE relationship_id=$1 AND coach_id=$2 AND status='ACTIVE' LIMIT 1`, [relationship.id, req.authUser.id]);
      const plan = current ? await loadPlan(database, current.id) : null;
      if (parsed.data.mode === 'REVISE' && !plan) return fail(res, 409, 'ACTIVE_PLAN_REQUIRED', 'Học viên chưa có giáo án đang áp dụng để chỉnh.');
      if (parsed.data.mode === 'REVISE' && (plan.days.length > 7 ||
          plan.days.some((day) => day.dayNumber > 7 || day.exercises.length > 12))) {
        return fail(res, 409, 'AI_PLAN_LIMIT', 'AI hiện hỗ trợ tuần tối đa 7 buổi, 12 bài mỗi buổi. Hãy chỉnh giáo án nhiều buổi cùng ngày trong form giáo án.');
      }
      const currentIds = plan?.days.flatMap((day) => day.exercises.map((item) => item.exerciseId)) ?? [];
      catalog = (await database.query(`SELECT id, name, left(instructions,250) AS instructions,
          left(safety_notes,250) AS "safetyNotes" FROM exercises WHERE status='ACTIVE'
        ORDER BY (id=ANY($1::uuid[])) DESC, name, id LIMIT 100`, [currentIds])).rows;
      if (!catalog.length) return fail(res, 409, 'EXERCISE_CATALOG_EMPTY', 'Cần bài tập đang hoạt động trong danh mục trước khi tạo giáo án AI.');
      context = { role: 'COACH', mode: parsed.data.mode, student: { profile: {
        fitnessGoal: relationship.fitness_goal?.slice(0,1000), heightCm: relationship.height_cm, weightKg: relationship.weight_kg,
        bodyFatPercent: relationship.body_fat_percent, healthNotes: relationship.health_notes?.slice(0,1000),
        injuryNotes: relationship.injury_notes?.slice(0,1000),
      }, currentPlan: plan ? { title: plan.title, goal: plan.goal?.slice(0,1000),
        days: plan.days.slice(0,7).map((day) => ({ dayNumber: day.dayNumber, title: day.title,
          notes: day.notes?.slice(0,500), exercises: day.exercises.slice(0,12).map((item) => ({
            exerciseId: item.exerciseId, name: item.exerciseName, sets: item.sets, reps: item.reps,
            durationSeconds: item.durationSeconds, restSeconds: item.restSeconds,
            notes: item.notes?.slice(0,500),
          })) })) } : null }, catalog,
        scope: 'Tối đa 7 buổi hiện tại, 12 bài/buổi và 100 bài danh mục; không có dữ liệu không đồng nghĩa chưa tập.' };
    } catch { return fail(res, 500, 'AI_CONTEXT_ERROR', 'Không tải được dữ liệu học viên cho AI.'); }
    try {
      const query = planAiWebQuery(parsed.data.useWebResearch
        ? `Tra cứu web và trích nguồn về tập luyện. ${parsed.data.instruction}` : parsed.data.instruction);
      let research = null;
      if (query) {
        try { research = typeof aiWebSearcher === 'function' ? await aiWebSearcher(query) : {status:'UNAVAILABLE',sources:[]}; }
        catch { research = {status:'UNAVAILABLE',sources:[]}; }
        context = {...context, webResearch:research};
      }
      const raw = await aiPlanDrafter({ content: parsed.data.instruction, context });
      const reply = parseCoachAiPlanResponse({ scope: raw.scope, answer: raw.answer, plan: raw.plan });
      if (reply.scope !== 'GYM') return fail(res, 422, 'AI_DRAFT_UNAVAILABLE',
        reply.scope === 'CLARIFY' ? 'Chưa đủ thông tin để tạo giáo án an toàn. Hãy bổ sung yêu cầu.' : 'Chỉ hỗ trợ tạo hoặc chỉnh giáo án tập luyện.');
      const allowed = new Set(catalog.map((item) => item.id));
      if (reply.plan.days.some((day) => day.exercises.some((item) => !allowed.has(item.exerciseId)))) throw new Error('AI_EXERCISE_INVALID');
      if ((await related()).rows[0]?.id !== relationship.id) {
        return fail(res, 403, 'RELATIONSHIP_REQUIRED', 'Quan hệ phụ trách đã thay đổi. Vui lòng chọn lại học viên.');
      }
      const summary = formatAiWebReply({content:reply.answer,safetyCategory:'GYM'},research).content;
      if (summary.length > 12000) throw new Error('AI_REVIEW_NOTES_TOO_LONG');
      // Generation never writes a plan. The client reviews locally and only saves ACTIVE after explicit confirmation.
      return res.json({ data: { summary, draft: { ...reply.plan, aiReviewNotes:summary,
        days: reply.plan.days.map((day) => ({ ...day, exercises: day.exercises.map((item, index) => ({ ...item, displayOrder: index+1 })) })) } } });
    } catch (error) {
      if (isTransientAiError(error) && error.status !== 429) {
        return fail(res, 503, 'AI_TEMPORARILY_UNAVAILABLE', 'AI đang quá tải hoặc phản hồi chậm sau các lần thử tự động. Hãy thử lại; giáo án hiện tại vẫn được giữ nguyên.');
      }
      return error.status === 429
        ? fail(res, 429, 'AI_RATE_LIMITED', 'AI đạt giới hạn lượt dùng, hãy thử lại sau.')
        : fail(res, 502, 'AI_PROVIDER_ERROR', 'AI chưa tạo được giáo án hợp lệ. Giáo án hiện tại vẫn được giữ nguyên.');
    }
  });
  return router;
}
