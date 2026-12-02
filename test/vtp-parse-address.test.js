import { test } from 'node:test';
import assert from 'node:assert/strict';
import { splitPasted, streetOf, readVtpAddress, vtpParseAddress } from '../vtp-parse-address.js';
import { vtpOldDistrictById } from '../vtp-district-ids.js';

// Mục danh mục phường Viettel Post (listallwards) của các mã họ trả về khi thử thật ngày 02/12/2026.
const CATALOG = {
  295: [1, 'Thành phố Hà Nội', 'Phường Ngọc Hà', 'P.Nghĩa Đô'],
  297: [1, 'Thành phố Hà Nội', 'Phường Nghĩa Đô', 'P.Dịch Vọng Hậu'],
  74: [1, 'Thành phố Hà Nội', 'Phường Định Công', 'P.Định Công'],
  772: [2, 'Thành phố Hồ Chí Minh', 'Phường Sài Gòn', 'P.Bến Nghé'],
  665: [2, 'Thành phố Hồ Chí Minh', 'Phường Bàn Cờ', 'P.02'],
  9218: [45, 'Tỉnh Đắk Lắk', 'Phường Ea Kao', 'X.Ea Kao'],
  9591: [51, 'Thành phố Đồng Nai', 'Phường Đồng Xoài', 'X.Tân Thành'],
  482: [1, 'Thành phố Hà Nội', 'Phường Láng', 'P.Láng Thượng'],
  9: [1, 'Thành phố Hà Nội', 'Phường Hoàn Kiếm', 'P.Tràng Tiền'],
  7: [1, 'Thành phố Hà Nội', 'Phường Cửa Nam', 'P.Hàng Bài'],
  215: [1, 'Thành phố Hà Nội', 'Phường Hai Bà Trưng', 'P.Phố Huế'],
  643: [2, 'Thành phố Hồ Chí Minh', 'Phường Chợ Quán', 'P.1']
};
const wards = {
  get: async () => CATALOG,
  lookup(id) {
    const w = CATALOG[String(id ?? '')];
    return w ? { provinceId: w[0], province: w[1], ward: w[2], oldWard: w[3] } : null;
  }
};
const ra = (PROVINCE_ID, DISTRICT_ID, WARD_ID) => ({ PROVINCE_ID, DISTRICT_ID, WARD_ID });

test('mã quận cũ Viettel Post ra đúng tên quận trong danh mục app', () => {
  assert.deepEqual(vtpOldDistrictById(14), { provinceId: 1, name: 'Q.Cầu Giấy' });
  assert.deepEqual(vtpOldDistrictById(43), { provinceId: 2, name: 'Q.1' });
  assert.deepEqual(vtpOldDistrictById(515), { provinceId: 45, name: 'TP.Buôn Ma Thuột' });
  assert.equal(vtpOldDistrictById(999999), null);
});

test('tách số điện thoại và bỏ tên đứng trước số', () => {
  assert.deepEqual(splitPasted('Lan Anh 0905 123 456, 12 ngõ 5 Trần Quốc Hoàn, Nghĩa Đô, Cầu Giấy, Hà Nội'), {
    phone: '0905123456',
    address: '12 ngõ 5 Trần Quốc Hoàn, Nghĩa Đô, Cầu Giấy, Hà Nội'
  });
  // Số đứng cuối: phần trước là địa chỉ, giữ nguyên.
  assert.deepEqual(splitPasted('thôn 3 xã Ea Kao, Buôn Ma Thuột, Đắk Lắk 0977111222'), {
    phone: '0977111222',
    address: 'thôn 3 xã Ea Kao, Buôn Ma Thuột, Đắk Lắk'
  });
  // Nhiều dòng có nhãn.
  assert.deepEqual(splitPasted('Tên: Nguyễn Văn B\nSĐT: 0912.345.678\nĐịa chỉ: 12 Nguyễn Thị Minh Khai, phường 2, quận 3, hcm'), {
    phone: '0912345678',
    address: '12 Nguyễn Thị Minh Khai, phường 2, quận 3, hcm'
  });
  assert.equal(splitPasted('+84 905 123 456 - 12 Lê Lợi, Huế').phone, '0905123456');
  // "ĐT 741" là đường tỉnh, không phải nhãn số điện thoại; số nhà ngắn không phải SĐT.
  assert.deepEqual(splitPasted('Km 5 ĐT 741, xã Tân Thành, Đồng Xoài, Bình Phước'), {
    phone: '',
    address: 'Km 5 ĐT 741, xã Tân Thành, Đồng Xoài, Bình Phước'
  });
  assert.equal(splitPasted('').address, '');
});

test('Viettel Post hiểu phường cũ + quận cũ: điền địa chỉ cũ, đúng mã họ trả', () => {
  const address = '12 ngõ 5 Trần Quốc Hoàn, Nghĩa Đô, Cầu Giấy, Hà Nội';
  const r = readVtpAddress({ address, ra: ra(1, 14, 295), wards });
  assert.equal(r.status, 'ok');
  assert.equal(r.mode, 'old');
  assert.equal(r.region, 'P.Nghĩa Đô, Q.Cầu Giấy, TP.Hà Nội');
  // Danh mục Viettel Post gộp phường cũ Nghĩa Đô vào Phường Ngọc Hà: báo kèm để shop biết.
  assert.equal(r.newPlace, 'Phường Ngọc Hà, TP.Hà Nội');
  assert.equal(r.street, '12 ngõ 5 Trần Quốc Hoàn');
});

test('gõ địa chỉ mới: Viettel Post trả mã phường cũ khác tên, điền phường mới', () => {
  const r = readVtpAddress({ address: '12 ngõ 5 Trần Quốc Hoàn, Phường Nghĩa Đô, Thành phố Hà Nội', ra: ra(1, 14, 297), wards });
  assert.equal(r.status, 'ok');
  assert.equal(r.mode, 'new');
  assert.equal(r.region, 'Phường Nghĩa Đô, TP.Hà Nội');
  assert.equal(r.street, '12 ngõ 5 Trần Quốc Hoàn');
  const s = readVtpAddress({ address: '88 Lê Lợi, Phường Sài Gòn, TP Hồ Chí Minh', ra: ra(2, 43, 772), wards });
  assert.equal(s.region, 'Phường Sài Gòn, TP.Hồ Chí Minh');
  assert.equal(s.street, '88 Lê Lợi');
});

test('không dấu, không dấu phẩy, viết tắt, phường số', () => {
  // Không dấu phẩy: không biết "dinh cong" là phường hay tên phố (ngõ 12 Định Công) → không tự điền, shop xem rồi bấm dùng.
  const a = readVtpAddress({ address: 'so 3 ngo 12 dinh cong hoang mai ha noi', ra: ra(1, 4, 74), wards });
  assert.equal(a.status, 'guess');
  assert.equal(a.region, '');
  assert.equal(a.guessRegion, 'P.Định Công, Q.Hoàng Mai, TP.Hà Nội');
  assert.equal(a.street, 'so 3 ngo 12 dinh cong hoang mai');
  const b = readVtpAddress({ address: '45 Lê Thánh Tôn, P.Bến Nghé, Q.1, TP.HCM', ra: ra(2, 43, 772), wards });
  assert.equal(b.region, 'P.Bến Nghé, Q.1, TP.Hồ Chí Minh');
  assert.equal(b.street, '45 Lê Thánh Tôn');
  const c = readVtpAddress({ address: '12 Nguyễn Thị Minh Khai, phường 2, quận 3, hcm', ra: ra(2, 34, 665), wards });
  assert.equal(c.region, 'P.02, Q.3, TP.Hồ Chí Minh');
  assert.equal(c.street, '12 Nguyễn Thị Minh Khai');
  const d = readVtpAddress({ address: 'thôn 3 xã Ea Kao, Buôn Ma Thuột, Đắk Lắk', ra: ra(45, 515, 9218), wards });
  assert.equal(d.region, 'X.Ea Kao, TP.Buôn Ma Thuột, T.Đăk Lăk');
  assert.equal(d.street, 'thôn 3');
  const e = readVtpAddress({ address: 'Km 5 ĐT 741, xã Tân Thành, Đồng Xoài, Bình Phước', ra: ra(48, 547, 9591), wards });
  assert.equal(e.region, 'X.Tân Thành, TP.Đồng Xoài, T.Bình Phước');
  assert.equal(e.street, 'Km 5 ĐT 741');
});

test('phường số phải có chữ "phường/P" đi kèm, số nhà trùng số phường không tính', () => {
  const r = readVtpAddress({ address: '2 Nguyễn Thị Minh Khai, quận 3, hcm', ra: ra(2, 34, 665), wards });
  assert.equal(r.status, 'guess');
  assert.equal(r.region, '');
  assert.equal(r.street, '2 Nguyễn Thị Minh Khai');
});

test('Viettel Post đoán phường mà chữ dán không có tên phường đó: không điền', () => {
  const r = readVtpAddress({ address: '12 Lê Lợi, Quận 1, HCM', ra: ra(2, 43, 772), wards });
  assert.equal(r.status, 'guess');
  assert.equal(r.region, '');
  // Số nhà vẫn trả về (bỏ quận/tỉnh) để shop khỏi gõ lại.
  assert.equal(r.street, '12 Lê Lợi');
  assert.match(r.message, /P\.Bến Nghé, Q\.1, TP\.Hồ Chí Minh/);
});

test('tên đường chứa tên phường, tên quận cũ trùng tên phường mới: không báo xanh nhầm', () => {
  // Thử thật: "Chùa Láng" là tên đường, Viettel Post đọc ra P.Láng Thượng (nay Phường Láng).
  const a = readVtpAddress({ address: '5 Chùa Láng, Đống Đa, Hà Nội', ra: ra(1, 24, 482), wards });
  assert.equal(a.status, 'guess');
  assert.equal(a.region, '');
  assert.equal(a.street, '5 Chùa Láng');
  // "Hoàn Kiếm" ở đây là quận cũ; Viettel Post ra P.Tràng Tiền (nay Phường Hoàn Kiếm), chữ dán không ghi phường này.
  const b = readVtpAddress({ address: '12 Hàng Bài, Hoàn Kiếm, Hà Nội', ra: ra(1, 1, 9), wards });
  assert.equal(b.status, 'guess');
  assert.equal(b.guessRegion, 'P.Tràng Tiền, Q.Hoàn Kiếm, TP.Hà Nội');
  assert.equal(b.street, '12 Hàng Bài');
  // Ghi rõ "phường Hàng Bài" thì Viettel Post ra đúng P.Hàng Bài: xanh, giữ tên đường Hàng Bài.
  const c = readVtpAddress({ address: '12 Hàng Bài, phường Hàng Bài, Hoàn Kiếm, Hà Nội', ra: ra(1, 1, 7), wards });
  assert.equal(c.status, 'ok');
  assert.equal(c.region, 'P.Hàng Bài, Q.Hoàn Kiếm, TP.Hà Nội');
  assert.equal(c.street, '12 Hàng Bài');
  // Ghi "Phường Láng" rõ ràng: xanh, nhưng "Chùa Láng" trong tên đường vẫn giữ.
  const d = readVtpAddress({ address: '5 Chùa Láng, Phường Láng, Hà Nội', ra: ra(1, 24, 482), wards });
  assert.equal(d.status, 'ok');
  assert.equal(d.region, 'Phường Láng, TP.Hà Nội');
  assert.equal(d.street, '5 Chùa Láng');
  // Phường số + quận số, không ghi tỉnh.
  const e = readVtpAddress({ address: '123 Trần Hưng Đạo, Phường 1, Quận 5', ra: ra(2, 33, 643), wards });
  assert.equal(e.status, 'ok');
  assert.equal(e.street, '123 Trần Hưng Đạo');
});

test('chỉ hiểu tới quận, hoặc không hiểu gì', () => {
  const a = readVtpAddress({ address: 'Quận 1, HCM', ra: ra(2, 43, null), wards });
  assert.equal(a.status, 'none');
  assert.equal(a.message, 'Viettel Post chỉ hiểu tới Q.1, TP.Hồ Chí Minh, thiếu phường / xã');
  assert.equal(a.street, '');
  const b = readVtpAddress({ address: 'gần chợ Bến Thành nha shop', ra: null, wards });
  assert.equal(b.status, 'none');
  assert.equal(b.region, '');
  assert.equal(b.street, 'gần chợ Bến Thành nha shop');
});

test('tên phường cùng tên đường ở giữa không bị cắt khỏi số nhà', () => {
  assert.equal(
    streetOf('12 Nghĩa Đô Plaza, ngõ 3, Nghĩa Đô, Cầu Giấy, Hà Nội', [
      { name: 'P.Nghĩa Đô', level: 'ward' },
      { name: 'Q.Cầu Giấy', level: 'district' },
      { name: 'TP.Hà Nội', level: 'province' }
    ]),
    '12 Nghĩa Đô Plaza, ngõ 3'
  );
});

test('tên đường trùng tên phường (Phố Huế, Hàng Bài) không bị cắt mất', () => {
  const units = (ward, district) => [
    { name: ward, level: 'ward' },
    { name: district, level: 'district' },
    { name: 'TP.Hà Nội', level: 'province' }
  ];
  assert.equal(streetOf('Số 5, Ngõ 10, Phố Huế, Hai Bà Trưng, HN', units('P.Phố Huế', 'Q.Hai Bà Trưng')), 'Số 5, Ngõ 10, Phố Huế');
  assert.equal(streetOf('12 Hàng Bài, Hoàn Kiếm, Hà Nội', units('P.Hàng Bài', 'Q.Hoàn Kiếm')), '12 Hàng Bài');
  // Có chữ "phường" thì chắc là phường: bỏ.
  assert.equal(streetOf('12 Hàng Bài, phường Hàng Bài, Hoàn Kiếm, Hà Nội', units('P.Hàng Bài', 'Q.Hoàn Kiếm')), '12 Hàng Bài');
});

test('ghi chú trong ngoặc hoặc sau tên tỉnh không làm hỏng số nhà', () => {
  const units = [
    { name: 'P.Bến Nghé', level: 'ward' },
    { name: 'Q.1', level: 'district' },
    { name: 'TP.Hồ Chí Minh', level: 'province' }
  ];
  assert.equal(streetOf('10 Hai Bà Trưng, Bến Nghé, Q.1, TP Hồ Chí Minh (giao giờ hành chính)', units), '10 Hai Bà Trưng');
  assert.equal(streetOf('10 Hai Bà Trưng, Bến Nghé, Q.1, TP Hồ Chí Minh giao giờ hành chính', units), '10 Hai Bà Trưng');
});

function fakeStore(conn) {
  return { get: () => conn, set() {} };
}

test('vtpParseAddress: gửi đúng địa chỉ (đã bỏ tên, SĐT) cho Viettel Post, chỉ hỏi cước', async () => {
  const calls = [];
  const call = async (store, userId, method, p, body) => {
    calls.push({ method, p, body });
    return { http: 200, json: { SENDER_ADDRESS: {}, RECEIVER_ADDRESS: ra(1, 14, 295), RESULT: [] } };
  };
  const store = fakeStore({ siteToken: 't', sender: { address: '1 Cầu Giấy, Hà Nội' } });
  const r = await vtpParseAddress(store, 'u1', 'Lan Anh 0905 123 456, 12 ngõ 5 Trần Quốc Hoàn, Nghĩa Đô, Cầu Giấy, Hà Nội', { wards, call });
  assert.equal(calls.length, 1);
  assert.equal(calls[0].p, '/v2/order/getPriceAllNlp');
  assert.equal(calls[0].body.RECEIVER_ADDRESS, '12 ngõ 5 Trần Quốc Hoàn, Nghĩa Đô, Cầu Giấy, Hà Nội');
  assert.equal(r.ok, true);
  assert.equal(r.phone, '0905123456');
  assert.equal(r.region, 'P.Nghĩa Đô, Q.Cầu Giấy, TP.Hà Nội');
});

test('vtpParseAddress: danh mục chưa có mã phường thì hỏi tên phường cũ theo quận', async () => {
  const empty = { get: async () => null, lookup: () => null };
  const call = async (store, userId, method, p) => {
    if (p.startsWith('/v2/categories/listWards?districtId=14')) {
      return { http: 200, json: { data: [{ WARDS_ID: 295, WARDS_NAME: 'PHƯỜNG NGHĨA ĐÔ', DISTRICT_ID: 14 }] } };
    }
    return { http: 200, json: { RECEIVER_ADDRESS: ra(1, 14, 295) } };
  };
  const store = fakeStore({ siteToken: 't', sender: { address: 'x' } });
  const r = await vtpParseAddress(store, 'u1', '12 Trần Quốc Hoàn, Nghĩa Đô, Cầu Giấy, Hà Nội', { wards: empty, call });
  assert.equal(r.status, 'ok');
  assert.equal(r.region, 'P.Nghĩa Đô, Q.Cầu Giấy, TP.Hà Nội');
  assert.equal(r.newPlace, 'Phường Ngọc Hà, TP.Hà Nội');
});

test('vtpParseAddress: chưa kết nối, lỗi mạng, Viettel Post báo lỗi', async () => {
  const noConn = await vtpParseAddress(fakeStore(null), 'u1', '12 Lê Lợi');
  assert.deepEqual(noConn, { ok: false, error: 'Chưa kết nối Viettel Post' });
  const store = fakeStore({ siteToken: 't', sender: { address: 'x' } });
  const down = await vtpParseAddress(store, 'u1', '12 Lê Lợi, Huế', { call: async () => ({ http: 0, json: null, text: 'Viettel Post không phản hồi' }) });
  assert.deepEqual(down, { ok: false, error: 'Viettel Post không phản hồi' });
  const priceErr = await vtpParseAddress(store, 'u1', 'gần chợ Bến Thành', {
    call: async () => ({ http: 200, json: { status: 200, error: true, message: 'Price does not apply to this itinerary!' } })
  });
  assert.equal(priceErr.ok, true);
  assert.equal(priceErr.status, 'none');
});
