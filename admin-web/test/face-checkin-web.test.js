import assert from 'node:assert/strict';
import test from 'node:test';
import { bindFaceCheckin, faceCheckinHtml, renderFaceCheckinPage } from '../src/pages/face-checkin.js';
import { renderShell } from '../src/components/layout.js';
import { openMemberFaceTemplate } from '../src/pages/member-face-template.js';
import { createDomEnvironment, flush, jsonResponse } from './helpers/dom-harness.js';

const member = { id: '40a32189-a48a-47ad-a778-ff5f3e9f60ad', fullName: 'Hội viên kiểm thử', email: 'test@example.com' };
const image = 'data:image/jpeg;base64,dGVzdA==';

test('admin captures a replacement for the selected member and closes its camera', async (t) => {
  const { document } = createDomEnvironment({ hash: '#/admin/members' });
  let stopped = false;
  const previousDevices = Object.getOwnPropertyDescriptor(navigator, 'mediaDevices');
  Object.defineProperty(navigator, 'mediaDevices', {
    value: { getUserMedia: async () => ({ getTracks: () => [{ stop() { stopped = true; } }] }) },
    configurable: true,
  });
  t.after(() => {
    if (previousDevices) Object.defineProperty(navigator, 'mediaDevices', previousDevices);
    else delete navigator.mediaDevices;
  });
  const create = document.createElement;
  document.createElement = (tag) => {
    const element = create(tag);
    if (tag === 'canvas') {
      element.getContext = () => ({ drawImage() {} });
      element.toDataURL = () => image;
    }
    return element;
  };
  let calls = 0;
  globalThis.fetch = async (url, options) => {
    assert.equal(new URL(url, 'http://localhost').pathname, `/api/v1/face-id/admin/members/${member.id}/template`);
    assert.equal(options.method, 'PUT');
    assert.equal(options.headers.Authorization, 'Bearer test-admin-token');
    assert.deepEqual(JSON.parse(options.body), { image: 'dGVzdA==', password: 'test-admin-password' });
    calls++;
    return jsonResponse({ data: { updated: true } });
  };
  openMemberFaceTemplate(member);
  const get = (name) => document.querySelector('#' + name);
  const video = get('member-face-camera');
  video.play = async () => {};
  video.videoWidth = 640;
  video.videoHeight = 480;
  const form = get('member-face-template-form');
  await form.onsubmit({ preventDefault() {} });
  assert.equal(calls, 0);
  await get('member-face-open-camera').onclick();
  get('member-face-admin-password').value = 'test-admin-password';
  await form.onsubmit({ preventDefault() {} });
  assert.equal(calls, 1);
  assert.equal(stopped, true);
  assert.equal(get('meta-modal-overlay').hidden, true);
});

for (const [name, rejection] of [
  ['matched member is recorded after API success', null],
  ['expired package shows API error without a visit', {
    status: 403, code: 'GYM_PACKAGE_REQUIRED', message: 'Cần gói tập còn hiệu lực để điểm danh',
  }],
  ['failed presentation check shows a camera error without a visit', {
    status: 422, code: 'FACE_PRESENTATION_REJECTED', message: 'Chưa xác thực được người thật.',
  }],
]) {
  test(name, async (t) => {
    const shouldRecord = rejection === null;
    const { root, document, window } = createDomEnvironment({ hash: '#/admin/face-checkin' });
    root.innerHTML = faceCheckinHtml;
    const get = (id) => root.querySelector('#' + id);
    const video = get('face-camera');
    video.play = async () => {};
    video.videoWidth = 640;
    video.videoHeight = 480;
    const originalCreate = document.createElement;
    document.createElement = (tag) => {
      const element = originalCreate(tag);
      if (tag === 'canvas') {
        element.getContext = () => ({ drawImage() {} });
        element.toDataURL = () => image;
      }
      return element;
    };
    const previousDevices = Object.getOwnPropertyDescriptor(navigator, 'mediaDevices');
    Object.defineProperty(navigator, 'mediaDevices', {
      value: { getUserMedia: async () => ({ getTracks: () => [{ stop() {} }] }) }, configurable: true,
    });
    t.after(() => {
      window.dispatchEvent({ type: 'pagehide' });
      if (previousDevices) Object.defineProperty(navigator, 'mediaDevices', previousDevices);
      else delete navigator.mediaDevices;
    });

    let calls = 0;
    let historyCalls = 0;
    let historyFails = false;
    const alignedFace = [240, 132, 160, 216];
    let faces = [];
    let activeRequest;
    t.mock.timers.enable({ apis: ['setTimeout', 'setInterval'] });
    globalThis.fetch = async (url, options) => {
      const path = new URL(url, 'http://localhost');
      assert.equal(options.headers.Authorization, 'Bearer test-admin-token');
      if (path.pathname === '/api/v1/gym-visits/admin/today') {
        historyCalls++;
        if (historyFails) return jsonResponse({ error: { message: 'Không tải được lượt đến hôm nay' } }, 500);
        const visits = [{ id: 'existing', checkedInAt: '2026-12-07T02:00:00Z',
          memberName: 'Hội viên trước', memberEmail: 'before@example.com' }];
        if (calls && shouldRecord) visits.unshift({
          id: 'new', checkedInAt: '2026-12-07T03:00:00Z', memberName: member.fullName, memberEmail: member.email,
        });
        return jsonResponse({ data: { day: '2026-12-07', entryCount: visits.length, memberCount: visits.length, visits } });
      }
      assert.equal(path.pathname, '/api/v1/gym-visits/face-check-in');
      assert.equal(options.method, 'POST');
      assert.deepEqual(JSON.parse(options.body), { image });
      calls++;
      activeRequest = options.signal;
      return shouldRecord
        ? jsonResponse({ data: { id: member.id, checkedInAt: '2026-12-07T03:00:00Z',
          memberName: member.fullName, duplicated: false, loyaltyPointsEarned: 10 } }, 201)
        : jsonResponse({ error: { code: rejection.code, message: rejection.message } }, rejection.status);
    };

    bindFaceCheckin(root, { detectFaces: async () => faces });
    const tick = async (time = 600) => {
      t.mock.timers.tick(time);
      await flush();
    };
    await flush();
    assert.equal(get('face-visits-summary').textContent, '1 lượt · 1 hội viên');
    assert.match(get('face-visits').textContent, /09:00:00.*Hội viên trước.*before@example.com/);
    await get('face-camera-toggle').onclick();
    assert.ok(get('face-camera-frame').classList.contains('face-camera-waiting'));
    assert.ok(!get('face-scan'));
    await tick();
    assert.equal(calls, 0);
    faces = [alignedFace, alignedFace];
    await tick();
    assert.equal(calls, 0);
    faces = [[275, 190, 90, 100]];
    await tick();
    assert.match(get('face-checkin-status').textContent, /gần camera/);
    faces = [[120, 30, 400, 420]];
    await tick();
    assert.match(get('face-checkin-status').textContent, /xa camera/);
    faces = [[20, 132, 160, 216]];
    await tick();
    assert.match(get('face-checkin-status').textContent, /giữa khung/);
    assert.equal(calls, 0);
    faces = [alignedFace];
    await tick();
    assert.equal(calls, 0);
    await tick();
    assert.equal(calls, 1);
    if (shouldRecord) {
      assert.ok(get('face-camera-frame').classList.contains('face-camera-success'));
      assert.equal(get('face-visits-summary').textContent, '2 lượt · 2 hội viên');
      assert.match(get('face-visits').textContent, /10:00:00.*Hội viên kiểm thử.*test@example.com/);
      assert.match(get('face-checkin-status').textContent, /\+10 điểm/);
      assert.equal(get('face-member-name').textContent, member.fullName);
      assert.equal(get('face-member-name').hidden, false);
      assert.equal(historyCalls, 2);
    } else {
      assert.ok(get('face-camera-frame').classList.contains('face-camera-failure'));
      assert.equal(get('face-visits-summary').textContent, '1 lượt · 1 hội viên');
      assert.equal(historyCalls, 1);
      assert.equal(get('face-member-name').hidden, true);
      assert.equal(get('face-checkin-status').textContent, rejection.message);
    }
    await tick(2499);
    assert.equal(calls, 1, 'no request during the result display');
    await tick(1);
    assert.equal(get('face-member-name').hidden, true);
    await tick(250);
    assert.equal(calls, 2, 'camera scans again after 2.5 seconds without requiring an empty frame');
    assert.ok(activeRequest);
    historyFails = true;
    await get('face-visits-refresh').onclick();
    assert.equal(get('face-visits-status').textContent, 'Không tải được lượt đến hôm nay');
    assert.equal(get('face-visits-refresh').disabled, false);
    await get('face-camera-toggle').onclick();
    assert.ok(get('face-camera-frame').hidden);
    await tick(1800);
    assert.equal(calls, 2);
  });
}

test('dedicated Face ID check-in page auto-opens camera on load for continuous scanning', async (t) => {
  const { root, window } = createDomEnvironment({ hash: '#/admin/face-checkin', token: 'test-admin-token' });
  let cameraOpened = 0;
  const previousDevices = Object.getOwnPropertyDescriptor(navigator, 'mediaDevices');
  Object.defineProperty(navigator, 'mediaDevices', {
    value: {
      getUserMedia: async () => {
        cameraOpened++;
        return { getTracks: () => [{ stop() {} }] };
      },
    },
    configurable: true,
  });
  t.after(() => {
    window.dispatchEvent({ type: 'pagehide' });
    if (previousDevices) Object.defineProperty(navigator, 'mediaDevices', previousDevices);
    else delete navigator.mediaDevices;
  });

  t.mock.timers.enable({ apis: ['setTimeout', 'setInterval'] });
  globalThis.fetch = async (url) => {
    const path = new URL(url, 'http://localhost').pathname;
    if (path === '/api/v1/gym-visits/admin/today') {
      return jsonResponse({ data: { day: '2026-12-10', entryCount: 0, memberCount: 0, visits: [] } });
    }
    throw new Error(`Unexpected fetch ${path}`);
  };

  await renderFaceCheckinPage({
    root,
    shell: (opts) => renderShell({
      root,
      user: { id: 'adm-1', role: 'ADMIN', fullName: 'Admin', email: 'admin@metagym.local' },
      ...opts,
    }),
    detectFaces: async () => [],
  });
  const video = root.querySelector('#face-camera');
  video.play = async () => {};
  await flush();

  assert.equal(cameraOpened, 1, 'camera must start automatically when opening Face ID check-in page');
  assert.equal(root.querySelector('#face-camera-frame').hidden, false);
  assert.equal(root.querySelector('#face-live-label').textContent, 'Đang quét liên tục');
  assert.equal(root.querySelector('#face-camera-toggle').textContent, 'Tạm dừng camera');
});
