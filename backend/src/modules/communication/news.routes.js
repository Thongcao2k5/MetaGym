import { randomUUID } from 'node:crypto';

import { Router } from 'express';
import { z } from 'zod';

import { prepareMediaAssetCleanup } from '../media/media-cleanup.js';
import { hasBackofficePermission } from '../users/staff-positions.js';
import { createAuthentication } from '../users/users.routes.js';

const uuid = z.uuid();
const timestampSchema = z.iso.datetime({ offset: true }).nullable().optional();

const categoryCreateSchema = z.strictObject({
  name: z.string().trim().min(2, 'Tên danh mục tối thiểu 2 ký tự').max(80, 'Tên danh mục tối đa 80 ký tự'),
  slug: z.string().trim().min(2).max(80).regex(/^[a-z0-9-]+$/, 'Đường dẫn tĩnh chỉ gồm chữ thường, số và dấu gạch ngang').optional(),
  description: z.union([z.null(), z.string().trim().max(400)]).optional().transform((v) => (v === '' ? null : v)),
  sortOrder: z.coerce.number().int().min(0).max(9999).default(0),
  isActive: z.boolean().default(true),
});

const categoryPatchSchema = categoryCreateSchema.partial();

const articleCreateSchema = z.strictObject({
  categoryId: uuid,
  title: z.string().trim().min(3, 'Tiêu đề bài viết tối thiểu 3 ký tự').max(180, 'Tiêu đề tối đa 180 ký tự'),
  slug: z.string().trim().min(2).max(220).regex(/^[a-z0-9-]+$/).optional(),
  summary: z.union([z.null(), z.string().trim().max(600)]).optional().transform((v) => (v === '' ? null : v)),
  content: z.string().trim().max(50000).default(''),
  authorUserId: uuid.nullable().optional(),
  authorName: z.union([z.null(), z.string().trim().max(120)]).optional().transform((v) => (v === '' ? null : v)),
  coverMediaId: uuid.nullable().optional(),
  publishedAt: timestampSchema,
  isFeatured: z.boolean().default(false),
  viewCount: z.coerce.number().int().min(0, 'Lượt xem không được âm').max(100000000).default(0),
  status: z.enum(['DRAFT', 'PUBLISHED', 'HIDDEN']).default('DRAFT'),
});

const articlePatchSchema = articleCreateSchema.partial();

function fail(response, status, code, message, details = {}) {
  return response.status(status).json({ error: { code, details, message } });
}

function escapeLike(value) {
  return value.replaceAll('\\', '\\\\').replaceAll('%', '\\%').replaceAll('_', '\\_');
}

function slugifyVietnamese(input) {
  const normalized = String(input || '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replaceAll('đ', 'd')
    .replaceAll('Đ', 'd')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 72);
  return normalized || `bai-viet-${randomUUID().slice(0, 6)}`;
}

async function verifyActiveActor(client, authUser) {
  const role = authUser?.role;
  if (!['ADMIN', 'STAFF'].includes(role)) return false;
  const r = await client.query(
    `SELECT id FROM users
     WHERE id = $1 AND role = $2 AND status = 'ACTIVE' AND session_version = $3
     FOR SHARE`,
    [authUser.id, role, authUser.session_version],
  );
  return r.rows.length === 1;
}

async function verifyNewsMedia(client, mediaId) {
  if (!mediaId) return true;
  const res = await client.query(
    `SELECT id FROM media_assets
     WHERE id = $1 AND status = 'READY' AND access_scope = 'PUBLIC' AND purpose = 'NEWS'`,
    [mediaId],
  );
  return res.rows.length === 1;
}

async function resolveArticleAuthor(client, { authorUserId, authorName }, actorUserId) {
  if (authorUserId) {
    const userRes = await client.query(
      `SELECT u.id, u.full_name, u.role, sp.position_code
       FROM users u
       LEFT JOIN staff_profiles sp ON sp.user_id = u.id
       WHERE u.id = $1 AND u.role IN ('COACH', 'ADMIN', 'STAFF')`,
      [authorUserId],
    );
    if (!userRes.rows.length) {
      return { error: 'Tác giả được chọn không hợp lệ (chỉ hỗ trợ Coach, Quản trị viên hoặc Nhân sự).' };
    }
    const u = userRes.rows[0];
    return {
      authorUserId: u.id,
      authorNameSnapshot: u.full_name,
      authorRoleSnapshot: u.role === 'STAFF' && u.position_code ? u.position_code : u.role,
    };
  }
  const cleanCustomName = String(authorName || '').trim();
  if (cleanCustomName) {
    return {
      authorUserId: null,
      authorNameSnapshot: cleanCustomName,
      authorRoleSnapshot: 'GUEST',
    };
  }
  const actorRes = await client.query(
    `SELECT u.id, u.full_name, u.role, sp.position_code
     FROM users u
     LEFT JOIN staff_profiles sp ON sp.user_id = u.id
     WHERE u.id = $1`,
    [actorUserId],
  );
  const actor = actorRes.rows[0];
  return {
    authorUserId: actor?.id ?? null,
    authorNameSnapshot: actor?.full_name || 'Ban biên tập MetaGym',
    authorRoleSnapshot: actor?.role === 'STAFF' && actor?.position_code ? actor.position_code : (actor?.role || 'ADMIN'),
  };
}

function serializeCategory(row) {
  return {
    id: row.id,
    name: row.name,
    slug: row.slug,
    description: row.description ?? null,
    sortOrder: Number(row.sort_order ?? 0),
    isActive: Boolean(row.is_active),
    articleCount: row.article_count !== undefined ? Number(row.article_count) : undefined,
    createdAt: row.created_at,
    updatedAt: row.updated_at,
  };
}

function serializeArticle(row, { includeContent = true } = {}) {
  const mediaId = row.cover_media_id || null;
  const authorId = row.author_user_id || null;
  return {
    id: row.id,
    categoryId: row.category_id,
    categoryName: row.category_name ?? null,
    categorySlug: row.category_slug ?? null,
    title: row.title,
    slug: row.slug,
    summary: row.summary ?? null,
    ...(includeContent ? { content: row.content ?? '' } : {}),
    authorUserId: authorId,
    authorName: row.author_name_snapshot || row.author_full_name || 'Ban biên tập MetaGym',
    authorRole: row.author_role_snapshot || row.author_user_role || 'ADMIN',
    authorAvatarUrl: authorId && row.author_avatar_media_id
      ? `/api/v1/users/${encodeURIComponent(authorId)}/avatar?v=${encodeURIComponent(row.author_avatar_media_id)}`
      : null,
    coverMediaId: mediaId,
    coverUrl: mediaId ? `/api/v1/media/public/${encodeURIComponent(mediaId)}?v=${encodeURIComponent(mediaId)}` : null,
    coverThumbnailUrl: mediaId ? `/api/v1/media/public/${encodeURIComponent(mediaId)}?size=120&v=${encodeURIComponent(mediaId)}` : null,
    publishedAt: row.published_at ?? null,
    isFeatured: Boolean(row.is_featured),
    viewCount: Number(row.view_count ?? 0),
    status: row.status,
    createdBy: row.created_by ?? null,
    createdAt: row.created_at,
    updatedAt: row.updated_at,
  };
}

const ARTICLE_SELECT = `
  SELECT a.*,
         c.name AS category_name,
         c.slug AS category_slug,
         u.full_name AS author_full_name,
         u.role AS author_user_role,
         u.avatar_media_id AS author_avatar_media_id
  FROM news_articles a
  JOIN news_categories c ON c.id = a.category_id
  LEFT JOIN users u ON u.id = a.author_user_id
`;

async function fetchArticleById(client, articleId, lock = false) {
  const res = await client.query(
    `${ARTICLE_SELECT}
     WHERE a.id = $1
     ${lock ? 'FOR UPDATE OF a' : ''}`,
    [articleId],
  );
  return res.rows[0] ?? null;
}

export function createNewsRouter({ database, jwtSecret, imageStorage }) {
  const router = Router();
  const authenticate = createAuthentication({ database, jwtSecret });

  // =========================================================================
  // Public Endpoints (Mobile / Web)
  // =========================================================================
  router.get('/news/categories', async (_request, response) => {
    try {
      const res = await database.query(
        `SELECT * FROM news_categories
         WHERE is_active = true
         ORDER BY sort_order ASC, name ASC`,
      );
      return response.json({ data: res.rows.map(serializeCategory) });
    } catch {
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được danh mục bài viết');
    }
  });

  router.get('/news', async (request, response) => {
    const categoryId = String(request.query.categoryId || '').trim();
    const categorySlug = String(request.query.categorySlug || '').trim().toLowerCase();
    const featuredParam = String(request.query.featured || '').trim().toLowerCase();
    const search = String(request.query.search || '').trim();
    const page = Math.max(1, Number(request.query.page || 1));
    const pageSize = Math.min(50, Math.max(1, Number(request.query.pageSize || 12)));

    if (categoryId && !uuid.safeParse(categoryId).success) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Mã danh mục không hợp lệ');
    }

    try {
      const filters = [
        `a.status = 'PUBLISHED'`,
        `c.is_active = true`,
        `(a.published_at IS NULL OR a.published_at <= now())`,
      ];
      const values = [];

      if (categoryId) {
        values.push(categoryId);
        filters.push(`a.category_id = $${values.length}`);
      }
      if (categorySlug) {
        values.push(categorySlug);
        filters.push(`c.slug = $${values.length}`);
      }
      if (featuredParam === 'true' || featuredParam === '1') {
        filters.push(`a.is_featured = true`);
      } else if (featuredParam === 'false' || featuredParam === '0') {
        filters.push(`a.is_featured = false`);
      }
      if (search) {
        values.push(`%${escapeLike(search)}%`);
        const p = `$${values.length}`;
        filters.push(`(a.title ILIKE ${p} ESCAPE '\\' OR COALESCE(a.summary, '') ILIKE ${p} ESCAPE '\\' OR a.author_name_snapshot ILIKE ${p} ESCAPE '\\')`);
      }

      const whereSql = `WHERE ${filters.join(' AND ')}`;
      const countRes = await database.query(
        `SELECT COUNT(*)::int AS total
         FROM news_articles a
         JOIN news_categories c ON c.id = a.category_id
         ${whereSql}`,
        values,
      );
      const totalItems = Number(countRes.rows[0]?.total ?? 0);
      const totalPages = Math.max(1, Math.ceil(totalItems / pageSize));
      const safePage = Math.min(page, totalPages);
      const offset = (safePage - 1) * pageSize;

      const listRes = await database.query(
        `${ARTICLE_SELECT}
         ${whereSql}
         ORDER BY a.is_featured DESC, COALESCE(a.published_at, a.created_at) DESC, a.created_at DESC
         LIMIT $${values.length + 1} OFFSET $${values.length + 2}`,
        [...values, pageSize, offset],
      );

      return response.json({
        data: listRes.rows.map((r) => serializeArticle(r, { includeContent: false })),
        pagination: { page: safePage, pageSize, totalItems, totalPages },
      });
    } catch {
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được danh sách tin tức');
    }
  });

  router.get('/news/:idOrSlug', async (request, response) => {
    const idOrSlug = String(request.params.idOrSlug || '').trim();
    if (!idOrSlug) return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy bài viết');
    const isUuid = uuid.safeParse(idOrSlug).success;
    try {
      const updated = await database.query(
        `UPDATE news_articles a
         SET view_count = a.view_count + 1
         FROM news_categories c
         WHERE c.id = a.category_id
           AND c.is_active = true
           AND a.status = 'PUBLISHED'
           AND (a.published_at IS NULL OR a.published_at <= now())
           AND ${isUuid ? 'a.id = $1' : 'a.slug = $1'}
         RETURNING a.id`,
        [idOrSlug],
      );
      if (!updated.rows.length) {
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy bài viết');
      }
      const fullRow = await fetchArticleById(database, updated.rows[0].id);
      return response.json({ data: serializeArticle(fullRow, { includeContent: true }) });
    } catch {
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được chi tiết bài viết');
    }
  });

  // =========================================================================
  // Admin Management Endpoints
  // =========================================================================
  router.use('/admin/news', authenticate);

  router.get('/admin/news/authors', async (request, response) => {
    if (!hasBackofficePermission(request.authUser, 'news:read')) {
      return fail(response, 403, 'FORBIDDEN', 'Không có quyền xem danh sách tác giả');
    }
    try {
      const res = await database.query(
        `SELECT u.id, u.full_name, u.role, sp.position_code AS staff_position, u.avatar_media_id
         FROM users u
         LEFT JOIN staff_profiles sp ON sp.user_id = u.id
         WHERE u.role IN ('COACH', 'ADMIN', 'STAFF')
           AND u.status = 'ACTIVE'
         ORDER BY CASE u.role WHEN 'COACH' THEN 1 WHEN 'ADMIN' THEN 2 ELSE 3 END, u.full_name ASC`,
      );
      return response.json({
        data: res.rows.map((u) => ({
          id: u.id,
          fullName: u.full_name,
          role: u.role,
          staffPosition: u.staff_position ?? null,
          isCoach: u.role === 'COACH',
          avatarUrl: u.avatar_media_id
            ? `/api/v1/users/${encodeURIComponent(u.id)}/avatar?v=${encodeURIComponent(u.avatar_media_id)}`
            : null,
        })),
      });
    } catch {
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được danh sách tác giả');
    }
  });

  router.get('/admin/news/categories', async (request, response) => {
    if (!hasBackofficePermission(request.authUser, 'news:read')) {
      return fail(response, 403, 'FORBIDDEN', 'Không có quyền xem danh mục bài viết');
    }
    try {
      const res = await database.query(
        `SELECT c.*, COUNT(a.id)::int AS article_count
         FROM news_categories c
         LEFT JOIN news_articles a ON a.category_id = c.id
         GROUP BY c.id
         ORDER BY c.sort_order ASC, c.name ASC`,
      );
      return response.json({ data: res.rows.map(serializeCategory) });
    } catch {
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được danh mục bài viết');
    }
  });

  router.post('/admin/news/categories', async (request, response) => {
    if (!hasBackofficePermission(request.authUser, 'news:manage')) {
      return fail(response, 403, 'FORBIDDEN', 'Không có quyền tạo danh mục bài viết');
    }
    const parsed = categoryCreateSchema.safeParse(request.body);
    if (!parsed.success) {
      return fail(response, 422, 'VALIDATION_ERROR', parsed.error.issues[0]?.message || 'Dữ liệu danh mục không hợp lệ');
    }
    const c = parsed.data;
    const id = randomUUID();
    const slug = c.slug || slugifyVietnamese(c.name);
    const client = await database.connect().catch(() => null);
    if (!client) return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kết nối được cơ sở dữ liệu');

    try {
      await client.query('BEGIN');
      if (!await verifyActiveActor(client, request.authUser)) {
        await client.query('ROLLBACK');
        return fail(response, 401, 'UNAUTHORIZED', 'Phiên đăng nhập đã hết hiệu lực');
      }
      const inserted = await client.query(
        `INSERT INTO news_categories (id, name, slug, description, sort_order, is_active)
         VALUES ($1, $2, $3, $4, $5, $6)
         RETURNING *, 0::int AS article_count`,
        [id, c.name, slug, c.description ?? null, c.sortOrder, c.isActive],
      );
      await client.query(
        `INSERT INTO admin_audit_logs (id, admin_id, action, entity_type, entity_id, summary, metadata)
         VALUES ($1, $2, 'NEWS_CATEGORY_CREATED', 'NEWS_CATEGORY', $3, $4, $5)`,
        [randomUUID(), request.authUser.id, id, `Tạo danh mục bài viết: ${c.name}`, JSON.stringify({ name: c.name, slug })],
      );
      await client.query('COMMIT');
      return response.status(201).json({ data: serializeCategory(inserted.rows[0]) });
    } catch (error) {
      await client.query('ROLLBACK').catch(() => {});
      if (error.code === '23505') {
        return fail(response, 409, 'NEWS_CATEGORY_SLUG_EXISTS', 'Đường dẫn danh mục đã tồn tại');
      }
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tạo được danh mục bài viết');
    } finally {
      client.release();
    }
  });

  router.patch('/admin/news/categories/:categoryId', async (request, response) => {
    if (!hasBackofficePermission(request.authUser, 'news:manage')) {
      return fail(response, 403, 'FORBIDDEN', 'Không có quyền cập nhật danh mục bài viết');
    }
    if (!uuid.safeParse(request.params.categoryId).success) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Mã danh mục không hợp lệ');
    }
    const parsed = categoryPatchSchema.safeParse(request.body);
    if (!parsed.success || !Object.keys(parsed.data).length) {
      return fail(response, 422, 'VALIDATION_ERROR', parsed.error?.issues[0]?.message || 'Dữ liệu danh mục không hợp lệ');
    }

    const client = await database.connect().catch(() => null);
    if (!client) return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kết nối được cơ sở dữ liệu');

    try {
      await client.query('BEGIN');
      if (!await verifyActiveActor(client, request.authUser)) {
        await client.query('ROLLBACK');
        return fail(response, 401, 'UNAUTHORIZED', 'Phiên đăng nhập đã hết hiệu lực');
      }
      const beforeRes = await client.query(`SELECT * FROM news_categories WHERE id = $1 FOR UPDATE`, [request.params.categoryId]);
      const before = beforeRes.rows[0];
      if (!before) {
        await client.query('ROLLBACK');
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy danh mục bài viết');
      }
      const patch = parsed.data;
      const merged = {
        name: patch.name ?? before.name,
        slug: patch.slug ?? before.slug,
        description: patch.description === undefined ? before.description : patch.description,
        sortOrder: patch.sortOrder ?? Number(before.sort_order ?? 0),
        isActive: patch.isActive ?? Boolean(before.is_active),
      };
      await client.query(
        `UPDATE news_categories
         SET name = $1, slug = $2, description = $3, sort_order = $4, is_active = $5, updated_at = now()
         WHERE id = $6`,
        [merged.name, merged.slug, merged.description, merged.sortOrder, merged.isActive, before.id],
      );
      const afterRes = await client.query(
        `SELECT c.*, COUNT(a.id)::int AS article_count
         FROM news_categories c
         LEFT JOIN news_articles a ON a.category_id = c.id
         WHERE c.id = $1
         GROUP BY c.id`,
        [before.id],
      );
      await client.query(
        `INSERT INTO admin_audit_logs (id, admin_id, action, entity_type, entity_id, summary, metadata)
         VALUES ($1, $2, 'NEWS_CATEGORY_UPDATED', 'NEWS_CATEGORY', $3, $4, $5)`,
        [randomUUID(), request.authUser.id, before.id, `Cập nhật danh mục bài viết: ${merged.name}`, JSON.stringify(merged)],
      );
      await client.query('COMMIT');
      return response.json({ data: serializeCategory(afterRes.rows[0]) });
    } catch (error) {
      await client.query('ROLLBACK').catch(() => {});
      if (error.code === '23505') {
        return fail(response, 409, 'NEWS_CATEGORY_SLUG_EXISTS', 'Đường dẫn danh mục đã tồn tại');
      }
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không cập nhật được danh mục bài viết');
    } finally {
      client.release();
    }
  });

  router.delete('/admin/news/categories/:categoryId', async (request, response) => {
    if (!hasBackofficePermission(request.authUser, 'news:manage')) {
      return fail(response, 403, 'FORBIDDEN', 'Không có quyền xóa danh mục bài viết');
    }
    if (!uuid.safeParse(request.params.categoryId).success) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Mã danh mục không hợp lệ');
    }
    const client = await database.connect().catch(() => null);
    if (!client) return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kết nối được cơ sở dữ liệu');

    try {
      await client.query('BEGIN');
      if (!await verifyActiveActor(client, request.authUser)) {
        await client.query('ROLLBACK');
        return fail(response, 401, 'UNAUTHORIZED', 'Phiên đăng nhập đã hết hiệu lực');
      }
      const existingRes = await client.query(`SELECT * FROM news_categories WHERE id = $1 FOR UPDATE`, [request.params.categoryId]);
      const existing = existingRes.rows[0];
      if (!existing) {
        await client.query('ROLLBACK');
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy danh mục bài viết');
      }
      const usageRes = await client.query(`SELECT COUNT(*)::int AS cnt FROM news_articles WHERE category_id = $1`, [existing.id]);
      if (Number(usageRes.rows[0]?.cnt ?? 0) > 0) {
        await client.query('ROLLBACK');
        return fail(response, 409, 'NEWS_CATEGORY_IN_USE', 'Danh mục này đang có bài viết sử dụng, không thể xóa vĩnh viễn.');
      }
      await client.query(`DELETE FROM news_categories WHERE id = $1`, [existing.id]);
      await client.query(
        `INSERT INTO admin_audit_logs (id, admin_id, action, entity_type, entity_id, summary, metadata)
         VALUES ($1, $2, 'NEWS_CATEGORY_DELETED', 'NEWS_CATEGORY', $3, $4, $5)`,
        [randomUUID(), request.authUser.id, existing.id, `Xóa danh mục bài viết: ${existing.name}`, JSON.stringify({ name: existing.name })],
      );
      await client.query('COMMIT');
      return response.json({ data: { deleted: true, id: existing.id } });
    } catch {
      await client.query('ROLLBACK').catch(() => {});
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không xóa được danh mục bài viết');
    } finally {
      client.release();
    }
  });

  router.get('/admin/news', async (request, response) => {
    if (!hasBackofficePermission(request.authUser, 'news:read')) {
      return fail(response, 403, 'FORBIDDEN', 'Không có quyền xem tin tức & bài viết');
    }
    const status = String(request.query.status || 'ALL').toUpperCase();
    const categoryId = String(request.query.categoryId || '').trim();
    const authorId = String(request.query.authorId || '').trim();
    const coachOnly = String(request.query.coachOnly || '').toLowerCase() === 'true';
    const featured = String(request.query.featured || 'ALL').toUpperCase();
    const search = String(request.query.search || '').trim();
    const sort = String(request.query.sort || 'newest').toLowerCase();
    const page = Math.max(1, Number(request.query.page || 1));
    const pageSize = Math.min(50, Math.max(1, Number(request.query.pageSize || 20)));

    if (categoryId && !uuid.safeParse(categoryId).success) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Mã danh mục không hợp lệ');
    }
    if (authorId && !uuid.safeParse(authorId).success) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Mã tác giả không hợp lệ');
    }

    try {
      const filters = [];
      const values = [];

      if (['DRAFT', 'PUBLISHED', 'HIDDEN'].includes(status)) {
        values.push(status);
        filters.push(`a.status = $${values.length}`);
      }
      if (categoryId) {
        values.push(categoryId);
        filters.push(`a.category_id = $${values.length}`);
      }
      if (authorId) {
        values.push(authorId);
        filters.push(`a.author_user_id = $${values.length}`);
      }
      if (coachOnly) {
        filters.push(`a.author_role_snapshot = 'COACH'`);
      }
      if (featured === 'TRUE' || featured === '1') {
        filters.push(`a.is_featured = true`);
      } else if (featured === 'FALSE' || featured === '0') {
        filters.push(`a.is_featured = false`);
      }
      if (search) {
        values.push(`%${escapeLike(search)}%`);
        const p = `$${values.length}`;
        filters.push(`(a.title ILIKE ${p} ESCAPE '\\' OR COALESCE(a.summary, '') ILIKE ${p} ESCAPE '\\' OR a.author_name_snapshot ILIKE ${p} ESCAPE '\\')`);
      }

      const whereSql = filters.length ? `WHERE ${filters.join(' AND ')}` : '';
      const orderSql = sort === 'views'
        ? 'ORDER BY a.view_count DESC, COALESCE(a.published_at, a.created_at) DESC'
        : sort === 'featured'
          ? 'ORDER BY a.is_featured DESC, COALESCE(a.published_at, a.created_at) DESC'
          : 'ORDER BY COALESCE(a.published_at, a.created_at) DESC, a.created_at DESC';

      const [summaryRes, countRes] = await Promise.all([
        database.query(
          `SELECT COUNT(*)::int AS total_articles,
                  COUNT(*) FILTER (WHERE status = 'PUBLISHED')::int AS published_count,
                  COUNT(*) FILTER (WHERE is_featured = true)::int AS featured_count,
                  COALESCE(SUM(view_count), 0)::bigint AS total_views
           FROM news_articles`,
        ),
        database.query(`SELECT COUNT(*)::int AS total FROM news_articles a ${whereSql}`, values),
      ]);

      const totalItems = Number(countRes.rows[0]?.total ?? 0);
      const totalPages = Math.max(1, Math.ceil(totalItems / pageSize));
      const safePage = Math.min(page, totalPages);
      const offset = (safePage - 1) * pageSize;

      const listRes = await database.query(
        `${ARTICLE_SELECT}
         ${whereSql}
         ${orderSql}
         LIMIT $${values.length + 1} OFFSET $${values.length + 2}`,
        [...values, pageSize, offset],
      );

      const sumRow = summaryRes.rows[0] || {};
      return response.json({
        data: listRes.rows.map((r) => serializeArticle(r, { includeContent: true })),
        summary: {
          totalArticles: Number(sumRow.total_articles ?? 0),
          publishedCount: Number(sumRow.published_count ?? 0),
          featuredCount: Number(sumRow.featured_count ?? 0),
          totalViews: Number(sumRow.total_views ?? 0),
        },
        pagination: { page: safePage, pageSize, totalItems, totalPages },
      });
    } catch {
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tải được danh sách tin tức');
    }
  });

  router.post('/admin/news', async (request, response) => {
    if (!hasBackofficePermission(request.authUser, 'news:manage')) {
      return fail(response, 403, 'FORBIDDEN', 'Không có quyền tạo bài viết');
    }
    const parsed = articleCreateSchema.safeParse(request.body);
    if (!parsed.success) {
      return fail(response, 422, 'VALIDATION_ERROR', parsed.error.issues[0]?.message || 'Dữ liệu bài viết không hợp lệ');
    }
    const a = parsed.data;
    const id = randomUUID();
    const baseSlug = a.slug || slugifyVietnamese(a.title);
    const slug = `${baseSlug}-${id.slice(0, 6)}`;
    const publishedAt = a.publishedAt ?? (a.status === 'PUBLISHED' ? new Date().toISOString() : null);

    const client = await database.connect().catch(() => null);
    if (!client) return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kết nối được cơ sở dữ liệu');

    try {
      await client.query('BEGIN');
      if (!await verifyActiveActor(client, request.authUser)) {
        await client.query('ROLLBACK');
        return fail(response, 401, 'UNAUTHORIZED', 'Phiên đăng nhập đã hết hiệu lực');
      }
      const catExists = await client.query(`SELECT id FROM news_categories WHERE id = $1`, [a.categoryId]);
      if (!catExists.rows.length) {
        await client.query('ROLLBACK');
        return fail(response, 422, 'VALIDATION_ERROR', 'Danh mục bài viết không tồn tại');
      }
      if (!await verifyNewsMedia(client, a.coverMediaId)) {
        await client.query('ROLLBACK');
        return fail(response, 422, 'VALIDATION_ERROR', 'Hình ảnh đại diện bài viết không hợp lệ');
      }
      const author = await resolveArticleAuthor(client, a, request.authUser.id);
      if (author.error) {
        await client.query('ROLLBACK');
        return fail(response, 422, 'VALIDATION_ERROR', author.error);
      }

      await client.query(
        `INSERT INTO news_articles (
           id, category_id, title, slug, summary, content,
           author_user_id, author_name_snapshot, author_role_snapshot,
           cover_media_id, published_at, is_featured, view_count, status, created_by
         ) VALUES (
           $1, $2, $3, $4, $5, $6,
           $7, $8, $9,
           $10, $11, $12, $13, $14, $15
         )`,
        [
          id, a.categoryId, a.title, slug, a.summary ?? null, a.content ?? '',
          author.authorUserId, author.authorNameSnapshot, author.authorRoleSnapshot,
          a.coverMediaId ?? null, publishedAt, a.isFeatured, a.viewCount, a.status, request.authUser.id,
        ],
      );

      await client.query(
        `INSERT INTO admin_audit_logs (id, admin_id, action, entity_type, entity_id, summary, metadata)
         VALUES ($1, $2, 'NEWS_ARTICLE_CREATED', 'NEWS_ARTICLE', $3, $4, $5)`,
        [
          randomUUID(),
          request.authUser.id,
          id,
          `Tạo bài viết: ${a.title}`,
          JSON.stringify({ categoryId: a.categoryId, authorName: author.authorNameSnapshot, isFeatured: a.isFeatured, status: a.status }),
        ],
      );

      const created = await fetchArticleById(client, id);
      await client.query('COMMIT');
      return response.status(201).json({ data: serializeArticle(created) });
    } catch (error) {
      await client.query('ROLLBACK').catch(() => {});
      if (error.code === '23505') {
        return fail(response, 409, 'NEWS_SLUG_EXISTS', 'Đường dẫn bài viết đã tồn tại');
      }
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không tạo được bài viết');
    } finally {
      client.release();
    }
  });

  router.patch('/admin/news/:articleId', async (request, response) => {
    if (!hasBackofficePermission(request.authUser, 'news:manage')) {
      return fail(response, 403, 'FORBIDDEN', 'Không có quyền cập nhật bài viết');
    }
    if (!uuid.safeParse(request.params.articleId).success) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Mã bài viết không hợp lệ');
    }
    const parsed = articlePatchSchema.safeParse(request.body);
    if (!parsed.success || !Object.keys(parsed.data).length) {
      return fail(response, 422, 'VALIDATION_ERROR', parsed.error?.issues[0]?.message || 'Dữ liệu cập nhật bài viết không hợp lệ');
    }

    const client = await database.connect().catch(() => null);
    if (!client) return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kết nối được cơ sở dữ liệu');

    try {
      await client.query('BEGIN');
      if (!await verifyActiveActor(client, request.authUser)) {
        await client.query('ROLLBACK');
        return fail(response, 401, 'UNAUTHORIZED', 'Phiên đăng nhập đã hết hiệu lực');
      }
      const before = await fetchArticleById(client, request.params.articleId, true);
      if (!before) {
        await client.query('ROLLBACK');
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy bài viết');
      }

      const patch = parsed.data;
      const nextStatus = patch.status ?? before.status;
      const nextCategoryId = patch.categoryId ?? before.category_id;
      const nextCoverMediaId = patch.coverMediaId === undefined ? before.cover_media_id : patch.coverMediaId;

      if (patch.categoryId) {
        const catExists = await client.query(`SELECT id FROM news_categories WHERE id = $1`, [nextCategoryId]);
        if (!catExists.rows.length) {
          await client.query('ROLLBACK');
          return fail(response, 422, 'VALIDATION_ERROR', 'Danh mục bài viết không tồn tại');
        }
      }
      if (!await verifyNewsMedia(client, nextCoverMediaId)) {
        await client.query('ROLLBACK');
        return fail(response, 422, 'VALIDATION_ERROR', 'Hình ảnh đại diện bài viết không hợp lệ');
      }

      let author = {
        authorUserId: before.author_user_id,
        authorNameSnapshot: before.author_name_snapshot,
        authorRoleSnapshot: before.author_role_snapshot,
      };
      if (patch.authorUserId !== undefined || patch.authorName !== undefined) {
        author = await resolveArticleAuthor(
          client,
          {
            authorUserId: patch.authorUserId === undefined ? before.author_user_id : patch.authorUserId,
            authorName: patch.authorName === undefined ? before.author_name_snapshot : patch.authorName,
          },
          request.authUser.id,
        );
        if (author.error) {
          await client.query('ROLLBACK');
          return fail(response, 422, 'VALIDATION_ERROR', author.error);
        }
      }

      let nextPublishedAt = patch.publishedAt === undefined ? before.published_at : patch.publishedAt;
      if (patch.status === 'PUBLISHED' && !nextPublishedAt) {
        nextPublishedAt = new Date().toISOString();
      }

      const isImageChanging = patch.coverMediaId !== undefined && patch.coverMediaId !== before.cover_media_id;
      const oldCleanup = isImageChanging && before.cover_media_id
        ? await prepareMediaAssetCleanup(client, before.cover_media_id, { purpose: 'NEWS' })
        : null;

      await client.query(
        `UPDATE news_articles SET
           category_id = $1,
           title = $2,
           slug = $3,
           summary = $4,
           content = $5,
           author_user_id = $6,
           author_name_snapshot = $7,
           author_role_snapshot = $8,
           cover_media_id = $9,
           published_at = $10,
           is_featured = $11,
           view_count = $12,
           status = $13,
           updated_at = now()
         WHERE id = $14`,
        [
          nextCategoryId,
          patch.title ?? before.title,
          patch.slug ?? before.slug,
          patch.summary === undefined ? before.summary : patch.summary,
          patch.content === undefined ? before.content : patch.content,
          author.authorUserId,
          author.authorNameSnapshot,
          author.authorRoleSnapshot,
          nextCoverMediaId,
          nextPublishedAt,
          patch.isFeatured ?? Boolean(before.is_featured),
          patch.viewCount ?? Number(before.view_count ?? 0),
          nextStatus,
          before.id,
        ],
      );

      if (oldCleanup) {
        await oldCleanup.deleteDbRow();
      }

      const after = await fetchArticleById(client, before.id);
      await client.query(
        `INSERT INTO admin_audit_logs (id, admin_id, action, entity_type, entity_id, summary, metadata)
         VALUES ($1, $2, 'NEWS_ARTICLE_UPDATED', 'NEWS_ARTICLE', $3, $4, $5)`,
        [
          randomUUID(),
          request.authUser.id,
          before.id,
          `Cập nhật bài viết: ${after.title}`,
          JSON.stringify({ status: after.status, isFeatured: after.is_featured }),
        ],
      );

      await client.query('COMMIT');
      if (oldCleanup) {
        await oldCleanup.removeStorageObjects(imageStorage);
      }
      return response.json({ data: serializeArticle(after) });
    } catch (error) {
      await client.query('ROLLBACK').catch(() => {});
      if (error.code === '23505') {
        return fail(response, 409, 'NEWS_SLUG_EXISTS', 'Đường dẫn bài viết đã tồn tại');
      }
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không cập nhật được bài viết');
    } finally {
      client.release();
    }
  });

  router.delete('/admin/news/:articleId', async (request, response) => {
    if (!hasBackofficePermission(request.authUser, 'news:manage')) {
      return fail(response, 403, 'FORBIDDEN', 'Không có quyền xóa bài viết');
    }
    if (!uuid.safeParse(request.params.articleId).success) {
      return fail(response, 422, 'VALIDATION_ERROR', 'Mã bài viết không hợp lệ');
    }

    const client = await database.connect().catch(() => null);
    if (!client) return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không kết nối được cơ sở dữ liệu');

    try {
      await client.query('BEGIN');
      if (!await verifyActiveActor(client, request.authUser)) {
        await client.query('ROLLBACK');
        return fail(response, 401, 'UNAUTHORIZED', 'Phiên đăng nhập đã hết hiệu lực');
      }
      const existing = await fetchArticleById(client, request.params.articleId, true);
      if (!existing) {
        await client.query('ROLLBACK');
        return fail(response, 404, 'NOT_FOUND', 'Không tìm thấy bài viết');
      }

      const cleanup = existing.cover_media_id
        ? await prepareMediaAssetCleanup(client, existing.cover_media_id, { purpose: 'NEWS' })
        : null;

      await client.query(`DELETE FROM news_articles WHERE id = $1`, [existing.id]);
      if (cleanup) {
        await cleanup.deleteDbRow();
      }

      await client.query(
        `INSERT INTO admin_audit_logs (id, admin_id, action, entity_type, entity_id, summary, metadata)
         VALUES ($1, $2, 'NEWS_ARTICLE_DELETED', 'NEWS_ARTICLE', $3, $4, $5)`,
        [randomUUID(), request.authUser.id, existing.id, `Xóa bài viết: ${existing.title}`, JSON.stringify({ title: existing.title })],
      );

      await client.query('COMMIT');
      if (cleanup) {
        await cleanup.removeStorageObjects(imageStorage);
      }
      return response.json({ data: { deleted: true, id: existing.id } });
    } catch {
      await client.query('ROLLBACK').catch(() => {});
      return fail(response, 500, 'INTERNAL_SERVER_ERROR', 'Không xóa được bài viết');
    } finally {
      client.release();
    }
  });

  return router;
}
