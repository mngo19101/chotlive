/**
 * Giám sát của Admin: tổng quan mọi tài khoản và chi tiết một tài khoản.
 * Số liệu tính từ dữ liệu đồng bộ trong bộ nhớ (đơn, phiên live) và các bảng SQLite (bình luận, vận đơn, đăng nhập).
 */
import * as sqlite from '../db.js';
import {
  computeUserStats,
  dayIndex,
  dayStart,
  DAILY_DAYS,
  deviceLabel,
  isExpiringSoon,
  monthPeriods,
  VN_OFFSET_MS
} from '../admin-stats.js';
import { db } from './database.js';
import { listUserDevices, usersDb } from './accounts.js';
import { statesByUserId } from './states.js';
import { onlineTokenHashes, sanitizeUser } from './hub.js';
import { liveManager } from './live.js';

const OVERVIEW_CACHE_MS = 15 * 1000;


const liveNow = (userId) => liveManager.list(userId).filter((l) => l.state === 'connected');

/** Mã vận đơn đang nằm trên đơn trong app (cả mã cũ của đơn đã tạo lại vận đơn). */
function orderCodes(state) {
  const codes = new Set();
  for (const o of Array.isArray(state.orders) ? state.orders : []) {
    if (o?.ship?.vtpCode) codes.add(String(o.ship.vtpCode));
    if (o?.ship?.vtpOldCode) codes.add(String(o.ship.vtpOldCode));
  }
  return codes;
}

function buildRow(u, now, online) {
  const state = statesByUserId[u.id] || {};
  const stats = computeUserStats(state, now);
  const { month, prevMonth } = monthPeriods(now);
  const commentsMonth = sqlite.countComments(db, u.id, month.from, month.to);
  const commentsPrev = sqlite.countComments(db, u.id, prevMonth.from, prevMonth.to);
  const devices = listUserDevices(u.id);
  const user = sanitizeUser(u);
  return {
    ...user,
    expiringSoon: !user.locked && isExpiringSoon(user.access, now),
    stats: { ...stats, recentSessions: undefined },
    spark: stats.daily.map((d) => d.orders),
    commentsMonth,
    commentsPrev,
    closeRatePct: commentsMonth > 0 ? Math.round((stats.ordersMonth / commentsMonth) * 1000) / 10 : null,
    waybills: sqlite.waybillStats(db, u.id, month.from, month.to, orderCodes(state)),
    liveNow: liveNow(u.id).map((l) => ({ username: l.username, startedAt: l.startedAt, viewers: l.viewers })),
    devices: devices.length,
    lastDevice: devices[0]
      ? { label: deviceLabel(devices[0].ua), ip: devices[0].ip, lastSeenAt: devices[0].lastSeenAt, online: online.has(devices[0].hash) }
      : null
  };
}

let cache = null;
export function invalidateOverview() {
  cache = null;
}

/**
 * Tổng quan mọi tài khoản. Tính lại tối đa 15 giây một lần: vài Admin mở cùng lúc không làm nặng máy chủ.
 * `fresh`: Admin bấm "Tải lại" thì tính lại ngay.
 */
export function buildOverview(now = Date.now(), { fresh = false } = {}) {
  if (!fresh && cache && now - cache.at < OVERVIEW_CACHE_MS) return cache.data;
  const online = onlineTokenHashes();
  const rows = usersDb.users.map((u) => buildRow(u, now, online));
  const members = rows.filter((r) => r.role !== 'admin');
  const sum = (f) => members.reduce((s, r) => s + (f(r) || 0), 0);
  const { monthNumber, prevMonthNumber } = monthPeriods(now);
  const data = {
    generatedAt: now,
    monthNumber,
    prevMonthNumber,
    totals: {
      accounts: members.length,
      active: members.filter((r) => !r.locked && (r.access.status === 'plan' || r.access.status === 'trial')).length,
      liveNow: members.filter((r) => r.liveNow.length).length,
      onlineDevices: sum((r) => r.onlineCount),
      ordersMonth: sum((r) => r.stats.ordersMonth),
      ordersPrev: sum((r) => r.stats.ordersPrev),
      revenueMonth: sum((r) => r.stats.revenueMonth),
      commentsMonth: sum((r) => r.commentsMonth),
      commentsPrev: sum((r) => r.commentsPrev),
      waybillsMonth: sum((r) => r.waybills.total),
      waybillsReturned: sum((r) => r.waybills.returned),
      waybillsCancelled: sum((r) => r.waybills.cancelled),
      waybillsOutside: sum((r) => r.waybills.outside),
      expiring: members.filter((r) => r.expiringSoon).length,
      expired: members.filter((r) => !r.locked && r.access.status === 'expired').length,
      trial: members.filter((r) => r.access.status === 'trial').length,
      locked: members.filter((r) => r.locked).length
    },
    users: rows
  };
  cache = { at: now, data };
  return data;
}

/**
 * Chi tiết một tài khoản: số liệu tháng, biểu đồ 30 ngày (đơn + bình luận), phiên live, thiết bị, đăng nhập.
 * `viewerTokenHash`: phiên của Admin đang xem, để đánh dấu "máy đang dùng" (đăng xuất máy đó là tự đăng xuất mình).
 */
export function buildUserDetail(userId, now = Date.now(), viewerTokenHash = '') {
  const u = usersDb.users.find((x) => x.id === userId);
  if (!u) return null;
  const online = onlineTokenHashes();
  const row = buildRow(u, now, online);
  const full = computeUserStats(statesByUserId[u.id] || {}, now);
  const firstDay = dayIndex(now) - DAILY_DAYS + 1;
  const perDay = sqlite.commentsPerDay(db, u.id, dayStart(firstDay), now + 1, VN_OFFSET_MS);
  const daily = full.daily.map((d) => ({ ...d, comments: perDay.get(d.day) || 0, date: dayStart(d.day) }));
  const devices = listUserDevices(u.id).map((d) => ({
    id: d.id,
    label: deviceLabel(d.ua),
    ua: d.ua,
    ip: d.ip,
    createdAt: d.createdAt,
    lastSeenAt: d.lastSeenAt,
    online: online.has(d.hash),
    current: Boolean(viewerTokenHash) && d.hash === viewerTokenHash
  }));
  return {
    user: row,
    daily,
    sessions: full.recentSessions,
    devices,
    logins: sqlite.listLoginEvents(db, u.id, { limit: 30 }).map((e) => ({ ...e, label: deviceLabel(e.ua) })),
    audit: sqlite.listAudit(db, { targetId: u.id, limit: 30 }),
    renewals: sqlite
      .listAudit(db, { targetId: u.id, actions: ['plan', 'days'], limit: 500 })
      .filter((e) => e.action === 'plan' || e.detail.days > 0).length
  };
}
