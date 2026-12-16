import { randomUUID } from 'node:crypto';

import { Router } from 'express';
import { z } from 'zod';

import { createAuthentication } from '../users/users.routes.js';
import { dispatchNotification } from '../../services/notification-dispatcher.js';
import {
  WeeklyPlanDateError,
  assertMondayWeekStart,
  resolveCurrentWeekStart,
} from '../training/weekly-plan-dates.js';

const uuid = z.uuid();
const food = z.strictObject({
  name: z.string().trim().min(1).max(150),
  kcalPer100g: z.number().min(0).max(1000),
  active: z.boolean(),
});
const foodPatch = z.strictObject({
  name: z.string().trim().min(1).max(150).optional(),
  kcalPer100g: z.number().min(0).max(1000).optional(),
  active: z.boolean().optional(),
}).refine((data) => Object.keys(data).length > 0);
const adminFoodsQuery = z.strictObject({
  search: z.string().trim().max(150).optional(),
  active: z.enum(['true', 'false']).optional(),
  page: z.coerce.number().int().min(1).default(1),
  pageSize: z.coerce.number().int().min(1).max(100).default(20),
});

function escapeLike(value) {
  return value.replaceAll('\\', '\\\\').replaceAll('%', '\\%').replaceAll('_', '\\_');
}
const plan = z.strictObject({
  title: z.string().trim().min(1).max(150),
  notes: z.string().trim().max(4000).nullable().optional(),
  items: z.array(z.strictObject({
    day: z.number().int().min(1).max(7),
    meal: z.enum(['BREAKFAST', 'LUNCH', 'DINNER', 'SNACK']),
    foodId: uuid,
    grams: z.number().int().min(1).max(10000),
  })).max(210),
});

const NOTES_START = '[NGUYÊN TẮC ĂN UỐNG]\n';
const NOTES_END = '\n[CHI TIẾT THỰC ĐƠN]\n';

function extractPlanNotes(content) {
  if (typeof content !== 'string' || !content.startsWith(NOTES_START)) {
    return null;
  }
  const endIdx = content.indexOf(NOTES_END, NOTES_START.length);
  const raw = endIdx < 0
    ? content.slice(NOTES_START.length)
    : content.slice(NOTES_START.length, endIdx);
  const trimmed = raw.trim();
  return trimmed.length > 0 ? trimmed : null;
}

function buildPlanContent(itemSummary, notes) {
  const trimmed = typeof notes === 'string' ? notes.trim() : '';
  if (!trimmed) return itemSummary;
  return `${NOTES_START}${trimmed}${NOTES_END}${itemSummary}`;
}

function fail(response, status, message) {
  return response.status(status).json({ error: { code: ({
    401: 'UNAUTHORIZED', 403: 'FORBIDDEN', 404: 'NOT_FOUND', 422: 'VALIDATION_ERROR',
  })[status] ?? 'INTERNAL_SERVER_ERROR', message, details: {} } });
}

async function activeAdmin(client, user) {
  const result = await client.query(
    `SELECT u.id FROM users u WHERE u.id = $1 AND u.role = 'ADMIN' AND u.status = 'ACTIVE'
     AND u.session_version = $2 FOR SHARE`,
    [user.id, user.session_version],
  );
  return result.rows.length === 1;
}

async function renderPlan(db, row) {
  const notes = extractPlanNotes(row.content);
  if (row.meal_items == null) return { ...row, notes, items: [] };
  if (row.status === 'ARCHIVED') return { ...row, notes, items: row.meal_items };
  const ids = [...new Set(row.meal_items.map(({ foodId }) => foodId))];
  const { rows } = await db.query(
    'SELECT id, name, kcal_per_100g::float8 AS kcal FROM nutrition_foods WHERE id = ANY($1::uuid[])', [ids],
  );
  const foods = new Map(rows.map((entry) => [entry.id, entry]));
  return { ...row, notes, items: row.meal_items.map((item) => ({
    ...item, foodName: foods.get(item.foodId)?.name ?? item.foodName,
    kcalPer100g: foods.get(item.foodId)?.kcal ?? item.kcalPer100g,
  })) };
}

export function createStructuredNutritionRouter({ database, jwtSecret, realtime, fcm }) {
  const router = Router();
  router.use(['/nutrition-foods', '/admin/nutrition-foods', '/meal-plans', '/coach/meal-plans'],
    createAuthentication({ database, jwtSecret }));

  router.get('/nutrition-foods', async (request, response) => {
    if (request.authUser.role !== 'COACH') {
      return fail(response, 403, 'Không có quyền xem danh mục thực phẩm');
    }
    try {
      const { rows } = await database.query(
        `SELECT id, name, kcal_per_100g::float8 AS "kcalPer100g", active
         FROM nutrition_foods WHERE active ORDER BY name, id`,
      );
      return response.json({ data: rows });
    } catch {
      return fail(response, 500, 'Không tải được danh mục thực phẩm');
    }
  });

  router.get('/admin/nutrition-foods', async (request, response) => {
    if (request.authUser.role !== 'ADMIN') {
      return fail(response, 403, 'Không có quyền xem danh mục thực phẩm');
    }
    const parsed = adminFoodsQuery.safeParse(request.query);
    if (!parsed.success) {
      return fail(response, 422, 'Bộ lọc danh mục thực phẩm không hợp lệ');
    }
    const { search, active, page, pageSize } = parsed.data;
    const filters = [];
    const values = [];
    if (active !== undefined) {
      values.push(active === 'true');
      filters.push(`active = $${values.length}`);
    }
    if (search) {
      values.push(`%${escapeLike(search)}%`);
      filters.push(`name ILIKE $${values.length} ESCAPE '\\'`);
    }
    const whereClause = filters.length ? `WHERE ${filters.join(' AND ')}` : '';
    try {
      const [totalResult, rowsResult] = await Promise.all([
        database.query(`SELECT count(*)::int AS count FROM nutrition_foods ${whereClause}`, values),
        database.query(
          `SELECT id, name, kcal_per_100g::float8 AS "kcalPer100g", active
           FROM nutrition_foods
           ${whereClause}
           ORDER BY name, id
           LIMIT $${values.length + 1} OFFSET $${values.length + 2}`,
          [...values, pageSize, (page - 1) * pageSize],
        ),
      ]);
      const totalItems = totalResult.rows[0].count;
      return response.json({
        data: rowsResult.rows,
        pagination: {
          page,
          pageSize,
          totalItems,
          totalPages: Math.ceil(totalItems / pageSize),
        },
      });
    } catch {
      return fail(response, 500, 'Không tải được danh mục thực phẩm');
    }
  });

  router.post('/admin/nutrition-foods', async (request, response) => {
    if (request.authUser.role !== 'ADMIN') return fail(response, 403, 'Chỉ Admin được thêm thực phẩm');
    const parsed = food.safeParse(request.body);
    if (!parsed.success) return fail(response, 422, 'Thông tin thực phẩm không hợp lệ');
    const { name, kcalPer100g, active } = parsed.data;
    const client = await database.connect().catch(() => null);
    if (!client) return fail(response, 500, 'Không kết nối được database');
    try {
      await client.query('BEGIN');
      if (!await activeAdmin(client, request.authUser)) {
        await client.query('ROLLBACK');
        return fail(response, 401, 'Phiên đăng nhập đã hết hiệu lực');
      }
      const id = randomUUID();
      const { rows: [item] } = await client.query(
        `INSERT INTO nutrition_foods (id, name, kcal_per_100g, active) VALUES ($1, $2, $3, $4)
         RETURNING id, name, kcal_per_100g::float8 AS "kcalPer100g", active`,
        [id, name, kcalPer100g, active],
      );
      await client.query(
        `INSERT INTO admin_audit_logs
         (id, admin_id, action, entity_type, entity_id, summary, metadata)
         VALUES ($1, $2, 'NUTRITION_FOOD_CREATED', 'NUTRITION_FOOD', $3, $4, $5)`,
        [
          randomUUID(),
          request.authUser.id,
          item.id,
          `Tạo thực phẩm dinh dưỡng: ${item.name}`,
          JSON.stringify({
            before: null,
            after: {
              id: item.id,
              name: item.name,
              kcalPer100g: item.kcalPer100g,
              active: item.active,
            },
          }),
        ],
      );
      await client.query('COMMIT');
      return response.status(201).json({ data: item });
    } catch {
      await client.query('ROLLBACK').catch(() => {});
      return fail(response, 500, 'Không thêm được thực phẩm');
    } finally {
      client.release();
    }
  });

  router.patch('/admin/nutrition-foods/:id', async (request, response) => {
    if (request.authUser.role !== 'ADMIN') return fail(response, 403, 'Chỉ Admin được cập nhật thực phẩm');
    const parsed = foodPatch.safeParse(request.body);
    if (!parsed.success || !uuid.safeParse(request.params.id).success) {
      return fail(response, 422, 'Thông tin thực phẩm không hợp lệ');
    }
    const client = await database.connect().catch(() => null);
    if (!client) return fail(response, 500, 'Không kết nối được database');
    try {
      await client.query('BEGIN');
      if (!await activeAdmin(client, request.authUser)) {
        await client.query('ROLLBACK');
        return fail(response, 401, 'Phiên đăng nhập đã hết hiệu lực');
      }
      const { rows: [before] } = await client.query(
        `SELECT id, name, kcal_per_100g::float8 AS "kcalPer100g", active
         FROM nutrition_foods WHERE id = $1 FOR UPDATE`,
        [request.params.id],
      );
      if (!before) {
        await client.query('ROLLBACK');
        return fail(response, 404, 'Không tìm thấy thực phẩm');
      }
      const name = parsed.data.name ?? before.name;
      const kcalPer100g = parsed.data.kcalPer100g ?? before.kcalPer100g;
      const active = parsed.data.active ?? before.active;
      const { rows: [item] } = await client.query(
        `UPDATE nutrition_foods SET name = $2, kcal_per_100g = $3, active = $4 WHERE id = $1
         RETURNING id, name, kcal_per_100g::float8 AS "kcalPer100g", active`,
        [request.params.id, name, kcalPer100g, active],
      );
      await client.query(
        `INSERT INTO admin_audit_logs
         (id, admin_id, action, entity_type, entity_id, summary, metadata)
         VALUES ($1, $2, 'NUTRITION_FOOD_UPDATED', 'NUTRITION_FOOD', $3, $4, $5)`,
        [
          randomUUID(),
          request.authUser.id,
          item.id,
          `Cập nhật thực phẩm dinh dưỡng: ${item.name}`,
          JSON.stringify({
            before: {
              id: before.id,
              name: before.name,
              kcalPer100g: before.kcalPer100g,
              active: before.active,
            },
            after: {
              id: item.id,
              name: item.name,
              kcalPer100g: item.kcalPer100g,
              active: item.active,
            },
          }),
        ],
      );
      await client.query('COMMIT');
      return response.json({ data: item });
    } catch {
      await client.query('ROLLBACK').catch(() => {});
      return fail(response, 500, 'Không cập nhật được thực phẩm');
    } finally {
      client.release();
    }
  });

  router.get('/meal-plans/me', async (request, response) => {
    if (request.authUser.role !== 'MEMBER') return fail(response, 403, 'Chỉ Member được xem thực đơn của mình');
    try {
      const requestedWeek = typeof request.query.weekStart === 'string' && request.query.weekStart.trim()
        ? assertMondayWeekStart(request.query.weekStart.trim())
        : null;
      const currentWeek = resolveCurrentWeekStart();
      const { rows } = requestedWeek
        ? await database.query(
            `SELECT id, relationship_id AS "relationshipId", title, content, status, meal_items,
                    to_char(week_start, 'YYYY-MM-DD') AS "weekStart", version,
                    published_at AS "publishedAt", archived_at AS "archivedAt"
             FROM nutrition_guides
             WHERE member_id = $1 AND status IN ('ACTIVE', 'ARCHIVED') AND week_start = $2
             ORDER BY (status = 'ACTIVE') DESC, version DESC LIMIT 100`,
            [request.authUser.id, requestedWeek],
          )
        : await database.query(
            `SELECT id, relationship_id AS "relationshipId", title, content, status, meal_items,
                    to_char(week_start, 'YYYY-MM-DD') AS "weekStart", version,
                    published_at AS "publishedAt", archived_at AS "archivedAt"
             FROM nutrition_guides
             WHERE member_id = $1 AND status IN ('ACTIVE', 'ARCHIVED')
               AND (week_start IS NULL OR week_start <= $2)
             ORDER BY (status = 'ACTIVE' AND (week_start = $2 OR week_start IS NULL)) DESC,
                      CASE WHEN week_start = $2 THEN 0 ELSE 1 END ASC,
                      week_start DESC NULLS LAST,
                      version DESC
             LIMIT 100`,
            [request.authUser.id, currentWeek],
          );
      return response.json({ data: await Promise.all(rows.map((row) => renderPlan(database, row))) });
    } catch (error) {
      if (error instanceof WeeklyPlanDateError) {
        return response.status(422).json({ error: { code: error.code, message: error.message, details: error.details ?? {} } });
      }
      return fail(response, 500, 'Không tải được thực đơn');
    }
  });

  router.get('/coach/meal-plans/:memberId', async (request, response) => {
    if (request.authUser.role !== 'COACH') return fail(response, 403, 'Chỉ Coach được xem thực đơn hội viên');
    if (!uuid.safeParse(request.params.memberId).success) return fail(response, 422, 'Mã hội viên không hợp lệ');
    try {
      const requestedWeek = typeof request.query.weekStart === 'string' && request.query.weekStart.trim()
        ? assertMondayWeekStart(request.query.weekStart.trim())
        : null;
      const rel = await database.query(
        `SELECT id FROM coach_relationships WHERE member_id = $1 AND coach_id = $2 AND status IN ('ACTIVE', 'PAUSED') LIMIT 1`,
        [request.params.memberId, request.authUser.id],
      );
      if (!rel.rows.length) {
        return fail(response, 404, 'Không tìm thấy hội viên trong danh sách phụ trách');
      }
      const currentWeek = resolveCurrentWeekStart();
      const { rows: [row] } = requestedWeek
        ? await database.query(
            `SELECT g.id, g.title, g.content, g.status, g.meal_items,
                    to_char(g.week_start, 'YYYY-MM-DD') AS "weekStart", g.version
               FROM nutrition_guides g
              WHERE g.relationship_id = $1 AND g.status = 'ACTIVE' AND g.week_start = $2
              LIMIT 1`,
            [rel.rows[0].id, requestedWeek],
          )
        : await database.query(
            `SELECT g.id, g.title, g.content, g.status, g.meal_items,
                    to_char(g.week_start, 'YYYY-MM-DD') AS "weekStart", g.version
               FROM nutrition_guides g
              WHERE g.relationship_id = $1 AND g.status = 'ACTIVE'
                AND (g.week_start = $2 OR g.week_start IS NULL)
              ORDER BY CASE WHEN g.week_start = $2 THEN 0 ELSE 1 END ASC, g.version DESC
              LIMIT 1`,
            [rel.rows[0].id, currentWeek],
          );
      return response.json({ data: row ? await renderPlan(database, row) : { items: [] } });
    } catch (error) {
      if (error instanceof WeeklyPlanDateError) {
        return response.status(422).json({ error: { code: error.code, message: error.message, details: error.details ?? {} } });
      }
      return fail(response, 500, 'Không tải được thực đơn hội viên');
    }
  });

  router.put('/coach/meal-plans/:memberId', (_request, response) =>
    response.status(410).json({
      error: {
        code: 'LEGACY_DIRECT_PUBLISH_DISABLED',
        message: 'Hãy dùng luồng lưu bản nháp tuần và xác nhận gửi trước khi phát hành thực đơn.',
        details: {},
      },
    }));

  return router;
}
