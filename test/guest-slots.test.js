import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createGuestSlots } from '../server/guest-slots.js';

test('chỗ cho kết nối chưa đăng nhập: giới hạn mỗi IP và cả server, trả chỗ một lần', () => {
  const slots = createGuestSlots({ perIp: 2, total: 3 });
  const a1 = slots.hold('a');
  const a2 = slots.hold('a');
  assert.ok(a1 && a2);
  assert.equal(slots.hold('a'), null, 'IP a đủ chỗ');
  const b1 = slots.hold('b');
  assert.ok(b1);
  assert.equal(slots.hold('c'), null, 'cả server đủ chỗ');
  a1();
  a1();
  assert.equal(slots.count, 2, 'trả chỗ hai lần chỉ tính một');
  assert.equal(slots.countFor('a'), 1);
  assert.ok(slots.hold('c'));
  a2();
  b1();
  assert.equal(slots.countFor('a'), 0);
  assert.equal(slots.count, 1);
});
