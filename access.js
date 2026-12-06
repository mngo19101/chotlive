/**
 * Quyền dùng app: dùng thử, gói do admin cấp, và cách tính IP khi giới hạn tạo tài khoản.
 * Mọi mốc thời gian đều do server đặt và tính theo đồng hồ của server; thiết bị chỉ được xem kết quả.
 */
import net from 'node:net';

export const DAY_MS = 24 * 60 * 60 * 1000;
export const TRIAL_DAYS = 3;
export const TRIAL_MS = TRIAL_DAYS * DAY_MS;
export const PLAN_MONTH_DAYS = 30;
export const MAX_PLAN_MONTHS = 36;
export const MAX_ACCOUNTS_PER_IP = 2;
/** Admin vừa cấp nhiều lần vẫn phải giới hạn được, tránh số quá lớn làm sai ngày hết hạn. */
export const MAX_PLAN_TOTAL_MS = 10 * 365 * DAY_MS;

export const TRIAL_EXPIRED_MESSAGE = `Đã hết ${TRIAL_DAYS} ngày dùng thử. Vui lòng mua gói để tiếp tục theo dõi live.`;
export const PLAN_EXPIRED_MESSAGE = 'Gói của bạn đã hết hạn. Vui lòng mua gói để tiếp tục theo dõi live.';
export const IP_LIMIT_MESSAGE = `Mạng này đã tạo đủ ${MAX_ACCOUNTS_PER_IP} tài khoản. Vui lòng đăng nhập tài khoản đã có hoặc liên hệ Admin.`;

const isTime = (v) => typeof v === 'number' && Number.isFinite(v);

/**
 * Thiếu mốc thời gian thì coi là hết hạn: tài khoản không có trialEndsAt không được thành dùng miễn phí mãi.
 * Tài khoản cũ được server đặt mốc lúc khởi động (xem startTrialForOldAccounts).
 */
export function accessOf(user, now = Date.now()) {
  const trialEndsAt = isTime(user?.trialEndsAt) ? user.trialEndsAt : null;
  const planEndsAt = isTime(user?.planEndsAt) ? user.planEndsAt : null;
  const base = { trialEndsAt, planEndsAt };

  if (user?.role === 'admin') {
    return { ...base, status: 'admin', canFollowLive: true, endsAt: null, code: '', message: '' };
  }
  if (planEndsAt !== null && now < planEndsAt) {
    return { ...base, status: 'plan', canFollowLive: true, endsAt: planEndsAt, code: '', message: '' };
  }
  if (trialEndsAt !== null && now < trialEndsAt) {
    return { ...base, status: 'trial', canFollowLive: true, endsAt: trialEndsAt, code: '', message: '' };
  }
  const planEnded = planEndsAt !== null;
  return {
    ...base,
    status: 'expired',
    canFollowLive: false,
    endsAt: null,
    code: planEnded ? 'PLAN_EXPIRED' : 'TRIAL_EXPIRED',
    message: planEnded ? PLAN_EXPIRED_MESSAGE : TRIAL_EXPIRED_MESSAGE
  };
}

export function validPlanMonths(months) {
  return Number.isInteger(months) && months >= 1 && months <= MAX_PLAN_MONTHS;
}

/**
 * Gói còn hạn thì cộng nối tiếp; đang dùng thử thì gói bắt đầu khi dùng thử hết, shop không mất ngày dùng thử;
 * đã hết hạn thì tính từ lúc cấp. Trả về mốc hết hạn mới.
 */
export function extendedPlanEnd(currentEnd, months, now = Date.now(), trialEnd = null) {
  const from = Math.max(now, isTime(currentEnd) ? currentEnd : now, isTime(trialEnd) ? trialEnd : now);
  return Math.min(from + months * PLAN_MONTH_DAYS * DAY_MS, now + MAX_PLAN_TOTAL_MS);
}

/** Một lần cộng hoặc trừ không quá 10 năm. */
export const MAX_ADJUST_DAYS = 3650;

export function validAdjustDays(days) {
  return Number.isInteger(days) && days !== 0 && Math.abs(days) <= MAX_ADJUST_DAYS;
}

/**
 * Cộng (days > 0) hoặc trừ (days < 0) ngày dùng của một tài khoản thường, tính trên mốc đang có hiệu lực:
 * - đang có gói: dời ngày hết gói;
 * - đang dùng thử: dời ngày hết dùng thử (vẫn là dùng thử);
 * - đã hết hạn: cộng thì thành gói tính từ lúc này; trừ thì không còn gì để trừ (trả lỗi).
 * Trừ quá số ngày còn lại thì tài khoản hết hạn ngay. Không đổi `user`; trả về mốc mới để nơi gọi ghi.
 */
export function adjustedAccess(user, days, now = Date.now()) {
  const access = accessOf(user, now);
  if (access.status === 'admin') return { error: 'Tài khoản Admin không cần hạn dùng.' };
  if (!validAdjustDays(days)) return { error: `Số ngày phải là số nguyên khác 0, tối đa ${MAX_ADJUST_DAYS}.` };
  const delta = days * DAY_MS;
  const cap = (t) => Math.min(t, now + MAX_PLAN_TOTAL_MS);
  if (access.status === 'plan') return { field: 'planEndsAt', before: access.endsAt, after: cap(access.endsAt + delta) };
  if (access.status === 'trial') return { field: 'trialEndsAt', before: access.endsAt, after: cap(access.endsAt + delta) };
  if (days < 0) return { error: 'Tài khoản đã hết hạn, không còn ngày để giảm.' };
  return { field: 'planEndsAt', before: null, after: cap(now + delta) };
}

/** "::ffff:1.2.3.4" là IPv4; IPv6 thì lấy /64 vì một nhà mạng cấp nguyên dải đó cho một thuê bao. */
export function ipKey(rawIp) {
  let ip = String(rawIp || '').trim().toLowerCase();
  if (!ip) return 'unknown';
  const zone = ip.indexOf('%');
  if (zone >= 0) ip = ip.slice(0, zone);
  if (ip.startsWith('::ffff:') && net.isIPv4(ip.slice(7))) return ip.slice(7);
  if (!net.isIPv6(ip)) return ip;

  const [head, tail] = ip.split('::');
  const left = head ? head.split(':') : [];
  const right = tail ? tail.split(':') : [];
  // Phần IPv4 ở cuối chiếm hai nhóm nhưng nằm ngoài 4 nhóm đầu, chỉ cần tính đúng số nhóm.
  const rightLength = right.reduce((sum, part) => sum + (part.includes('.') ? 2 : 1), 0);
  const missing = ip.includes('::') ? Array(Math.max(0, 8 - left.length - rightLength)).fill('0') : [];
  const groups = [...left, ...missing, ...right].slice(0, 4).map((g) => g.replace(/^0+(?=.)/, ''));
  return `${groups.join(':')}::/64`;
}

/** Biến môi trường luôn là chuỗi, mà Express hiểu chuỗi "1" là một địa chỉ IP chứ không phải số lớp proxy. */
export function parseTrustProxy(value) {
  const text = String(value ?? '').trim();
  if (!text) return 'loopback';
  return /^\d+$/.test(text) ? Number(text) : text;
}
