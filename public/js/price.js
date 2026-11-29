/**
 * Hệ thống Bắt Giá Tiền & Bóc Tách Thông Tin Đơn Hàng Livestream Toàn Diện
 * Hỗ trợ:
 * 1. Bắt mọi dạng giá Tiếng Việt: 150k, 1tr1, 1tr250, 150 (tự nhân 1.000), 1.100.000đ
 * 2. Nhận diện số lượng: "chốt 2 cái 150k" -> quantity = 2, tổng = 300.000đ
 * 3. Chuẩn hóa SĐT với mọi định dạng: 0988 123 456, 098.812.3456, +84988...
 * 4. Nhận diện câu hỏi/tư vấn (tránh tạo đơn 0đ nhầm lẫn)
 */

/**
 * Độ dài tối đa của một bình luận được xử lý và lưu (TikTok cho khoảng 150 ký tự).
 * Một số regex bên dưới chạy chậm theo bình phương độ dài, nên phải cắt trước khi chạy.
 */
export const MAX_COMMENT_CHARS = 500;

export const stripAccents = (s) =>
  String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g, 'd').replace(/Đ/g, 'D');

/**
 * Một chữ cái hoặc "mã" dính liền trước số vẫn là mã: "l40", "m39", "x40", "mã150" là 40k, 39k, 40k, 150k.
 * Hai chữ trở lên thì không ("sl40", "xl40", "size38"); số đứng ngay trước chữ cũng không ("8h30", "1m2").
 * Giá có thể dính "x" số lượng phía sau: "150kx2", "150x2" là 150k.
 * Sau "tr", "triệu", "củ" được cách một dấu cách trước phần lẻ: "1 triệu 2" = 1.200.000.
 * Không tính khi số đó là số lượng hoặc một giá khác: "1tr 2 cái", "1tr 200k".
 * Giống regex của PriceParser trên app iPhone và Android.
 */
const RE =
  /(?:(?<![a-z\d])|(?<=^[a-z]|[^a-z\d][a-z])|(?<=^ma|[^a-z\d]ma))(\d{1,3}(?:[.,]\d{3})+|\d+(?:[.,]\d+)?)\s*(k|tr(?:ieu)?|cu|nghin|ngan|vnd|d)?(?:(?<=tr|ieu|cu)\s(?=\d{1,3}(?!\d)(?![.,]\d)(?!\s*(?:cai|chiec|doi|bo|hop|set|kg|sp|goi|cap|chai|tui|lo|cuon|k|tr|cu|nghin|ngan|d|vnd)(?![a-z]))))?(?:(?:(?<!\s)|(?<=tr\s|ieu\s|cu\s))(\d{1,3}))?(?:(?![a-z\d])|(?=x\s?\d))/g;

/**
 * Số điện thoại Việt Nam (0… hoặc +84…), kể cả viết tách bằng dấu cách, chấm, gạch:
 * "0912 345 678", "098.812.3456", "024 3826 1234". Phải đủ 10-11 số mới tính là số điện thoại.
 * Giống PHONE của PriceParser trên app iPhone và Android.
 */
const PHONE_RE = /(?<!\d)(?:\+84[\s.-]{0,3}|0)\d{2,3}[\s.-]{0,3}\d{3,4}[\s.-]{0,3}\d{3,4}(?!\d)/g;

/** Số điện thoại gõ thiếu 1-2 số, bắt đầu bằng "0" và 3 số: "0912 345 67", "0912 3456". Giống SHORT_PHONE của app. */
const SHORT_PHONE_RE = /(?<!\d)0\d{3}(?:[\s.-]{0,3}\d{2,4}){1,2}(?!\d)/g;
/** Ngày tháng năm: "29/11/2026" không phải giá. Giống DATE của app. */
const DATE_RE = /(?<!\d)\d{1,2}\/\d{1,2}\/\d{2,4}(?!\d)/g;

/** Thay số điện thoại và ngày tháng bằng "#" (giữ nguyên độ dài) để phần bắt giá không đọc nhầm thành giá. */
function maskPhones(s) {
  const digitCount = (m) => m.replace(/\D/g, '').length;
  return s
    .replace(PHONE_RE, (m) => {
      const digits = digitCount(m) - (m.startsWith('+') ? 1 : 0);
      return digits === 10 || digits === 11 ? '#'.repeat(m.length) : m;
    })
    .replace(SHORT_PHONE_RE, (m) => (digitCount(m) >= 8 ? '#'.repeat(m.length) : m))
    .replace(DATE_RE, (m) => '#'.repeat(m.length));
}

/** Số ngay sau "size", "sz", "sl", "số lượng" là size/số lượng: "size 38", "sl: 2". */
const SIZE_QTY_BEFORE = /(?<![a-z\d])(?:size|sz|sl|so luong)\s*:?\s*$/;
/** Số 1-2 chữ số ngay trước "cái", "đôi", "kg"... là số lượng/cân nặng: "lấy 2 cái", "50 kg". */
const QTY_AFTER = /^\s*(?:cai|chiec|doi|bo|hop|set|kg|sp|goi|cap|chai|tui|lo|cuon)(?![a-z\d])/;
/** Có "mã" đứng trước thì vẫn là mã: "mã 99 bộ đồ". */
const CODE_BEFORE = /(?<![a-z\d])ma\s*$/;
/** Tên món giữ lại số đứng sau "mã" hoặc dính liền một chữ ("m39"). */
const NAME_CODE_BEFORE = /(?<![a-z\d])(?:ma\s*|[a-z])$/;

/** Số ở vị trí [start, end) của s là size hoặc số lượng, không phải giá. Giống isSizeOrQty trên app iPhone và Android. */
function isSizeOrQty(s, start, end, rawNum, unit) {
  if (unit) return false;
  const before = s.slice(0, start);
  if (SIZE_QTY_BEFORE.test(before)) return true;
  return /^\d{1,2}$/.test(rawNum) && QTY_AFTER.test(s.slice(end)) && !CODE_BEFORE.test(before);
}

const INQUIRY_RE =
  /(?:bao nhieu|bn\b|co duoc|khong|k a|k shop|xem lai|con size|khi nao|may ngay|ship ve|tu van|hoi |o dau|co hop k)/i;

/**
 * Kiểm tra xem bình luận có phải là câu hỏi tư vấn hay không
 */
export function isInquiry(comment = '') {
  if (!comment) return false;
  return INQUIRY_RE.test(stripAccents(comment));
}

const folded = (text) => maskPhones(stripAccents(String(text || '').toLowerCase()));

/**
 * Mọi số/giá trong chuỗi đã bỏ dấu `s`, theo thứ tự xuất hiện: { index, end, match, price }.
 * Giống PriceParser.tokens của app iPhone và Android.
 */
function priceTokens(s, opts = {}) {
  // wholeFrom: số thuần từ mức này trở lên là đồng. Bình luận 10.000 ("1500" = 1,5 triệu), ô nhập giá tay 1.000 ("1500" = 1.500đ).
  const { multiplier = 1000, minPrice = 1, maxPrice = 50000000, wholeFrom = 10000 } = opts;
  const found = [];
  for (const m of s.matchAll(RE)) {
    const [rawMatch, rawNum, unit = '', trail = ''] = m;
    const digitsOnly = rawNum.replace(/[.,]/g, '');
    if (digitsOnly.length >= 9) continue; // số điện thoại / mã đơn
    // Số 0 đứng đầu và từ 4 chữ số là số điện thoại dở dang: "0912".
    if (digitsOnly.length >= 4 && digitsOnly.startsWith('0')) continue;
    if (isSizeOrQty(s, m.index, m.index + rawMatch.length, rawNum, unit)) continue;

    const isGrouped = /^\d{1,3}(?:[.,]\d{3})+$/.test(rawNum);
    // "2.500k" là 2.500 nghìn; riêng "1.500tr" vẫn đọc là 1,5 triệu.
    let n = isGrouped && !/^(tr|trieu|cu)$/.test(unit)
      ? Number(digitsOnly)
      : Number(rawNum.replace(',', '.'));
    if (!Number.isFinite(n)) continue;

    let v;
    if (unit === 'k' || unit === 'nghin' || unit === 'ngan') {
      if (trail) continue;
      v = n * 1000;
    } else if (unit === 'tr' || unit === 'trieu' || unit === 'cu') {
      v = n * 1_000_000 + (trail ? Number('0.' + trail) * 1_000_000 : 0);
    } else {
      if (trail) continue;
      // Trong bình luận số thuần dưới 10.000 là nghìn: "150" = 150k, "1500" = "1.500" = 1,5 triệu.
      v = n >= wholeFrom ? n : n * multiplier;
    }
    v = Math.round(v);
    if (v < minPrice || v > maxPrice) continue;
    found.push({ index: m.index, end: m.index + rawMatch.length, match: rawMatch, price: v });
  }
  return found;
}

/**
 * Bắt giá tiền cùng cụm từ khớp từ bình luận: số có giá lớn nhất.
 */
export function parsePriceWithMatch(text, opts = {}) {
  if (!text) return { price: null, matchText: '', index: -1 };
  let best = null;
  for (const t of priceTokens(folded(text), opts)) if (!best || t.price > best.price) best = t;
  return best ? { price: best.price, matchText: best.match, index: best.index } : { price: null, matchText: '', index: -1 };
}

/**
 * Bắt giá tiền từ bình luận
 */
export function parsePrice(text, opts = {}) {
  return parsePriceWithMatch(text, opts).price;
}

/** Chữ nối giữa các mã và số lượng "x2" ngay sau giá ("150kx2"). Giống fillers của app. */
const CODE_FILLERS = /(?<![a-z\d])(?:ma|va|voi|[x×]\s?\d{1,2})(?![a-z\d])|[\s,;+&/.-]/g;
/** Phần đứng ngay trước một số và đi cùng số đó: "mã ", "L ", "x " hoặc một chữ dính liền ("m39"). Giống codeLead của app. */
const CODE_PREFIX = /(?<![a-z\d])(?:ma\s*|[lx]\s*|[a-z])$/;

/**
 * Bình luận chỉ ghi mã/giá, ví dụ "280", "mã 150, 180", "m39". "Mã 130 giá sao" là hỏi giá nên không tính.
 * Giống PriceParser.isOnlyCodes của app iPhone và Android.
 */
export function isOnlyCodes(text, opts = {}) {
  const s = folded(text);
  const all = priceTokens(s, opts);
  if (!all.length) return false;
  let rest = '';
  let cursor = 0;
  for (const t of all) {
    rest += s.slice(cursor, t.index).replace(CODE_PREFIX, '') + ' ';
    cursor = t.end;
  }
  rest += s.slice(cursor);
  return rest.replace(CODE_FILLERS, '') === '';
}

/** Giá nhập tay: "150" = 150.000đ, nhưng "1500" = 1.500đ (khác bình luận, nơi "1500" là 1,5 triệu). */
export function parsePriceInput(text, multiplier = 1000) {
  if (text === '' || text == null) return 0;
  const v = parsePrice(String(text), { multiplier, minPrice: 1, maxPrice: 1e12, wholeFrom: 1000 });
  return v ?? 0;
}

const MONEY_INPUT_RE = /^(\d{1,3}(?:[.,]\d{3})+|\d+(?:[.,]\d+)?)(k|tr(?:ieu)?|cu|nghin|ngan|vnd|d)?(\d{1,3})?$/;

/**
 * Ô nhập số tiền (thu hộ, tiền cọc): số thuần là đồng ("150" = 150đ), dấu chấm/phẩy là nhóm nghìn
 * ("150.000" = 150.000đ), nhận "150k", "1.5tr". Trống hoặc không hợp lệ (số âm, "150.5") trả null.
 */
export function parseMoneyInput(text) {
  const s = stripAccents(String(text ?? '').toLowerCase()).replace(/\s+/g, '');
  const m = MONEY_INPUT_RE.exec(s);
  if (!m) return null;
  const [, rawNum, unit = ''] = m;
  const bigUnit = /^(k|tr|trieu|cu|nghin|ngan)$/.test(unit);
  if (!bigUnit && /[.,]/.test(rawNum) && !/^\d{1,3}(?:[.,]\d{3})+$/.test(rawNum)) return null;
  return parsePriceWithMatch(s, { multiplier: 1, minPrice: 0, maxPrice: 1e12 }).price;
}

export function formatVND(n) {
  return (Number(n) || 0).toLocaleString('vi-VN') + 'đ';
}

/**
 * Định dạng SĐT đẹp mắt: 0988 123 456
 */
export function formatPhone(p) {
  if (!p) return '';
  const digits = String(p).replace(/\D/g, '');
  if (digits.length === 10) {
    return `${digits.slice(0, 4)} ${digits.slice(4, 7)} ${digits.slice(7)}`;
  }
  return p;
}

/**
 * Trích xuất thông tin: Tên sản phẩm, Số lượng, SĐT, Loại bình luận (địa chỉ do shop tự nhập)
 */
const QTY_UNIT = '(?:cái|chiếc|đôi|bộ|hộp|set|kg)';
const QTY_RE = new RegExp(`(?:chốt|lấy|mua|cho em|cho e|cho chị|cho c)\\s+(\\d{1,2})(\\s*${QTY_UNIT})?(?![\\p{L}\\d])`, 'iu');
/** "350k x2", "x 3", "×2": số lượng ghi sau chữ x. */
const TIMES_QTY_RE = /(?:^|[\s\dk])[x×]\s?(\d{1,2})(?!\d)/i;

/**
 * Số lượng trong bình luận. Số ngay sau "chốt/lấy/mua" chỉ là số lượng khi có chữ "cái/đôi..." đi kèm,
 * hoặc khi bỏ số đó đi vẫn còn nguyên giá: "chốt 2 áo 150k" là 2 cái, còn "chốt 99" là giá 99k, 1 cái.
 */
function quantityOf(str) {
  const m = QTY_RE.exec(str);
  if (m) {
    const n = Math.max(1, parseInt(m[1], 10));
    if (m[2]) return n;
    const at = m.index + m[0].length - m[1].length;
    const rest = str.slice(0, at) + str.slice(at + m[1].length);
    const full = parsePrice(str);
    if (full && parsePrice(rest) === full) return n;
  }
  const t = timesQty(str);
  return t ? Math.max(1, parseInt(t[1], 10)) : 1;
}

/**
 * "x2" là số lượng khi bỏ nó đi vẫn còn nguyên giá: "150kx2", "x2 350k" là 2 cái.
 * Đứng một mình thì "x40" là mã 40k, không phải 40 cái.
 */
function timesQty(str) {
  const t = TIMES_QTY_RE.exec(str);
  if (!t) return null;
  const at = t.index + t[0].search(/[x×]/i);
  const rest = str.slice(0, at) + ' ' + str.slice(t.index + t[0].length);
  const full = parsePrice(str);
  return full && parsePrice(rest) === full ? t : null;
}

export function extractProductInfo(comment = '', price = 0) {
  const text = String(comment).normalize('NFC').trim().slice(0, MAX_COMMENT_CHARS);
  let str = text;
  const isQuestion = isInquiry(str);

  // 1. Tìm số điện thoại (hỗ trợ dấu cách, dấu chấm, +84)
  const phoneMatch = str.match(/(?:(?:\+|00)84|0)(?:[\s.-]*\d){9,10}/);
  let phone = '';
  if (phoneMatch) {
    phone = phoneMatch[0].replace(/[\s.-]/g, '').replace(/^\+84/, '0');
    str = str.replace(phoneMatch[0], '').replace(/(?:s[đd]t|sdt|phone|tel|alo)[:\s]*/gi, '');
  }

  // 2. Nhận diện số lượng: "chốt 2 cái", "lấy 3 đôi", "cho e 2 áo"
  const quantity = quantityOf(str);
  const hasTimesQty = !!timesQty(str);

  // 3. Chỉ xoá cụm giá tiền đã nhận diện (giữ nguyên size 2, max 3).
  // Số đứng sau "mã" hoặc dính liền một chữ là mã sản phẩm: "chốt mã 268" giữ tên "Mã 268", "chốt m39" giữ "M39".
  // Vị trí lấy từ chuỗi đã bỏ dấu: chuỗi NFC bỏ dấu vẫn đủ số ký tự nên cắt thẳng trên chuỗi gốc được.
  const { matchText, index } = parsePriceWithMatch(str);
  if (matchText && index >= 0 && !NAME_CODE_BEFORE.test(stripAccents(str.slice(0, index)).toLowerCase())) {
    str = str.slice(0, index) + str.slice(index + matchText.length);
  }
  if (hasTimesQty) str = str.replace(TIMES_QTY_RE, (m) => m.replace(/[x×]\s?\d{1,2}$/i, ''));

  // 4. Làm sạch từ khóa chốt đơn thông dụng
  let cleaned = str
    .replace(/^([!@#.,\-_]+)/, '')
    .replace(/(?:^|\s+)(chốt|chot|lấy thêm|lấy|lay them|lay|cho em|cho e|cho chị|cho c|mua|ship|order)(?:\s+\d{1,2}\s*(?:cái|chiếc|đôi|bộ|hộp|set|kg)?)?(?=\s+|$)/gi, ' ')
    .replace(/(?:^|\s+)(giá|gia|nha shop|nhe shop|nha|nhé|nhe|ạ|a|ơi|oi|cho|em|chị|mình|minh|shop)(?=\s+|$)/gi, ' ')
    .replace(/[,\-:;]+/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();

  // Viết hoa chữ cái đầu
  if (cleaned.length >= 2) {
    cleaned = cleaned.charAt(0).toUpperCase() + cleaned.slice(1);
  } else {
    cleaned = text;
  }

  return {
    productName: cleaned || 'Sản phẩm livestream',
    phone,
    quantity,
    isInquiry: isQuestion && !price,
  };
}
