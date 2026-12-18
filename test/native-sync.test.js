import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  applyNativeUpdate,
  mergeNativeSessions,
  sessionName,
  toNativeSnapshot
} from '../native-sync.js';

const webOrder = (over = {}) => ({
  id: 'o_web',
  code: 'HD26110701',
  uniqueId: 'Linh.Nguyen',
  userId: '71928419201',
  nickname: 'Linh',
  status: 'new',
  ts: 1794000000000,
  shippingFee: 20000,
  items: [{ id: 'it_1', commentId: 'c1', name: 'Mã 150', price: 150000, qty: 2, comment: 'chốt 150', ts: 1794000000000 }],
  total: 320000,
  ...over
});

const baseState = () => ({
  seq: 1,
  settings: {},
  orders: [webOrder()],
  customers: [
    {
      id: 'c_1',
      uniqueId: 'linh.nguyen',
      userId: '71928419201',
      name: 'Linh',
      phone: '0905123456',
      street: '25 Lê Lợi',
      ward: 'Bến Nghé',
      district: 'Quận 1',
      province: 'TP.HCM',
      deliveryNote: 'Gọi trước',
      tag: 'Mua nhiều'
    }
  ],
  comments: [{ id: 'c1', printed: true }, { id: 'c2' }],
  sessions: [],
  accounts: [{ id: 'acc1', name: 'Shop', handle: '@shop.live', active: true }]
});

test('đơn web hiện đúng bên app: gom vào khách, đúng trạng thái và địa chỉ', () => {
  const snap = toNativeSnapshot(baseState());
  assert.equal(snap.customers.length, 1);
  const c = snap.customers[0];
  assert.equal(c.id, 'linh.nguyen');
  assert.equal(c.items[0].id, 'it_1');
  assert.equal(c.items[0].code, '150');
  assert.equal(c.items[0].groupId, 'o_web');
  assert.equal(c.items[0].printed, false);
  assert.deepEqual(c.address, {
    receiver: 'Linh',
    phone: '0905123456',
    street: '25 Lê Lợi',
    region: 'Bến Nghé, Quận 1, TP.HCM',
    note: 'Gọi trước'
  });
  assert.deepEqual(snap.printedCommentIds, ['c1']);
  assert.deepEqual(snap.accounts, [{ id: 'shop.live', uniqueId: 'shop.live', displayName: 'Shop' }]);
  assert.equal(snap.activeAccountId, 'shop.live');
});

test('trạng thái đơn web quyết định cờ giao hàng bên app', () => {
  const st = baseState();
  st.orders[0].status = 'shipping';
  let it = toNativeSnapshot(st).customers[0].items[0];
  assert.deepEqual([it.printed, it.shipping, it.delivered], [true, true, false]);
  st.orders[0].status = 'done';
  it = toNativeSnapshot(st).customers[0].items[0];
  assert.deepEqual([it.shipping, it.delivered], [false, true]);
});

test('đơn đã huỷ trên web không hiện bên app', () => {
  const st = baseState();
  st.orders[0].status = 'cancelled';
  assert.deepEqual(toNativeSnapshot(st).customers[0].items, []);
});

const nativeCustomer = (items, over = {}) => ({
  id: 'mai.pham',
  uniqueId: 'mai.pham',
  userId: '72538194012',
  nickname: 'Mai Phạm',
  items,
  ...over
});
const nativeItem = (over = {}) => ({
  id: 'cmt9',
  comment: 'Chốt 120',
  price: 120000,
  ts: 1794000500000,
  printed: false,
  delivered: false,
  shipping: false,
  qty: 1,
  sessionId: 's1',
  groupId: 's1',
  code: '120',
  commentId: 'cmt9',
  ...over
});

test('đơn chốt trên app xuất hiện thành đơn và khách trên web', () => {
  const st = baseState();
  applyNativeUpdate(st, { customers: [nativeCustomer([nativeItem()])] });
  const order = st.orders.find((o) => o.uniqueId === 'mai.pham');
  assert.ok(order, 'có đơn mới');
  assert.match(order.code, /^HD\d{8}$/);
  assert.equal(order.status, 'new');
  assert.equal(order.total, 120000);
  assert.equal(order.items[0].name, 'Mã 120');
  assert.equal(order.items[0].commentId, 'cmt9');
  const cust = st.customers.find((c) => c.uniqueId === 'mai.pham');
  assert.equal(cust.name, 'Mai Phạm');
  assert.equal(cust.totalSpent, 120000);
  assert.equal(cust.orderCount, 1);
  assert.equal(st.orders.length, 2);
});

test('gửi lại cùng một thay đổi không tạo đơn trùng', () => {
  const st = baseState();
  const update = { customers: [nativeCustomer([nativeItem()])] };
  applyNativeUpdate(st, update);
  applyNativeUpdate(st, update);
  applyNativeUpdate(st, update);
  assert.equal(st.orders.filter((o) => o.uniqueId === 'mai.pham').length, 1);
  assert.equal(st.orders.find((o) => o.uniqueId === 'mai.pham').items.length, 1);
  assert.equal(st.customers.filter((c) => c.uniqueId === 'mai.pham').length, 1);
});

test('món cùng nhóm vào cùng một đơn, nhóm khác thành đơn khác', () => {
  const st = baseState();
  applyNativeUpdate(st, {
    customers: [
      nativeCustomer([
        nativeItem(),
        nativeItem({ id: 'cmt10', commentId: 'cmt10', code: '130', price: 130000 }),
        nativeItem({ id: 'cmt11', commentId: 'cmt11', groupId: 'manual-1', sessionId: null })
      ])
    ]
  });
  const mine = st.orders.filter((o) => o.uniqueId === 'mai.pham');
  assert.equal(mine.length, 2);
  assert.equal(mine.find((o) => o.items.length === 2).total, 250000);
});

test('sửa trên app giữ nguyên mã đơn và phí ship của web', () => {
  const st = baseState();
  const snap = toNativeSnapshot(st);
  const c = snap.customers[0];
  c.items[0].qty = 3;
  c.items[0].printed = true;
  applyNativeUpdate(st, { customers: [c] });
  const o = st.orders[0];
  assert.equal(o.id, 'o_web');
  assert.equal(o.code, 'HD26110701');
  assert.equal(o.shippingFee, 20000);
  assert.equal(o.total, 150000 * 3 + 20000);
  assert.equal(o.status, 'printed');
  assert.equal(o.printCount, 1);
  assert.equal(st.customers[0].tag, 'Mua nhiều');
});

test('chuyển trạng thái giao hàng từ app cập nhật đơn web', () => {
  const st = baseState();
  const c = toNativeSnapshot(st).customers[0];
  c.items[0].shipping = true;
  applyNativeUpdate(st, { customers: [c] });
  assert.equal(st.orders[0].status, 'shipping');
  c.items[0].shipping = false;
  c.items[0].delivered = true;
  applyNativeUpdate(st, { customers: [c] });
  assert.equal(st.orders[0].status, 'done');
});

test('xoá món trên app: xoá món, hết món thì xoá đơn, còn thông tin thì giữ khách', () => {
  const st = baseState();
  applyNativeUpdate(st, { customers: [nativeCustomer([nativeItem()])] });
  applyNativeUpdate(st, { deletedItemIds: ['cmt9'] });
  assert.equal(st.orders.some((o) => o.uniqueId === 'mai.pham'), false);
  assert.equal(st.customers.some((c) => c.uniqueId === 'mai.pham'), false, 'khách rỗng bị bỏ');

  applyNativeUpdate(st, { deletedItemIds: ['it_1'] });
  assert.equal(st.orders.length, 0);
  assert.equal(st.customers[0].uniqueId, 'linh.nguyen', 'khách có SĐT vẫn còn');
  assert.equal(st.customers[0].orderCount, 0);
});

test('món đã xoá không bị thêm lại dù gửi kèm trong khách', () => {
  const st = baseState();
  applyNativeUpdate(st, { customers: [nativeCustomer([nativeItem()])], deletedItemIds: ['cmt9'] });
  assert.equal(st.orders.some((o) => o.uniqueId === 'mai.pham'), false);
});

test('app không gửi khách nào thì đơn web không đổi', () => {
  const st = baseState();
  const before = JSON.stringify(st.orders);
  applyNativeUpdate(st, { customers: [] });
  assert.equal(JSON.stringify(st.orders), before);
});

test('sửa địa chỉ trên app ghi vào khách và đơn web, gửi lại không đổi', () => {
  const st = baseState();
  const c = toNativeSnapshot(st).customers[0];
  c.address = { receiver: 'Chị Linh', phone: '0911', street: '1 Trần Phú', region: 'P1, Q3, Huế', note: 'Cho xem hàng' };
  applyNativeUpdate(st, { customers: [c] });
  const rec = st.customers[0];
  assert.deepEqual([rec.phone, rec.street, rec.ward, rec.district, rec.province], ['0911', '1 Trần Phú', 'P1', 'Q3', 'Huế']);
  assert.equal(rec.deliveryNote, 'Cho xem hàng');
  assert.equal(st.orders[0].street, '1 Trần Phú');
  assert.deepEqual(toNativeSnapshot(st).customers[0].address, c.address);
});

test('khách trên web chưa có đơn vẫn hiện bên app', () => {
  const st = baseState();
  st.orders = [];
  assert.deepEqual(toNativeSnapshot(st).customers[0].items, []);
});

test('ID TikTok: thêm, đổi đang chọn và xoá từ app', () => {
  const st = baseState();
  applyNativeUpdate(st, {
    accounts: [{ id: 'kho.linh', uniqueId: 'Kho.Linh', displayName: 'Kho Linh' }],
    activeAccountId: 'kho.linh'
  });
  assert.equal(st.accounts.length, 2);
  assert.equal(st.accounts.find((a) => a.active).handle, '@Kho.Linh');
  assert.equal(st.settings.accounts, st.accounts);
  applyNativeUpdate(st, { deletedAccountIds: ['shop.live'] });
  assert.deepEqual(st.accounts.map((a) => a.handle), ['@Kho.Linh']);
});

test('ID lỡ lưu nguyên link phiên live vẫn đọc đúng tên', () => {
  const st = baseState();
  st.accounts = [{ id: 'a', name: 'Shop', handle: '@https://www.tiktok.com/@shop.hai/live' }];
  assert.equal(toNativeSnapshot(st).accounts[0].id, 'shop.hai');
});

test('phiên cũ trên app được thêm vào server, không đè phiên đang ghi', () => {
  const st = baseState();
  st.sessions = [{ id: 's_live', startTs: 1794000000000, isLive: true, commentCount: 5 }];
  const changed = mergeNativeSessions(st, [
    { id: 's_live', start: 1, commentCount: 99 },
    { id: 'old', tiktok: 'shop', start: 1793000000000, end: 1793003600000, commentCount: 7 }
  ]);
  assert.equal(changed, true);
  assert.equal(st.sessions.length, 2);
  assert.equal(st.sessions[0].commentCount, 5);
  assert.equal(st.sessions[1].duration, '1g 0p');
  assert.equal(st.sessions[1].isLive, false);
  assert.equal(mergeNativeSessions(st, [{ id: 'old', start: 1 }]), false);
});

test('tên phiên theo giờ Việt Nam, không theo múi giờ máy chủ', () => {
  // 13:00 UTC = 20:00 giờ Việt Nam
  assert.equal(sessionName(Date.UTC(2026, 10, 7, 13, 0)), 'Phiên tối');
  // 02:00 UTC = 09:00 giờ Việt Nam
  assert.equal(sessionName(Date.UTC(2026, 10, 7, 2, 0)), 'Phiên sáng');
});

test('app nhận ship và mã đơn của web, gửi ship lên thì web thấy đúng duyệt đơn', () => {
  const state = baseState();
  state.orders[0].ship = { state: 'hold', pay: 'cod', payer: 'receiver', deposit: '50000', weightG: 1500, extra: 'x' };
  const snap = toNativeSnapshot(state);
  const item = snap.customers.find((c) => c.id === 'linh.nguyen').items[0];
  assert.equal(item.orderCode, 'HD26110701');
  assert.deepEqual(item.ship, {
    state: 'hold', pay: 'cod', payer: 'receiver', deposit: 50000, shipFee: null, codOverride: null, goodsOverride: null,
    weightG: 1500, exportedAt: null, batchId: null, lengthCm: null, widthCm: null, heightCm: null, goodsName: null,
    extras: null, special: null, orderNote: null,
    draftCode: null, draftAt: null, draftHash: null, draftAccount: null, draftError: null, draftErrorAt: null
  });

  // Đơn chưa có ship: gửi null để app biết là chưa duyệt.
  const fresh = toNativeSnapshot(baseState()).customers.find((c) => c.id === 'linh.nguyen').items[0];
  assert.equal(fresh.ship, null);

  // App duyệt "Xác nhận gửi" với COD nhập tay rồi gửi lên.
  applyNativeUpdate(state, {
    customers: [{ ...snap.customers.find((c) => c.id === 'linh.nguyen'),
      items: [{ ...item, ship: { ...item.ship, state: 'ready', codOverride: 300000, payer: 'bogus' } }] }]
  });
  assert.deepEqual(state.orders[0].ship, { state: 'ready', pay: 'cod', deposit: 50000, codOverride: 300000, weightG: 1500 });

  // Dịch vụ cộng thêm và ghi chú vận đơn chọn ở bảng Duyệt đơn: giữ mã hợp lệ, bỏ mã lạ, gọn khoảng trắng.
  applyNativeUpdate(state, {
    customers: [{ ...snap.customers.find((c) => c.id === 'linh.nguyen'),
      items: [{ ...item, ship: { ...item.ship, state: 'ready', extras: 'sms,GBH,XYZ', orderNote: '  Gọi trước;   Cho xem hàng ' } }] }]
  });
  assert.equal(state.orders[0].ship.extras, 'GBH,SMS');
  assert.equal(state.orders[0].ship.orderNote, 'Gọi trước; Cho xem hàng');

  // Tính chất hàng hóa đặc biệt: chỉ giữ 4 mã Viettel Post, theo thứ tự danh sách.
  applyNativeUpdate(state, {
    customers: [{ ...snap.customers.find((c) => c.id === 'linh.nguyen'),
      items: [{ ...item, ship: { ...item.ship, state: 'ready', special: 'pdvcl,GBH,HGC' } }] }]
  });
  assert.equal(state.orders[0].ship.special, 'HGC,PDVCL');

  // App xuất Viettel Post: Đang giao + exported.
  applyNativeUpdate(state, {
    customers: [{ ...snap.customers.find((c) => c.id === 'linh.nguyen'),
      items: [{ ...item, shipping: true, ship: { state: 'exported', exportedAt: 1794000000001, batchId: 'vtp_1' } }] }]
  });
  assert.equal(state.orders[0].status, 'shipping');
  assert.equal(state.orders[0].ship.state, 'exported');
  assert.equal(state.orders[0].ship.exportedAt, 1794000000001);

  // App bản cũ không gửi ship: giữ nguyên ship trên server.
  applyNativeUpdate(state, {
    customers: [{ ...snap.customers.find((c) => c.id === 'linh.nguyen'), items: [{ ...item, ship: undefined, shipping: true }] }]
  });
  assert.equal(state.orders[0].ship.state, 'exported');
});

test('app nhận mã vận đơn Viettel Post, gửi bản cũ lên không kéo đơn về Chờ gửi', () => {
  const state = baseState();
  state.orders[0].status = 'shipping';
  state.orders[0].ship = {
    state: 'exported', pay: 'cod', exportedAt: 1794000000001, batchId: 'vtp_1',
    vtpCode: '1562881200', vtpFee: 22000, vtpStatus: 0, vtpStatusName: 'Chờ lấy hàng', vtpKind: 'created', vtpNote: ''
  };
  const snap = toNativeSnapshot(state);
  const cust = snap.customers.find((c) => c.id === 'linh.nguyen');
  const item = cust.items[0];
  assert.equal(item.ship.vtpCode, '1562881200');
  assert.equal(item.ship.vtpFee, 22000);
  assert.equal(item.ship.vtpStatusName, 'Chờ lấy hàng');
  assert.equal(item.shipping, true);

  // App chưa nhận bản mới vẫn còn "ready", chưa Đang giao: máy chủ giữ vận đơn.
  applyNativeUpdate(state, {
    customers: [{ ...cust, items: [{ ...item, shipping: false, ship: { state: 'ready', pay: 'cod', vtpCode: 'APP_SAI' } }] }]
  });
  assert.equal(state.orders[0].status, 'shipping');
  assert.equal(state.orders[0].ship.state, 'exported');
  assert.equal(state.orders[0].ship.vtpCode, '1562881200');
  assert.equal(state.orders[0].ship.batchId, 'vtp_1');

  // Bấm Đã giao trên app vẫn được.
  applyNativeUpdate(state, { customers: [{ ...cust, items: [{ ...item, shipping: false, delivered: true }] }] });
  assert.equal(state.orders[0].status, 'done');

  // Vận đơn bị huỷ (máy chủ đưa về Chờ gửi) mà app còn giữ mã cũ: giữ Chờ gửi.
  state.orders[0].status = 'printed';
  state.orders[0].ship = { state: 'ready', pay: 'cod', vtpOldCode: '1562881200', vtpKind: 'cancelled' };
  applyNativeUpdate(state, {
    customers: [{ ...cust, items: [{ ...item, shipping: true, ship: { state: 'exported', vtpCode: '1562881200', batchId: 'vtp_1' } }] }]
  });
  assert.equal(state.orders[0].status, 'printed');
  assert.equal(state.orders[0].ship.state, 'ready');
  assert.equal(state.orders[0].ship.batchId, undefined);

  // Duyệt lại trên app (không còn mã cũ) thì app quyết như thường.
  applyNativeUpdate(state, { customers: [{ ...cust, items: [{ ...item, shipping: false, ship: { state: 'hold' } }] }] });
  assert.equal(state.orders[0].ship.state, 'hold');
});

test('app đổi tên khách: tên người nhận còn là tên cũ thì đổi theo, đặt riêng thì giữ', () => {
  const st = baseState();
  st.customers[0].receiver = 'Linh';
  st.orders[0].receiver = 'Linh';
  const c = toNativeSnapshot(st).customers[0];
  c.nickname = 'Minh Trí';
  c.address = { ...c.address, receiver: 'Linh' };
  applyNativeUpdate(st, { customers: [c] });
  assert.equal(st.customers[0].name, 'Minh Trí');
  assert.equal(st.customers[0].receiver, 'Minh Trí');
  assert.equal(st.orders[0].receiver, 'Minh Trí');
  assert.equal(toNativeSnapshot(st).customers[0].address.receiver, 'Minh Trí');

  // Người nhận đặt khác tên khách ("Mẹ Lan") thì đổi tên khách không động tới.
  const c2 = toNativeSnapshot(st).customers[0];
  c2.nickname = 'Trí Minh';
  c2.address = { ...c2.address, receiver: 'Mẹ Lan' };
  applyNativeUpdate(st, { customers: [c2] });
  assert.equal(st.customers[0].name, 'Trí Minh');
  assert.equal(st.customers[0].receiver, 'Mẹ Lan');
});

test('món chốt thêm sau khi đơn đã có vận đơn: sang đơn mới, đơn đã gửi giữ nguyên', () => {
  const st = baseState();
  st.orders[0].status = 'shipping';
  st.orders[0].ship = { state: 'exported', vtpCode: 'VTP123456' };
  const customer = (items) => ({ customers: [{ id: 'linh.nguyen', uniqueId: 'Linh.Nguyen', userId: '71928419201', nickname: 'Linh', items }] });
  const item = (id) => ({ id, comment: 'chốt 90', price: 90000, ts: 1794000100000, groupId: 'o_web' });

  applyNativeUpdate(st, customer([item('it_2')]));
  assert.equal(st.orders.length, 2);
  const sent = st.orders.find((o) => o.id === 'o_web');
  const extra = st.orders.find((o) => o.id !== 'o_web');
  assert.deepEqual(sent.items.map((i) => i.id), ['it_1']);
  assert.equal(sent.status, 'shipping');
  assert.equal(sent.ship.vtpCode, 'VTP123456');
  assert.deepEqual(extra.items.map((i) => i.id), ['it_2']);
  assert.equal(extra.status, 'new');
  assert.equal(extra.ship, undefined);

  // Món chốt thêm tiếp theo của cùng nhóm vào chung đơn mới, không tạo thêm đơn.
  applyNativeUpdate(st, customer([item('it_3')]));
  assert.equal(st.orders.length, 2);
  assert.deepEqual(extra.items.map((i) => i.id), ['it_2', 'it_3']);

  // App nhận lại: món mới mang nhóm của đơn mới nên không bị gộp vào đơn đã gửi.
  const groups = Object.fromEntries(toNativeSnapshot(st).customers[0].items.map((i) => [i.id, i.groupId]));
  assert.equal(groups.it_1, 'o_web');
  assert.equal(groups.it_2, extra.id);
  assert.equal(groups.it_3, extra.id);

  // Gửi lại đúng các món đó (app gửi lại cả khách) không sinh thêm đơn.
  applyNativeUpdate(st, customer([{ ...item('it_2'), groupId: extra.id }, { ...item('it_3'), groupId: extra.id }]));
  assert.equal(st.orders.length, 2);
});

test('món chốt thêm khi đơn đang chờ rõ kết quả tạo vận đơn: sang đơn mới, không lọt vào vận đơn có thể đã tạo', () => {
  const customer = (items) => ({ customers: [{ id: 'linh.nguyen', uniqueId: 'Linh.Nguyen', userId: '71928419201', nickname: 'Linh', items }] });
  const extraItem = { id: 'it_2', comment: 'chốt 90', price: 90000, ts: 1794000100000, groupId: 'o_web' };
  for (const vtpKind of ['creating', 'unknown']) {
    const st = baseState();
    st.orders[0].ship = { state: 'ready', pay: 'cod', vtpKind, vtpAttempt: { id: 'a1', cod: 320000 } };
    applyNativeUpdate(st, customer([extraItem]));
    assert.equal(st.orders.length, 2, vtpKind);
    const locked = st.orders.find((o) => o.id === 'o_web');
    const extra = st.orders.find((o) => o.id !== 'o_web');
    assert.deepEqual(locked.items.map((i) => i.id), ['it_1']);
    assert.equal(locked.total, 320000, 'tổng đơn khớp số thu hộ có thể đã gửi Viettel Post');
    assert.equal(locked.ship.vtpKind, vtpKind);
    assert.deepEqual(extra.items.map((i) => i.id), ['it_2']);
    assert.equal(extra.ship, undefined);
  }
  // Đơn đã rõ (vận đơn cũ đã huỷ, đơn về Chờ gửi) thì vẫn nhận thêm món như thường.
  const st = baseState();
  st.orders[0].ship = { state: 'ready', pay: 'cod', vtpKind: 'cancelled', vtpOldCode: 'VTP1' };
  applyNativeUpdate(st, customer([extraItem]));
  assert.equal(st.orders.length, 1);
});

test('gợi ý mã vận đơn từ webhook: gửi xuống app mã mới nhất và số thu hộ; không gửi danh sách thô', () => {
  const st = baseState();
  st.orders[0].ship = {
    state: 'ready', pay: 'cod', vtpKind: 'unknown', vtpAttempt: { id: 'a1', at: 1, cod: 320000 },
    vtpHints: [{ code: 'VTP999', cod: 320000, at: 2 }, { code: 'VTP998', cod: null, at: 1 }]
  };
  const ship = toNativeSnapshot(st).customers[0].items[0].ship;
  assert.equal(ship.vtpHint, 'VTP999');
  assert.equal(ship.vtpHintCod, 320000);
  assert.equal(ship.vtpKind, 'unknown');
  assert.equal(ship.vtpHints, undefined);
  assert.equal(ship.vtpAttempt, undefined, 'dấu lần tạo chỉ máy chủ dùng');
});

test('nháp Viettel Post app đẩy từ máy: máy chủ lưu, gửi lại app, bỏ nhãn thì xoá', () => {
  const state = baseState();
  state.orders[0].ship = { state: 'ready', pay: 'cod' };
  const snap = toNativeSnapshot(state);
  const cust = snap.customers.find((c) => c.id === 'linh.nguyen');
  const item = cust.items[0];
  const draft = { draftCode: 157700000001, draftAt: 1794000000000, draftHash: 'ab12cd34ef56ab12',
    draftAccount: '0987 *** 321', draftError: null, draftErrorAt: null };
  applyNativeUpdate(state, { customers: [{ ...cust, items: [{ ...item, ship: { ...item.ship, ...draft } }] }] });
  assert.equal(state.orders[0].ship.draftCode, '157700000001');
  assert.equal(state.orders[0].ship.draftHash, 'ab12cd34ef56ab12');
  assert.equal('draftError' in state.orders[0].ship, false);

  const back = toNativeSnapshot(state).customers.find((c) => c.id === 'linh.nguyen').items[0].ship;
  assert.equal(back.draftCode, '157700000001');
  assert.equal(back.draftAt, 1794000000000);
  assert.equal(back.draftAccount, '0987 *** 321');

  // Bỏ nhãn nháp trên app: các trường nháp không còn gửi lên, máy chủ xoá.
  applyNativeUpdate(state, { customers: [{ ...cust, items: [{ ...item, ship: { state: 'ready', pay: 'cod' } }] }] });
  assert.equal(state.orders[0].ship.draftCode, undefined);
});

test('nháp đã duyệt trên Viettel Post thành vận đơn: app gửi bản cũ còn nhãn nháp thì không kéo về Chờ gửi, bỏ nhãn nháp', () => {
  const state = baseState();
  // Máy chủ đã gắn mã nháp làm mã vận đơn (webhook báo đã tiếp nhận).
  state.orders[0].status = 'shipping';
  state.orders[0].ship = { state: 'exported', pay: 'cod', exportedAt: 1794000000001, batchId: 'vtpd_hook1',
    vtpCode: '158884054315', vtpStatus: 100, vtpStatusName: 'Tiếp nhận đơn hàng từ đối tác', vtpKind: 'moving' };
  const snap = toNativeSnapshot(state);
  const cust = snap.customers.find((c) => c.id === 'linh.nguyen');
  const item = cust.items[0];
  assert.equal(item.ship.vtpCode, '158884054315');
  assert.equal(item.ship.draftCode, null, 'gửi xuống app rõ là không còn nháp');

  // App chưa nhận bản mới: còn Chờ gửi với nhãn nháp cùng mã.
  applyNativeUpdate(state, {
    customers: [{ ...cust, items: [{ ...item, shipping: false, ship: { state: 'ready', pay: 'cod', draftCode: '158884054315',
      draftAt: 1794000000000, draftHash: 'ab12', draftAccount: '0362 *** 627' } }] }]
  });
  const o = state.orders[0];
  assert.equal(o.status, 'shipping');
  assert.equal(o.ship.state, 'exported');
  assert.equal(o.ship.vtpCode, '158884054315');
  assert.equal(o.ship.draftCode, undefined);
  assert.equal(o.ship.draftAccount, undefined);
});

test('Chốt dạo độc lập với nhãn mua và Bom hàng, app cũ không xoá cảnh báo', () => {
  const st = baseState();
  const read = () => toNativeSnapshot(st).customers[0];
  const old = { ...read(), label: 'big', bom: true };
  assert.equal(old.chotDao, undefined);
  const write = (customer) => applyNativeUpdate(st, { customers: [customer] });
  write({ ...old, chotDao: true });
  assert.equal(read().chotDao, true);
  write(old);
  write({ ...old, chotDao: 'false' });
  assert.equal(read().chotDao, true);
  write({ ...read(), bom: false });
  assert.equal(read().chotDao, true);
  write({ ...read(), chotDao: false, bom: true });
  assert.equal(read().chotDao, false);
  assert.equal(read().bom, true);
  assert.equal(read().label, 'big');
});

test('nhãn chọn tay và Bom hàng từ app lưu ở khách, gửi lại app; app cũ không gửi thì giữ nguyên', () => {
  const st = baseState();
  const snap = toNativeSnapshot(st);
  assert.equal(snap.customers[0].label, undefined);
  assert.equal(snap.customers[0].bom, undefined);

  const c = { ...snap.customers[0], label: 'old', bom: true };
  applyNativeUpdate(st, { customers: [c] });
  let back = toNativeSnapshot(st).customers[0];
  assert.equal(back.label, 'old');
  assert.equal(back.bom, true);

  // Bản app cũ: không có label/bom trong gói gửi lên.
  const { label, bom, ...old } = back;
  applyNativeUpdate(st, { customers: [old] });
  back = toNativeSnapshot(st).customers[0];
  assert.equal(back.label, 'old');
  assert.equal(back.bom, true);

  // Về Tự động và bỏ Bom hàng; nhãn lạ bị bỏ.
  applyNativeUpdate(st, { customers: [{ ...back, label: '', bom: false }] });
  back = toNativeSnapshot(st).customers[0];
  assert.equal(back.label, undefined);
  assert.equal(back.bom, undefined);
  applyNativeUpdate(st, { customers: [{ ...back, label: '<script>' }] });
  assert.equal(toNativeSnapshot(st).customers[0].label, undefined);
});

test('app gộp 2 đơn chưa gửi thành 1 (groupId merge-…): server chuyển món sang một đơn, bỏ đơn rỗng; tách lại thì ra 2 đơn', () => {
  const st = baseState();
  const day = 86400000;
  st.orders = [
    webOrder({ id: 'o_a', code: 'HD1', items: [{ id: 'a1', name: 'Mã 75', price: 75000, qty: 1, ts: 1794000000000 }], total: 75000 }),
    webOrder({ id: 'o_b', code: 'HD2', ts: 1794000000000 + day, items: [{ id: 'b1', name: 'Mã 40', price: 40000, qty: 1, ts: 1794000000000 + day }], total: 40000 })
  ];
  const snap = toNativeSnapshot(st).customers[0];
  assert.deepEqual(snap.items.map((x) => x.groupId).sort(), ['o_a', 'o_b']);

  const ship = { state: 'ready', pay: 'cod', deposit: 10000 };
  const merged = { ...snap, items: snap.items.map((x) => ({ ...x, groupId: 'merge-ab12cd34', ship })) };
  applyNativeUpdate(st, { customers: [merged] });
  const mine = st.orders.filter((o) => o.uniqueId === 'Linh.Nguyen');
  assert.equal(mine.length, 1, 'Còn một đơn');
  assert.deepEqual(mine[0].items.map((x) => x.id).sort(), ['a1', 'b1']);
  assert.equal(mine[0].ship.deposit, 10000, 'Một cọc, không nhân đôi');
  const back = toNativeSnapshot(st).customers[0];
  assert.deepEqual([...new Set(back.items.map((x) => x.groupId))], ['merge-ab12cd34']);

  // Gửi lại y nguyên: không đổi gì.
  applyNativeUpdate(st, { customers: [back] });
  assert.equal(st.orders.filter((o) => o.uniqueId === 'Linh.Nguyen').length, 1);

  const split = {
    ...back,
    items: back.items.map((x) => ({ ...x, groupId: x.id === 'a1' ? 'split-1' : 'split-2', ship: { ...ship, deposit: x.id === 'a1' ? 0 : 10000 } }))
  };
  applyNativeUpdate(st, { customers: [split] });
  const parts = st.orders.filter((o) => o.uniqueId === 'Linh.Nguyen');
  assert.equal(parts.length, 2);
  assert.deepEqual(parts.map((o) => o.items.map((x) => x.id).join()).sort(), ['a1', 'b1']);
  // Tổng đơn = tiền hàng + phí ship của đơn (webOrder có shippingFee 20.000).
  assert.deepEqual(parts.map((o) => o.total - (o.shippingFee || 0)).sort((a, b) => a - b), [40000, 75000]);
  assert.equal(new Set(parts.map((o) => o.code)).size, 2, 'Đơn tách ra có mã riêng');
});

test('đơn đã gửi đi không bị gộp dù app gửi groupId merge-…', () => {
  const st = baseState();
  st.orders = [
    webOrder({ id: 'o_a', items: [{ id: 'a1', name: 'Mã 75', price: 75000, qty: 1, ts: 1794000000000 }], total: 75000, status: 'shipping', ship: { state: 'exported', vtpCode: 'VTP1' } }),
    webOrder({ id: 'o_b', items: [{ id: 'b1', name: 'Mã 40', price: 40000, qty: 1, ts: 1794000001000 }], total: 40000 })
  ];
  const snap = toNativeSnapshot(st).customers[0];
  applyNativeUpdate(st, { customers: [{ ...snap, items: snap.items.map((x) => ({ ...x, groupId: 'merge-x' })) }] });
  const a = st.orders.find((o) => o.id === 'o_a');
  assert.deepEqual(a.items.map((x) => x.id), ['a1'], 'Đơn có vận đơn giữ nguyên món');
});
