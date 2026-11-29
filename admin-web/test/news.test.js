import assert from 'node:assert/strict';
import test from 'node:test';

import { createDomEnvironment, flush, jsonResponse } from './helpers/dom-harness.js';
import { renderShell } from '../src/components/layout.js';
import { renderNewsPage } from '../src/pages/news.js';
import { setCurrentUser, setToken } from '../src/services/api.js';
import { parseHash } from '../src/state/router.js';

test('News & Articles module renders list with/without cover, Coach author, view count, and category tab', async () => {
  const env = createDomEnvironment({ hash: '#/admin/news', token: 'tok-news' });
  setToken('tok-news');
  setCurrentUser({
    id: 'tech-1',
    role: 'STAFF',
    staffPosition: 'TECHNICIAN',
    fullName: 'Kỹ thuật viên Nội dung',
    email: 'tech@metagym.vn',
  });

  assert.equal(parseHash('#/admin/news').section, 'news');
  assert.equal(parseHash('#/admin/articles').section, 'news');
  assert.equal(parseHash('#/admin/tintuc').section, 'news');

  const categories = [
    { id: 'cat-1', name: 'Kiến thức tập luyện', slug: 'kien-thuc-tap-luyen', description: 'Kỹ thuật tập', sortOrder: 1, isActive: true, articleCount: 2 },
  ];
  const authors = [
    { id: 'coach-1', fullName: 'HLV Minh Tuấn', role: 'COACH', isCoach: true },
    { id: 'tech-1', fullName: 'Kỹ thuật viên Nội dung', role: 'STAFF', staffPosition: 'TECHNICIAN', isCoach: false },
  ];
  let articles = [
    {
      id: 'art-1',
      categoryId: 'cat-1',
      categoryName: 'Kiến thức tập luyện',
      title: 'Kỹ thuật Deadlift an toàn cho người mới',
      summary: 'Giữ cột sống trung lập trước khi nâng tạ.',
      content: 'Bước 1: Đặt chân rộng bằng vai.',
      authorUserId: 'coach-1',
      authorName: 'HLV Minh Tuấn',
      authorRole: 'COACH',
      coverMediaId: 'med-1',
      coverUrl: '/api/v1/media/public/med-1?v=med-1',
      coverThumbnailUrl: '/api/v1/media/public/med-1?size=120&v=med-1',
      publishedAt: '2026-11-28T02:00:00.000Z',
      isFeatured: true,
      viewCount: 342,
      status: 'PUBLISHED',
    },
    {
      id: 'art-2',
      categoryId: 'cat-1',
      categoryName: 'Kiến thức tập luyện',
      title: 'Thông báo bảo trì máy chạy khu Cardio',
      summary: null,
      content: 'Bảo trì định kỳ sáng Chủ nhật.',
      authorUserId: 'tech-1',
      authorName: 'Kỹ thuật viên Nội dung',
      authorRole: 'TECHNICIAN',
      coverMediaId: null,
      coverUrl: null,
      coverThumbnailUrl: null,
      publishedAt: '2026-11-27T01:00:00.000Z',
      isFeatured: false,
      viewCount: 58,
      status: 'DRAFT',
    },
  ];
  const createdArticles = [];
  const patchedPayloads = [];
  const createdCategories = [];

  globalThis.fetch = async (url, opts = {}) => {
    const u = new URL(url, 'http://localhost');
    const method = opts.method || 'GET';
    const body = opts.body ? JSON.parse(opts.body) : undefined;

    if (u.pathname === '/api/v1/admin/news' && method === 'GET') {
      return jsonResponse({
        data: articles,
        summary: {
          totalArticles: articles.length,
          publishedCount: articles.filter((a) => a.status === 'PUBLISHED').length,
          featuredCount: articles.filter((a) => a.isFeatured).length,
          totalViews: articles.reduce((s, a) => s + a.viewCount, 0),
        },
        pagination: { page: 1, pageSize: 20, totalItems: articles.length, totalPages: 1 },
      });
    }
    if (u.pathname === '/api/v1/admin/news/categories' && method === 'GET') {
      return jsonResponse({ data: categories });
    }
    if (u.pathname === '/api/v1/admin/news/authors' && method === 'GET') {
      return jsonResponse({ data: authors });
    }
    if (u.pathname === '/api/v1/admin/news' && method === 'POST') {
      createdArticles.push(body);
      const created = {
        id: `art-${articles.length + 1}`,
        categoryName: 'Kiến thức tập luyện',
        authorName: 'HLV Minh Tuấn',
        authorRole: 'COACH',
        coverUrl: null,
        coverThumbnailUrl: null,
        ...body,
      };
      articles = [created, ...articles];
      return jsonResponse({ data: created }, 201);
    }
    if (u.pathname === '/api/v1/admin/news/art-2' && method === 'PATCH') {
      patchedPayloads.push(body);
      articles = articles.map((a) => (a.id === 'art-2' ? { ...a, ...body } : a));
      return jsonResponse({ data: articles.find((a) => a.id === 'art-2') });
    }
    if (u.pathname === '/api/v1/admin/news/categories' && method === 'POST') {
      createdCategories.push(body);
      categories.push({ id: 'cat-2', slug: 'dinh-duong', articleCount: 0, ...body });
      return jsonResponse({ data: categories[categories.length - 1] }, 201);
    }
    throw new Error(`Unexpected ${method} ${u.pathname}`);
  };

  await renderNewsPage({
    root: env.root,
    params: new URLSearchParams(),
    shell: (opts) => renderShell({
      root: env.root,
      user: { id: 'tech-1', role: 'STAFF', staffPosition: 'TECHNICIAN', fullName: 'Kỹ thuật viên Nội dung', email: 'tech@metagym.vn' },
      ...opts,
    }),
  });

  // Sidebar entry visible for TECHNICIAN
  assert.ok(env.root.querySelector('a.meta-nav-item[href="#/admin/news"]'));
  assert.ok(env.root.querySelector('.media-subnav .media-subnav-btn[data-news-tab="articles"][aria-selected="true"]'));
  assert.ok(env.root.querySelector('.news-kpi-grid'));
  assert.equal(env.root.innerHTML.includes('Kỹ thuật Deadlift an toàn cho người mới'), true);
  assert.equal(env.root.innerHTML.includes('HLV Minh Tuấn'), true);
  assert.equal(env.root.innerHTML.includes('Huấn luyện viên'), true);
  assert.equal(env.root.innerHTML.includes('342'), true);

  // Uniform 44x44 action buttons enabled for TECHNICIAN
  const actionBtns = env.root.querySelectorAll('.catalog-cell-actions button.btn-icon');
  assert.equal(actionBtns.length >= 5, true);
  actionBtns.forEach((b) => assert.equal(b.disabled, false));

  // Preview Drawer renders article content
  env.root.querySelector('.preview-news-btn[data-id="art-1"]').click();
  assert.equal(env.drawerOverlay.hidden, false);
  assert.equal(env.drawerPanel.innerHTML.includes('Bước 1: Đặt chân rộng bằng vai.'), true);

  // Quick toggle featured on art-2
  env.root.querySelector('.toggle-featured-news-btn[data-id="art-2"]').click();
  await flush();
  assert.deepEqual(patchedPayloads[0], { isFeatured: true });

  // Create article without cover image and with Coach author
  env.root.querySelector('#add-news-btn').click();
  await flush();
  assert.ok(env.modalDialog.querySelector('#news-article-form .meta-modal-body .meta-modal-horizontal-layout'));
  assert.ok(env.modalDialog.querySelector('#news-article-form .news-publish-grid'));
  env.modalDialog.querySelector('#nf-title').value = '5 bài giãn cơ sau buổi tập chân';
  env.modalDialog.querySelector('#nf-author-select').value = 'coach-1';
  env.modalDialog.querySelector('#nf-featured').checked = true;
  env.modalDialog.querySelector('#news-article-form').dispatchEvent({ type: 'submit' });
  await flush();

  assert.equal(createdArticles.length, 1);
  assert.equal(createdArticles[0].authorUserId, 'coach-1');
  assert.equal(createdArticles[0].coverMediaId, null);
  assert.equal(createdArticles[0].isFeatured, true);

  // Categories tab
  await renderNewsPage({
    root: env.root,
    params: new URLSearchParams('tab=categories'),
    shell: (opts) => renderShell({
      root: env.root,
      user: { id: 'tech-1', role: 'STAFF', staffPosition: 'TECHNICIAN', fullName: 'Kỹ thuật viên Nội dung', email: 'tech@metagym.vn' },
      ...opts,
    }),
  });
  assert.equal(env.root.innerHTML.includes('kien-thuc-tap-luyen'), true);
  env.root.querySelector('#add-news-category-btn').click();
  await flush();
  assert.ok(env.modalDialog.querySelector('#news-category-form .meta-modal-body .modal-section-card'));
  env.modalDialog.querySelector('#nc-name').value = 'Dinh dưỡng & Thực đơn';
  env.modalDialog.querySelector('#news-category-form').dispatchEvent({ type: 'submit' });
  await flush();
  assert.equal(createdCategories.length, 1);
  assert.equal(createdCategories[0].name, 'Dinh dưỡng & Thực đơn');
});
