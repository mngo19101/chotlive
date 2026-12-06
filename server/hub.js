/**
 * Trung tâm WebSocket: gửi tin tới các thiết bị đang nối và thay đổi dữ liệu của tài khoản
 * (mutateState) rồi báo cho mọi thiết bị của tài khoản đó.
 */
import proxyaddr from 'proxy-addr';
import { WebSocketServer } from 'ws';
import { snapCollections, diffCollections, snapScalars, diffScalars } from '../delta.js';
import { MAX_GUEST_WS_PER_IP, MAX_GUEST_WS_TOTAL, MAX_UNAUTHENTICATED_WS_BYTES } from '../limits.js';
import { accessOf, ipKey } from '../access.js';
import { hashSessionToken } from '../db.js';
import { toNativeSnapshot } from '../native-sync.js';
import { MAX_WS_MESSAGE_BYTES, WS_LOGIN_TIMEOUT_MS } from './config.js';
import { app, server } from './app.js';
import { createGuestSlots } from './guest-slots.js';
import { getUserByToken, usersDb } from './accounts.js';
import { getStateForUser, persistAllStates } from './states.js';
import { safely } from './util.js';

export const wss = new WebSocketServer({ noServer: true, path: '/ws', maxPayload: MAX_WS_MESSAGE_BYTES });
// Kết nối chưa có token hợp lệ trên URL chỉ được gửi gói nhỏ. Giới hạn phải đặt ngay lúc bắt tay:
// thư viện ws ngắt khi đọc phần đầu khung vượt maxPayload, còn kiểm tra trong 'message' thì gói đã nằm cả trong bộ nhớ.
const guestWss = new WebSocketServer({
  noServer: true,
  path: '/ws',
  maxPayload: MAX_UNAUTHENTICATED_WS_BYTES,
  clientTracking: false
});

function wsUrlHasValidToken(req) {
  try {
    const tk = new URL(req.url, 'http://localhost').searchParams.get('token') || '';
    return Boolean(tk && getUserByToken(tk));
  } catch {
    return false;
  }
}

const guestSlots = createGuestSlots({ perIp: MAX_GUEST_WS_PER_IP, total: MAX_GUEST_WS_TOTAL });

/** IP thật của người nối, theo cùng cài đặt TRUST_PROXY với các API (req.ip của Express). */
function upgradeIp(req) {
  try {
    return ipKey(proxyaddr(req, app.get('trust proxy fn')));
  } catch {
    return ipKey(req.socket?.remoteAddress);
  }
}

function refuseUpgrade(socket, status, text) {
  if (socket.writable) socket.write(`HTTP/1.1 ${status} ${text}\r\nConnection: close\r\nContent-Length: 0\r\n\r\n`);
  socket.destroy();
}

server.on('upgrade', (req, socket, head) => {
  if (wss.shouldHandle(req) && wsUrlHasValidToken(req)) {
    wss.handleUpgrade(req, socket, head, (ws) => wss.emit('connection', ws, req));
    return;
  }
  if (!guestWss.shouldHandle(req)) return refuseUpgrade(socket, 400, 'Bad Request');
  const release = guestSlots.hold(upgradeIp(req));
  if (!release) return refuseUpgrade(socket, 429, 'Too Many Requests');
  let opened = false;
  // Thư viện ws gọi hàm này ngay (không có verifyClient), nên biết được bắt tay có thành công không.
  guestWss.handleUpgrade(req, socket, head, (ws) => {
    opened = true;
    // Chưa đăng nhập sau WS_LOGIN_TIMEOUT_MS thì đóng: không ai giữ chỗ mãi. Đăng nhập (tin `auth`) thì trả chỗ.
    const timer = setTimeout(() => {
      if (!ws.userId) ws.close(4008, 'login timeout');
    }, WS_LOGIN_TIMEOUT_MS);
    timer.unref();
    ws.releaseGuestSlot = () => {
      clearTimeout(timer);
      release();
    };
    ws.once('close', ws.releaseGuestSlot);
    // Vẫn nằm trong wss.clients: đăng nhập bằng tin `auth` thì nhận tin như mọi thiết bị khác.
    wss.clients.add(ws);
    ws.once('close', () => wss.clients.delete(ws));
    wss.emit('connection', ws, req);
  });
  if (!opened) release();
});

export function sanitizeUser(u) {
  return {
    id: u.id,
    username: u.displayName || u.username,
    role: u.role || 'user',
    locked: Boolean(u.locked),
    createdAt: u.createdAt || Date.now(),
    lastLoginAt: u.lastLoginAt || null,
    onlineCount: countOnlineClientsForUser(u.id),
    access: accessOf(u)
  };
}

/**
 * Báo rồi ngắt các thiết bị đang nối của một tài khoản (trừ thiết bị đang dùng exceptToken):
 * token đã thu hồi thì kết nối đang mở cũng không được tiếp tục nhận dữ liệu.
 */
export function kickUserSockets(userId, payload, exceptToken = null) {
  const msg = JSON.stringify(payload);
  wss.clients.forEach((client) => {
    if (client.userId !== userId || (exceptToken && client.token === exceptToken)) return;
    try {
      if (client.readyState === 1) client.send(msg);
      client.close(4001, 'session revoked');
    } catch {}
  });
}

/** Ngắt các kết nối đang dùng một token (Admin đăng xuất đúng một thiết bị). */
export function kickTokenSockets(tokenHash, payload) {
  const msg = JSON.stringify(payload);
  wss.clients.forEach((client) => {
    if (!client.token || hashSessionToken(client.token) !== tokenHash) return;
    try {
      if (client.readyState === 1) client.send(msg);
      client.close(4001, 'session revoked');
    } catch {}
  });
}

/** Chuỗi băm token của các kết nối đang mở: thiết bị nào đang online. */
export function onlineTokenHashes() {
  const out = new Set();
  wss.clients.forEach((c) => {
    if (c.readyState === 1 && c.token) out.add(hashSessionToken(c.token));
  });
  return out;
}

export function countOnlineClientsForUser(userId) {
  let cnt = 0;
  wss.clients.forEach((c) => {
    if (c.readyState === 1 && c.userId && c.userId === userId) {
      cnt++;
    }
  });
  return cnt;
}

export function broadcastToUser(userId, payload, excludeWs = null) {
  const targetUid = userId;
  if (!targetUid) return;
  const msg = JSON.stringify(payload);
  wss.clients.forEach((client) => {
    if (client !== excludeWs && client.readyState === 1 && client.userId === targetUid) {
      try {
        client.send(msg);
      } catch {}
    }
  });
}

export function broadcastAdminUsersUpdate() {
  const allSanitized = usersDb.users.map(sanitizeUser);
  wss.clients.forEach((client) => {
    if (client.readyState === 1 && client.userRole === 'admin') {
      try {
        client.send(
          JSON.stringify({
            type: 'admin_users_sync',
            users: allSanitized
          })
        );
      } catch {}
    }
  });
}

function broadcastStateUpdate(userId, payloadFull, delta, scalars, baseRev, excludeWs = null) {
  if (!userId) return;
  let fullMsg = null;
  const deltaMsg = delta
    ? JSON.stringify({
        type: 'state_delta',
        baseRev,
        rev: payloadFull.rev,
        collections: delta,
        scalars,
        action: payloadFull.action,
        clientId: payloadFull.clientId
      })
    : null;
  wss.clients.forEach((client) => {
    if (client === excludeWs || client.readyState !== 1 || client.userId !== userId || client.native) return;
    try {
      if (client.delta && deltaMsg) {
        client.send(deltaMsg);
      } else {
        fullMsg ??= JSON.stringify(payloadFull);
        client.send(fullMsg);
      }
    } catch {}
  });
}

/* App iOS nhận dữ liệu đã chuyển sang định dạng của app. */
const nativeStateTimers = new Map();

function nativeStateMessage(userId) {
  const st = getStateForUser(userId);
  return { type: 'native_state', rev: st.rev, snapshot: toNativeSnapshot(st) };
}

function sendNativeStateNow(userId) {
  let msg = null;
  wss.clients.forEach((client) => {
    if (client.readyState !== 1 || client.userId !== userId || !client.native) return;
    try {
      msg ??= JSON.stringify(nativeStateMessage(userId));
      client.send(msg);
    } catch {}
  });
}

function scheduleNativeState(userId) {
  if (nativeStateTimers.has(userId)) return;
  nativeStateTimers.set(
    userId,
    setTimeout(
      safely('native state', () => {
        nativeStateTimers.delete(userId);
        sendNativeStateNow(userId);
      }),
      150
    )
  );
}

export function broadcastClientCountForUser(userId) {
  const targetUid = userId;
  if (!targetUid) return;
  const count = countOnlineClientsForUser(targetUid);
  broadcastToUser(targetUid, {
    type: 'clients_count',
    clientsCount: count
  });
  broadcastAdminUsersUpdate();
}

/**
 * Thay đổi dữ liệu của một tài khoản rồi báo cho mọi thiết bị của tài khoản đó.
 */
export function mutateState(userId, action, clientId, excludeWs, fn) {
  const targetState = getStateForUser(userId);
  const beforeCols = snapCollections(targetState);
  const beforeScalars = snapScalars(targetState);
  const baseRev = targetState.rev;

  fn(targetState);

  const afterCols = snapCollections(targetState);

  targetState.rev = (targetState.rev || 1) + 1;
  targetState.updatedAt = Date.now();
  persistAllStates(userId);

  const delta = diffCollections(beforeCols, afterCols);
  broadcastStateUpdate(
    userId,
    {
      type: 'state_sync',
      rev: targetState.rev,
      state: targetState,
      action,
      clientId
    },
    delta,
    { ...diffScalars(beforeScalars, targetState), rev: targetState.rev, updatedAt: targetState.updatedAt },
    baseRev,
    excludeWs
  );
  scheduleNativeState(userId);
  return targetState;
}

export function broadcastToAdmins(payload) {
  const msg = JSON.stringify(payload);
  wss.clients.forEach((client) => {
    if (client.readyState === 1 && client.userRole === 'admin') {
      try {
        client.send(msg);
      } catch {}
    }
  });
}
