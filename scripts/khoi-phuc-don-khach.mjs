/**
 * Lấy lại đơn đã mất của MỘT khách từ bản sao lưu, không đụng tới dữ liệu khác.
 *
 * Khác `npm run backup:restore` (thay toàn bộ dữ liệu, mất mọi thay đổi sau bản sao), lệnh này chỉ chép lại
 * những đơn của khách đó có trong bản sao mà dữ liệu đang dùng không còn. Đơn, khách, bình luận khác giữ nguyên.
 *
 *   node scripts/khoi-phuc-don-khach.mjs <khách> [--from file.db ...] [--cloud [tên bản]] [--shop tên] [--yes]
 *
 *   <khách>   @tài khoản TikTok, số điện thoại hoặc tên (ví dụ: heoteen95, 0363950859, "kim Nguyễn")
 *   --from    file CSDL sao lưu (.db). Ghi nhiều lần để xem nhiều bản.
 *             Không ghi thì đọc mọi bản trên máy: data/backups, data/sync/before-replace, data/sync/received.
 *   --cloud   tải thêm một bản trên Google Drive (không ghi tên là bản mới nhất; cần BACKUP_* trong .env).
 *   --shop    chỉ xét tài khoản shop có tên đăng nhập này (khi một máy có nhiều shop).
 *   --yes     ghi thật. Không có thì chỉ liệt kê những đơn sẽ lấy lại. Phải tắt server trước.
 *
 * Đơn mà món của nó vẫn còn ở một đơn khác (đã gộp, đã tách) thì không phải đơn mất: bỏ qua.
 * Trước khi ghi, dữ liệu đang dùng được chép ra data/backups/truoc-khoi-phuc-<giờ>.db.
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { DatabaseSync } from 'node:sqlite';
import { customerKey } from '../native-sync.js';
import { snapshotDb, loadConfig, fetchBackup } from '../backup/core.js';
import { appRunning } from '../sync/core.js';

const rootDir = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
const cfg = loadConfig(process.env, rootDir);
const dataDir = cfg.dataDir;
const liveFile = path.join(dataDir, 'susu.db');

/* ------------------------------ Tham số ------------------------------ */

const argv = process.argv.slice(2);
const froms = [];
let query = '';
let cloud = null;
let shop = '';
let yes = false;
for (let i = 0; i < argv.length; i++) {
  const a = argv[i];
  if (a === '--yes') yes = true;
  else if (a === '--from') froms.push(argv[++i]);
  else if (a === '--shop') shop = String(argv[++i] || '');
  else if (a === '--cloud') cloud = argv[i + 1] && !argv[i + 1].startsWith('--') ? argv[++i] : '';
  else if (!query) query = a;
}
if (!query) {
  console.error('Cách dùng: node scripts/khoi-phuc-don-khach.mjs <@tài khoản | số điện thoại | tên> [--from file.db] [--cloud] [--yes]');
  process.exit(1);
}
if (!fs.existsSync(liveFile)) {
  console.error(`Không thấy dữ liệu đang dùng: ${liveFile}. Đặt DATA_DIR nếu dữ liệu nằm chỗ khác.`);
  process.exit(1);
}

/* ------------------------------ Nhận khách ------------------------------ */

const lower = (s) => String(s ?? '').normalize('NFC').trim().toLowerCase();
const digits = (s) => String(s ?? '').replace(/\D/g, '');
const keyOf = (r) => customerKey(r?.uniqueId, r?.userId, r?.nickname || r?.name);

const q = lower(query).replace(/^@/, '');
const qDigits = digits(query);
const isPhone = qDigits.length >= 9 && qDigits.length === q.replace(/[\s.+-]/g, '').length;

function matches(r) {
  if (!r) return false;
  if (isPhone) return [r.phone, r.receiverPhone].some((p) => digits(p) && digits(p).slice(-9) === qDigits.slice(-9));
  if (lower(r.uniqueId) === q) return true;
  return [r.name, r.nickname, r.receiver].some((n) => lower(n) && lower(n).includes(q));
}

/* ------------------------------ Đọc CSDL ------------------------------ */

function readDb(file) {
  const db = new DatabaseSync(file, { readOnly: true });
  try {
    const rows = (table) => {
      try {
        return db.prepare(`SELECT user_id, id, pos, data FROM ${table}`).all();
      } catch {
        return [];
      }
    };
    const users = new Map();
    try {
      for (const r of db.prepare('SELECT id, data FROM users').all()) {
        const u = JSON.parse(r.data);
        users.set(String(r.id), u.username || u.displayName || String(r.id));
      }
    } catch {}
    const parse = (list) => list.map((r) => ({ userId: r.user_id, id: r.id, pos: r.pos, data: JSON.parse(r.data) }));
    return { users, orders: parse(rows('orders')), customers: parse(rows('customers')) };
  } finally {
    db.close();
  }
}

function localBackups() {
  const dirs = [path.join(dataDir, 'backups'), path.join(dataDir, 'sync', 'before-replace'), path.join(dataDir, 'sync', 'received')];
  const files = [];
  for (const d of dirs) {
    if (!fs.existsSync(d)) continue;
    for (const f of fs.readdirSync(d)) {
      const p = path.join(d, f);
      if (/\.(db|sqlite)$/i.test(f) && fs.statSync(p).isFile()) files.push(p);
    }
  }
  return files;
}

const live = readDb(liveFile);
const shopOk = (userId) => !shop || lower(live.users.get(userId) || userId) === lower(shop) || userId === shop;

// Khách cần tìm, theo từng shop: các khoá khách và userId TikTok (đổi @tài khoản thì userId vẫn vậy).
const targets = new Map(); // userId shop -> { keys:Set, tiktokIds:Set }
function collectTargets(snap) {
  for (const r of [...snap.customers, ...snap.orders]) {
    if (!shopOk(r.userId) || !matches(r.data)) continue;
    const key = keyOf(r.data);
    if (!key) continue;
    if (!targets.has(r.userId)) targets.set(r.userId, { keys: new Set(), tiktokIds: new Set() });
    const t = targets.get(r.userId);
    t.keys.add(key);
    if (r.data.userId) t.tiktokIds.add(String(r.data.userId));
  }
}
const belongs = (userId, o) => {
  const t = targets.get(userId);
  if (!t) return false;
  return t.keys.has(keyOf(o)) || (o.userId && t.tiktokIds.has(String(o.userId)));
};

/* ------------------------------ Nguồn sao lưu ------------------------------ */

const sources = [];
for (const f of froms.length ? froms : localBackups()) {
  if (!f || !fs.existsSync(f)) {
    console.error(`Không thấy file sao lưu: ${f}`);
    process.exit(1);
  }
  if (path.resolve(f) === path.resolve(liveFile)) continue;
  try {
    sources.push({ name: f, at: fs.statSync(f).mtimeMs, ...readDb(f) });
  } catch (err) {
    console.warn(`Bỏ qua ${f}: ${err.message}`);
  }
}
let cloudGot = null;
if (cloud !== null) {
  console.log('Đang tải bản sao từ đám mây...');
  cloudGot = await fetchBackup(cfg, cloud);
  sources.push({ name: `đám mây: ${cloudGot.entry.name}`, at: cloudGot.entry.at || Date.now(), ...readDb(cloudGot.dbFile) });
}
if (!sources.length) {
  console.error('Không có bản sao lưu nào để đọc. Ghi đường dẫn bằng --from file.db, hoặc thêm --cloud để tải từ Google Drive.');
  process.exit(1);
}

collectTargets(live);
for (const s of sources) collectTargets(s);
if (!targets.size) {
  console.log(`Không thấy khách nào khớp "${query}" trong dữ liệu đang dùng lẫn ${sources.length} bản sao lưu.`);
  process.exit(0);
}

/* ------------------------------ So sánh ------------------------------ */

const liveOrderIds = new Set(live.orders.map((r) => `${r.userId}|${r.id}`));
const liveItemIds = new Set();
for (const r of live.orders) for (const it of r.data.items || []) liveItemIds.add(`${r.userId}|${it.id}`);

// Mỗi đơn lấy bản mới nhất trong các bản sao.
const found = new Map(); // userId|orderId -> { row, source }
for (const s of [...sources].sort((a, b) => a.at - b.at)) {
  for (const r of s.orders) {
    if (!shopOk(r.userId) || !belongs(r.userId, r.data)) continue;
    found.set(`${r.userId}|${r.id}`, { row: r, source: s.name });
  }
}

const money = (n) => `${Math.round(Number(n) || 0).toLocaleString('vi-VN')}đ`;
const day = (ts) => (ts ? new Date(Number(ts)).toLocaleString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' }) : '?');

const restore = [];
let moved = 0;
let present = 0;
let cancelled = 0;
for (const [k, f] of found) {
  if (liveOrderIds.has(k)) {
    present++;
    continue;
  }
  const o = f.row.data;
  if (o.status === 'cancelled') {
    cancelled++;
    continue;
  }
  const items = (o.items || []).filter((it) => !liveItemIds.has(`${f.row.userId}|${it.id}`));
  if (!items.length) {
    moved++;
    continue;
  }
  restore.push({ ...f, order: { ...o, items } });
}

for (const [userId, t] of targets) {
  console.log(`Shop ${live.users.get(userId) || userId}: khách ${[...t.keys].join(', ')}`);
}
console.log(`Đã xem ${sources.length} bản sao lưu:`);
for (const s of sources) console.log(`  ${s.name}  (${day(s.at)})`);
console.log(`Đơn của khách trong bản sao: ${found.size} · còn trong dữ liệu đang dùng: ${present} · đã gộp/tách sang đơn khác: ${moved} · đã huỷ: ${cancelled}`);

if (!restore.length) {
  console.log('Không có đơn nào bị mất để lấy lại.');
  cloudGot?.cleanup();
  process.exit(0);
}

restore.sort((a, b) => (Number(b.order.ts) || 0) - (Number(a.order.ts) || 0));
console.log(`\nSẽ lấy lại ${restore.length} đơn:`);
for (const r of restore) {
  const o = r.order;
  const total = o.items.reduce((s, it) => s + (Number(it.price) || 0) * (Number(it.qty) || 1), 0);
  console.log(`  ${o.code || o.id} · ${day(o.ts)} · ${o.status || 'new'} · ${o.items.length} món · ${money(total)}  [${r.source}]`);
  for (const it of o.items) {
    console.log(`      - ${it.name || it.comment || it.code || it.id} × ${Number(it.qty) || 1} · ${money(it.price)}`);
  }
}

if (!yes) {
  console.log('\nChưa ghi gì. Tắt server rồi chạy lại lệnh này kèm --yes để lấy lại các đơn trên.');
  cloudGot?.cleanup();
  process.exit(0);
}

/* ------------------------------ Ghi ------------------------------ */

if (await appRunning({ config: { appPort: cfg.appPort } })) {
  console.error('Server ChốtLive đang chạy. Tắt server rồi chạy lại lệnh này (server giữ dữ liệu trong bộ nhớ và sẽ ghi đè).');
  cloudGot?.cleanup();
  process.exit(1);
}

const stamp = new Date().toISOString().replace(/[-:]/g, '').replace('T', '-').slice(0, 15);
fs.mkdirSync(path.join(dataDir, 'backups'), { recursive: true });
const safety = path.join(dataDir, 'backups', `truoc-khoi-phuc-${stamp}.db`);
snapshotDb(liveFile, safety);
console.log(`\nĐã chép dữ liệu đang dùng ra ${safety}`);

const db = new DatabaseSync(liveFile);
try {
  db.exec('PRAGMA busy_timeout = 15000');
  db.exec('BEGIN');
  const minPos = db.prepare('SELECT MIN(pos) AS p FROM orders WHERE user_id = ?');
  const insOrder = db.prepare('INSERT INTO orders (user_id, id, pos, data) VALUES (?, ?, ?, ?)');
  const byShop = new Map();
  for (const r of restore) {
    if (!byShop.has(r.row.userId)) byShop.set(r.row.userId, []);
    byShop.get(r.row.userId).push(r);
  }
  for (const [userId, list] of byShop) {
    // Đơn lấy lại đứng đầu danh sách như đơn mới; lần lưu sau server tự đánh lại thứ tự.
    let pos = (Number(minPos.get(userId)?.p) || 0) - list.length;
    for (const r of list) {
      const o = r.order;
      const subtotal = o.items.reduce((s, it) => s + (Number(it.price) || 0) * (Number(it.qty) || 1), 0);
      if (o.subtotal !== undefined) o.subtotal = subtotal;
      o.total = Math.max(0, subtotal + (Number(o.shippingFee) || 0) - (Number(o.discount) || 0));
      insOrder.run(userId, String(r.row.id), pos++, JSON.stringify(o));
    }

    // Hồ sơ khách: thiếu thì lấy lại từ bản sao, rồi tính lại số đơn và tổng chi tiêu như server.
    const t = targets.get(userId);
    const liveCustomers = db.prepare('SELECT id, data FROM customers WHERE user_id = ?').all(userId)
      .map((x) => ({ id: x.id, data: JSON.parse(x.data) }));
    const hasRecord = liveCustomers.some((c) => t.keys.has(keyOf(c.data)));
    if (!hasRecord) {
      const fromBackup = [...sources].sort((a, b) => b.at - a.at)
        .flatMap((s) => s.customers).find((c) => c.userId === userId && t.keys.has(keyOf(c.data)));
      if (fromBackup) {
        const p = (Number(db.prepare('SELECT MIN(pos) AS p FROM customers WHERE user_id = ?').get(userId)?.p) || 0) - 1;
        db.prepare('INSERT OR IGNORE INTO customers (user_id, id, pos, data) VALUES (?, ?, ?, ?)')
          .run(userId, String(fromBackup.id), p, JSON.stringify(fromBackup.data));
        liveCustomers.push({ id: fromBackup.id, data: fromBackup.data });
      }
    }
    const allOrders = db.prepare('SELECT data FROM orders WHERE user_id = ?').all(userId).map((x) => JSON.parse(x.data));
    const upd = db.prepare('UPDATE customers SET data = ? WHERE user_id = ? AND id = ?');
    for (const c of liveCustomers) {
      const key = keyOf(c.data);
      if (!t.keys.has(key)) continue;
      const mine = allOrders.filter((o) => o.status !== 'cancelled' && keyOf(o) === key);
      c.data.orderCount = mine.length;
      c.data.totalSpent = mine.reduce((s, o) => s + (Number(o.total) || 0), 0);
      upd.run(JSON.stringify(c.data), userId, String(c.id));
    }
  }
  db.exec('COMMIT');
} catch (err) {
  try {
    db.exec('ROLLBACK');
  } catch {}
  throw err;
} finally {
  db.close();
  cloudGot?.cleanup();
}

console.log(`Đã lấy lại ${restore.length} đơn. Bật lại server, mở app và kéo xuống để tải lại: Lịch sử mua hàng sẽ có lại các đơn này.`);
