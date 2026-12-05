// Từ 7/12/2026 Viettel Post mã hoá (ẩn) SĐT, địa chỉ, tiền thu hộ khi hiển thị. Nếu webhook cũng gửi giá trị đã ẩn
// thì app vẫn phải cập nhật trạng thái bình thường và không đoán sai tiền thu hộ.
import test from 'node:test';
import assert from 'node:assert/strict';
import { parseVtpWebhook, addVtpHint } from '../vtp.js';

test('webhook có tiền thu hộ bị ẩn vẫn đọc được trạng thái, COD coi như không biết', () => {
  for (const masked of ['***', '1.2**.000', '******']) {
    const h = parseVtpWebhook({ DATA: { ORDER_NUMBER: '123', ORDER_STATUS: 200, STATUS_NAME: 'Đã lấy hàng', MONEY_COLLECTION: masked, EMPLOYEE_PHONE: '09******12' } });
    assert.equal(h.code, '123');
    assert.equal(h.status, 200);
    assert.equal(h.statusName, 'Đã lấy hàng');
    assert.equal(h.cod, null);
  }
});

test('COD bị ẩn không chặn gợi ý vận đơn cho lần tạo chưa rõ', () => {
  const now = Date.now();
  const state = { orders: [{ id: 'a', ship: { vtpKind: 'unknown', vtpAttempt: { id: 'x', at: now - 1000, cod: 250000 } } }] };
  const hint = parseVtpWebhook({ ORDER_NUMBER: '999', MONEY_COLLECTION: '***' });
  assert.deepEqual(addVtpHint(state, hint, now), ['a']);
});
