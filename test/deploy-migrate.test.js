/**
 * deploy/dong-goi.sh + deploy/khoi-phuc.sh kiem-tra: gói chuyển máy có đủ code, dữ liệu, cấu hình; kiểm tra phát hiện
 * gói bị sửa và khoá không mở được token Viettel Post; không in token hay khoá ra màn hình.
 * Chạy script thật trong thư mục tạm (cần bash, tar, sha256sum).
 */
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PACK = path.join(ROOT, 'deploy', 'dong-goi.sh');
const RESTORE = path.join(ROOT, 'deploy', 'khoi-phuc.sh');
const skip = process.platform === 'win32' ? 'cần bash' : false;
const KEY = 'KHOA-BI-MAT-KHONG-DUOC-IN';
const TOKEN = 'TOKEN-VTP-KHONG-DUOC-IN';

function encrypt(secret, text) {
  const key = crypto.createHash('sha256').update(secret).digest();
  const iv = crypto.randomBytes(12);
  const c = crypto.createCipheriv('aes-256-gcm', key, iv);
  const body = Buffer.concat([c.update(text, 'utf8'), c.final()]);
  return 'enc:v1:' + Buffer.concat([iv, c.getAuthTag(), body]).toString('base64');
}

function run(file, args, env = {}) {
  return new Promise((resolve) => {
    execFile('bash', [file, ...args], { env: { ...process.env, ...env } }, (err, stdout, stderr) =>
      resolve({ code: err ? err.code : 0, out: stdout + stderr })
    );
  });
}

/** Một "máy chủ" giả trong thư mục tạm, đóng gói nó và trả về đường dẫn gói. */
async function packServer({ envKey = KEY } = {}) {
  const t = fs.mkdtempSync(path.join(os.tmpdir(), 'chotlive-goi-'));
  const app = path.join(t, 'app');
  const data = path.join(t, 'data');
  fs.mkdirSync(path.join(app, 'deploy'), { recursive: true });
  fs.mkdirSync(path.join(app, 'node_modules', 'x'), { recursive: true });
  fs.mkdirSync(data);
  for (const f of ['server.js', 'package.json', 'package-lock.json']) fs.writeFileSync(path.join(app, f), '{}');
  fs.writeFileSync(path.join(app, 'node_modules', 'x', 'big.js'), 'x');
  for (const f of ['backup.mjs', 'setup.sh']) fs.copyFileSync(path.join(ROOT, 'deploy', f), path.join(app, 'deploy', f));
  const db = new DatabaseSync(path.join(data, 'susu.db'));
  db.exec("PRAGMA journal_mode = WAL; CREATE TABLE users (id TEXT PRIMARY KEY, data TEXT); INSERT INTO users VALUES ('u1', '{}'), ('u2', '{}');" +
    "CREATE TABLE orders (id TEXT PRIMARY KEY, data TEXT); INSERT INTO orders VALUES ('o1', '{}'), ('o2', '{}'), ('o3', '{}')");
  db.close();
  fs.writeFileSync(path.join(data, 'vtp-connections.json'), JSON.stringify({ u1: { siteToken: encrypt(KEY, TOKEN), phone: '0900' } }));
  fs.writeFileSync(path.join(data, 'rclone.conf'), '[drive]\n');
  const envFile = path.join(t, 'chotlive.env');
  fs.writeFileSync(envFile, `TOKEN_TTL_DAYS=30\nVTP_SECRET_KEY=${envKey}\n`);
  const caddy = path.join(t, 'Caddyfile');
  fs.writeFileSync(caddy, '# chú thích\nchotlive.1-2-3-4.sslip.io {\n\treverse_proxy 127.0.0.1:3000\n}\n');
  const out = path.join(t, 'out');
  const r = await run(PACK, [out], {
    APP_DIR: app,
    DATA_DIR: data,
    ENV_FILE: envFile,
    CADDYFILE: caddy,
    CRON_FILE: path.join(t, 'khong-co'),
    APP_USER: os.userInfo().username,
    ALLOW_NON_ROOT: '1',
    SUDO_USER: ''
  });
  assert.equal(r.code, 0, r.out);
  const file = r.out.trim().split('\n').at(-1);
  assert.match(path.basename(file), /^chotlive-goi-\d{8}-\d{6}\.tar\.gz$/);
  return { t, file, out: r.out };
}

function list(file) {
  return new Promise((resolve, reject) =>
    execFile('tar', ['-tzf', file], (err, stdout) => (err ? reject(err) : resolve(stdout.split('\n').filter(Boolean))))
  );
}

test('gói có đủ code (không có node_modules), dữ liệu, cấu hình và script khôi phục', { skip }, async () => {
  const { file, out } = await packServer();
  const names = (await list(file)).map((n) => n.replace(/^[^/]+\//, ''));
  for (const n of ['code/server.js', 'code/deploy/setup.sh', 'data/susu.db', 'data/vtp-connections.json', 'data/rclone.conf',
    'etc/chotlive.env', 'etc/Caddyfile', 'khoi-phuc.sh', 'khoi-phuc-mac.sh', 'khoi-phuc-windows.ps1', 'dong-goi.sh', 'THONG-TIN.txt', 'SHA256SUMS']) {
    assert.ok(names.includes(n), `thiếu ${n}`);
  }
  assert.ok(!names.some((n) => n.includes('node_modules')), 'không được mang node_modules');
  assert.ok(!names.some((n) => /susu\.db-(wal|shm)$/.test(n)), 'không mang file WAL: CSDL đã chụp nguyên vẹn');
  assert.ok(!out.includes(KEY) && !out.includes(TOKEN));
  assert.equal(fs.statSync(file).mode & 0o077, 0, 'gói chỉ chủ sở hữu đọc được');
});

test('kiem-tra: gói tốt thì dùng được, mở được 1/1 token, không in bí mật', { skip }, async () => {
  const { file } = await packServer();
  const r = await run(RESTORE, ['kiem-tra', file]);
  assert.equal(r.code, 0, r.out);
  assert.match(r.out, /Tài khoản: 2/);
  assert.match(r.out, /mở được bằng khoá trong gói: 1\/1/);
  assert.match(r.out, /chotlive\.1-2-3-4\.sslip\.io/);
  assert.match(r.out, /Gói dùng được/);
  assert.ok(!r.out.includes(KEY) && !r.out.includes(TOKEN));
});

test('kiem-tra: khoá trong gói không mở được token thì báo lỗi', { skip }, async () => {
  const { file } = await packServer({ envKey: 'khoa-khac' });
  const r = await run(RESTORE, ['kiem-tra', file]);
  assert.notEqual(r.code, 0);
  assert.match(r.out, /0\/1/);
  assert.match(r.out, /dán lại token/);
});

test('kiem-tra: gói bị sửa sau khi đóng thì báo lỗi', { skip }, async () => {
  const { t, file } = await packServer();
  const x = path.join(t, 'x');
  fs.mkdirSync(x);
  await new Promise((res, rej) => execFile('tar', ['-C', x, '-xzf', file], (e) => (e ? rej(e) : res())));
  const [dir] = fs.readdirSync(x);
  fs.appendFileSync(path.join(x, dir, 'etc', 'chotlive.env'), 'THEM=1\n');
  const bad = path.join(t, 'chotlive-goi-sua.tar.gz');
  await new Promise((res, rej) => execFile('tar', ['-C', x, '-czf', bad, dir], (e) => (e ? rej(e) : res())));
  const r = await run(RESTORE, ['kiem-tra', bad]);
  assert.notEqual(r.code, 0);
  assert.match(r.out, /không khớp/);
});

test('kiem-tra: file không phải gói thì báo lỗi rõ ràng', { skip }, async () => {
  const t = fs.mkdtempSync(path.join(os.tmpdir(), 'chotlive-goi-'));
  const f = path.join(t, 'rac.tar.gz');
  fs.writeFileSync(f, 'khong phai gzip');
  const r = await run(RESTORE, ['kiem-tra', f]);
  assert.notEqual(r.code, 0);
  assert.match(r.out, /Không giải nén được/);
});

/** Một CSDL "bản sao hằng ngày" có n đơn. */
function dailyDb(dir, name, orders) {
  const f = path.join(dir, name);
  const db = new DatabaseSync(f);
  db.exec("CREATE TABLE users (id TEXT PRIMARY KEY, data TEXT); CREATE TABLE orders (id TEXT PRIMARY KEY, data TEXT)");
  for (let i = 0; i < orders; i++) db.prepare('INSERT INTO orders VALUES (?, ?)').run(`o${i}`, '{}');
  db.close();
  return f;
}

test('CSDL_MOI: bản nhiều đơn hơn gói thì dùng được; ít đơn hơn thì dừng, trừ khi CHAP_NHAN_IT_DON=1', { skip }, async () => {
  const { t, file } = await packServer();
  const newer = await run(RESTORE, ['kiem-tra', file], { CSDL_MOI: dailyDb(t, 'susu-moi.db', 5) });
  assert.equal(newer.code, 0, newer.out);
  assert.match(newer.out, /CSDL trong gói: 2 tài khoản, 3 đơn/);
  assert.match(newer.out, /CSDL_MOI: +0 tài khoản, 5 đơn/);

  const older = dailyDb(t, 'susu-cu.db', 1);
  const refused = await run(RESTORE, ['kiem-tra', file], { CSDL_MOI: older });
  assert.notEqual(refused.code, 0);
  assert.match(refused.out, /1 < 3/);
  assert.match(refused.out, /CHAP_NHAN_IT_DON=1/);
  const forced = await run(RESTORE, ['kiem-tra', file], { CSDL_MOI: older, CHAP_NHAN_IT_DON: '1' });
  assert.equal(forced.code, 0, forced.out);

  const junk = path.join(t, 'rac.db');
  fs.writeFileSync(junk, 'khong phai sqlite');
  const bad = await run(RESTORE, ['kiem-tra', file], { CSDL_MOI: junk });
  assert.notEqual(bad.code, 0);
  assert.match(bad.out, /CSDL_MOI không dùng được/);
});
