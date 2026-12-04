/**
 * Chạy server thật với Viettel Post giả (trả lời chậm) để thử tạo vận đơn qua /api/vtp/create:
 * hai yêu cầu cho cùng một đơn gửi cùng lúc chỉ được tạo một vận đơn.
 */
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { after, before, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { WebSocket } from 'ws';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const DATA_DIR = fs.mkdtempSync(path.join(os.tmpdir(), 'chotlive-vtp-'));
const PORT = 4100 + Math.floor(Math.random() * 90);
const BASE = `http://127.0.0.1:${PORT}`;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

let created = 0;
const fakeVtp = http.createServer((req, res) => {
  let body = '';
  req.on('data', (c) => (body += c));
  req.on('end', async () => {
    const send = (o) => res.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify(o));
    const okData = (data) => send({ status: 200, error: false, message: 'OK', data });
    if (req.url === '/wards') return send([]);
    if (req.url === '/v2/user/LoginVTP') return okData({ token: 'partner', phone: '0900000000', userId: 1 });
    // Dán địa chỉ: Viettel Post đọc ra mã phường cũ; danh mục /wards rỗng nên máy chủ hỏi tên phường theo quận.
    if (req.url === '/v2/order/getPriceAllNlp') {
      const p = JSON.parse(body || '{}');
      if (/Bến Nghé/.test(p.RECEIVER_ADDRESS)) return send({ SENDER_ADDRESS: {}, RECEIVER_ADDRESS: { PROVINCE_ID: 2, DISTRICT_ID: 43, WARD_ID: 772 }, RESULT: [] });
      return send({ status: 200, error: true, message: 'Price does not apply to this itinerary!' });
    }
    if (req.url === '/v2/categories/listWards?districtId=43') return okData([{ WARDS_ID: 772, WARDS_NAME: 'PHƯỜNG BẾN NGHÉ', DISTRICT_ID: 43 }]);
    if (req.url === '/v2/user/listInventory') return okData([{ groupaddressId: 1, name: 'Shop', phone: '0900000000', address: '1 Lê Lợi, Phường Thuận Hoá, TP.Huế' }]);
    if (req.url === '/v2/order/createOrderNlp') {
      created += 1;
      const code = 'VTP' + created;
      await sleep(400);
      return okData({ ORDER_NUMBER: code, MONEY_TOTAL: 18480, RECEIVER_WARDS: 7969 });
    }
    if (req.url === '/v2/order/UpdateOrder') {
      const p = JSON.parse(body || '{}');
      if (p.TYPE === 1) {
        if (p.ORDER_NUMBER === 'DRAFT123456') return okData({ ORDER_NUMBER: 'DRAFT123456', MONEY_TOTAL: 25000 });
        return send({ status: 200, error: true, message: 'Không tìm thấy đơn nháp' });
      }
      const n = p.ORDER_NUMBER;
      if (n === 'GONE12345') return send({ status: 200, error: true, message: 'Đơn hàng đã hủy!' });
      return send({ status: 200, error: true, message: 'Trạng thái đơn hàng không hợp lệ' });
    }
    send({ status: 404, error: true, message: 'no' });
  });
});

let server;
let token;
async function api(pathname, body) {
  const res = await fetch(BASE + pathname, {
    method: body ? 'POST' : 'GET',
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}` } : {}) },
    body: body ? JSON.stringify(body) : undefined
  });
  return { status: res.status, body: await res.json() };
}

async function startServer() {
  const vtpBase = `http://127.0.0.1:${fakeVtp.address().port}`;
  server = spawn(process.execPath, ['--no-warnings', '--import', './test/fake-tiktok/register.js', 'server.js'], {
    cwd: ROOT,
    env: { ...process.env, PORT: String(PORT), DATA_DIR, ADMIN_PASSWORD: 'admin-test', LAN_MODE: '', VTP_BASE: vtpBase, VTP_WARDS_URL: vtpBase + '/wards' },
    stdio: 'ignore'
  });
  for (let i = 0; i < 200; i++) {
    try {
      if ((await fetch(`${BASE}/healthz`)).ok) break;
    } catch {}
    await sleep(40);
  }
}

async function stopServer() {
  if (!server) return;
  const gone = new Promise((r) => server.once('exit', r));
  server.kill('SIGTERM');
  await Promise.race([gone, sleep(3000)]);
  if (server.exitCode === null && server.signalCode === null) {
    server.kill('SIGKILL');
    await Promise.race([gone, sleep(3000)]);
  }
  server = null;
}

before(async () => {
  await new Promise((r) => fakeVtp.listen(0, '127.0.0.1', r));
  await startServer();
  const reg = await api('/api/auth/register', { username: 'shop.vtp', password: 'mat-khau', confirmPassword: 'mat-khau' });
  token = reg.body.token;
  assert.ok(token);
  assert.equal((await api('/api/vtp/connect', { siteToken: 'site' })).status, 200);
  assert.equal((await api('/api/vtp/sender', { id: 1 })).status, 200);
});

after(async () => {
  await stopServer();
  fakeVtp.close();
  await sleep(100);
  fs.rmSync(DATA_DIR, { recursive: true, force: true });
});

test('dán địa chỉ: máy chủ trả phường/tỉnh Viettel Post hiểu, số nhà và SĐT', async () => {
  const r = await api('/api/vtp/parse-address', { text: 'Chị Hoa 0905 123 456, 45 Lê Thánh Tôn, P.Bến Nghé, Q.1, TP.HCM' });
  assert.equal(r.status, 200);
  assert.equal(r.body.status, 'ok');
  assert.equal(r.body.region, 'P.Bến Nghé, Q.1, TP.Hồ Chí Minh');
  assert.equal(r.body.street, '45 Lê Thánh Tôn');
  assert.equal(r.body.phone, '0905123456');
  assert.equal(r.body.newPlace, 'Phường Sài Gòn, TP.Hồ Chí Minh');
  const bad = await api('/api/vtp/parse-address', { text: 'gần chợ nha shop' });
  assert.equal(bad.status, 200);
  assert.equal(bad.body.status, 'none');
  assert.equal(bad.body.region, '');
  const saved = token;
  token = '';
  assert.equal((await api('/api/vtp/parse-address', { text: 'x' })).status, 401);
  token = saved;
});

test('bấm tạo vận đơn hai lần cùng lúc: chỉ tạo một vận đơn, lần sau nhận lại đúng mã đó', async () => {
  const order = {
    id: 'o1', code: 'HD1', uniqueId: 'lan.nguyen', nickname: 'Lan', status: 'printed', ts: Date.now(), total: 150000,
    items: [{ id: 'it1', name: 'Mã 150', price: 150000, qty: 1 }], ship: { state: 'ready', pay: 'cod' }
  };
  assert.equal((await api('/api/sync', { state: { orders: [order], customers: [] } })).status, 200);

  const group = {
    key: 'lan', orderIds: ['o1'], ref: 'HD1', receiver: 'Lan', phone: '0363000000',
    address: '12 Lê Lợi, Phường Thuỷ Xuân, TP.Huế', goodsName: 'Quần áo', qty: 1, weightG: 500, goods: 150000, cod: 150000
  };
  const [a, b] = await Promise.all([
    api('/api/vtp/create', { service: 'VSL9', groups: [group] }),
    api('/api/vtp/create', { service: 'VSL9', groups: [group] })
  ]);

  assert.equal(created, 1, 'Viettel Post chỉ nhận một lần tạo đơn');
  const results = [a.body.results[0], b.body.results[0]];
  assert.deepEqual(results.map((r) => r.ok), [true, true]);
  assert.deepEqual(results.map((r) => r.code), ['VTP1', 'VTP1']);
  assert.equal(results.filter((r) => r.already).length, 1, 'một trong hai yêu cầu được báo là đã có vận đơn');

  const state = (await api('/api/state')).body;
  const saved = (state.state || state).orders.find((o) => o.id === 'o1');
  assert.equal(saved.ship.vtpCode, 'VTP1');
  assert.equal(saved.status, 'shipping');
});

const serverOrder = async () => {
  const state = (await api('/api/state')).body;
  return (state.state || state).orders.find((o) => o.id === 'o1');
};
const hookPath = async () => new URL((await api('/api/vtp/status')).body.hookUrl).pathname;
const until = async (fn, label) => {
  for (let i = 0; i < 100; i++) {
    if (await fn()) return;
    await sleep(40);
  }
  assert.fail(`Quá giờ chờ: ${label}`);
};

test('web gửi lại danh sách đơn cũ: không làm mất mã vận đơn và trạng thái Viettel Post vừa báo', async () => {
  const hook = await hookPath();
  await api(hook, { DATA: { ORDER_NUMBER: 'VTP1', ORDER_STATUS: 103, STATUS_NAME: 'Giao cho bưu cục', ORDER_STATUSDATE: '11/11/2026 10:00:00' } });
  await until(async () => (await serverOrder()).ship.vtpStatus === 103, 'ghi trạng thái webhook');

  // Bản web chụp từ trước khi tạo vận đơn: chưa có mã, đơn còn "đã duyệt".
  const stale = {
    id: 'o1', code: 'HD1', uniqueId: 'lan.nguyen', nickname: 'Lan đổi tên', status: 'printed', ts: Date.now(), total: 150000,
    items: [{ id: 'it1', name: 'Mã 150', price: 150000, qty: 1 }], ship: { state: 'ready', pay: 'cod' }
  };
  assert.equal((await api('/api/sync', { state: { orders: [stale], customers: [] } })).status, 200);
  let o = await serverOrder();
  assert.equal(o.nickname, 'Lan đổi tên', 'phần web sửa vẫn được nhận');
  assert.equal(o.ship.vtpCode, 'VTP1');
  assert.equal(o.ship.state, 'exported');
  assert.equal(o.status, 'shipping');
  assert.equal(o.ship.vtpStatus, 103);

  // Bản web ngay sau khi tạo vận đơn: có mã nhưng còn "Chờ lấy hàng".
  const justCreated = { ...stale, status: 'shipping', ship: { state: 'exported', pay: 'cod', vtpCode: 'VTP1', vtpStatus: 0, vtpStatusName: 'Chờ lấy hàng', vtpKind: 'created' } };
  assert.equal((await api('/api/sync', { state: { orders: [justCreated], customers: [] } })).status, 200);
  o = await serverOrder();
  assert.equal(o.ship.vtpStatus, 103);
  assert.equal(o.ship.vtpStatusName, 'Giao cho bưu cục');
});

test('huỷ vận đơn: Viettel Post báo đã huỷ thì đơn về Chờ gửi; huỷ lỗi thì gỡ được mã khỏi app (force)', async () => {
  const base = { uniqueId: 'lan.nguyen', nickname: 'Lan', status: 'shipping', ts: Date.now(), total: 90000,
    items: [{ id: 'x', name: 'Mã 90', price: 90000, qty: 1 }] };
  const ship = (code) => ({ state: 'exported', pay: 'cod', vtpCode: code, vtpStatus: 0, vtpStatusName: 'Chờ lấy hàng', vtpKind: 'created' });
  const prev = (await api('/api/state')).body;
  const orders = [...(prev.state || prev).orders,
    { ...base, id: 'o2', code: 'HD2', ship: ship('GONE12345') },
    { ...base, id: 'o3', code: 'HD3', ship: ship('STUCK12345') }];
  assert.equal((await api('/api/sync', { state: { orders, customers: [] } })).status, 200);
  const find = async (id) => { const s = (await api('/api/state')).body; return (s.state || s).orders.find((o) => o.id === id); };

  const gone = await api('/api/vtp/cancel', { code: 'GONE12345' });
  assert.equal(gone.status, 200);
  assert.equal(gone.body.already, true);
  let o = await find('o2');
  assert.equal(o.ship.vtpCode, undefined);
  assert.equal(o.ship.vtpOldCode, 'GONE12345');
  assert.equal(o.ship.state, 'ready');
  assert.notEqual(o.status, 'shipping');

  const stuck = await api('/api/vtp/cancel', { code: 'STUCK12345' });
  assert.equal(stuck.status, 400);
  assert.equal(stuck.body.error, 'Trạng thái đơn hàng không hợp lệ');
  assert.equal((await find('o3')).ship.vtpCode, 'STUCK12345', 'lỗi thì chưa gỡ');
  const forced = await api('/api/vtp/cancel', { code: 'STUCK12345', force: true });
  assert.equal(forced.status, 200);
  o = await find('o3');
  assert.equal(o.ship.vtpCode, undefined);
  assert.equal(o.ship.vtpOldCode, 'STUCK12345');
  assert.equal(o.ship.vtpStatusName, 'Shop gỡ vận đơn khỏi app');
});

test('adopt-draft và approve-draft giữ nguyên mã nháp, không gọi createOrderNlp tạo mã mới', async () => {
  const prev = (await api('/api/state')).body;
  const orders = [
    ...(prev.state || prev).orders,
    {
      id: 'o_adopt', code: 'HD_ADOPT', uniqueId: 'lan.nguyen', nickname: 'Lan', status: 'printed', ts: Date.now(), total: 120000,
      items: [{ id: 'it_adopt', name: 'Mã 120', price: 120000, qty: 1 }],
      ship: { state: 'ready', pay: 'cod', draftCode: 'ADOPT999888', draftHash: 'hh', draftAccount: '0900 *** 111' }
    },
    {
      id: 'o_other', code: 'HD_OTHER', uniqueId: 'lan.nguyen', nickname: 'Lan', status: 'printed', ts: Date.now(), total: 100000,
      items: [{ id: 'it_other', name: 'Mã 100', price: 100000, qty: 1 }],
      ship: { state: 'ready', pay: 'cod' }
    },
    {
      id: 'o_apr', code: 'HD_APR', uniqueId: 'lan.nguyen', nickname: 'Lan', status: 'printed', ts: Date.now(), total: 150000,
      items: [{ id: 'it_apr', name: 'Mã 150', price: 150000, qty: 1 }],
      ship: { state: 'ready', pay: 'cod', draftCode: 'DRAFT123456' }
    },
    {
      id: 'o_fail', code: 'HD_FAIL', uniqueId: 'lan.nguyen', nickname: 'Lan', status: 'printed', ts: Date.now(), total: 150000,
      items: [{ id: 'it_fail', name: 'Mã 150b', price: 150000, qty: 1 }],
      ship: { state: 'ready', pay: 'cod', draftCode: 'DRAFTFAIL' }
    }
  ];
  assert.equal((await api('/api/sync', { state: { orders, customers: [] } })).status, 200);
  const find = async (id) => { const s = (await api('/api/state')).body; return (s.state || s).orders.find((o) => o.id === id); };
  const beforeCreated = created;

  // 1. adopt-draft: thiết bị đã duyệt trên máy, máy chủ ghi nhận mã đó và ghi sổ nguồn "draft".
  const adopt = await api('/api/vtp/adopt-draft', {
    service: 'VSL9',
    groups: [{ key: 'lan', orderIds: ['o_adopt'], code: 'ADOPT999888', fee: 22000, cod: 120000, goods: 120000, batchId: 'vtpd_test1' }]
  });
  assert.equal(adopt.status, 200);
  assert.equal(adopt.body.results[0].ok, true);
  assert.equal(adopt.body.results[0].code, 'ADOPT999888');
  assert.equal(adopt.body.results[0].fromDraft, true);
  assert.equal(adopt.body.results[0].already, false);
  const adoptedOrder = await find('o_adopt');
  assert.equal(adoptedOrder.status, 'shipping');
  assert.equal(adoptedOrder.ship.state, 'exported');
  assert.equal(adoptedOrder.ship.vtpCode, 'ADOPT999888');
  assert.equal(adoptedOrder.ship.draftCode, undefined);

  // Idempotent khi gửi lại đúng đơn, và từ chối nếu gắn trùng mã sang đơn khác.
  const adoptAgain = await api('/api/vtp/adopt-draft', {
    service: 'VSL9',
    groups: [{ key: 'lan', orderIds: ['o_adopt'], code: 'ADOPT999888', fee: 22000, cod: 120000, goods: 120000 }]
  });
  assert.equal(adoptAgain.body.results[0].ok, true);
  assert.equal(adoptAgain.body.results[0].already, true);
  const dup = await api('/api/vtp/adopt-draft', {
    service: 'VSL9',
    groups: [{ key: 'other', orderIds: ['o_other'], code: 'ADOPT999888', cod: 100000 }]
  });
  assert.equal(dup.body.results[0].ok, false);

  // 2. approve-draft: máy chủ gọi UpdateOrder TYPE 1 thay máy, giữ nguyên mã nháp DRAFT123456.
  const apr = await api('/api/vtp/approve-draft', {
    service: 'VSL9',
    groups: [
      { key: 'k1', orderIds: ['o_apr'], code: 'DRAFT123456', cod: 150000, ref: 'HD_APR', batchId: 'vtpd_apr1' },
      { key: 'k2', orderIds: ['o_fail'], code: 'DRAFTFAIL', cod: 150000, ref: 'HD_FAIL' }
    ]
  });
  assert.equal(apr.status, 200);
  assert.equal(created, beforeCreated, 'không gọi createOrderNlp tạo mã vận đơn khác');
  assert.equal(apr.body.results[0].ok, true);
  assert.equal(apr.body.results[0].code, 'DRAFT123456');
  assert.equal(apr.body.results[0].fee, 25000);
  assert.equal(apr.body.results[0].fromDraft, true);
  const aprOrder = await find('o_apr');
  assert.equal(aprOrder.status, 'shipping');
  assert.equal(aprOrder.ship.state, 'exported');
  assert.equal(aprOrder.ship.vtpCode, 'DRAFT123456');
  assert.equal(aprOrder.ship.vtpFee, 25000);
  assert.equal(aprOrder.ship.draftCode, undefined);

  assert.equal(apr.body.results[1].ok, false);
  assert.equal(apr.body.results[1].error, 'Không tìm thấy đơn nháp');
  const failOrder = await find('o_fail');
  assert.equal(failOrder.ship.vtpError, 'Không tìm thấy đơn nháp');
  assert.notEqual(failOrder.status, 'shipping');

  const waybills = (await api('/api/vtp/waybills')).body.waybills;
  assert.equal(waybills.find((w) => w.code === 'ADOPT999888')?.source, 'draft');
  assert.equal(waybills.find((w) => w.code === 'DRAFT123456')?.source, 'draft');
});

test('nháp duyệt thẳng trên Viettel Post: webhook mang mã nháp thì đơn tự sang Đang giao', async () => {
  const hook = await hookPath();
  const prev = (await api('/api/state')).body;
  const draftOrder = (id, code, extra = {}) => ({
    id, code: 'HD_' + id, uniqueId: 'mai.tran', nickname: 'Mai', status: 'printed', ts: Date.now(), total: 80000,
    items: [{ id: 'it_' + id, name: 'Mã 80', price: 80000, qty: 1 }],
    ship: { state: 'ready', pay: 'cod', draftCode: code, draftHash: 'h1', draftAccount: '0900 *** 000' },
    ...extra
  });
  const orders = [
    ...(prev.state || prev).orders,
    // Hai đơn của một khách gộp chung một nháp.
    draftOrder('o_h1', 'HOOK777000'),
    draftOrder('o_h2', 'HOOK777000'),
    draftOrder('o_h3', 'HOOK777111'),
    draftOrder('o_h4', 'HOOK777222')
  ];
  assert.equal((await api('/api/sync', { state: { orders, customers: [] } })).status, 200);
  const find = async (id) => { const s = (await api('/api/state')).body; return (s.state || s).orders.find((o) => o.id === id); };

  // Trạng thái âm (còn là nháp) thì chưa đụng.
  await api(hook, { DATA: { ORDER_NUMBER: 'HOOK777000', ORDER_STATUS: -100, STATUS_NAME: 'Đơn nháp', ORDER_STATUSDATE: '04/12/2026 09:00:00' } });
  // Nháp bị huỷ trên Viettel Post: không gắn.
  await api(hook, { DATA: { ORDER_NUMBER: 'HOOK777111', ORDER_STATUS: 107, STATUS_NAME: 'Huỷ', ORDER_STATUSDATE: '04/12/2026 09:00:00' } });
  await sleep(150);
  assert.equal((await find('o_h1')).ship.state, 'ready');
  assert.equal((await find('o_h1')).ship.vtpCode, undefined);
  assert.equal((await find('o_h3')).ship.vtpCode, undefined);
  assert.equal((await find('o_h3')).ship.draftCode, 'HOOK777111');

  await api(hook, { DATA: { ORDER_NUMBER: 'HOOK777000', ORDER_STATUS: 100, STATUS_NAME: 'Tiếp nhận đơn hàng từ đối tác', ORDER_STATUSDATE: '04/12/2026 09:05:00', MONEY_TOTAL: 21000, MONEY_COLLECTION: 160000 } });
  await until(async () => (await find('o_h1')).ship.vtpCode === 'HOOK777000', 'gắn mã nháp đã duyệt');
  for (const id of ['o_h1', 'o_h2']) {
    const o = await find(id);
    assert.equal(o.status, 'shipping');
    assert.equal(o.ship.state, 'exported');
    assert.equal(o.ship.vtpCode, 'HOOK777000');
    assert.equal(o.ship.vtpStatus, 100);
    assert.equal(o.ship.vtpStatusName, 'Tiếp nhận đơn hàng từ đối tác');
    assert.equal(o.ship.vtpFee, 21000);
    assert.equal(o.ship.vtpCod, 160000);
    assert.match(o.ship.batchId, /^vtpd_/);
    assert.equal(o.ship.draftCode, undefined);
  }
  const wb = (await api('/api/vtp/waybills')).body.waybills.find((w) => w.code === 'HOOK777000');
  // Sổ giữ nguồn đầu tiên (bản tin -100 về trước), nhưng mã không còn "unmatched".
  assert.equal(wb.source, 'webhook');
  assert.equal(wb.state, 'created');
  assert.deepEqual([...wb.orderIds].sort(), ['o_h1', 'o_h2']);

  // Báo tiếp thì chỉ cập nhật trạng thái như vận đơn thường.
  await api(hook, { DATA: { ORDER_NUMBER: 'HOOK777000', ORDER_STATUS: 501, STATUS_NAME: 'Phát thành công', ORDER_STATUSDATE: '05/12/2026 10:00:00' } });
  await until(async () => (await find('o_h1')).status === 'done', 'đã giao');

  // Mã đã thuộc đơn khác thì không gắn thêm vào đơn đang mang nháp trùng mã.
  const s2 = (await api('/api/state')).body;
  const withDup = (s2.state || s2).orders.map((o) =>
    o.id === 'o_h4' ? { ...o, ship: { ...o.ship, draftCode: 'VTP1' } } : o);
  assert.equal((await api('/api/sync', { state: { orders: withDup, customers: [] } })).status, 200);
  await api(hook, { DATA: { ORDER_NUMBER: 'VTP1', ORDER_STATUS: 200, STATUS_NAME: 'Nhận từ bưu tá', ORDER_STATUSDATE: '05/12/2026 11:00:00' } });
  await sleep(150);
  assert.equal((await find('o_h4')).ship.vtpCode, undefined);
  assert.equal((await find('o_h4')).ship.state, 'ready');
});

test('webhook về trước khi máy chủ biết gắn nháp: khởi động lại thì dò sổ vận đơn, gắn bù vào đơn', async () => {
  const hook = await hookPath();
  // Bản tin về khi chưa đơn nào mang mã này (như các nháp duyệt trên Viettel Post trước bản sửa): sổ ghi "unmatched".
  await api(hook, { DATA: { ORDER_NUMBER: 'LATE555000', ORDER_STATUS: 300, STATUS_NAME: 'Đóng bảng kê đi', ORDER_STATUSDATE: '04/12/2026 08:00:00' } });
  await api(hook, { DATA: { ORDER_NUMBER: 'LATE555999', ORDER_STATUS: 107, STATUS_NAME: 'Huỷ', ORDER_STATUSDATE: '04/12/2026 08:00:00' } });
  await until(async () => (await api('/api/vtp/waybills')).body.waybills.some((w) => w.code === 'LATE555999'), 'ghi sổ');
  assert.equal((await api('/api/vtp/waybills')).body.waybills.find((w) => w.code === 'LATE555000').state, 'unmatched');

  const prev = (await api('/api/state')).body;
  const mk = (id, code) => ({
    id, code: 'HD_' + id, uniqueId: 'thu.le', nickname: 'Thu', status: 'printed', ts: Date.now(), total: 50000,
    items: [{ id: 'it_' + id, name: 'Mã 50', price: 50000, qty: 1 }],
    ship: { state: 'ready', pay: 'cod', draftCode: code }
  });
  const orders = [...(prev.state || prev).orders, mk('o_late', 'LATE555000'), mk('o_late_x', 'LATE555999'), mk('o_late_n', 'LATE555777')];
  assert.equal((await api('/api/sync', { state: { orders, customers: [] } })).status, 200);
  await sleep(400);

  await stopServer();
  await startServer();
  const find = async (id) => { const s = (await api('/api/state')).body; return (s.state || s).orders.find((o) => o.id === id); };
  await until(async () => (await find('o_late'))?.ship?.vtpCode === 'LATE555000', 'gắn bù lúc khởi động');
  const o = await find('o_late');
  assert.equal(o.status, 'shipping');
  assert.equal(o.ship.state, 'exported');
  assert.equal(o.ship.vtpStatus, 300);
  assert.equal(o.ship.vtpStatusName, 'Đóng bảng kê đi');
  assert.equal(o.ship.draftCode, undefined);
  assert.equal((await api('/api/vtp/waybills')).body.waybills.find((w) => w.code === 'LATE555000').state, 'created');
  // Nháp đã huỷ, hoặc chưa có bản tin nào: để nguyên ở Chờ gửi.
  assert.equal((await find('o_late_x')).ship.vtpCode, undefined);
  assert.equal((await find('o_late_x')).ship.state, 'ready');
  assert.equal((await find('o_late_n')).ship.vtpCode, undefined);
  assert.equal((await find('o_late_n')).ship.draftCode, 'LATE555777');
});

test('iPhone gửi mã nháp lên sau khi Viettel Post đã báo mã đó (đẩy lúc mất mạng rồi duyệt ngay): gắn luôn khi đồng bộ', async () => {
  const hook = await hookPath();
  // Duyệt trên Viettel Post trước: máy chủ chưa biết nháp nên sổ ghi "unmatched".
  await api(hook, { DATA: { ORDER_NUMBER: 'OFFL444000', ORDER_STATUS: 100, STATUS_NAME: 'Tiếp nhận đơn hàng từ đối tác', ORDER_STATUSDATE: '04/12/2026 13:00:00', MONEY_COLLECTION: 70000 } });
  await until(async () => (await api('/api/vtp/waybills')).body.waybills.find((w) => w.code === 'OFFL444000')?.state === 'unmatched', 'ghi sổ unmatched');

  // iPhone có mạng lại, gửi đơn mang mã nháp đó (và một nháp khác chưa duyệt).
  const ws = new WebSocket(`ws://127.0.0.1:${PORT}/ws?token=${token}&native=1`);
  let snapshot = null;
  ws.on('message', (raw) => {
    const m = JSON.parse(raw.toString());
    if (m.type === 'native_state' || (m.type === 'hello' && m.snapshot)) snapshot = m.snapshot;
  });
  ws.on('error', () => {});
  await new Promise((r) => ws.once('open', r));
  await until(async () => snapshot, 'app nhận hello');
  const ship = (code) => ({ state: 'ready', pay: 'cod', draftCode: code, draftAt: Date.now(), draftHash: 'h9', draftAccount: '0900 *** 000' });
  ws.send(JSON.stringify({
    type: 'native_update',
    id: 41,
    customers: [{
      id: 'hoa.vo', uniqueId: 'hoa.vo', nickname: 'Hoa',
      items: [
        { id: 'it_off', comment: 'Chốt 70', price: 70000, ts: Date.now(), qty: 1, groupId: 'g_off', code: '70', ship: ship('OFFL444000') },
        { id: 'it_wait', comment: 'Chốt 30', price: 30000, ts: Date.now(), qty: 1, groupId: 'g_wait', code: '30', ship: ship('OFFL444111') }
      ]
    }]
  }));
  try {
    const item = (id) => snapshot?.customers?.find((c) => c.id === 'hoa.vo')?.items?.find((it) => it.id === id);
    await until(async () => item('it_off')?.ship?.vtpCode === 'OFFL444000', 'app nhận lại đơn đã sang Đang giao');
    assert.equal(item('it_off').shipping, true);
    assert.equal(item('it_off').ship.state, 'exported');
    assert.equal(item('it_off').ship.draftCode, null);
    assert.equal(item('it_off').ship.vtpStatusName, 'Tiếp nhận đơn hàng từ đối tác');
    assert.equal(item('it_wait').ship.vtpCode, undefined, 'nháp chưa có bản tin thì để nguyên');
    assert.equal(item('it_wait').ship.draftCode, 'OFFL444111');
  } finally {
    ws.terminate();
  }
  const s = (await api('/api/state')).body;
  const o = (s.state || s).orders.find((x) => (x.items || []).some((it) => it.id === 'it_off'));
  assert.equal(o.status, 'shipping');
  assert.equal(o.ship.vtpCod, 70000);
  const wb = (await api('/api/vtp/waybills')).body.waybills.find((w) => w.code === 'OFFL444000');
  assert.equal(wb.state, 'created');
  assert.deepEqual(wb.orderIds, [String(o.id)]);
});

test('hành trình vận đơn: lưu từng chặng, bưu tá và nơi đang ở; app đọc qua /api/vtp/events', async () => {
  const hook = await hookPath();
  const prev = (await api('/api/state')).body;
  const orders = [...(prev.state || prev).orders, {
    id: 'o_trk', code: 'HD_TRK', uniqueId: 'nga.do', nickname: 'Nga', status: 'shipping', ts: Date.now(), total: 90000,
    items: [{ id: 'it_trk', name: 'Mã 90', price: 90000, qty: 1 }],
    ship: { state: 'exported', pay: 'cod', vtpCode: 'TRK000111', vtpStatus: 0, vtpStatusName: 'Chờ lấy hàng', vtpKind: 'created' }
  }];
  assert.equal((await api('/api/sync', { state: { orders, customers: [] } })).status, 200);
  const find = async () => { const s = (await api('/api/state')).body; return (s.state || s).orders.find((o) => o.id === 'o_trk'); };

  await api(hook, { DATA: { ORDER_NUMBER: 'TRK000111', ORDER_STATUS: 104, STATUS_NAME: 'Giao cho Bưu tá đi nhận', ORDER_STATUSDATE: '04/12/2026 12:17:37',
    EMPLOYEE_NAME: 'Trần Văn Bình', EMPLOYEE_PHONE: '0905 123 812', LOCATION_CURRENTLY: 'Bưu cục Huế' } });
  await api(hook, { DATA: { ORDER_NUMBER: 'TRK000111', ORDER_STATUS: 300, STATUS_NAME: 'Đóng bảng kê đi', ORDER_STATUSDATE: '04/12/2026 18:04:00',
    LOCATION_CURRENTLY: 'Bưu cục Huế', NOTE: 'Đi TT Đà Nẵng' } });
  // Viettel Post gửi trùng một bản tin: không thêm chặng.
  await api(hook, { DATA: { ORDER_NUMBER: 'TRK000111', ORDER_STATUS: 300, STATUS_NAME: 'Đóng bảng kê đi', ORDER_STATUSDATE: '04/12/2026 18:04:00' } });
  await until(async () => (await find()).ship.vtpStatus === 300, 'ghi chặng 300');

  const o = await find();
  assert.equal(o.ship.vtpCourier, 'Trần Văn Bình');
  assert.equal(o.ship.vtpCourierPhone, '0905123812');
  assert.equal(o.ship.vtpCourierStatus, 104, 'chặng 300 không kèm bưu tá thì giữ người báo gần nhất');
  assert.equal(o.ship.vtpLocation, 'Bưu cục Huế');

  const r = await api('/api/vtp/events?code=TRK000111');
  assert.equal(r.status, 200);
  assert.deepEqual(r.body.events.map((e) => e.status), [300, 104], 'mới nhất trước, không trùng');
  assert.equal(r.body.events[0].note, 'Đi TT Đà Nẵng');
  assert.equal(r.body.events[1].employee, 'Trần Văn Bình');
  assert.equal(r.body.events[1].phone, '0905123812');
  assert.equal(r.body.events[1].at, Date.UTC(2026, 11, 4, 5, 17, 37), 'giờ Viettel Post ghi (giờ VN)');
  assert.equal((await api('/api/vtp/events?code=../x')).status, 400);

  // App nhận các trường mới trong bản chụp.
  const { toNativeSnapshot } = await import('../native-sync.js');
  const item = toNativeSnapshot({ orders: [o], customers: [] }).customers[0].items[0];
  assert.equal(item.ship.vtpCourierPhone, '0905123812');
  assert.equal(item.ship.vtpCourierStatus, 104);
  assert.equal(item.ship.vtpLocation, 'Bưu cục Huế');
});

test('xoá tài khoản thì xoá luôn kết nối Viettel Post, webhook cũ không dựng lại dữ liệu', async () => {
  const hook = await hookPath();
  const file = path.join(DATA_DIR, 'vtp-connections.json');
  assert.match(fs.readFileSync(file, 'utf8'), /"siteToken"/);
  const userToken = token;
  const userId = (await api('/api/auth/me')).body.user?.id;

  const login = await api('/api/auth/login', { username: 'admin', password: 'admin-test' });
  token = login.body.token;
  assert.ok(token, 'đăng nhập admin');
  const users = (await api('/api/admin/users')).body.users;
  const target = userId || users.find((u) => u.username === 'shop.vtp').id;
  const del = await fetch(`${BASE}/api/admin/users/${target}`, { method: 'DELETE', headers: { Authorization: `Bearer ${token}` } });
  assert.equal(del.status, 200);

  assert.doesNotMatch(fs.readFileSync(file, 'utf8'), /"siteToken"/, 'token Viettel Post đã bị xoá');
  const res = await api(hook, { DATA: { ORDER_NUMBER: 'VTP1', ORDER_STATUS: 501, STATUS_NAME: 'Phát thành công' } });
  assert.equal(res.status, 200);
  token = userToken;
  assert.equal((await api('/api/vtp/status')).status, 401, 'tài khoản đã xoá không còn dùng được');
});
