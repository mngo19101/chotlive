import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import * as price from '../public/js/price.js';
import { summarizeGroup } from '../public/js/vtp-export.js';

const { isOnlyCodes, parsePrice } = price;
const parseMoneyInput = (text) => price.parseMoneyInput(text);

test('"L40" (lấy 40) là giá 40.000, "sl40"/"xl40" dính liền cũng là giá', () => {
  for (const [text, v] of [['L40', 40000], ['l40', 40000], ['chốt L40', 40000], ['L 40', 40000], ['L150k', 150000], ['sl40', 40000], ['xl40', 40000]])
    assert.equal(parsePrice(text), v, text);
  for (const text of ['L40', 'L 40', 'L40, L50']) assert.equal(isOnlyCodes(text), true, text);
});

test('số lượng ngay sau giá không làm mất giá: "L40 2 cái" vẫn là 40.000', () => {
  for (const [text, v] of [['L40 2 cái', 40000], ['L40 2', 40000], ['150 2 cái', 150000], ['chốt 150 2 cái', 150000], ['2 150', 150000],
    // Phần lẻ sau "tr", "triệu", "củ" vẫn đọc như cũ.
    ['1tr2', 1200000], ['1tr 2', 1200000], ['1 triệu 2', 1200000], ['1 tr 2', 1200000], ['1 củ 5', 1500000], ['1tr 2 cái', 1000000]])
    assert.equal(parsePrice(text), v, text);
});

test('chỉ ghi mã mới tính là chốt đơn, có số thôi thì không', () => {
  for (const text of ['280', 'mã 150, 180', '150k', 'Mã 120 và 180']) assert.equal(isOnlyCodes(text), true, text);
  for (const text of ['Mã 130 giá sao', '35 tuổi', 'Cho em xem mã 25 với', '0905123456', 'sz 38 mã 250', '', 'hello'])
    assert.equal(isOnlyCodes(text), false, text);
});

// BL-12: bộ vector dùng chung. Android (LogicTest.kt) và iOS (PriceParserTests.swift) giữ đúng danh sách này.
const PRICE_VECTORS = [
  ['chốt mã 150 sđt 0912 345 678', 150000],
  ['lấy 150 0912.345.678', 150000],
  ['150 sđt 0912-345-678', 150000],
  ['sđt 098.812.3456 lấy 250', 250000],
  ['0988 123 456 mã 99', 99000],
  ['024 3826 1234 mã 120', 120000],
  ['+84 912 345 678 mã 150', 150000],
  ['0912345678 150', 150000],
  ['0912 345 678', null],
  ['2.500k', 2500000],
  ['1,200k', 1200000],
  ['1.5k', 1500],
  ['150k', 150000],
  ['150 k', 150000],
  ['1.5tr', 1500000],
  ['150,000', 150000],
  ['150.000đ', 150000],
  ['1.200.000', 1200000],
  ['1,5tr', 1500000],
  ['Chốt 120 với 180', 180000],
  ['lấy 2 cái 150', 150000],
  ['mã 090 150 180', 180000],
  ['cho em xin giá', null],
  ['1 triệu 2', 1200000],
  ['1 triệu 250', 1250000],
  ['1tr 2 cái', 1000000],
  ['1tr 200k', 1000000],
  ['giá 1 triệu.', 1000000],
  ['', null],
];

test('BL-12: số điện thoại không thành giá, nhóm nghìn kèm k nhân đủ', () => {
  for (const [text, price] of PRICE_VECTORS) assert.equal(parsePrice(text), price, text);
});

// Size và số lượng không phải giá. Android (LogicTest.kt) và iOS (PriceParserTests.swift) giữ đúng danh sách này.
const SIZE_QTY_VECTORS = [
  ['size 38 0912 345 678', null],
  ['size 38', null],
  ['sz 38 mã 250', 250000],
  ['size: 40 lấy 150', 150000],
  ['lấy 2 cái', null],
  ['chốt 2 cái 150', 150000],
  ['lấy 2 cái 150', 150000],
  ['sl 2', null],
  ['số lượng: 3 mã 120', 120000],
  ['50 kg', null],
  ['nặng 50 kg mã 199', 199000],
  ['mã 99 bộ đồ', 99000],
  ['150 cái', 150000],
  ['38', 38000],
];

test('size và số lượng không thành giá', () => {
  for (const [text, price] of SIZE_QTY_VECTORS) assert.equal(parsePrice(text), price, text);
});

// Chữ dính liền số, "x" số lượng, số 4 chữ số, số điện thoại thiếu số. Android (LogicTest.kt) và iOS (PriceParserTests.swift) giữ đúng danh sách này.
const CODE_VECTORS = [
  ['150kx2', 150000],
  ['150x2', 150000],
  ['150kx 2', 150000],
  ['mã150', 150000],
  ['ma150', 150000],
  ['m150', 150000],
  ['m39', 39000],
  ['x40', 40000],
  ['a12', 12000],
  ['sl40', 40000],
  ['xl40', 40000],
  ['size38', 38000],
  ['8h30', null],
  ['1m2', null],
  ['1500', 1500000],
  ['1200', 1200000],
  ['1.500', 1500000],
  ['9999', 9999000],
  ['12000', 12000],
  ['0912 345 67', null],
  ['0912 345 67 150', 150000],
  ['0912', null],
  ['ngày 29/11/2026 lấy 150', 150000],
  ['x2', null],
  ['s2', null],
  ['x 2', null],
  ['mã 5', 5000],
  ['29/11', null],
  ['5/12', null],
  ['29/11 lấy 150', 150000],
  ['120/180', 180000],
];

test('chữ dính liền số là mã, "x2" sau giá là số lượng, 1500 là 1,5 triệu, số điện thoại thiếu số không thành giá', () => {
  for (const [text, price] of CODE_VECTORS) assert.equal(parsePrice(text), price, text);
  for (const text of ['m39', 'mã150', 'm39 m40', '150kx2', '150kx 2', 'x40']) assert.equal(isOnlyCodes(text), true, text);
  for (const text of ['0912 345 67', 'e 150', 'x2', 's2', '29/11']) assert.equal(isOnlyCodes(text), false, text);
  assert.equal(isOnlyCodes('x2 350k'), true);
  const info = (text) => price.extractProductInfo(text, parsePrice(text));
  assert.equal(info('chốt m39').productName, 'M39');
  // Ô tiền (thu hộ, cọc) vẫn đọc số thuần là đồng.
  assert.equal(parseMoneyInput('1500'), 1500);
  // Ô nhập giá tay: "1500" là 1.500đ, "150" vẫn là 150.000đ.
  assert.equal(price.parsePriceInput('1500', 1000), 1500);
  assert.equal(price.parsePriceInput('9999', 1000), 9999);
  assert.equal(price.parsePriceInput('150', 1000), 150000);
});

// Bao nhiêu chữ dính liền số cũng là mã, trừ số 0 đứng đầu sau 2 chữ trở lên và tên được tag.
// Android (LogicTest.kt) và iOS (PriceParserTests.swift) giữ đúng danh sách này.
const MULTI_LETTER_VECTORS = [
  ['cb200', 200000],
  ['CB200', 200000],
  ['chốt cb200', 200000],
  ['cb200k', 200000],
  ['xxl150', 150000],
  ['Hc19', 19000],
  ['chốt200', 200000],
  ['chốt5', 5000],
  ['ma5', 5000],
  ['cb5', null],
  ['mix2', null],
  ['cb20 cái', null],
  ['2kg50', null],
  ['size 38', null],
  ['sl:2', null],
  ['Mh01', null],
  ['VE01', null],
  ['B03', 3000],
  ['@maily3983', null],
  ['@ngoc_anh95', null],
  ['@m55 dài k c', null],
  ['@30', 30000],
  ['@@ÁNH1008❤️ 15k', 15000],
];

test('nhiều chữ dính liền số là mã ("cb200"), trừ "MH01" và tên được tag', () => {
  for (const [text, price] of MULTI_LETTER_VECTORS) assert.equal(parsePrice(text), price, text);
  for (const text of ['cb200', 'CB200', 'cb200 cb300', 'size38']) assert.equal(isOnlyCodes(text), true, text);
  for (const text of ['Mh01', 'chốt200', '@maily3983', 'cb5']) assert.equal(isOnlyCodes(text), false, text);
  const name = (text) => price.extractProductInfo(text, parsePrice(text)).productName;
  assert.equal(name('chốt cb200'), 'Cb200');
  assert.equal(name('chốt áo cb200'), 'Áo cb200');
});

// Chữ dính liền sau số ("30l", "30d", "30f", "30xl"...): bắt giá từ phần số, không đọc nhầm "30trắng"/"30 cuộn" thành triệu hay "50kg" thành giá.
// Android (LogicTest.kt) và iOS (PriceParserTests.swift) giữ đúng danh sách này.
const TRAILING_LETTER_VECTORS = [
  ['30l', 30000],
  ['30L', 30000],
  ['30d', 30000],
  ['30đ', 30000],
  ['30f', 30000],
  ['30F', 30000],
  ['30s', 30000],
  ['30xl', 30000],
  ['chốt 30l', 30000],
  ['lấy 30f', 30000],
  ['30đen', 30000],
  ['30trắng', 30000],
  ['30 cuộn', null],
  ['50kg', null],
  ['lấy 2cái', null],
  ['150.000f', 150000],
  ['2.500l', 2500000],
  ['30lx2', 30000],
  ['2trl', 2000000],
  ['1.5trnha', 1500000],
  ['1tr2l', 1200000],
  ['35tuổi', 35000],
  ['50cm', 50000],
  ['150nha', 150000],
  ['30không', 30000],
  ['12h30', null],
  ['1.5m2', null],
];

test('chữ dính liền sau số vẫn bắt giá ("30l", "30d", "30f")', () => {
  for (const [text, v] of TRAILING_LETTER_VECTORS) assert.equal(parsePrice(text), v, text);
  for (const text of ['30l', '30L', '30d', '30f', '30xl', '30kl', '30l, 40f', '30lx2', '2trl', '1tr2l'])
    assert.equal(isOnlyCodes(text), true, text);
  for (const text of ['30không', '150nha', '150cái', '50kg', '35tuổi', '30đẹp', '50cm', '100ml', '1.5trnha'])
    assert.equal(isOnlyCodes(text), false, text);
  const info = (text) => price.extractProductInfo(text, parsePrice(text));
  assert.equal(info('chốt áo 30l').productName, 'Áo');
  assert.equal(info('chốt áo 150nha').productName, 'Áo');
  assert.equal(info('chốt áo 30lx2').productName, 'Áo');
  assert.equal(info('30lx2').productName, '30lx2');
  assert.equal(info('0912345678 30l').phone, '0912345678');
  assert.equal(info('0912 345 678 30f').phone, '0912345678');
});

test('BL-14a: ô sửa giá món đọc giá như ô Tạo đơn (nhân hệ số, nhận k, nhóm nghìn)', () => {
  for (const [text, v] of [['150', 150000], ['150k', 150000], ['150.000đ', 150000], ['1.5tr', 1500000]])
    assert.equal(price.parsePriceInput(text, 1000), v, text);
  const app = readFileSync(new URL('../public/js/app.js', import.meta.url), 'utf8');
  const handler = app.slice(app.indexOf("e.target.classList.contains('item-edit-price')"));
  assert.match(handler.slice(0, 300), /parsePriceInput\(e\.target\.value, priceOpts\(\)\.multiplier\)/);
});

test('BL-12: số điện thoại viết tách không làm bình luận thành "chỉ ghi mã"', () => {
  for (const text of ['0912 345 678', '0912.345.678', '150 0912 345 678']) assert.equal(isOnlyCodes(text), false, text);
  assert.equal(isOnlyCodes('mã 150'), true);
});

test('BL-13: ô tiền đọc dấu chấm/phẩy là nhóm nghìn, số thuần là đồng', () => {
  const cases = [
    ['150.000', 150000],
    ['150,000', 150000],
    ['150.000đ', 150000],
    ['150 000', 150000],
    ['150000', 150000],
    ['150k', 150000],
    ['150 k', 150000],
    ['2.500k', 2500000],
    ['1.5tr', 1500000],
    ['150', 150],
    ['0', 0],
    ['', null],
    ['   ', null],
    ['-150000', null],
    ['150.5', null],
    ['abc', null],
    ['1e5', null],
  ];
  for (const [text, v] of cases) assert.equal(parseMoneyInput(text), v, JSON.stringify(text));
});

test('BL-13: gõ "150.000" vào ô COD cho thu hộ 150.000đ, không phải 17.150đ', () => {
  const order = {
    id: 'o1',
    uniqueId: 'lan.anh',
    status: 'new',
    items: [{ name: 'Mã 24', price: 150000, qty: 1 }],
    ship: { state: 'ready', pay: 'cod', payer: 'receiver', codOverride: parseMoneyInput('150.000') },
  };
  assert.equal(summarizeGroup({ orders: [order], customer: {} }).cod, 150000);
});

test('BL-13: ô COD và tiền cọc trên web là ô chữ, để trình duyệt không tự đọc "150.000" thành 150', () => {
  const html = readFileSync(new URL('../public/index.html', import.meta.url), 'utf8');
  for (const id of ['ship-cod', 'ship-deposit']) {
    const tag = html.match(new RegExp(`<input[^>]*id="${id}"[^>]*>`))?.[0] || '';
    assert.match(tag, /type="text"/, id);
  }
  const app = readFileSync(new URL('../public/js/app.js', import.meta.url), 'utf8');
  assert.match(app, /const moneyInput = \(el\) => parseMoneyInput\(el\.value\);/);
});

test('số lượng luôn là 1 như app iPhone/Android, chỉ lấy giá: "lấy 2 cái 150" là 1 cái 150k', () => {
  const qty = (text) => price.extractProductInfo(text, parsePrice(text)).quantity;
  for (const text of ['chốt 99', 'chốt 5', 'mua 45k', 'chốt 2 cái 99', 'lấy 2 cái 150', 'chốt 2cái 99', 'chốt 2 áo 150k', 'chốt 2 99k',
    '2 cái 150', '150 2 cái', 'L40 2 cái', '350k x2', '350k x 3', '150kx2', 'x2 350k', 'mix2 150k'])
    assert.equal(qty(text), 1, text);
  for (const [text, v] of [['lấy 2 cái 150', 150000], ['150kx2', 150000], ['350k x 3', 350000]]) assert.equal(parsePrice(text), v, text);
});

test('tên món: số sau "mã" giữ lại làm tên, giá có dấu vẫn được bỏ khỏi tên', () => {
  const name = (text) => price.extractProductInfo(text, parsePrice(text)).productName;
  assert.equal(name('Chốt mã 268'), 'Mã 268');
  assert.equal(name('chốt mã 15 giá 250k'), 'Mã 15');
  assert.equal(name('đầm hoa 350 size L'), 'Đầm hoa size L');
  assert.equal(name('chốt áo 150k'), 'Áo');
  assert.equal(name('chốt áo 1 triệu 2'), 'Áo');
  assert.equal(name('váy 150.000đ'), 'Váy');
});

test('in tem trên web đọc lại số lượng từ nội dung bình luận, không tin số lượng đã lưu', () => {
  const src = readFileSync(new URL('../public/js/app.js', import.meta.url), 'utf8');
  const body = src.slice(src.indexOf('function printSingleComment'), src.indexOf('async function handlePrintOrder'));
  assert.match(body, /qty: extractProductInfo\(/);
  assert.doesNotMatch(body, /qty: c\.qty/);
});
