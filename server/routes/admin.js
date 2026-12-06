/** API của Admin: xem, tạo, khoá, đổi mật khẩu, cấp gói và xoá tài khoản. */
import crypto from 'node:crypto';
import express from 'express';
import * as sqlite from '../../db.js';
import * as support from '../../support.js';
import { accessOf, adjustedAccess, extendedPlanEnd, TRIAL_MS, validPlanMonths } from '../../access.js';
import { db } from '../database.js';
import {
  flushUsersDb,
  hashPassword,
  listUserDevices,
  revokeUserDevice,
  newPasswordProblem,
  normalizeAccountName,
  persistUsersDb,
  revokeUserTokens,
  usernameProblem,
  usersDb
} from '../accounts.js';
import { forgetUserState, getStateForUser, persistAllStates } from '../states.js';
import { broadcastAdminUsersUpdate, broadcastToUser, kickTokenSockets, kickUserSockets, sanitizeUser } from '../hub.js';
import { applyLiveAccess, liveManager } from '../live.js';
import { vtpStore } from '../vtp-stores.js';
import { requireAdmin } from '../middleware.js';
import {
  buildOverview,
  buildUserDetail,
  invalidateOverview
} from '../admin-monitor.js';
import { pushSupportMessage } from './support.js';

const router = express.Router();

/** Ghi nhật ký thao tác của Admin đang gọi. Lỗi ghi nhật ký không được làm hỏng chính thao tác. */
function audit(req, action, target, detail = {}) {
  try {
    sqlite.addAudit(db, {
      adminId: req.user.id,
      adminName: req.user.displayName || req.user.username,
      action,
      targetId: target?.id ?? null,
      targetName: target ? target.displayName || target.username : null,
      detail
    });
  } catch (err) {
    console.warn('[admin] Lỗi ghi nhật ký:', err.message);
  }
  invalidateOverview();
}

const MAX_REASON = 200;
const cleanReason = (v) => String(v ?? '').replace(/\s+/g, ' ').trim().slice(0, MAX_REASON);

const fmtDate = (ts) => new Date(ts).toLocaleDateString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' });

/** Nhắn khách qua mục Trợ giúp (tin của Admin). Trả về true nếu đã gửi. */
function noticeUser(userId, text) {
  const result = support.postAdminNotice(db, { userId, text });
  if (!result) return false;
  pushSupportMessage(userId, result);
  return true;
}

/* ============================================================
   API QUẢN TRỊ VIÊN (ADMIN QUẢN LÝ TÀI KHOẢN: KHOÁ, ĐỔI PASS, TẠO, XOÁ)
   ============================================================ */

// Lấy danh sách toàn bộ tài khoản
router.get('/api/admin/users', requireAdmin, (_req, res) => {
  res.json({
    ok: true,
    users: usersDb.users.map(sanitizeUser)
  });
});

// Admin tạo tài khoản mới
router.post('/api/admin/users/create', requireAdmin, async (req, res) => {
  const { username = '', password = '', confirmPassword = '', role = 'user' } = req.body || {};
  const rawName = String(username).trim();
  const cleanName = normalizeAccountName(rawName);

  const problem = usernameProblem(rawName) || newPasswordProblem(password, confirmPassword);
  if (problem) return res.status(400).json({ error: problem });

  const nameTaken = () => usersDb.users.some((u) => normalizeAccountName(u.username) === cleanName);
  if (nameTaken()) {
    return res.status(409).json({ error: 'Tên tài khoản này đã tồn tại.' });
  }

  const passwordHash = await hashPassword(password);
  if (nameTaken()) {
    return res.status(409).json({ error: 'Tên tài khoản này đã tồn tại.' });
  }

  const newUser = {
    id: 'u_' + Date.now().toString(36) + crypto.randomBytes(3).toString('hex'),
    username: cleanName,
    displayName: rawName,
    passwordHash,
    role: role === 'admin' ? 'admin' : 'user',
    locked: false,
    createdAt: Date.now(),
    lastLoginAt: null,
    trialEndsAt: Date.now() + TRIAL_MS
  };

  usersDb.users.push(newUser);
  getStateForUser(newUser.id);
  persistAllStates(newUser.id);
  persistUsersDb();
  audit(req, 'create', newUser, { role: newUser.role });
  broadcastAdminUsersUpdate();

  res.json({
    ok: true,
    user: sanitizeUser(newUser),
    users: usersDb.users.map(sanitizeUser)
  });
});

// Admin Khoá / Mở khoá tài khoản
router.post('/api/admin/users/:id/lock', requireAdmin, (req, res) => {
  const targetId = req.params.id;
  const { locked } = req.body || {};
  const target = usersDb.users.find((u) => u.id === targetId);
  if (!target) {
    return res.status(404).json({ error: 'Không tìm thấy tài khoản này.' });
  }
  if (target.id === req.user.id) {
    return res.status(400).json({ error: 'Bạn không thể tự khoá tài khoản Admin của chính mình.' });
  }

  const wasLocked = Boolean(target.locked);
  target.locked = Boolean(locked);
  if (wasLocked !== target.locked) audit(req, target.locked ? 'lock' : 'unlock', target, { reason: cleanReason(req.body?.reason) });
  if (target.locked) {
    liveManager.stop(target.id);
    revokeUserTokens(target.id);
    // Đẩy thông báo khoá tài khoản tức thì tới mọi thiết bị của user đó đang mở
    kickUserSockets(target.id, {
      type: 'account_locked',
      userId: target.id,
      message: 'Tài khoản của bạn đã bị Quản trị viên khoá.'
    });
  }
  persistUsersDb();
  broadcastAdminUsersUpdate();

  res.json({
    ok: true,
    user: sanitizeUser(target),
    users: usersDb.users.map(sanitizeUser)
  });
});

// Admin Đổi mật khẩu cho bất kỳ tài khoản nào
router.post('/api/admin/users/:id/password', requireAdmin, async (req, res) => {
  const targetId = req.params.id;
  const { newPassword = '', confirmPassword = '' } = req.body || {};
  const target = usersDb.users.find((u) => u.id === targetId);
  if (!target) {
    return res.status(404).json({ error: 'Không tìm thấy tài khoản này.' });
  }
  const problem = newPasswordProblem(newPassword, confirmPassword);
  if (problem) return res.status(400).json({ error: problem });

  target.passwordHash = await hashPassword(newPassword);
  audit(req, 'password', target);
  const exceptToken = target.id === req.user.id ? req.token : null;
  revokeUserTokens(target.id, exceptToken);
  kickUserSockets(target.id, {
    type: 'password_changed_force_login',
    userId: target.id,
    message: 'Mật khẩu tài khoản đã được Quản trị viên thay đổi. Vui lòng đăng nhập lại.'
  }, exceptToken);
  persistUsersDb();
  broadcastAdminUsersUpdate();

  res.json({
    ok: true,
    message: `Đã đổi mật khẩu cho tài khoản ${target.displayName || target.username}!`,
    users: usersDb.users.map(sanitizeUser)
  });
});

/** Tài khoản nhận gói phải là thành viên thường: admin vốn không bị giới hạn. Trả về null nếu đã báo lỗi. */
function findPlanTarget(req, res) {
  const target = usersDb.users.find((u) => u.id === req.params.id);
  if (!target) {
    res.status(404).json({ error: 'Không tìm thấy tài khoản này.' });
    return null;
  }
  if (target.role === 'admin') {
    res.status(400).json({ error: 'Tài khoản Admin không cần cấp gói.' });
    return null;
  }
  return target;
}

function finishPlanChange(res, target) {
  flushUsersDb();
  applyLiveAccess(target);
  broadcastToUser(target.id, { type: 'access', access: accessOf(target) });
  broadcastAdminUsersUpdate();
  res.json({
    ok: true,
    user: sanitizeUser(target),
    users: usersDb.users.map(sanitizeUser)
  });
}

// Admin cấp hoặc gia hạn gói (tính theo tháng) cho tài khoản thường
router.post('/api/admin/users/:id/plan', requireAdmin, (req, res) => {
  const target = findPlanTarget(req, res);
  if (!target) return;
  const { months } = req.body || {};
  if (!validPlanMonths(months)) {
    return res.status(400).json({ error: 'Số tháng của gói không hợp lệ.' });
  }
  const before = accessOf(target).endsAt;
  target.planEndsAt = extendedPlanEnd(target.planEndsAt, months, Date.now(), target.trialEndsAt);
  audit(req, 'plan', target, { months, before, after: target.planEndsAt, note: cleanReason(req.body?.note) });
  finishPlanChange(res, target);
});

// Admin thu hồi gói: live đang chạy dừng ngay nếu tài khoản không còn hạn dùng thử
router.delete('/api/admin/users/:id/plan', requireAdmin, (req, res) => {
  const target = findPlanTarget(req, res);
  if (!target) return;
  audit(req, 'plan_revoke', target, { before: target.planEndsAt ?? null });
  delete target.planEndsAt;
  finishPlanChange(res, target);
});

// Admin Xoá tài khoản
router.delete('/api/admin/users/:id', requireAdmin, (req, res) => {
  const targetId = req.params.id;
  const target = usersDb.users.find((u) => u.id === targetId);
  if (!target) {
    return res.status(404).json({ error: 'Không tìm thấy tài khoản này.' });
  }
  if (target.id === req.user.id || normalizeAccountName(target.username) === 'admin') {
    return res.status(400).json({ error: 'Không thể xoá tài khoản Admin gốc.' });
  }

  audit(req, 'delete', target);
  liveManager.stop(target.id);
  revokeUserTokens(target.id);
  kickUserSockets(target.id, {
    type: 'account_locked',
    userId: target.id,
    message: 'Tài khoản của bạn đã bị Quản trị viên xoá khỏi hệ thống.'
  });

  usersDb.users = usersDb.users.filter((u) => u.id !== targetId);
  forgetUserState(targetId);
  // Bỏ luôn token Viettel Post: để lại thì webhook cũ còn gọi về sẽ dựng lại dữ liệu cho tài khoản đã xoá.
  vtpStore.remove(targetId);
  try {
    sqlite.deleteUserData(db, targetId);
    sqlite.deleteUserMonitorData(db, targetId);
    support.deleteUserSupport(db, targetId);
  } catch (err) {
    console.warn('[db] Lỗi xoá dữ liệu user:', err.message);
  }
  persistUsersDb();
  broadcastAdminUsersUpdate();

  res.json({
    ok: true,
    users: usersDb.users.map(sanitizeUser)
  });
});

/* ============================================================
   GIÁM SÁT: tổng quan, chi tiết, cộng/trừ ngày, thiết bị, nhắn khách, nhật ký
   ============================================================ */

router.get('/api/admin/overview', requireAdmin, (req, res) => {
  res.json({ ok: true, ...buildOverview(Date.now(), { fresh: req.query.fresh === '1' }) });
});

router.get('/api/admin/users/:id/detail', requireAdmin, (req, res) => {
  const detail = buildUserDetail(req.params.id, Date.now(), req.token ? sqlite.hashSessionToken(req.token) : '');
  if (!detail) return res.status(404).json({ error: 'Không tìm thấy tài khoản này.' });
  res.json({ ok: true, ...detail });
});

/**
 * Cộng hoặc trừ ngày dùng của một tài khoản. Ghi nhật ký kèm lý do; `notify` thì nhắn khách hạn dùng mới.
 * Trả về lỗi (chuỗi) hoặc thông tin thay đổi.
 */
function applyDays(req, target, days, reason, notify) {
  if (target.role === 'admin') return { error: 'Tài khoản Admin không cần hạn dùng.' };
  const change = adjustedAccess(target, days);
  if (change.error) return change;
  target[change.field] = change.after;
  audit(req, 'days', target, { days, reason, field: change.field, before: change.before, after: change.after });
  applyLiveAccess(target);
  broadcastToUser(target.id, { type: 'access', access: accessOf(target) });
  let notified = false;
  if (notify) {
    const text =
      days > 0
        ? `Quản trị viên đã gia hạn thêm ${days} ngày cho tài khoản của bạn. Hạn dùng mới: ${fmtDate(change.after)}.`
        : `Quản trị viên đã điều chỉnh giảm ${-days} ngày dùng của tài khoản. Hạn dùng mới: ${fmtDate(change.after)}.`;
    notified = noticeUser(target.id, reason ? `${text}\nLý do: ${reason}` : text);
  }
  return { ...change, notified };
}

function readDaysBody(req, res) {
  const days = Number(req.body?.days);
  const reason = cleanReason(req.body?.reason);
  if (!Number.isInteger(days) || days === 0) {
    res.status(400).json({ error: 'Nhập số ngày (số nguyên, khác 0).' });
    return null;
  }
  if (!reason) {
    res.status(400).json({ error: 'Vui lòng ghi lý do để lưu vào nhật ký.' });
    return null;
  }
  return { days, reason, notify: req.body?.notify === true };
}

router.post('/api/admin/users/:id/days', requireAdmin, (req, res) => {
  const target = usersDb.users.find((u) => u.id === req.params.id);
  if (!target) return res.status(404).json({ error: 'Không tìm thấy tài khoản này.' });
  const body = readDaysBody(req, res);
  if (!body) return;
  const result = applyDays(req, target, body.days, body.reason, body.notify);
  if (result.error) return res.status(400).json({ error: result.error });
  flushUsersDb();
  broadcastAdminUsersUpdate();
  res.json({ ok: true, change: result, user: sanitizeUser(target), users: usersDb.users.map(sanitizeUser) });
});

const MAX_BULK = 500;
function bulkTargets(req, res) {
  const ids = Array.isArray(req.body?.ids) ? [...new Set(req.body.ids.map(String))] : [];
  if (!ids.length) {
    res.status(400).json({ error: 'Chưa chọn tài khoản nào.' });
    return null;
  }
  if (ids.length > MAX_BULK) {
    res.status(400).json({ error: `Mỗi lần chọn tối đa ${MAX_BULK} tài khoản.` });
    return null;
  }
  return ids.map((id) => usersDb.users.find((u) => u.id === id)).filter((u) => u && u.role !== 'admin');
}

router.post('/api/admin/bulk/days', requireAdmin, (req, res) => {
  const body = readDaysBody(req, res);
  if (!body) return;
  const targets = bulkTargets(req, res);
  if (!targets) return;
  const done = [];
  const skipped = [];
  for (const t of targets) {
    const r = applyDays(req, t, body.days, body.reason, body.notify);
    if (r.error) skipped.push({ id: t.id, username: t.displayName || t.username, error: r.error });
    else done.push(t.id);
  }
  flushUsersDb();
  broadcastAdminUsersUpdate();
  res.json({ ok: true, done: done.length, skipped, users: usersDb.users.map(sanitizeUser) });
});

function readNotice(req, res) {
  const text = support.cleanText(req.body?.text);
  if (!text) {
    res.status(400).json({ error: 'Vui lòng nhập nội dung tin nhắn.' });
    return null;
  }
  return text;
}

router.post('/api/admin/users/:id/notify', requireAdmin, (req, res) => {
  const target = usersDb.users.find((u) => u.id === req.params.id);
  if (!target) return res.status(404).json({ error: 'Không tìm thấy tài khoản này.' });
  const text = readNotice(req, res);
  if (!text) return;
  noticeUser(target.id, text);
  audit(req, 'notify', target, { text: text.slice(0, 200) });
  res.json({ ok: true });
});

router.post('/api/admin/bulk/notify', requireAdmin, (req, res) => {
  const text = readNotice(req, res);
  if (!text) return;
  const targets = bulkTargets(req, res);
  if (!targets) return;
  for (const t of targets) {
    noticeUser(t.id, text);
    audit(req, 'notify', t, { text: text.slice(0, 200), bulk: targets.length });
  }
  res.json({ ok: true, done: targets.length });
});

router.delete('/api/admin/users/:id/devices/:deviceId', requireAdmin, (req, res) => {
  const target = usersDb.users.find((u) => u.id === req.params.id);
  if (!target) return res.status(404).json({ error: 'Không tìm thấy tài khoản này.' });
  const device = listUserDevices(target.id).find((d) => d.id === req.params.deviceId);
  if (device && req.token && device.hash === sqlite.hashSessionToken(req.token)) {
    return res.status(400).json({ error: 'Đây là máy bạn đang dùng. Muốn thoát thì bấm Đăng xuất ở mục Tôi.' });
  }
  const hash = revokeUserDevice(target.id, req.params.deviceId);
  if (!hash) return res.status(404).json({ error: 'Thiết bị này đã đăng xuất.' });
  kickTokenSockets(hash, {
    type: 'password_changed_force_login',
    userId: target.id,
    message: 'Thiết bị này đã bị Quản trị viên đăng xuất. Vui lòng đăng nhập lại.'
  });
  audit(req, 'logout_device', target, { ip: device?.ip || '', ua: (device?.ua || '').slice(0, 120) });
  broadcastAdminUsersUpdate();
  res.json({ ok: true, devices: listUserDevices(target.id).length });
});

router.post('/api/admin/users/:id/logout-all', requireAdmin, (req, res) => {
  const target = usersDb.users.find((u) => u.id === req.params.id);
  if (!target) return res.status(404).json({ error: 'Không tìm thấy tài khoản này.' });
  const exceptToken = target.id === req.user.id ? req.token : null;
  const count = listUserDevices(target.id).length;
  revokeUserTokens(target.id, exceptToken);
  kickUserSockets(target.id, {
    type: 'password_changed_force_login',
    userId: target.id,
    message: 'Quản trị viên đã đăng xuất tài khoản khỏi mọi thiết bị. Vui lòng đăng nhập lại.'
  }, exceptToken);
  audit(req, 'logout_all', target, { devices: count });
  broadcastAdminUsersUpdate();
  res.json({ ok: true });
});

const AUDIT_KINDS = {
  days: ['days', 'plan', 'plan_revoke'],
  lock: ['lock', 'unlock'],
  password: ['password', 'logout_device', 'logout_all'],
  account: ['create', 'delete'],
  notify: ['notify']
};

router.get('/api/admin/audit', requireAdmin, (req, res) => {
  const kind = String(req.query.kind || '');
  const entries = sqlite.listAudit(db, {
    targetId: String(req.query.userId || ''),
    actions: AUDIT_KINDS[kind] || [],
    before: Number(req.query.before) || 0,
    limit: Number(req.query.limit) || 100
  });
  res.json({ ok: true, entries });
});

export default router;
