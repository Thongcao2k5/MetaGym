import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import test from 'node:test';

import jwt from 'jsonwebtoken';
import sharp from 'sharp';

import { createApp } from '../src/app.js';
import { buildNewsStorageKeys, resolveThumbKeys } from '../src/storage/storage-key.js';

const SECRET = 'news-articles-test-secret-32-chars!!';

function tokenFor(id, role, extra = {}) {
  return jwt.sign({ role, sessionVersion: 0, ...extra }, SECRET, {
    algorithm: 'HS256',
    audience: 'meta-gym-clients',
    issuer: 'meta-gym-api',
    subject: id,
    expiresIn: 3600,
  });
}

test('Migration 0046 defines news_categories, news_articles, and NEWS media purpose', () => {
  const upSql = readFileSync(new URL('../../database/migrations/0046_news_articles.up.sql', import.meta.url), 'utf8');
  const downSql = readFileSync(new URL('../../database/migrations/0046_news_articles.down.sql', import.meta.url), 'utf8');

  assert.equal(upSql.includes("'NEWS'"), true);
  assert.equal(upSql.includes('CREATE TABLE IF NOT EXISTS news_categories'), true);
  assert.equal(upSql.includes('CREATE TABLE IF NOT EXISTS news_articles'), true);
  assert.equal(upSql.includes('author_user_id'), true);
  assert.equal(upSql.includes('published_at'), true);
  assert.equal(upSql.includes('is_featured'), true);
  assert.equal(upSql.includes('view_count'), true);
  assert.equal(upSql.includes('cover_media_id'), true);
  assert.equal(downSql.includes('DROP TABLE IF EXISTS news_articles'), true);
  assert.equal(downSql.includes('DROP TABLE IF EXISTS news_categories'), true);
});

test('News routes support categories, Coach authors, optional WebP cover images, view count increment, and DB+Storage delete cleanup', async () => {
  const adminId = randomUUID();
  const techId = randomUUID();
  const coachId = randomUUID();
  const catId = '71000000-0000-4000-8000-000000000002';

  const stored = new Map();
  const removedKeys = [];
  const mediaRows = new Map();
  const categoryRows = new Map([
    [catId, {
      id: catId,
      name: 'Kiến thức tập luyện',
      slug: 'kien-thuc-tap-luyen',
      description: 'Kỹ thuật & lịch tập',
      sort_order: 2,
      is_active: true,
      created_at: new Date().toISOString(),
      updated_at: new Date().toISOString(),
    }],
  ]);
  const articleRows = new Map();

  assert.deepEqual(buildNewsStorageKeys('art1'), {
    storageKey: 'marketing/news/art1.webp',
    thumbKey: 'marketing/news/thumbs/art1.webp',
  });
  assert.deepEqual(resolveThumbKeys('marketing/news/art1.webp'), ['marketing/news/thumbs/art1.webp']);

  const userById = new Map([
    [adminId, { id: adminId, email: 'admin@metagym.vn', full_name: 'Quản trị viên', role: 'ADMIN', position_code: 'ADMIN', status: 'ACTIVE', session_version: 0, avatar_media_id: null }],
    [techId, { id: techId, email: 'tech@metagym.vn', full_name: 'Kỹ thuật viên Nội dung', role: 'STAFF', position_code: 'TECHNICIAN', status: 'ACTIVE', session_version: 0, avatar_media_id: null }],
    [coachId, { id: coachId, email: 'coach@metagym.vn', full_name: 'HLV Trần Minh', role: 'COACH', position_code: null, status: 'ACTIVE', session_version: 0, avatar_media_id: null }],
  ]);

  const runQuery = async (sql, params = []) => {
    const text = String(sql).replace(/\s+/g, ' ').trim();
    if (['BEGIN', 'COMMIT', 'ROLLBACK'].includes(text) || text.startsWith('SAVEPOINT') || text.startsWith('RELEASE SAVEPOINT') || text.startsWith('ROLLBACK TO SAVEPOINT')) {
      return { rows: [], rowCount: 0 };
    }
    if (text.includes('FROM staff_profiles sp') && text.includes('WHERE sp.user_id = $1')) {
      const u = userById.get(params[0]);
      return { rows: u?.role === 'STAFF' ? [{ position_code: u.position_code, department: 'Nội dung', shift_note: null, role_permissions: null }] : [] };
    }
    if (text.includes('FROM users u') && text.includes('WHERE u.id = $1')) {
      const u = userById.get(params[0]);
      return { rows: u ? [u] : [] };
    }
    if (text.startsWith('SELECT id FROM users WHERE id = $1 AND role = $2')) {
      const u = userById.get(params[0]);
      return { rows: u && u.role === params[1] ? [{ id: u.id }] : [] };
    }
    if (text.includes('WHERE u.role IN') && text.includes("u.status = 'ACTIVE'")) {
      return { rows: [...userById.values()].map((u) => ({ ...u, staff_position: u.position_code })) };
    }
    if (text.startsWith('INSERT INTO media_assets')) {
      const [id, ownerId, purpose, accessScope, storageKey] = params;
      mediaRows.set(id, { id, owner_id: ownerId, purpose, access_scope: accessScope, storage_key: storageKey, status: 'UPLOADING' });
      return { rows: [], rowCount: 1 };
    }
    if (text.includes("UPDATE media_assets SET status = 'READY'")) {
      const [mimeType, sizeBytes, width, height, id] = params;
      const m = mediaRows.get(id);
      if (m) Object.assign(m, { status: 'READY', mime_type: mimeType, size_bytes: sizeBytes, width, height });
      return { rows: [], rowCount: 1 };
    }
    if (text.startsWith('SELECT id FROM media_assets WHERE id = $1')) {
      const m = mediaRows.get(params[0]);
      return { rows: m && m.purpose === 'NEWS' && m.status === 'READY' ? [{ id: m.id }] : [] };
    }
    if (text.startsWith('SELECT id, storage_key, purpose FROM media_assets WHERE id = $1')) {
      const m = mediaRows.get(params[0]);
      return { rows: m && m.purpose === params[1] ? [m] : [] };
    }
    if (text.startsWith('DELETE FROM images WHERE storage_key = $1')) return { rows: [], rowCount: 1 };
    if (text.startsWith('DELETE FROM media_assets WHERE id = $1')) {
      mediaRows.delete(params[0]);
      return { rows: [], rowCount: 1 };
    }
    if (text.startsWith('SELECT id FROM news_categories WHERE id = $1')) {
      return { rows: categoryRows.has(params[0]) ? [{ id: params[0] }] : [] };
    }
    if (text.includes('FROM news_categories') && text.includes('WHERE is_active = true')) {
      return { rows: [...categoryRows.values()].filter((c) => c.is_active) };
    }
    if (text.includes('FROM news_categories c') && text.includes('GROUP BY c.id')) {
      return {
        rows: [...categoryRows.values()].map((c) => ({
          ...c,
          article_count: [...articleRows.values()].filter((a) => a.category_id === c.id).length,
        })),
      };
    }
    if (text.startsWith('INSERT INTO news_categories')) {
      const [id, name, slug, description, sortOrder, isActive] = params;
      const row = { id, name, slug, description, sort_order: sortOrder, is_active: isActive, article_count: 0, created_at: new Date().toISOString(), updated_at: new Date().toISOString() };
      categoryRows.set(id, row);
      return { rows: [row] };
    }
    if (text.startsWith('INSERT INTO news_articles')) {
      const [
        id, categoryId, title, slug, summary, content,
        authorUserId, authorNameSnapshot, authorRoleSnapshot,
        coverMediaId, publishedAt, isFeatured, viewCount, status, createdBy,
      ] = params;
      articleRows.set(id, {
        id,
        category_id: categoryId,
        title,
        slug,
        summary,
        content,
        author_user_id: authorUserId,
        author_name_snapshot: authorNameSnapshot,
        author_role_snapshot: authorRoleSnapshot,
        cover_media_id: coverMediaId,
        published_at: publishedAt,
        is_featured: isFeatured,
        view_count: viewCount,
        status,
        created_by: createdBy,
        created_at: new Date().toISOString(),
        updated_at: new Date().toISOString(),
      });
      return { rows: [], rowCount: 1 };
    }
    if (text.startsWith('UPDATE news_articles a SET view_count = a.view_count + 1')) {
      const target = [...articleRows.values()].find((a) => a.id === params[0] || a.slug === params[0]);
      if (!target || target.status !== 'PUBLISHED') return { rows: [] };
      target.view_count = Number(target.view_count || 0) + 1;
      return { rows: [{ id: target.id }] };
    }
    if (text.startsWith('UPDATE news_articles SET')) {
      const [categoryId, title, slug, summary, content, authorUserId, authorNameSnapshot, authorRoleSnapshot, coverMediaId, publishedAt, isFeatured, viewCount, status, id] = params;
      const a = articleRows.get(id);
      if (a) {
        Object.assign(a, {
          category_id: categoryId, title, slug, summary, content,
          author_user_id: authorUserId, author_name_snapshot: authorNameSnapshot, author_role_snapshot: authorRoleSnapshot,
          cover_media_id: coverMediaId, published_at: publishedAt, is_featured: isFeatured, view_count: viewCount, status,
        });
      }
      return { rows: [], rowCount: 1 };
    }
    if (text.startsWith('DELETE FROM news_articles WHERE id = $1')) {
      articleRows.delete(params[0]);
      return { rows: [], rowCount: 1 };
    }
    if (text.includes('FROM news_articles a JOIN news_categories c') && text.includes('WHERE a.id = $1')) {
      const a = articleRows.get(params[0]);
      if (!a) return { rows: [] };
      const c = categoryRows.get(a.category_id);
      const u = a.author_user_id ? userById.get(a.author_user_id) : null;
      return {
        rows: [{
          ...a,
          category_name: c?.name ?? null,
          category_slug: c?.slug ?? null,
          author_full_name: u?.full_name ?? null,
          author_user_role: u?.role ?? null,
          author_avatar_media_id: u?.avatar_media_id ?? null,
        }],
      };
    }
    if (text.includes('COUNT(*)::int AS total_articles')) {
      const all = [...articleRows.values()];
      return {
        rows: [{
          total_articles: all.length,
          published_count: all.filter((a) => a.status === 'PUBLISHED').length,
          featured_count: all.filter((a) => a.is_featured).length,
          total_views: all.reduce((s, a) => s + Number(a.view_count || 0), 0),
        }],
      };
    }
    if (text.includes('SELECT COUNT(*)::int AS total FROM news_articles')) {
      return { rows: [{ total: articleRows.size }] };
    }
    if (text.includes('FROM news_articles a JOIN news_categories c') && text.includes('LIMIT')) {
      const rows = [...articleRows.values()].map((a) => {
        const c = categoryRows.get(a.category_id);
        const u = a.author_user_id ? userById.get(a.author_user_id) : null;
        return {
          ...a,
          category_name: c?.name ?? null,
          category_slug: c?.slug ?? null,
          author_full_name: u?.full_name ?? null,
          author_user_role: u?.role ?? null,
          author_avatar_media_id: u?.avatar_media_id ?? null,
        };
      });
      return { rows };
    }
    if (text.startsWith('INSERT INTO admin_audit_logs')) return { rows: [], rowCount: 1 };
    return { rows: [], rowCount: 0 };
  };

  const database = {
    query: runQuery,
    connect: async () => ({ query: runQuery, release() {} }),
  };

  const imageStorage = {
    put: async (key, buf) => { stored.set(key, buf); },
    get: async (key) => stored.get(key) ?? null,
    remove: async (key) => { removedKeys.push(key); stored.delete(key); },
  };

  const app = createApp({ database, jwtSecret: SECRET, imageStorage });
  const server = app.listen(0);
  const { port } = server.address();
  const base = `http://127.0.0.1:${port}`;
  const techToken = tokenFor(techId, 'STAFF');
  const adminToken = tokenFor(adminId, 'ADMIN');

  try {
    // 1. Scoped STAFF (TECHNICIAN) uploads NEWS WebP + thumb cover
    const samplePng = await sharp({
      create: { width: 800, height: 450, channels: 4, background: { r: 255, g: 94, b: 54, alpha: 1 } },
    }).png().toBuffer();

    const uploadRes = await fetch(`${base}/api/v1/media/images`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${techToken}`,
        'Content-Type': 'image/png',
        'x-image-purpose': 'NEWS',
        'x-file-name': 'squat-guide.png',
      },
      body: samplePng,
    });
    assert.equal(uploadRes.status, 201);
    const uploaded = (await uploadRes.json()).data;
    assert.equal(uploaded.purpose, 'NEWS');
    assert.equal(stored.has(`marketing/news/${uploaded.id}.webp`), true);
    assert.equal(stored.has(`marketing/news/thumbs/${uploaded.id}.webp`), true);

    // 2. Create article WITH Coach author and cover image
    const createWithImgRes = await fetch(`${base}/api/v1/admin/news`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${techToken}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        categoryId: catId,
        title: 'Kỹ thuật Squat chuẩn cùng HLV Trần Minh',
        summary: 'Hướng dẫn giữ lưng thẳng và hít thở đúng nhịp.',
        content: 'Nội dung chi tiết bài hướng dẫn Squat.',
        authorUserId: coachId,
        coverMediaId: uploaded.id,
        isFeatured: true,
        status: 'PUBLISHED',
      }),
    });
    assert.equal(createWithImgRes.status, 201);
    const art1 = (await createWithImgRes.json()).data;
    assert.equal(art1.authorUserId, coachId);
    assert.equal(art1.authorName, 'HLV Trần Minh');
    assert.equal(art1.authorRole, 'COACH');
    assert.equal(art1.isFeatured, true);
    assert.equal(art1.viewCount, 0);
    assert.equal(art1.coverMediaId, uploaded.id);

    // 3. Create article WITHOUT cover image (coverMediaId: null)
    const createNoImgRes = await fetch(`${base}/api/v1/admin/news`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${adminToken}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        categoryId: catId,
        title: 'Thông báo lịch nghỉ lễ Quốc Khánh',
        authorName: 'Ban quản lý MetaGym',
        coverMediaId: null,
        isFeatured: false,
        status: 'PUBLISHED',
      }),
    });
    assert.equal(createNoImgRes.status, 201);
    const art2 = (await createNoImgRes.json()).data;
    assert.equal(art2.coverMediaId, null);
    assert.equal(art2.coverUrl, null);
    assert.equal(art2.authorName, 'Ban quản lý MetaGym');

    // 4. Reading public article increments view_count atomically
    const readRes = await fetch(`${base}/api/v1/news/${art1.id}`);
    assert.equal(readRes.status, 200);
    const readArt = (await readRes.json()).data;
    assert.equal(readArt.viewCount, 1);

    // 5. Deleting article with cover removes both main and thumb files from DB & Storage
    const delRes = await fetch(`${base}/api/v1/admin/news/${art1.id}`, {
      method: 'DELETE',
      headers: { Authorization: `Bearer ${adminToken}` },
    });
    assert.equal(delRes.status, 200);
    assert.equal(mediaRows.has(uploaded.id), false, 'media_assets row must be removed');
    assert.equal(removedKeys.includes(`marketing/news/${uploaded.id}.webp`), true);
    assert.equal(removedKeys.includes(`marketing/news/thumbs/${uploaded.id}.webp`), true);
  } finally {
    server.close();
  }
});
