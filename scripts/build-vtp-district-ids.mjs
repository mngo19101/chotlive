/**
 * Tạo vtp-district-ids.js: mã quận/huyện CŨ của Viettel Post → tên quận/huyện trong danh mục của app
 * (public/js/vtp-address-old.js). Viettel Post đọc địa chỉ chữ (getPriceAllNlp) rồi trả DISTRICT_ID cũ;
 * bảng này đổi mã đó ra đúng tên app dùng. Quận/huyện cũ đã đóng băng từ 1/7/2025 nên chỉ cần tạo một lần.
 *
 * Lấy danh sách bằng token Partner của một shop đã kết nối: /v2/categories/listDistrict?provinceId=-1.
 * Chạy: node scripts/build-vtp-district-ids.mjs <thư mục data có vtp-connections.json> [userId]
 */
import fs from 'node:fs';
import { createVtpStore, vtpCall } from '../vtp.js';
import { vtpOldDistrictsOf, oldKey } from '../public/js/vtp-address-old.js';

const dir = process.argv[2] || 'data';
const store = createVtpStore(dir);
const all = JSON.parse(fs.readFileSync(`${dir}/vtp-connections.json`, 'utf8'));
const userId = process.argv[3] || Object.keys(all).find((k) => all[k]?.siteToken);
if (!userId) throw new Error('Không có shop nào đã kết nối Viettel Post trong ' + dir);

const r = await vtpCall(store, userId, 'GET', '/v2/categories/listDistrict?provinceId=-1');
const list = r.json?.data;
if (!Array.isArray(list) || list.length < 700) throw new Error(`Danh sách quận/huyện lạ: HTTP ${r.http}`);

const kind = (s) => {
  const n = String(s).normalize('NFD').replace(/[̀-ͯ]/g, '').replace(/[đĐ]/g, 'd').toLowerCase();
  if (/^(quan|q\.)/.test(n)) return 'q';
  if (/^(huyen|h\.)/.test(n)) return 'h';
  if (/^(thi xa|tx\.)/.test(n)) return 'tx';
  if (/^(thanh pho|tp\.)/.test(n)) return 'tp';
  return '';
};

const rows = [];
const missing = [];
for (const d of list.sort((a, b) => a.DISTRICT_ID - b.DISTRICT_ID)) {
  const names = vtpOldDistrictsOf(d.PROVINCE_ID);
  // Danh mục app chép cả tên gõ lặp tiền tố của Viettel Post ("H.Huỵên Tam Đảo", "H.Thi Xã Phú Thọ"): bỏ tiền tố hai lần.
  const deep = (s) => oldKey(oldKey(s));
  let same = names.filter((n) => oldKey(n) === oldKey(d.DISTRICT_NAME));
  if (!same.length) same = names.filter((n) => deep(n) === deep(d.DISTRICT_NAME));
  const hit = same.length === 1 ? same[0] : same.find((n) => kind(n) === kind(d.DISTRICT_NAME));
  if (!hit) missing.push(`${d.DISTRICT_ID} ${d.PROVINCE_ID} ${d.DISTRICT_NAME}`);
  rows.push(`${d.DISTRICT_ID}:${d.PROVINCE_ID}:${hit || ''}`);
}

const head = `/**
 * Mã quận/huyện CŨ của Viettel Post → tên trong danh mục app (public/js/vtp-address-old.js).
 * Tạo bằng scripts/build-vtp-district-ids.mjs từ /v2/categories/listDistrict?provinceId=-1 (ngày ${new Date().toISOString().slice(0, 10)}).
 * Mỗi mục "mã quận:mã tỉnh cũ:tên"; tên rỗng là quận Viettel Post còn giữ mà danh mục app không có.
 */
`;
const body = `const RAW = ${JSON.stringify(rows.join(';'))};

let map = null;

/** { provinceId, name } của một DISTRICT_ID cũ, hoặc null. */
export function vtpOldDistrictById(id) {
  if (!map) {
    map = new Map();
    for (const item of RAW.split(';')) {
      const [d, p, ...rest] = item.split(':');
      map.set(Number(d), { provinceId: Number(p), name: rest.join(':') });
    }
  }
  return map.get(Number(id)) || null;
}
`;
fs.writeFileSync(new URL('../vtp-district-ids.js', import.meta.url), head + body);
console.log(`${list.length} quận/huyện, ${list.length - missing.length} khớp danh mục app, thiếu ${missing.length}`);
for (const m of missing) console.log('  thiếu:', m);
