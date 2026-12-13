/**
 * Giám sát của Admin: số liệu tháng theo giờ Việt Nam, cộng/trừ ngày dùng, thiết bị, nhật ký thao tác,
 * nhắn khách. Phần hàm thuần gọi thẳng; phần API chạy server thật.
 */
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { after, before, describe, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { accessOf, adjustedAccess, DAY_MS, MAX_ADJUST_DAYS, MAX_PLAN_TOTAL_MS, TRIAL_MS } from '../access.js';
import * as sqlite from '../db.js';
import {
  computeUserStats,
  dayIndex,
  deviceLabel,
  growthPct,
  isExpiringSoon,
  monthPeriods,
  VN_OFFSET_MS
} from '../admin-stats.js';

/* ============================================================
   Hàm thuần
   ============================================================ */

/** Giờ Việt Nam → mốc thời gian. */
const vn = (y, m, d, h = 12, min = 0) => Date.UTC(y, m - 1, d, h, min) - VN_OFFSET_MS;

describe('cộng/trừ ngày dùng', () => {
  const now = vn(2026, 12, 6);

  test('đang có gói: dời ngày hết gói', () => {
    const user = { role: 'user', createdAt: now - 60 * DAY_MS, planEndsAt: now + 10 * DAY_MS };
    assert.deepEqual(adjustedAccess(user, 15, now), { field: 'planEndsAt', before: now + 10 * DAY_MS, after: now + 25 * DAY_MS });
    assert.deepEqual(adjustedAccess(user, -4, now), { field: 'planEndsAt', before: now + 10 * DAY_MS, after: now + 6 * DAY_MS });
  });

  test('trừ quá số ngày còn lại thì hết hạn ngay', () => {
    const user = { role: 'user', createdAt: now - 60 * DAY_MS, planEndsAt: now + 3 * DAY_MS };
    const change = adjustedAccess(user, -20, now);
    assert.equal(accessOf({ ...user, planEndsAt: change.after }, now).status, 'expired');
  });

  test('đang dùng thử: dời ngày hết dùng thử, vẫn là dùng thử', () => {
    const user = { role: 'user', createdAt: now - DAY_MS, trialEndsAt: now - DAY_MS + TRIAL_MS };
    const change = adjustedAccess(user, 5, now);
    assert.equal(change.field, 'trialEndsAt');
    assert.equal(change.after, user.trialEndsAt + 5 * DAY_MS);
    assert.equal(accessOf({ ...user, trialEndsAt: change.after }, now).status, 'trial');
  });

  test('đã hết hạn: cộng thì thành gói tính từ lúc này, trừ thì báo lỗi', () => {
    const user = { role: 'user', createdAt: now - 90 * DAY_MS, planEndsAt: now - 5 * DAY_MS };
    assert.deepEqual(adjustedAccess(user, 7, now), { field: 'planEndsAt', before: null, after: now + 7 * DAY_MS });
    assert.match(adjustedAccess(user, -1, now).error, /hết hạn/);
  });

  test('số ngày sai, Admin, và giới hạn 10 năm', () => {
    const user = { role: 'user', createdAt: now, planEndsAt: now + 9 * 365 * DAY_MS };
    for (const bad of [0, 1.5, NaN, MAX_ADJUST_DAYS + 1, -MAX_ADJUST_DAYS - 1]) assert.ok(adjustedAccess(user, bad, now).error, String(bad));
    assert.ok(adjustedAccess({ role: 'admin' }, 5, now).error);
    assert.equal(adjustedAccess(user, MAX_ADJUST_DAYS, now).after, now + MAX_PLAN_TOTAL_MS);
  });
});

describe('số liệu tháng', () => {
  test('đơn lúc 0g–7g sáng ngày 1 (giờ VN) thuộc tháng mới, không phải tháng trước', () => {
    // Cuối tháng: "tháng trước cùng số ngày" phủ hết tháng 11, gồm cả 23g30 ngày 30/11.
    const now = vn(2026, 12, 30, 23, 59);
    const state = {
      orders: [
        { id: 'a', status: 'done', ts: vn(2026, 12, 1, 0, 30), total: 100000 },
        { id: 'b', status: 'done', ts: vn(2026, 11, 30, 23, 30), total: 50000 },
        { id: 'c', status: 'cancelled', ts: vn(2026, 12, 2), total: 999000 },
        { id: 'd', status: 'printed', ts: vn(2026, 12, 5), items: [{ price: 80000, qty: 2 }] }
      ]
    };
    const s = computeUserStats(state, now);
    assert.equal(s.ordersMonth, 2);
    assert.equal(s.revenueMonth, 260000);
    assert.equal(s.ordersPrev, 1);
    assert.equal(s.revenuePrev, 50000);
    assert.equal(s.daily.length, 30);
    assert.equal(s.daily.at(-1).day, dayIndex(now));
    assert.equal(s.daily.find((d) => d.day === dayIndex(vn(2026, 12, 1, 0, 30))).orders, 1);
  });

  test('tháng trước chỉ so cùng số ngày', () => {
    const now = vn(2026, 12, 6, 10);
    const { month, prevMonth, monthNumber, prevMonthNumber } = monthPeriods(now);
    assert.equal(monthNumber, 12);
    assert.equal(prevMonthNumber, 11);
    assert.equal(month.from, vn(2026, 12, 1, 0));
    assert.equal(prevMonth.from, vn(2026, 11, 1, 0));
    assert.equal(prevMonth.to - prevMonth.from, month.to - month.from);
  });

  test('tháng 1 so với tháng 12 năm trước', () => {
    const { prevMonth, prevMonthNumber } = monthPeriods(vn(2027, 1, 3));
    assert.equal(prevMonthNumber, 12);
    assert.equal(prevMonth.from, vn(2026, 12, 1, 0));
  });

  test('đơn và tiền theo phiên live, thời lượng live trong tháng', () => {
    const now = vn(2026, 12, 6, 20);
    const state = {
      orders: [
        { id: 'a', status: 'done', ts: vn(2026, 12, 6, 19), items: [{ price: 100000, qty: 1, sessionId: 's1' }, { price: 50000, qty: 2, sessionId: 's1' }] },
        { id: 'b', status: 'done', ts: vn(2026, 12, 6, 19), items: [{ price: 70000, qty: 1, sessionId: 's1' }] }
      ],
      sessions: [
        { id: 's1', startTs: vn(2026, 12, 6, 18), isLive: true, commentCount: 40 },
        { id: 's0', startTs: vn(2026, 12, 5, 18), endTs: vn(2026, 12, 5, 19, 30) }
      ]
    };
    const s = computeUserStats(state, now);
    assert.equal(s.sessionsMonth, 2);
    assert.equal(s.liveMsMonth, 3.5 * 3600000);
    assert.equal(s.lastLiveAt, now);
    assert.deepEqual(
      s.recentSessions.map((x) => [x.id, x.orders, x.revenue, x.comments]),
      [['s1', 2, 270000, 40], ['s0', 0, 0, 0]]
    );
  });

  test('đơn mở từ tháng trước rồi chốt thêm: mỗi tháng chỉ tính phần món chốt trong tháng đó (như web và app)', () => {
    const now = vn(2026, 12, 6, 20);
    const state = {
      orders: [
        {
          id: 'mo',
          status: 'new',
          ts: vn(2026, 12, 5, 19),
          total: 380000,
          items: [
            { price: 100000, qty: 1, ts: vn(2026, 11, 3, 19) },
            { price: 80000, qty: 1, ts: vn(2026, 11, 3, 19, 5) },
            { price: 200000, qty: 1, ts: vn(2026, 12, 5, 19) }
          ]
        }
      ]
    };
    const s = computeUserStats(state, now);
    assert.equal(s.revenueMonth, 200000);
    assert.equal(s.ordersMonth, 1);
    assert.equal(s.revenuePrev, 180000);
    assert.equal(s.ordersPrev, 1);
    assert.equal(s.daily.find((d) => d.day === dayIndex(vn(2026, 12, 5))).revenue, 200000);
  });

  test('đơn gộp được tính theo phiên trong ngày, tháng và kỳ so sánh', () => {
    const now = vn(2026, 12, 6, 20);
    const items = [
      { ts: vn(2026, 11, 5), price: 30000, sessionId: 'prev' },
      { ts: vn(2026, 12, 6, 8), price: 10000, sessionId: 'a' },
      { ts: vn(2026, 12, 6, 9), price: 20000, sessionId: 'a' },
      { ts: vn(2026, 12, 6, 14), price: 40000, sessionId: 'b' }
    ];
    const s = computeUserStats({ orders: [{ id: 'merged', items, ts: now, total: 115000 }] }, now);
    assert.equal(s.ordersMonth, 2);
    assert.equal(s.ordersPrev, 1);
    assert.equal(s.daily.at(-1).orders, 2);
    assert.equal(s.revenueMonth, 85000);
    assert.equal(s.revenuePrev, 30000);
  });

  test('phí ship và giảm giá tính vào ngày của đơn, như trang Doanh số', () => {
    const now = vn(2026, 12, 6, 20);
    const s = computeUserStats(
      { orders: [{ id: 'x', status: 'printed', ts: vn(2026, 12, 6, 10), total: 125000, items: [{ price: 100000, qty: 1, ts: vn(2026, 12, 6, 9) }] }] },
      now
    );
    assert.equal(s.revenueMonth, 125000);
    assert.equal(s.ordersMonth, 1);
    assert.equal(s.daily.at(-1).orders, 1);
  });

  test('tăng trưởng', () => {
    assert.equal(growthPct(15, 10), 50);
    assert.equal(growthPct(5, 0), null);
  });
});

describe('vận đơn trong tháng', () => {
  test('chỉ đếm mã gắn với đơn trong app; mã Viettel Post báo về mà không thuộc đơn nào đếm riêng', () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'chotlive-waybill-'));
    const db = sqlite.openDb(path.join(dir, 'susu.db'));
    try {
      const t = Date.UTC(2026, 11, 5);
      sqlite.recordWaybill(db, 'u1', 'A1', { source: 'create', state: 'delivered', orderIds: ['o1'] }, t);
      sqlite.recordWaybill(db, 'u1', 'A2', { source: 'webhook', state: 'returned', orderIds: ['o2'] }, t);
      sqlite.recordWaybill(db, 'u1', 'A3', { source: 'create', state: 'cancelled', orderIds: ['o3'] }, t);
      sqlite.recordWaybill(db, 'u1', 'B1', { source: 'webhook', state: 'delivered' }, t);
      sqlite.recordWaybill(db, 'u1', 'B2', { source: 'webhook', state: 'unmatched' }, t);
      // Sổ chưa ghi đơn, nhưng mã đang nằm trên một đơn trong app.
      sqlite.recordWaybill(db, 'u1', 'C1', { source: 'webhook', state: 'created' }, t);
      sqlite.recordWaybill(db, 'u1', 'OLD', { source: 'create', state: 'delivered', orderIds: ['o9'] }, t - 40 * DAY_MS);
      sqlite.recordWaybill(db, 'u2', 'X1', { source: 'create', state: 'delivered', orderIds: ['x'] }, t);
      const r = sqlite.waybillStats(db, 'u1', t - DAY_MS, t + DAY_MS, new Set(['C1']));
      assert.deepEqual(r, { total: 4, returned: 1, cancelled: 1, outside: 2 });
    } finally {
      db.close();
      fs.rmSync(dir, { recursive: true, force: true });
    }
  });
});

describe('sắp hết hạn, thiết bị', () => {
  const now = vn(2026, 12, 6);

  test('gói còn ≤ 7 ngày, dùng thử chỉ ngày cuối', () => {
    assert.equal(isExpiringSoon({ status: 'plan', endsAt: now + 7 * DAY_MS }, now), true);
    assert.equal(isExpiringSoon({ status: 'plan', endsAt: now + 8 * DAY_MS }, now), false);
    assert.equal(isExpiringSoon({ status: 'trial', endsAt: now + 2 * DAY_MS }, now), false);
    assert.equal(isExpiringSoon({ status: 'trial', endsAt: now + DAY_MS / 2 }, now), true);
    assert.equal(isExpiringSoon({ status: 'expired', endsAt: now - DAY_MS }, now), false);
    assert.equal(isExpiringSoon({ status: 'admin' }, now), false);
  });

  test('tên thiết bị từ User-Agent', () => {
    assert.equal(deviceLabel('Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 Version/18.1 Mobile Safari/604.1'), 'iPhone · Safari');
    assert.equal(deviceLabel('Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0 Safari/537.36'), 'Windows · Chrome');
    assert.equal(deviceLabel('Mozilla/5.0 (Windows NT 10.0) Chrome/131.0 Safari/537.36 Edg/131.0'), 'Windows · Edge');
    assert.equal(deviceLabel('ChotLive/1.4 CFNetwork/1568 Darwin/24.0'), 'App');
    assert.equal(deviceLabel('okhttp/4.12.0'), 'App');
    assert.equal(deviceLabel('curl/8.4'), 'Máy khác');
    assert.equal(deviceLabel(''), '');
  });
});

/* ============================================================
   API trên server thật
   ============================================================ */

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const DATA_DIR = fs.mkdtempSync(path.join(os.tmpdir(), 'chotlive-admin-monitor-'));
const PORT = 4400 + Math.floor(Math.random() * 90);
const BASE = `http://127.0.0.1:${PORT}`;
const ADMIN_PASSWORD = 'admin-test-password';
const PASSWORD = 'mat-khau-tot';
const IPHONE_UA = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 Version/18.1 Mobile Safari/604.1';
const WINDOWS_UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0 Safari/537.36';

let server;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function call(method, url, { body, token, ip, ua } = {}) {
  const res = await fetch(BASE + url, {
    method,
    headers: {
      'Content-Type': 'application/json',
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...(ip ? { 'X-Forwarded-For': ip } : {}),
      ...(ua ? { 'User-Agent': ua } : {})
    },
    ...(body === undefined ? {} : { body: JSON.stringify(body) })
  });
  return { status: res.status, body: await res.json().catch(() => ({})) };
}
const get = (url, token) => call('GET', url, { token });
const post = (url, body, token, opts = {}) => call('POST', url, { body, token, ...opts });

let ipCounter = 0;
const newIp = () => `203.0.113.${++ipCounter}`;

async function login(username, password, ua) {
  const r = await post('/api/auth/login', { username, password }, null, { ip: newIp(), ua });
  assert.equal(r.status, 200, JSON.stringify(r.body));
  return r.body.token;
}

async function register(username) {
  const r = await post('/api/auth/register', { username, password: PASSWORD, confirmPassword: PASSWORD }, null, { ip: newIp(), ua: IPHONE_UA });
  assert.equal(r.status, 200, JSON.stringify(r.body));
  return { id: r.body.user.id, token: r.body.token };
}

let admin;
let shop;
let shop2;

before(async () => {
  server = spawn(process.execPath, ['--no-warnings', '--import', './test/fake-tiktok/register.js', 'server.js'], {
    cwd: ROOT,
    env: { ...process.env, PORT: String(PORT), DATA_DIR, ADMIN_PASSWORD, LAN_MODE: '', TRUST_PROXY: '' },
    stdio: ['ignore', 'ignore', 'ignore']
  });
  for (let i = 0; i < 200; i++) {
    assert.equal(server.exitCode, null, 'server đã thoát trong lúc khởi động');
    try {
      if ((await fetch(`${BASE}/healthz`)).ok) break;
    } catch {}
    await sleep(50);
  }
  admin = await login('admin', ADMIN_PASSWORD, WINDOWS_UA);
  shop = await register('shop.thu.ha');
  shop2 = await register('shop.may.may');
});

after(async () => {
  server?.kill('SIGTERM');
  await sleep(300);
  if (server && server.exitCode === null) server.kill('SIGKILL');
  fs.rmSync(DATA_DIR, { recursive: true, force: true });
});

describe('API giám sát', () => {
  test('đã gỡ báo cáo sáng', async () => {
    assert.equal((await get('/api/admin/report-settings', admin)).status, 404);
  });

  test('chỉ Admin mới xem được', async () => {
    assert.equal((await get('/api/admin/overview', shop.token)).status, 403);
    assert.equal((await get(`/api/admin/users/${shop2.id}/detail`, shop.token)).status, 403);
    assert.equal((await post(`/api/admin/users/${shop.id}/days`, { days: 30, reason: 'tự cộng' }, shop.token)).status, 403);
    assert.equal((await get('/api/admin/audit', shop.token)).status, 403);
  });

  test('tổng quan đếm tài khoản, không tính Admin', async () => {
    const r = await get('/api/admin/overview', admin);
    assert.equal(r.status, 200);
    assert.equal(r.body.totals.accounts, 2);
    assert.equal(r.body.totals.trial, 2);
    const row = r.body.users.find((u) => u.id === shop.id);
    assert.equal(row.stats.ordersMonth, 0);
    assert.equal(row.commentsMonth, 0);
    assert.equal(row.spark.length, 30);
    assert.equal(row.devices, 1);
    assert.equal(row.lastDevice.label, 'iPhone · Safari');
  });

  test('cộng ngày: cần lý do, ghi nhật ký, báo khách khi chọn', async () => {
    assert.equal((await post(`/api/admin/users/${shop.id}/days`, { days: 15 }, admin)).status, 400);
    assert.equal((await post(`/api/admin/users/${shop.id}/days`, { days: 0, reason: 'x' }, admin)).status, 400);

    const beforeEnd = (await get(`/api/admin/users/${shop.id}/detail`, admin)).body.user.access.endsAt;
    const r = await post(`/api/admin/users/${shop.id}/days`, { days: 15, reason: 'Bù máy in lỗi', notify: true }, admin);
    assert.equal(r.status, 200, JSON.stringify(r.body));
    assert.equal(r.body.change.field, 'trialEndsAt');
    assert.equal(r.body.change.after - beforeEnd, 15 * DAY_MS);
    assert.equal(r.body.change.notified, true);
    assert.equal(r.body.user.access.status, 'trial');

    // Khách thấy tin trong mục Trợ giúp.
    const msgs = await get('/api/support/messages', shop.token);
    assert.match(msgs.body.messages.at(-1).text, /gia hạn thêm 15 ngày[\s\S]*Lý do: Bù máy in lỗi/);

    const log = await get(`/api/admin/audit?userId=${shop.id}&kind=days`, admin);
    assert.equal(log.body.entries[0].action, 'days');
    assert.equal(log.body.entries[0].detail.days, 15);
    assert.equal(log.body.entries[0].detail.reason, 'Bù máy in lỗi');
    assert.equal((await get(`/api/admin/users/${shop.id}/detail`, admin)).body.renewals, 1);
  });

  test('trừ quá số ngày thì hết hạn; hết hạn rồi không trừ được nữa', async () => {
    const r = await post(`/api/admin/users/${shop2.id}/days`, { days: -20, reason: 'Thử giảm' }, admin);
    assert.equal(r.status, 200);
    assert.equal(r.body.user.access.status, 'expired');
    const again = await post(`/api/admin/users/${shop2.id}/days`, { days: -1, reason: 'Thử giảm' }, admin);
    assert.equal(again.status, 400);
    assert.match(again.body.error, /hết hạn/);
    const me = await get('/api/auth/me', shop2.token);
    assert.equal(me.body.user.access.status, 'expired');
  });

  test('cộng ngày hàng loạt: bỏ qua Admin, báo tài khoản không làm được', async () => {
    const meId = (await get('/api/auth/me', admin)).body.user.id;
    const r = await post('/api/admin/bulk/days', { ids: [shop.id, shop2.id, meId], days: 7, reason: 'Khuyến mãi' }, admin);
    assert.equal(r.status, 200, JSON.stringify(r.body));
    assert.equal(r.body.done, 2);
    assert.deepEqual(r.body.skipped, []);
    const users = Object.fromEntries(r.body.users.map((u) => [u.id, u]));
    assert.equal(users[shop2.id].access.status, 'plan');
    assert.equal((await post('/api/admin/bulk/days', { ids: [], days: 7, reason: 'x' }, admin)).status, 400);

    const minus = await post('/api/admin/bulk/days', { ids: [shop2.id], days: -30, reason: 'Thu hồi' }, admin);
    assert.equal(minus.body.done, 1);
    const minusAgain = await post('/api/admin/bulk/days', { ids: [shop2.id], days: -1, reason: 'Thu hồi' }, admin);
    assert.equal(minusAgain.body.done, 0);
    assert.equal(minusAgain.body.skipped.length, 1);
  });

  test('nhắn khách: một người và hàng loạt', async () => {
    assert.equal((await post(`/api/admin/users/${shop.id}/notify`, { text: '  ' }, admin)).status, 400);
    assert.equal((await post(`/api/admin/users/${shop.id}/notify`, { text: 'Chào shop' }, admin)).status, 200);
    const bulk = await post('/api/admin/bulk/notify', { ids: [shop.id, shop2.id], text: 'Bảo trì tối nay' }, admin);
    assert.equal(bulk.body.done, 2);
    for (const s of [shop, shop2]) {
      const msgs = await get('/api/support/messages', s.token);
      assert.equal(msgs.body.messages.at(-1).text, 'Bảo trì tối nay');
    }
    const log = await get('/api/admin/audit?kind=notify', admin);
    assert.equal(log.body.entries.length, 3);
  });

  test('thiết bị: ghi IP và máy lúc đăng nhập, đăng xuất từng máy hoặc mọi máy', async () => {
    const pcToken = await login('shop.thu.ha', PASSWORD, WINDOWS_UA);
    let detail = (await get(`/api/admin/users/${shop.id}/detail`, admin)).body;
    assert.equal(detail.devices.length, 2);
    assert.ok(detail.logins.some((l) => l.label === 'Windows · Chrome' && l.ip.startsWith('203.0.113.')));

    const pc = detail.devices.find((d) => d.label === 'Windows · Chrome');
    const r = await call('DELETE', `/api/admin/users/${shop.id}/devices/${pc.id}`, { token: admin });
    assert.equal(r.status, 200);
    assert.equal(r.body.devices, 1);
    assert.equal((await get('/api/auth/me', pcToken)).status, 401);
    assert.equal((await get('/api/auth/me', shop.token)).status, 200);
    assert.equal((await call('DELETE', `/api/admin/users/${shop.id}/devices/${pc.id}`, { token: admin })).status, 404);

    assert.equal((await post(`/api/admin/users/${shop.id}/logout-all`, {}, admin)).status, 200);
    assert.equal((await get('/api/auth/me', shop.token)).status, 401);
    detail = (await get(`/api/admin/users/${shop.id}/detail`, admin)).body;
    assert.equal(detail.devices.length, 0);
    shop.token = await login('shop.thu.ha', PASSWORD, IPHONE_UA);

    const log = await get(`/api/admin/audit?userId=${shop.id}&kind=password`, admin);
    assert.deepEqual(log.body.entries.map((e) => e.action), ['logout_all', 'logout_device']);
  });

  test('nhật ký ghi cả khoá/mở khoá; lọc và phân trang', async () => {
    assert.equal((await post(`/api/admin/users/${shop2.id}/lock`, { locked: true }, admin)).status, 200);
    assert.equal((await post(`/api/admin/users/${shop2.id}/lock`, { locked: false }, admin)).status, 200);
    const lock = await get('/api/admin/audit?kind=lock', admin);
    assert.deepEqual(lock.body.entries.map((e) => e.action), ['unlock', 'lock']);
    assert.equal(lock.body.entries[0].adminName, 'admin');

    const all = await get('/api/admin/audit?limit=3', admin);
    assert.equal(all.body.entries.length, 3);
    const next = await get(`/api/admin/audit?limit=3&before=${all.body.entries.at(-1).id}`, admin);
    assert.ok(next.body.entries.length > 0);
    assert.ok(next.body.entries.every((e) => e.id < all.body.entries.at(-1).id));
  });

  test('máy Admin đang dùng: đánh dấu và không tự đăng xuất được', async () => {
    const meId = (await get('/api/auth/me', admin)).body.user.id;
    const other = await login('admin', ADMIN_PASSWORD, IPHONE_UA);
    const detail = (await get(`/api/admin/users/${meId}/detail`, admin)).body;
    const mine = detail.devices.filter((d) => d.current);
    assert.equal(mine.length, 1);
    assert.equal(mine[0].label, 'Windows · Chrome');
    const r = await call('DELETE', `/api/admin/users/${meId}/devices/${mine[0].id}`, { token: admin });
    assert.equal(r.status, 400);
    assert.equal((await get('/api/auth/me', admin)).status, 200);
    // Máy khác của chính mình thì đăng xuất được.
    const phone = detail.devices.find((d) => !d.current && d.label === 'iPhone · Safari');
    assert.equal((await call('DELETE', `/api/admin/users/${meId}/devices/${phone.id}`, { token: admin })).status, 200);
    assert.equal((await get('/api/auth/me', other)).status, 401);
  });

  test('Tải lại (fresh) thấy ngay tài khoản vừa đăng ký, không chờ bộ nhớ đệm', async () => {
    const before = (await get('/api/admin/overview', admin)).body.totals.accounts;
    await register('shop.moi.dang.ky');
    const fresh = await get('/api/admin/overview?fresh=1', admin);
    assert.equal(fresh.body.totals.accounts, before + 1);
    assert.equal(typeof fresh.body.totals.waybillsOutside, 'number');
  });

  test('xoá tài khoản thì xoá cả lần đăng nhập, nhật ký vẫn giữ', async () => {
    const del = await call('DELETE', `/api/admin/users/${shop2.id}`, { token: admin });
    assert.equal(del.status, 200, JSON.stringify(del.body));
    assert.equal((await get(`/api/admin/users/${shop2.id}/detail`, admin)).status, 404);
    const log = await get(`/api/admin/audit?userId=${shop2.id}`, admin);
    assert.equal(log.body.entries[0].action, 'delete');
    const overview = await get('/api/admin/overview?fresh=1', admin);
    assert.ok(!overview.body.users.some((u) => u.id === shop2.id));
  });
});
