/**
 * Dán địa chỉ khách gửi → Viettel Post tự tìm phường/tỉnh.
 *
 * App gửi nguyên đoạn shop dán. Máy chủ tách số điện thoại ra (trên máy, không cần mạng), gửi phần địa chỉ
 * cho Viettel Post đọc bằng getPriceAllNlp (chỉ hỏi cước, không tạo đơn), rồi đọc RECEIVER_ADDRESS họ trả:
 * PROVINCE_ID · DISTRICT_ID · WARD_ID theo địa giới CŨ (thử thật ngày 02/12/2026: kể cả khi gõ địa chỉ mới,
 * họ vẫn trả mã phường cũ). Mã được đổi ra đúng tên trong danh mục Viettel Post của app.
 *
 * Phường/tỉnh chỉ lấy từ câu trả lời của Viettel Post, không đoán. Chỉ báo "hiểu" (ô xanh) khi tên phường
 * Viettel Post trả về có trong chữ shop dán, kèm quận hoặc tỉnh; còn lại báo để shop chọn tay, vì NLP của họ
 * có lúc đọc ra một phường bất kỳ (ví dụ địa chỉ chỉ ghi tới quận).
 */
import { VTP_PROVINCES } from './public/js/vtp-address.js';
import { VTP_OLD_PROVINCES, findVtpOldAddress, findVtpNewAddress, oldKey } from './public/js/vtp-address-old.js';
import { vtpOldDistrictById } from './vtp-district-ids.js';
import { vtpCall } from './vtp.js';

/** Bỏ dấu, chữ thường, chỉ giữ chữ/số cách nhau một dấu cách; "02" = "2". */
export function plain(s) {
  return String(s ?? '')
    .replace(/Ð/g, 'Đ')
    .normalize('NFD')
    .replace(/[̀-ͯ]/g, '')
    .replace(/[đĐ]/g, 'd')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, ' ')
    .replace(/\b0+(\d)/g, '$1')
    .trim();
}

// Số di động 0xxxxxxxxx / +84xxxxxxxxx, số bàn 02xxxxxxxxx; được viết tách bằng dấu cách, chấm, gạch.
const PHONE_RE = /(?<![\d+])(?:\+84|0)(?:[\s.-]?\d){9,10}(?!\d)/g;

function normPhone(m) {
  let d = m.replace(/\D/g, '');
  if (m.trim().startsWith('+84')) d = '0' + d.slice(2);
  return /^0\d{9}$/.test(d) || /^02\d{9}$/.test(d) ? d : '';
}

const NAME_LINE = /^\s*(?:họ\s*(?:và\s*)?tên|ho\s*(?:va\s*)?ten|tên|ten|người\s*nhận|nguoi\s*nhan|name)\s*[:\-–]/i;
// "ĐT 741" còn là đường tỉnh: nhãn ngắn (đt, dt, tel) phải có dấu hai chấm mới bỏ.
const PHONE_LABEL =
  /(?:^|(?<=[\s,;|(]))(?:(?:số\s*điện\s*thoại|so\s*dien\s*thoai|điện\s*thoại|dien\s*thoai|sđt|sdt|phone|zalo)\s*[:.\-–]?|(?:đt|dt|tel)\s*:)\s*/gi;
const ADDR_LABEL = /(?:^|(?<=[\s,;|(]))(?:địa\s*chỉ|dia\s*chi|đ\/c|đc|dc|add(?:ress)?)\s*(?:nhận(?:\s*hàng)?|nhan(?:\s*hang)?)?\s*[:\-–]\s*/gi;
const tidy = (s) =>
  String(s)
    .replace(/\s*[,;|]+\s*/g, ', ')
    .replace(/\s+/g, ' ')
    .replace(/^[\s,.;:\-–|]+|[\s,.;:\-–|]+$/g, '');

/**
 * Tách đoạn dán: { phone, address }. Dòng "Tên: …" bỏ đi; tên đứng ngay trước số điện thoại
 * ("Lan Anh 0905 123 456, 12 Lê Lợi…") cũng bỏ, vì nó không phải địa chỉ.
 */
export function splitPasted(text) {
  const src = String(text ?? '').slice(0, 2000);
  let phone = '';
  const lines = [];
  for (const raw of src.split(/\r?\n/)) {
    if (NAME_LINE.test(raw)) continue;
    let line = raw;
    const m = [...line.matchAll(PHONE_RE)].find((x) => normPhone(x[0]));
    if (m) {
      if (!phone) phone = normPhone(m[0]);
      const before = tidy(line.slice(0, m.index).replace(PHONE_LABEL, ' '));
      const after = tidy(line.slice(m.index + m[0].length));
      // Trước số là vài chữ không có số (tên người), sau số còn địa chỉ: bỏ phần trước.
      const looksName = before && !/\d/.test(before) && before.split(/\s+/).length <= 5;
      line = after && /\p{L}/u.test(after) && looksName ? after : [before, after].filter(Boolean).join(', ');
    }
    line = line.replace(PHONE_RE, ' ').replace(PHONE_LABEL, ' ').replace(ADDR_LABEL, ' ');
    line = tidy(line);
    if (line) lines.push(line);
  }
  return { phone, address: tidy(lines.join(', ')) };
}

// Cách viết tắt hay gặp của tỉnh/thành (đã bỏ dấu).
const PROVINCE_ALIASES = {
  'ho chi minh': ['hcm', 'tphcm', 'hcmc', 'sai gon', 'saigon', 'sg'],
  'ha noi': ['hn', 'hanoi'],
  'da nang': ['danang'],
  'hai phong': ['haiphong'],
  'can tho': ['cantho'],
  'thua thien hue': ['hue'],
  hue: ['thua thien hue'],
  'ba ria vung tau': ['vung tau', 'brvt']
};
const PREFIXES = ['phuong', 'p', 'f', 'xa', 'x', 'thi tran', 'tt', 'dac khu', 'quan', 'q', 'huyen', 'h', 'thi xa', 'tx', 'thanh pho', 'tp', 'tinh', 't'];
const NUM_PREFIX = { ward: ['phuong', 'p', 'f'], district: ['quan', 'q'] };

/** Tên lõi của một đơn vị: bỏ tiền tố cấp (kể cả tên gõ lặp "H.Huỵên Tam Đảo"). */
function cores(name) {
  const a = plain(oldKey(name));
  const b = plain(oldKey(a));
  return [...new Set([a, b].filter(Boolean))];
}

const LEVEL_PREFIX = {
  ward: ['phuong', 'p', 'f', 'xa', 'x', 'thi tran', 'tt', 'dac khu'],
  district: ['quan', 'q', 'huyen', 'h', 'thi xa', 'tx', 'thanh pho', 'tp']
};

/** Các phần của đoạn địa chỉ, ngăn bởi dấu phẩy, chấm phẩy, xuống dòng, " - "; ghi chú trong ngoặc bỏ đi. */
export function segmentsOf(address) {
  return String(address ?? '')
    .replace(/\([^)]*\)/g, ' ')
    .split(/[,;|\n]|\s[-–]\s/)
    .map(plain)
    .filter(Boolean);
}

/**
 * Đoạn dán có ghi đơn vị này không. Chỉ tính khi có tiền tố cấp đi kèm ("phường Láng", "P.Bến Nghé", "xã Ea Kao")
 * hoặc tên đứng riêng thành một phần ("…, Nghĩa Đô, Cầu Giấy, …"): "Chùa Láng" là tên đường, không phải Phường Láng.
 * Tên là số ("P.02", "Q.3") phải có tiền tố. `notBare`: tên trần không tính (tên phường mới trùng tên quận cũ
 * "Hoàn Kiếm" thì "…, Hoàn Kiếm, Hà Nội" là quận, không phải Phường Hoàn Kiếm).
 */
function said(segs, name, level, notBare = []) {
  for (const c of cores(name)) {
    const numeric = /^\d+$/.test(c);
    for (const seg of segs) {
      const s = ` ${seg} `;
      for (const p of LEVEL_PREFIX[level]) {
        if (s.includes(` ${p} ${c} `) || (numeric && s.includes(` ${p}${c} `))) return true;
      }
      if (!numeric && seg === c && !notBare.includes(c)) return true;
    }
  }
  return false;
}

function provinceKeys(name) {
  const out = new Set();
  for (const c of cores(name)) {
    out.add(c);
    for (const a of PROVINCE_ALIASES[c] || []) out.add(a);
  }
  return [...out];
}

const mentionsProvince = (textKey, name) => provinceKeys(name).some((k) => textKey.includes(` ${k} `));

// Chữ chung của số nhà, không phải tên đường: "Số 5, Ngõ 10" chưa có tên đường nào.
const GENERIC = new Set(
  'so ngo ngach hem kiet duong pho to thon ap xom khu lo can phong tang nha toa chung cu km doi ban buon khom cum day block'.split(' ')
);

/**
 * Số nhà, tên đường: đoạn địa chỉ bỏ dần từ cuối các phần là tên phường/quận/tỉnh Viettel Post hiểu,
 * cả khi không có dấu phẩy ("so 3 ngo 12 dinh cong hoang mai ha noi"). Ghi chú trong ngoặc bỏ đi.
 * Tên có tiền tố ("P.Bến Nghé", "Quận 1", "TP HCM") luôn bỏ. Tên trần ("Phố Huế", "Hàng Bài") hay cũng là tên
 * đường, nên chỉ bỏ khi phía trước còn một tên đường thật: "Số 5, Ngõ 10, Phố Huế" giữ nguyên "Phố Huế".
 */
export function streetOf(address, names) {
  const src = String(address ?? '').replace(/\([^)]*\)/g, ' ');
  const prefixed = new Set(['viet nam', 'vn', 'vietnam']);
  const bare = new Set();
  const provinceKeySet = new Set();
  for (const { name, level } of names) {
    const list = level === 'province' ? provinceKeys(name) : cores(name);
    for (const c of list) {
      const numeric = /^\d+$/.test(c);
      if (!numeric) bare.add(c);
      if (level === 'province') provinceKeySet.add(c);
      for (const p of numeric ? NUM_PREFIX[level] || [] : PREFIXES) {
        prefixed.add(`${p} ${c}`);
        if (level === 'province') provinceKeySet.add(`${p} ${c}`);
        if (numeric) prefixed.add(`${p}${c}`);
      }
    }
  }
  const words = [...src.matchAll(/[\p{L}\p{N}]+/gu)].map((m) => ({ at: m.index, len: m[0].length, k: plain(m[0]) }));
  // Từ thứ i mở đầu một phần mới (sau dấu phẩy, chấm phẩy, xuống dòng, " - ").
  const segStart = words.map((w, i) => i === 0 || /[,;|\n]|\s[-–]\s/.test(src.slice(words[i - 1].at + words[i - 1].len, w.at)));
  const realWordBefore = (end) => words.slice(0, end).some((w) => /^[a-z]{2,}$/.test(w.k) && !GENERIC.has(w.k));
  const keyAt = (end, n) => words.slice(end - n, end).map((w) => w.k).join(' ');
  // Tên trần chỉ bỏ khi đứng riêng một phần ("…, Nghĩa Đô, …"), hoặc là tỉnh ở cuối cùng ("… hoang mai ha noi").
  const wholePart = (end, n, k) =>
    (segStart[end - n] && (end === words.length || segStart[end])) || (end === words.length && provinceKeySet.has(k));

  const stripFrom = (start) => {
    let end = start;
    for (;;) {
      let cut = 0;
      for (let n = Math.min(8, end); n >= 1; n--) {
        const k = keyAt(end, n);
        if (prefixed.has(k) || (bare.has(k) && wholePart(end, n, k) && realWordBefore(end - n))) {
          cut = n;
          break;
        }
      }
      if (!cut) break;
      end -= cut;
    }
    return end;
  };

  let end = stripFrom(words.length);
  if (end === words.length) {
    // Còn chữ thừa sau tên tỉnh ("…, TP Hồ Chí Minh giao giờ HC"): cắt từ chỗ tên tỉnh cuối cùng.
    for (let e = words.length - 1; e >= 1 && end === words.length; e--) {
      for (let n = Math.min(8, e); n >= 1; n--) {
        if (provinceKeySet.has(keyAt(e, n))) {
          const s = stripFrom(e);
          if (s < e) end = s;
          break;
        }
      }
    }
  }
  if (end === words.length) return tidy(src);
  return end ? tidy(src.slice(0, words[end].at)) : '';
}

/**
 * Đọc câu trả lời của Viettel Post cho đoạn dán. Thuần, không gọi mạng (để kiểm thử).
 * ra: RECEIVER_ADDRESS họ trả (null khi họ báo lỗi). wards: danh mục phường (createVtpWardCatalog).
 * oldWardName: tên phường cũ lấy từ /v2/categories/listWards khi danh mục không có mã này.
 * Trả { status: 'ok' | 'guess' | 'none', mode, region, place, newPlace, street, message }.
 */
export function readVtpAddress({ address, ra, wards, oldWardName = '' }) {
  const textKey = ` ${plain(address)} `;
  // Không điền khu vực, nhưng vẫn trả phần số nhà để shop khỏi gõ lại (bỏ quận/tỉnh Viettel Post nhận ra ở cuối).
  const none = (message, strip = []) => ({ status: 'none', street: streetOf(address, strip), region: '', mode: '', place: '', newPlace: '', message });
  if (!ra || !Number(ra.PROVINCE_ID)) return none('Viettel Post chưa nhận ra phường / tỉnh');

  const hit = ra.WARD_ID != null ? wards?.lookup?.(ra.WARD_ID) : null;
  const oldProv = VTP_OLD_PROVINCES.find(([id]) => id === Number(ra.PROVINCE_ID));
  const dist = vtpOldDistrictById(ra.DISTRICT_ID);
  const distName = dist && oldProv && dist.provinceId === oldProv[0] ? dist.name : '';
  const wardOldName = hit ? hit.oldWard : oldWardName;

  // Địa chỉ cũ đúng mã Viettel Post trả (tỉnh, quận, phường cũ), tên theo danh mục app.
  const old = oldProv && distName && wardOldName ? findVtpOldAddress({ province: oldProv[1], district: distName, ward: wardOldName }) : null;
  // Phường mới tương ứng: theo danh mục phường của chính Viettel Post, không có thì theo danh mục app.
  let nw = null;
  if (hit?.ward) {
    const p = VTP_PROVINCES.find(([id]) => id === Number(hit.provinceId));
    nw = p ? findVtpNewAddress({ province: p[1], ward: hit.ward }) : null;
  }
  if (!nw && old?.newWard) nw = { province: old.newProvince, ward: old.newWard };

  const provNames = [oldProv?.[1], nw?.province, old?.province].filter(Boolean);
  const segs = segmentsOf(address);
  // Tên quận cũ, tên tỉnh viết trần là quận/tỉnh, không phải phường trùng tên.
  const notBare = [...(old ? cores(old.district) : distName ? cores(distName) : []), ...provNames.flatMap(cores)];
  const provSaid = provNames.some((n) => mentionsProvince(textKey, n));
  const distSaid = !!old && said(segs, old.district, 'district');
  const oldWardSaid = !!old && said(segs, old.ward, 'ward', notBare);
  const newWardSaid = !!nw && said(segs, nw.ward, 'ward', notBare);

  const strip = [
    old && { name: old.ward, level: 'ward' },
    old && { name: old.district, level: 'district' },
    nw && { name: nw.ward, level: 'ward' },
    ...provNames.map((name) => ({ name, level: 'province' }))
  ].filter(Boolean);
  const oldOut = () => ({
    status: 'ok',
    mode: 'old',
    region: [old.ward, old.district, old.province].join(', '),
    place: [old.ward, old.district, old.province].join(', '),
    newPlace: nw ? `${nw.ward}, ${nw.province}` : '',
    street: streetOf(address, strip),
    message: ''
  });
  const newOut = () => ({
    status: 'ok',
    mode: 'new',
    region: `${nw.ward}, ${nw.province}`,
    place: `${nw.ward}, ${nw.province}`,
    newPlace: '',
    street: streetOf(address, strip),
    message: ''
  });

  // Đủ phường cũ + quận cũ: đúng y đơn vị Viettel Post hiểu.
  if (old && oldWardSaid && distSaid) return oldOut();
  // Ghi theo địa chỉ mới (phường mới + tỉnh).
  if (nw && newWardSaid && (provSaid || distSaid)) return newOut();
  // Phường cũ + tỉnh, không ghi quận.
  if (old && oldWardSaid && provSaid) return oldOut();

  // Viettel Post ra một phường mà chữ dán không ghi rõ: không tự điền. Trả kèm `guessRegion` để shop
  // xem lại rồi tự bấm "Dùng kết quả này" nếu đúng.
  const guess = old ? [old.ward, old.district, old.province].join(', ') : nw ? `${nw.ward}, ${nw.province}` : '';
  if (guess) {
    return {
      status: 'guess',
      mode: old ? 'old' : 'new',
      region: '',
      guessRegion: guess,
      place: guess,
      newPlace: old && nw ? `${nw.ward}, ${nw.province}` : '',
      // Chỉ bỏ quận/tỉnh: phường họ đoán không ghi rõ trong chữ dán nên không bỏ.
      street: streetOf(address, strip.filter((x) => x.level !== 'ward')),
      message: `Viettel Post đoán là ${guess}, nhưng chữ dán không ghi rõ phường này. Kiểm tra lại.`
    };
  }
  // Viettel Post chỉ hiểu tới quận/tỉnh, không ra phường.
  const upTo = [distName, oldProv?.[1]].filter(Boolean).join(', ');
  const units = [distName && { name: distName, level: 'district' }, oldProv && { name: oldProv[1], level: 'province' }].filter(Boolean);
  return none(upTo ? `Viettel Post chỉ hiểu tới ${upTo}, thiếu phường / xã` : 'Viettel Post chưa nhận ra phường / tỉnh', units);
}

/** Viettel Post giới hạn địa chỉ theo byte: đoạn quá dài thì giữ phần CUỐI (phường, quận, tỉnh nằm cuối). */
function tailBytes(s, max = 150) {
  const chars = [...String(s)];
  let out = '';
  for (let i = chars.length - 1; i >= 0; i--) {
    if (Buffer.byteLength(chars[i] + out, 'utf8') > max) break;
    out = chars[i] + out;
  }
  return out.replace(/^[^\p{L}\p{N}]+/u, '');
}

const wardNameCache = new Map();

/** Tên phường cũ theo mã, từ danh sách phường của quận (Viettel Post, cần token). Lưu lại vì địa giới cũ không đổi. */
async function oldWardNameById(store, userId, districtId, wardId, call) {
  if (!districtId || wardId == null) return '';
  let m = wardNameCache.get(Number(districtId));
  if (!m) {
    const r = await call(store, userId, 'GET', `/v2/categories/listWards?districtId=${Number(districtId)}`);
    const list = r.json?.data;
    if (!Array.isArray(list)) return '';
    m = new Map(list.map((w) => [Number(w.WARDS_ID), String(w.WARDS_NAME || '')]));
    wardNameCache.set(Number(districtId), m);
  }
  return m.get(Number(wardId)) || '';
}

/**
 * Dán địa chỉ: tách SĐT, hỏi Viettel Post, trả kết quả cho app.
 * { ok: true, phone, address, status, mode, region, place, newPlace, street, message } · { ok: false, error }.
 */
export async function vtpParseAddress(store, userId, text, { wards = null, call = vtpCall } = {}) {
  const conn = store.get(userId);
  if (!conn?.siteToken) return { ok: false, error: 'Chưa kết nối Viettel Post' };
  if (!conn.sender?.address) return { ok: false, error: 'Chưa chọn điểm lấy hàng Viettel Post' };
  const { phone, address } = splitPasted(text);
  if (!address) return { ok: true, phone, address, ...readVtpAddress({ address, ra: null }) };
  const r = await call(store, userId, 'POST', '/v2/order/getPriceAllNlp', {
    SENDER_ADDRESS: tailBytes(conn.sender.address),
    RECEIVER_ADDRESS: tailBytes(address),
    PRODUCT_TYPE: 'HH',
    PRODUCT_WEIGHT: 1000,
    PRODUCT_PRICE: 0,
    MONEY_COLLECTION: 0,
    TYPE: 1,
    PRODUCT_LENGTH: 0,
    PRODUCT_WIDTH: 0,
    PRODUCT_HEIGHT: 0
  });
  if (!r.http) return { ok: false, error: r.text || 'Viettel Post không phản hồi' };
  if (r.http === 401) return { ok: false, error: r.json?.message || 'Token Viettel Post đã hết hạn. Kết nối lại.' };
  const ra = r.json?.RECEIVER_ADDRESS ?? r.json?.data?.RECEIVER_ADDRESS ?? null;
  // Không chờ tải lại danh mục (có thể tới 60 giây): chưa có mã thì hỏi tên phường theo quận ngay bên dưới.
  wards?.warm?.();
  let oldWardName = '';
  if (ra?.WARD_ID != null && !wards?.lookup?.(ra.WARD_ID)) {
    oldWardName = await oldWardNameById(store, userId, ra.DISTRICT_ID, ra.WARD_ID, call).catch(() => '');
  }
  return { ok: true, phone, address, ...readVtpAddress({ address, ra, wards, oldWardName }) };
}
