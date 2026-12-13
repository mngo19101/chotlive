/**
 * Số liệu giám sát cho Admin: đơn, doanh thu, phiên live theo tháng của từng tài khoản.
 * Hàm thuần, không đọc CSDL: máy chủ đưa dữ liệu vào, test gọi thẳng được.
 *
 * Tiền tính y như trang Doanh số (dùng chung `moneyEvents`): món nào tính vào ngày chốt món đó, nên đơn mở từ
 * tháng trước rồi chốt thêm sang tháng này chỉ cộng phần chốt trong tháng này, khớp với web và app.
 *
 * Ngày và tháng tính theo giờ Việt Nam (UTC+7, không đổi giờ mùa hè), không theo múi giờ của máy chủ:
 * máy chủ trên AWS chạy giờ UTC, tính theo đó thì đơn chốt lúc 0g–7g sáng bị cộng vào ngày hôm trước.
 */
import { salesBySession } from './public/js/sales.js';

export const DAY_MS = 24 * 60 * 60 * 1000;
export const VN_OFFSET_MS = 7 * 60 * 60 * 1000;
export const DAILY_DAYS = 30;

export const dayIndex = (ts) => Math.floor((Number(ts) + VN_OFFSET_MS) / DAY_MS);
export const dayStart = (idx) => idx * DAY_MS - VN_OFFSET_MS;

/** Ngày đầu tháng (giờ Việt Nam) của tháng chứa `now`, lùi `back` tháng. */
export function monthStart(now, back = 0) {
  const d = new Date(Number(now) + VN_OFFSET_MS);
  return Date.UTC(d.getUTCFullYear(), d.getUTCMonth() - back, 1) - VN_OFFSET_MS;
}

/**
 * Tháng này tính tới lúc này, và cùng số ngày đó của tháng trước: đầu tháng mà so với cả tháng trước
 * thì lúc nào cũng thấy giảm.
 */
export function monthPeriods(now) {
  const cur = monthStart(now);
  const prev = monthStart(now, 1);
  return {
    month: { from: cur, to: now + 1 },
    prevMonth: { from: prev, to: Math.min(prev + (now + 1 - cur), cur) },
    monthNumber: new Date(cur + VN_OFFSET_MS).getUTCMonth() + 1,
    prevMonthNumber: new Date(prev + VN_OFFSET_MS).getUTCMonth() + 1
  };
}

const itemAmount = (it) => (Number(it?.price) || 0) * (Number(it?.qty) || 1);

const liveOrders = (state) => (Array.isArray(state?.orders) ? state.orders : []).filter((o) => o && o.status !== 'cancelled');

export function growthPct(cur, prev) {
  return prev > 0 ? Math.round(((cur - prev) / prev) * 100) : null;
}

/**
 * Số liệu một tài khoản từ dữ liệu đồng bộ (đơn, phiên live). Bình luận và vận đơn nằm ở bảng riêng,
 * nơi gọi đếm rồi ghép vào.
 */
export function computeUserStats(state, now = Date.now()) {
  const { month, prevMonth } = monthPeriods(now);
  const orders = liveOrders(state);
  const today = dayIndex(now);
  const firstDay = today - DAILY_DAYS + 1;
  const daily = Array.from({ length: DAILY_DAYS }, (_, i) => ({ day: firstDay + i, orders: 0, revenue: 0, comments: 0 }));
  const inRange = (ts, r) => ts >= r.from && ts < r.to;

  let ordersMonth = 0;
  let ordersPrev = 0;
  let revenueMonth = 0;
  let revenuePrev = 0;
  // Mỗi lượt chốt theo phiên được đếm ở tháng (ngày) có món, như trang doanh thu trên app.
  for (const events of orders.flatMap(salesBySession)) {
    let inMonth = false;
    let inPrev = false;
    const days = new Set();
    for (const e of events) {
      if (inRange(e.ts, month)) {
        revenueMonth += e.amount;
        inMonth = true;
      } else if (inRange(e.ts, prevMonth)) {
        revenuePrev += e.amount;
        inPrev = true;
      }
      const d = dayIndex(e.ts);
      if (d >= firstDay && d <= today) {
        daily[d - firstDay].revenue += e.amount;
        days.add(d);
      }
    }
    if (inMonth) ordersMonth++;
    if (inPrev) ordersPrev++;
    for (const d of days) daily[d - firstDay].orders++;
  }

  // Mỗi món trong đơn biết nó chốt từ phiên live nào: đếm đơn và tiền theo phiên.
  const perSession = new Map();
  for (const o of orders) {
    const seen = new Set();
    for (const it of Array.isArray(o.items) ? o.items : []) {
      if (!it?.sessionId) continue;
      const s = perSession.get(it.sessionId) || { orders: 0, revenue: 0 };
      s.revenue += itemAmount(it);
      if (!seen.has(it.sessionId)) {
        s.orders++;
        seen.add(it.sessionId);
      }
      perSession.set(it.sessionId, s);
    }
  }

  const sessions = (Array.isArray(state?.sessions) ? state.sessions : [])
    .filter((s) => Number(s?.startTs) > 0)
    .sort((a, b) => b.startTs - a.startTs);
  let liveMsMonth = 0;
  let sessionsMonth = 0;
  for (const s of sessions) {
    if (!inRange(s.startTs, month)) continue;
    sessionsMonth++;
    const end = s.isLive ? now : Number(s.endTs) || Number(s.lastActivityTs) || s.startTs;
    liveMsMonth += Math.max(0, end - s.startTs);
  }
  const lastLiveAt = sessions.length ? Math.max(...sessions.map((s) => (s.isLive ? now : Number(s.lastActivityTs) || s.startTs))) : null;

  return {
    ordersMonth,
    ordersPrev,
    ordersGrowthPct: growthPct(ordersMonth, ordersPrev),
    revenueMonth,
    revenuePrev,
    daily,
    sessionsMonth,
    liveMsMonth,
    lastLiveAt,
    recentSessions: sessions.slice(0, 20).map((s) => ({
      id: s.id,
      tiktok: s.tiktok || s.handle || '',
      startTs: s.startTs,
      endTs: s.isLive ? null : Number(s.endTs) || Number(s.lastActivityTs) || null,
      isLive: Boolean(s.isLive),
      comments: Number(s.commentCount) || 0,
      priced: Number(s.priceCount) || 0,
      orders: perSession.get(s.id)?.orders || 0,
      revenue: perSession.get(s.id)?.revenue || 0
    }))
  };
}

/* ============================================================
   Sắp hết hạn
   ============================================================ */

/**
 * "Sắp hết hạn": gói còn 7 ngày trở xuống. Dùng thử chỉ có 3 ngày nên chỉ tính ngày cuối,
 * không thì tài khoản vừa đăng ký đã nằm trong danh sách này.
 */
export const EXPIRING_PLAN_DAYS = 7;
export const EXPIRING_TRIAL_DAYS = 1;

export function isExpiringSoon(access, now = Date.now()) {
  if (!access || (access.status !== 'plan' && access.status !== 'trial') || !access.endsAt) return false;
  const days = access.status === 'trial' ? EXPIRING_TRIAL_DAYS : EXPIRING_PLAN_DAYS;
  return access.endsAt - now <= days * DAY_MS;
}

/* ============================================================
   Thiết bị
   ============================================================ */

/** Tên thiết bị đọc được từ User-Agent; không nhận ra thì trả chuỗi rỗng. */
export function deviceLabel(ua = '') {
  const s = String(ua);
  if (!s) return '';
  const os = /iPhone/.test(s)
    ? 'iPhone'
    : /iPad/.test(s)
      ? 'iPad'
      : /Android/.test(s)
        ? 'Android'
        : /Windows/.test(s)
          ? 'Windows'
          : /Mac OS X|Macintosh/.test(s)
            ? 'Mac'
            : /Linux/.test(s)
              ? 'Linux'
              : '';
  const app = /ChotLive|CFNetwork|Darwin|okhttp|Dalvik/i.test(s)
    ? 'App'
    : /Edg\//.test(s)
      ? 'Edge'
      : /Chrome\//.test(s)
        ? 'Chrome'
        : /Firefox\//.test(s)
          ? 'Firefox'
          : /Safari\//.test(s)
            ? 'Safari'
            : '';
  return [os || (app === 'App' ? '' : 'Máy khác'), app].filter(Boolean).join(' · ') || 'Thiết bị lạ';
}
