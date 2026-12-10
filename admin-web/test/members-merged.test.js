import assert from 'node:assert/strict';
import test from 'node:test';

import { renderShell } from '../src/components/layout.js';
import { renderAccountsPage } from '../src/pages/accounts.js';
import { setCurrentUser, setToken } from '../src/services/api.js';
import { createDomEnvironment, flush, jsonResponse } from './helpers/dom-harness.js';

function makeShell(root) {
  return (opts) => renderShell({
    root,
    user: { id: 'adm-1', role: 'ADMIN', fullName: 'Meta Admin', email: 'admin@metagym.vn' },
    ...opts,
  });
}

test('Merged Members page renders 2 tabs, Face ID/check-in/Meta Points columns, redesigned 6-block detail drawer, and creates member via POST /admin/members', async () => {
  const env = createDomEnvironment({ hash: '#/admin/members', token: 'tok-m' });
  setToken('tok-m');
  setCurrentUser({ id: 'adm-1', role: 'ADMIN', staffPosition: 'ADMIN', permissions: ['*'], fullName: 'Meta Admin', email: 'admin@metagym.vn' });

  const memberRow = {
    id: '11111111-1111-4111-8111-111111111111',
    accountCode: 'HV-000018',
    fullName: 'Nguyễn Minh Quân',
    email: 'quan@metagym.vn',
    phone: '0909888777',
    gender: 'MALE',
    role: 'MEMBER',
    status: 'ACTIVE',
    createdAt: '2026-10-01T02:00:00Z',
    lastLoginAt: '2026-12-10T01:30:00Z',
    activeMembershipEndDate: '2026-12-15',
    activeMembershipPlanName: 'Gói Pro 30 ngày',
    activeMembershipDaysRemaining: 5,
    hasScheduledMembership: true,
    faceIdEnrolled: true,
    faceIdUpdatedAt: '2026-12-01T03:00:00Z',
    checkinCount: 14,
    lastCheckinAt: '2026-12-10T01:45:00Z',
    loyaltyPoints: 1250,
    loyaltyTierPoints: 1250,
    loyaltyTierCode: 'SILVER',
    loyaltyTierName: 'Bạc',
    coachRelationshipStatus: 'ACTIVE',
    coachName: 'Coach Bảo',
  };

  const createdPayloads = [];
  globalThis.fetch = async (url, options = {}) => {
    const u = new URL(url, 'http://localhost');
    if (u.pathname === '/api/v1/admin/users' && (!options.method || options.method === 'GET')) {
      return jsonResponse({
        data: [memberRow],
        pagination: { page: 1, pageSize: 10, totalItems: 1, totalPages: 1 },
      });
    }
    if (u.pathname === `/api/v1/admin/users/${memberRow.id}`) {
      return jsonResponse({
        data: {
          ...memberRow,
          currentMembership: {
            id: 'mem-1',
            planName: 'Gói Pro 30 ngày',
            startDate: '2026-11-15',
            endDate: '2026-12-15',
            daysRemaining: 5,
            status: 'ACTIVE',
          },
          scheduledMembership: {
            id: 'mem-2',
            planName: 'Gói Pro 90 ngày',
            startDate: '2026-12-16',
            endDate: '2027-03-16',
            status: 'SCHEDULED',
          },
          currentCoachRelationship: {
            id: 'rel-1',
            coachName: 'Coach Bảo',
            status: 'ACTIVE',
          },
          currentCoachEntitlement: {
            id: 'ent-1',
            planName: 'Gói Coach 12 buổi',
            status: 'ACTIVE',
            totalSessions: 12,
            remainingSessions: 7,
            startsOn: '2026-11-20',
            endsOn: '2027-01-20',
          },
          faceId: { enrolled: true, loginEnabled: true, paymentEnabled: false, updatedAt: '2026-12-01T03:00:00Z' },
          checkins: {
            totalCount: 14,
            last30DaysCount: 9,
            lastCheckinAt: '2026-12-10T01:45:00Z',
            recent: [{ id: 'v1', checkedInAt: '2026-12-10T01:45:00Z', gymName: 'Meta Gym Flagship' }],
          },
          paymentsSummary: {
            totalSpent: 1500000,
            successfulCount: 2,
            recent: [{
              id: 'p1',
              transactionCode: 'MG20261210A1',
              planName: 'Gói Pro 30 ngày',
              method: 'VIETQR',
              amount: 500000,
              status: 'SUCCESS',
              confirmedAt: '2026-12-01T02:00:00Z',
            }],
          },
          loyalty: {
            availablePoints: 1250,
            tierPoints: 1250,
            tierCode: 'SILVER',
            tierName: 'Bạc',
            tierLabel: 'Hạng Bạc',
            activeVoucherCount: 2,
          },
          recentLockHistory: [],
        },
      });
    }
    if (u.pathname === '/api/v1/admin/members' && options.method === 'POST') {
      const body = JSON.parse(options.body);
      createdPayloads.push(body);
      return jsonResponse({
        data: {
          id: '22222222-2222-4222-8222-222222222222',
          accountCode: 'HV-000019',
          fullName: body.fullName,
          email: body.email,
          phone: body.phone ?? null,
          gender: body.gender ?? null,
          role: 'MEMBER',
          status: 'ACTIVE',
        },
        temporaryPassword: 'MgTemp9APassword',
      }, 201);
    }
    throw new Error(`Unexpected ${options.method || 'GET'} ${u.pathname}`);
  };

  await renderAccountsPage({
    root: env.root,
    role: 'MEMBER',
    params: new URLSearchParams(),
    shell: makeShell(env.root),
  });

  // 2-tab switcher present
  assert.ok(env.root.querySelector('a.member-tab-link[href="#/admin/members"]'));
  assert.ok(env.root.querySelector('a.member-tab-link[href="#/admin/members?tab=memberships"]'));

  // Enriched columns rendered
  const tableHtml = env.root.innerHTML;
  assert.equal(tableHtml.includes('Gói Pro 30 ngày'), true);
  assert.equal(tableHtml.includes('Còn 5 ngày'), true);
  assert.equal(tableHtml.includes('Face ID ✓'), true);
  assert.equal(tableHtml.includes('14 lượt'), true);
  assert.equal(tableHtml.includes('1.250 điểm'), true);
  assert.equal(tableHtml.includes('Hạng Bạc'), true);

  // Redesigned 6-block detail drawer (NO raw UUID kỹ thuật)
  env.root.querySelector('.detail').click();
  await flush();
  const drawerHtml = env.drawerPanel.innerHTML;
  assert.equal(drawerHtml.includes('UUID kỹ thuật'), false);
  assert.equal(drawerHtml.includes('HV-000018'), true);
  assert.equal(drawerHtml.includes('Gói Pro 90 ngày'), true);
  assert.equal(drawerHtml.includes('7 / 12 buổi'), true);
  assert.equal(drawerHtml.includes('MG20261210A1'), true);
  assert.equal(drawerHtml.includes('VietQR'), true);
  assert.equal(drawerHtml.includes('2 voucher khả dụng'), true);
  assert.equal(drawerHtml.includes('9 lượt / 30 ngày'), true);

  // Create member at front desk hits real POST /admin/members
  env.root.querySelector('#create-member').click();
  const form = env.modalDialog.querySelector('#create-member-form');
  form.querySelector('[name="fullName"]').value = 'Trần Lan Anh';
  form.querySelector('[name="email"]').value = 'lananh@metagym.vn';
  form.querySelector('[name="phone"]').value = '0912345678';
  form.querySelector('[name="gender"]').value = 'FEMALE';
  form.dispatchEvent({ type: 'submit' });
  await flush();

  assert.equal(createdPayloads.length, 1);
  assert.deepEqual(createdPayloads[0], {
    fullName: 'Trần Lan Anh',
    email: 'lananh@metagym.vn',
    phone: '0912345678',
    gender: 'FEMALE',
  });
});

test('Merged Members tab=memberships renders 4 KPI filter cards and GET /admin/memberships under Hội viên section', async () => {
  const env = createDomEnvironment({ hash: '#/admin/members?tab=memberships', token: 'tok-m' });
  setToken('tok-m');
  setCurrentUser({ id: 'adm-1', role: 'ADMIN', staffPosition: 'ADMIN', permissions: ['*'], fullName: 'Meta Admin', email: 'admin@metagym.vn' });

  globalThis.fetch = async (url) => {
    const u = new URL(url, 'http://localhost');
    if (u.pathname === '/api/v1/admin/memberships') {
      return jsonResponse({
        data: [],
        summary: { activeCount: 5, expiringIn7DaysCount: 2, expiringIn3DaysCount: 1, scheduledCount: 1 },
        pagination: { page: 1, pageSize: 10, totalItems: 0, totalPages: 1 },
      });
    }
    throw new Error(`Unexpected GET ${u.pathname}`);
  };

  await renderAccountsPage({
    root: env.root,
    role: 'MEMBER',
    params: new URLSearchParams({ tab: 'memberships' }),
    shell: makeShell(env.root),
  });

  assert.ok(env.root.querySelector('a.member-tab-link.is-active[href="#/admin/members?tab=memberships"]'));
  assert.equal(env.root.querySelectorAll('[data-ent-kpi]').length, 4);
  assert.ok(env.root.querySelector('#create-member'));
});
