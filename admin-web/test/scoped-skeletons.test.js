import assert from 'node:assert/strict';
import test from 'node:test';

import { createDomEnvironment, jsonResponse } from './helpers/dom-harness.js';
import { setCurrentUser, setToken } from '../src/services/api.js';
import { renderShell } from '../src/components/layout.js';
import { renderDashboardPage } from '../src/pages/dashboard.js';
import { renderPlansPage } from '../src/pages/plans.js';
import { renderPaymentsPage } from '../src/pages/payments.js';
import { renderIncidentsPage } from '../src/pages/incidents.js';
import { renderStaffPage } from '../src/pages/staff.js';
import { renderVouchersPage } from '../src/pages/vouchers.js';
import { renderSystemInfoPage } from '../src/pages/system-info.js';
import { renderGymPage } from '../src/pages/gym.js';
import { renderProfilePage } from '../src/pages/profile.js';
import { renderMediaLibraryPage } from '../src/pages/media-library.js';
import { renderMediaAnalyticsPage } from '../src/pages/media-analytics.js';
import { renderMediaSettingsPage } from '../src/pages/media-settings.js';

function makeShell(root) {
  return (opts) => renderShell({
    root,
    user: { id: 'adm-1', role: 'ADMIN', staffPosition: 'ADMIN', permissions: ['*'], fullName: 'Admin', email: 'admin@metagym.vn' },
    ...opts,
  });
}

function deferredFetch(payloadFactory) {
  let released = false;
  const resolvers = [];
  globalThis.fetch = (url) => {
    const pathname = new URL(url, 'http://localhost').pathname;
    if (released) {
      return Promise.resolve(jsonResponse(payloadFactory(pathname)));
    }
    return new Promise((resolve) => {
      resolvers.push(() => resolve(jsonResponse(payloadFactory(pathname))));
    });
  };
  return {
    flushAll() {
      released = true;
      while (resolvers.length) resolvers.shift()();
    },
  };
}

test('Scoped skeletons keep fixed headers, filter bars, and KPI shells mounted during initial load', async () => {
  // 1. Dashboard keeps #dashboard-period-form fixed while KPIs & chart show skeletons
  {
    const env = createDomEnvironment({ hash: '#/admin/dashboard', token: 'tok' });
    setToken('tok');
    setCurrentUser({ id: 'adm-1', role: 'ADMIN', permissions: ['*'] });
    const df = deferredFetch(() => ({ data: { members: {}, coaches: {}, revenue: { byDay: [] } } }));

    const pending = renderDashboardPage({ root: env.root, params: new URLSearchParams(), shell: makeShell(env.root) });
    const periodForm = env.root.querySelector('#dashboard-period-form');
    assert.ok(periodForm, 'Dashboard must mount real period filter bar during loading');
    assert.equal(periodForm.querySelectorAll('.skel').length, 0, 'Period filter bar must not be replaced by skeletons');
    assert.ok(env.root.querySelector('.skel-chart'), 'Dashboard chart skeleton must mount');
    df.flushAll();
    await pending;
  }

  // 2. Plans entitlements keeps 4 KPI card shells + filter bar fixed while counts & table show skeletons
  {
    const env = createDomEnvironment({ hash: '#/admin/plans?tab=entitlements', token: 'tok' });
    setToken('tok');
    const df = deferredFetch(() => ({ data: [], summary: {}, pagination: { page: 1, pageSize: 10, totalItems: 0, totalPages: 1 } }));

    const pending = renderPlansPage({ root: env.root, params: new URLSearchParams({ tab: 'entitlements' }), shell: makeShell(env.root) });
    assert.ok(env.root.querySelector('[data-ent-kpi="expiring-7"] .skel-kpi-val'), 'Plans entitlements KPI shell mounts with scoped number skeleton');
    assert.ok(env.root.querySelector('#plans-filter-form'), 'Plans entitlements filter bar stays mounted during loading');
    assert.ok(env.root.querySelector('.skel-table-list'), 'Table skeleton mounts during loading');
    df.flushAll();
    await pending;
  }

  // 3. Payments keeps POS card header + #pay-filter-form mounted while lists/table load
  {
    const env = createDomEnvironment({ hash: '#/admin/payments', token: 'tok' });
    setToken('tok');
    const df = deferredFetch(() => ({ data: [], pagination: { page: 1, pageSize: 10, totalItems: 0, totalPages: 1 } }));

    const pending = renderPaymentsPage({ root: env.root, params: new URLSearchParams(), shell: makeShell(env.root) });
    assert.equal(env.root.innerHTML.includes('Ghi nhận thanh toán gói Gym tại quầy'), true, 'POS card header mounts immediately');
    assert.ok(env.root.querySelector('#pay-filter-form'), 'Payments filter bar mounts immediately');
    assert.ok(env.root.querySelector('.skel-table-list'), 'Payments table skeleton mounts');
    df.flushAll();
    await pending;
  }

  // 4. Incidents refunds tab keeps 2 KPI shells + #inc-filter-form mounted during loading
  {
    const env = createDomEnvironment({ hash: '#/admin/incidents?tab=refunds', token: 'tok' });
    setToken('tok');
    const df = deferredFetch(() => ({ data: [], summary: { totalRefundAmount: 0, count: 0 }, pagination: { page: 1, pageSize: 10, totalItems: 0, totalPages: 1 } }));

    const pending = renderIncidentsPage({ root: env.root, params: new URLSearchParams({ tab: 'refunds' }), shell: makeShell(env.root) });
    assert.equal(env.root.innerHTML.includes('Tổng tiền hoàn mô phỏng'), true, 'Refund KPI card shell mounts immediately');
    assert.ok(env.root.querySelector('#inc-filter-form'), 'Incidents filter bar mounts immediately');
    df.flushAll();
    await pending;
  }

  // 5. Staff keeps subnav, 5 KPI shells, and filter bar mounted during loading
  {
    const env = createDomEnvironment({ hash: '#/admin/staff', token: 'tok' });
    setToken('tok');
    const df = deferredFetch((path) => (path.includes('staff-positions')
      ? { data: { positions: [] } }
      : { data: [], pagination: { page: 1, pageSize: 20, totalItems: 0, totalPages: 1 } }));

    const pending = renderStaffPage({ root: env.root, params: new URLSearchParams(), shell: makeShell(env.root) });
    assert.ok(env.root.querySelector('.media-subnav'), 'Staff subnav mounts immediately');
    assert.equal(env.root.querySelectorAll('.staff-pos-kpi').length, 5, 'Staff 5 KPI shells mount immediately');
    assert.ok(env.root.querySelector('#staff-search'), 'Staff filter bar mounts immediately');
    df.flushAll();
    await pending;
  }

  // 6. Vouchers keeps 4 compact KPI shells and filter bar mounted during loading
  {
    const env = createDomEnvironment({ hash: '#/admin/vouchers', token: 'tok' });
    setToken('tok');
    const df = deferredFetch(() => ({ data: [], summary: {}, pagination: { page: 1, pageSize: 20, totalItems: 0, totalPages: 1 } }));

    const pending = renderVouchersPage({ root: env.root, params: new URLSearchParams(), shell: makeShell(env.root) });
    assert.equal(env.root.querySelectorAll('.staff-pos-kpi').length, 4, 'Voucher 4 KPI shells mount immediately');
    assert.ok(env.root.querySelector('#voucher-search'), 'Voucher filter bar mounts immediately');
    df.flushAll();
    await pending;
  }

  // 7. System Info equipment tab keeps subnav, #sys-eq-filter, and #sys-eq-table-slot mounted during loading
  {
    const env = createDomEnvironment({ hash: '#/admin/system-info?tab=equipment', token: 'tok' });
    setToken('tok');
    const df = deferredFetch(() => ({ data: [] }));

    const pending = renderSystemInfoPage({ root: env.root, params: new URLSearchParams({ tab: 'equipment' }), shell: makeShell(env.root) });
    assert.ok(env.root.querySelector('.media-subnav'), 'System info subnav mounts immediately');
    assert.ok(env.root.querySelector('#sys-eq-filter'), 'Equipment filter bar mounts immediately');
    assert.ok(env.root.querySelector('#sys-eq-table-slot .skel-table-list'), 'Table skeleton scopes inside #sys-eq-table-slot');
    df.flushAll();
    await pending;
  }

  // 8. Gym & Profile render 2-column .grid-split shells matching final layout
  {
    const env = createDomEnvironment({ hash: '#/admin/gym', token: 'tok' });
    setToken('tok');
    const df = deferredFetch(() => ({ data: { name: 'Meta Gym', address: '123' } }));
    const pending = renderGymPage({ root: env.root, params: new URLSearchParams(), shell: makeShell(env.root) });
    assert.ok(env.root.querySelector('.grid-split'), 'Gym loading keeps 2-column .grid-split layout');
    assert.equal(env.root.innerHTML.includes('Thông tin phòng gym công khai'), true);
    df.flushAll();
    await pending;
  }
  {
    const env = createDomEnvironment({ hash: '#/admin/profile', token: 'tok' });
    setToken('tok');
    const df = deferredFetch(() => ({ data: { fullName: 'Admin', email: 'a@b.c' } }));
    const pending = renderProfilePage({ root: env.root, shell: makeShell(env.root) });
    assert.ok(env.root.querySelector('.grid-split'), 'Profile loading keeps 2-column .grid-split layout');
    assert.equal(env.root.innerHTML.includes('Đổi mật khẩu quản trị'), true);
    df.flushAll();
    await pending;
  }

  // 9. Media Library, Analytics, and Settings render layout-matched scoped skeletons
  {
    const env = createDomEnvironment({ hash: '#/admin/media-library', token: 'tok' });
    setToken('tok');
    const df = deferredFetch(() => ({ data: [] }));
    const pending = renderMediaLibraryPage({ root: env.root, params: new URLSearchParams(), shell: makeShell(env.root) });
    assert.ok(env.root.querySelector('.media-kpi-strip .skel-kpi-val'), 'Media Library mounts KPI shells immediately');
    assert.ok(env.root.querySelector('.media-dropzone'), 'Media Library mounts dropzone immediately');
    df.flushAll();
    await pending;
  }
  {
    const env = createDomEnvironment({ hash: '#/admin/media-analytics', token: 'tok' });
    setToken('tok');
    const df = deferredFetch(() => ({ data: {} }));
    const pending = renderMediaAnalyticsPage({ root: env.root, params: new URLSearchParams(), shell: makeShell(env.root) });
    assert.ok(env.root.querySelector('.media-kpi-strip .skel-kpi-val'), 'Media Analytics mounts KPI shells immediately');
    assert.ok(env.root.querySelector('.media-charts-grid .chart-box'), 'Media Analytics mounts chart grid shells immediately');
    df.flushAll();
    await pending;
  }
  {
    const env = createDomEnvironment({ hash: '#/admin/media-settings', token: 'tok' });
    setToken('tok');
    const df = deferredFetch(() => ({ data: {} }));
    const pending = renderMediaSettingsPage({ root: env.root, shell: makeShell(env.root) });
    assert.ok(env.root.querySelector('#settings-container.media-settings-grid'), 'Media Settings keeps .media-settings-grid layout during loading');
    df.flushAll();
    await pending;
    const container = env.root.querySelector('#settings-container');
    assert.equal(container.classList.contains('media-settings-grid'), false, 'Container must drop .media-settings-grid once form renders so form occupies 100% width');
    assert.equal(container.getAttribute('aria-busy'), null);
    assert.ok(env.root.querySelector('#media-settings-form.media-settings-grid'), 'Loaded form owns the 2-column .media-settings-grid layout');
  }
});
