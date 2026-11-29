import assert from 'node:assert/strict';
import test from 'node:test';

import { createDomEnvironment, flush, jsonResponse } from './helpers/dom-harness.js';
import { renderShell } from '../src/components/layout.js';
import { destroyDashboardChart, renderDashboardPage } from '../src/pages/dashboard.js';
import { setCurrentUser, setToken } from '../src/services/api.js';

test('Dashboard Tiers 2, 3, 4 render charts, tabs, coach capacity, recent transactions, expiring memberships, and destroy cleanly', async () => {
  const env = createDomEnvironment({ hash: '#/admin/dashboard', token: 'tok-dash' });
  setToken('tok-dash');
  setCurrentUser({
    id: 'adm-1',
    role: 'ADMIN',
    fullName: 'Meta Admin',
    email: 'admin@metagym.vn',
  });

  const createdCharts = [];
  const destroyedCharts = [];

  class FakeChart {
    constructor(canvas, config) {
      this.canvasId = canvas?.id;
      this.config = config;
      createdCharts.push(this);
    }

    destroy() {
      destroyedCharts.push(this.canvasId);
    }
  }

  globalThis.fetch = async (url) => {
    const pathname = new URL(url, 'http://localhost').pathname;
    if (pathname === '/api/v1/admin/dashboard') {
      return jsonResponse({
        data: {
          from: '2026-10-31',
          to: '2026-11-29',
          timezone: 'Asia/Ho_Chi_Minh',
          members: { active: 120, disabled: 3 },
          coaches: { active: 6, disabled: 0 },
          activeMemberships: 85,
          todayCheckins: 18,
          activeCoachRelationships: 24,
          actionQueue: {
            coachLockedWaitingCount: 1,
            coachLockedRefundRequestedCount: 0,
            disputedTerminationCount: 2,
          },
          revenue: {
            gymGrossPayments: 20100000,
            totalVoidReversals: 550000,
            voidReversalCount: 1,
            coachGrossPayments: 9500000,
            grossRevenue: 29050000,
            totalSimulatedRefunds: 1500000,
            simulatedRefundCount: 1,
            netRevenue: 27550000,
            byDay: [
              { day: '2026-11-28', grossRevenue: 5000000, simulatedRefunds: 0, netRevenue: 5000000 },
              { day: '2026-11-29', grossRevenue: 6000000, simulatedRefunds: 1500000, netRevenue: 4500000 },
            ],
          },
          analytics: {
            paymentMethods: [
              { method: 'VNPAY', count: 5, amount: 11200000 },
              { method: 'FRONT_DESK', count: 4, amount: 8900000 },
            ],
            topPackages: [
              { name: 'Gói Pro 6 Tháng', kind: 'GYM', salesCount: 4, revenue: 10400000 },
              { name: 'Tiêu chuẩn (20 buổi)', kind: 'COACH', salesCount: 2, revenue: 9000000 },
            ],
            checkinsByDay: [
              { day: '2026-11-28', count: 14 },
              { day: '2026-11-29', count: 18 },
            ],
            checkinsByHour: [
              { key: '05-08', label: '05h–08h', count: 12 },
              { key: '17-20', label: '17h–20h', count: 34 },
            ],
            coachCapacity: [
              {
                fullName: 'Trần Bảo Ngọc',
                specialties: ['Giảm mỡ', 'Body Recomposition'],
                usedSlots: 6,
                openHoldCount: 1,
                completedSessions: 9,
                periodRevenue: 6200000,
              },
            ],
            recentTransactions: [
              {
                memberName: 'Nguyễn Trung Hậu',
                kind: 'GYM',
                label: 'Gói Pro 6 Tháng',
                method: 'FRONT_DESK',
                amount: 2600000,
                transactionCode: 'MG-20261129-001',
                occurredAt: '2026-11-29T10:15:00Z',
              },
              {
                memberName: 'Bùi Thị Hà My',
                kind: 'REFUND',
                label: 'Hoàn PT · ACTIVE',
                method: 'SIMULATED_REFUND',
                amount: -1500000,
                transactionCode: '',
                occurredAt: '2026-11-28T09:00:00Z',
              },
            ],
            expiringMemberships: [
              {
                memberName: 'Đỗ Phương Thảo',
                planName: 'Gói Cơ Bản 1 Tháng',
                endDate: '2026-11-30',
                daysLeft: 1,
              },
            ],
          },
        },
      });
    }
    throw new Error(`Unexpected request: ${pathname}`);
  };

  await renderDashboardPage({
    root: env.root,
    params: new URLSearchParams(),
    shell: (opts) => renderShell({
      root: env.root,
      user: { fullName: 'Meta Admin', email: 'admin@metagym.vn' },
      ...opts,
    }),
    ChartCtor: FakeChart,
  });

  const html = env.root.innerHTML;

  // Tầng 2: Main Revenue Chart + Mix Doughnut
  assert.equal(createdCharts.some((c) => c.canvasId === 'revenue-chart' && c.config.type === 'line'), true);
  assert.equal(createdCharts.some((c) => c.canvasId === 'revenue-mix-chart' && c.config.type === 'doughnut'), true);
  assert.equal(html.includes('Gói tập Gym'), true);
  assert.equal(html.includes('Thuê Coach (PT)'), true);

  // Switch Tier 2 tabs -> Kênh TT & Top gói
  env.root.querySelector('[data-mix-tab="methods"]').click();
  await flush();
  assert.equal(env.root.querySelector('#dash-mix-content').innerHTML.includes('VNPay Sandbox'), true);
  assert.equal(env.root.querySelector('#dash-mix-content').innerHTML.includes('Tại quầy (Gym)'), true);

  env.root.querySelector('[data-mix-tab="packages"]').click();
  await flush();
  assert.equal(env.root.querySelector('#dash-mix-content').innerHTML.includes('Gói Pro 6 Tháng'), true);
  assert.equal(env.root.querySelector('#dash-mix-content').innerHTML.includes('Tiêu chuẩn (20 buổi)'), true);

  // Tầng 3: Check-ins 14d & Peak Hours + Coach Capacity Table
  assert.equal(createdCharts.some((c) => c.canvasId === 'checkins-chart' && c.config.type === 'bar'), true);
  assert.equal(html.includes('18 lượt'), true);
  env.root.querySelector('[data-checkin-tab="hours"]').click();
  await flush();
  assert.equal(env.root.querySelector('#dash-checkin-pills').innerHTML.includes('17h–20h (34 lượt)'), true);

  assert.equal(html.includes('Trần Bảo Ngọc'), true);
  assert.equal(html.includes('6 / 8 suất'), true);
  assert.equal(html.includes('9 buổi'), true);

  // Tầng 4: Recent transactions + Expiring 7d + Queue Alerts (strictly #/admin/incidents)
  assert.equal(html.includes('Nguyễn Trung Hậu'), true);
  assert.equal(html.includes('MG-20261129-001'), true);
  assert.equal(html.includes('Bùi Thị Hà My'), true);
  assert.equal(html.includes('Đỗ Phương Thảo'), true);
  assert.equal(html.includes('Còn 1 ngày'), true);
  assert.equal(html.includes('#/admin/incidents'), true);
  assert.equal(html.includes('#/admin/coach-incidents'), false);

  // Cleanup destroys active charts without error
  destroyDashboardChart();
  assert.equal(destroyedCharts.includes('revenue-chart'), true);
  assert.equal(destroyedCharts.includes('checkins-chart'), true);
});
