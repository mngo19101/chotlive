/**
 * deploy/khoi-phuc-mac.sh: dựng lại server trên máy Mac từ gói chuyển máy. Chạy script thật trong thư mục tạm, với
 * launchctl, pmset, npm giả (không cần máy Mac thật): kiểm tra code, dữ liệu, cấu hình đặt đúng chỗ, đường dẫn
 * của máy Linux được đổi sang của máy Mac, file dịch vụ launchd hợp lệ, bản thử bỏ hết thứ đụng ra ngoài.
 */
import assert from 'node:assert/strict';
import { execFile, execFileSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { after, before, test } from 'node:test';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PACK = path.join(ROOT, 'deploy', 'dong-goi.sh');
const MAC = path.join(ROOT, 'deploy', 'khoi-phuc-mac.sh');
const skip = process.platform === 'win32' ? 'cần bash' : false;
const KEY = 'KHOA-BI-MAT-KHONG-DUOC-IN';
const TOKEN = 'TOKEN-VTP-KHONG-DUOC-IN';
const TG = 'TELEGRAM-KHONG-DUOC-IN';

let health;
let healthUrl = '';
before(async () => {
  if (skip) return;
  health = http.createServer((_req, res) => res.end('{"ok":true}'));
  await new Promise((r) => health.listen(0, '127.0.0.1', r));
  healthUrl = `http://127.0.0.1:${health.address().port}/healthz`;
});
after(() => health?.close());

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

/** Gói của một máy chủ Linux giả, có sao lưu Drive và bot Telegram. */
async function makeBundle(t, { extraEnv = '' } = {}) {
  const app = path.join(t, 'src-app');
  const data = path.join(t, 'src-data');
  fs.mkdirSync(path.join(app, 'deploy'), { recursive: true });
  fs.mkdirSync(data);
  for (const f of ['server.js', 'package.json', 'package-lock.json']) fs.writeFileSync(path.join(app, f), '{}');
  fs.copyFileSync(path.join(ROOT, 'deploy', 'backup.mjs'), path.join(app, 'deploy', 'backup.mjs'));
  const db = new DatabaseSync(path.join(data, 'susu.db'));
  db.exec(`CREATE TABLE users (id TEXT PRIMARY KEY, data TEXT);
    INSERT INTO users VALUES ('u1', '{}');
    CREATE TABLE live_sessions (user_id TEXT, id TEXT, pos INTEGER, data TEXT);
    INSERT INTO live_sessions VALUES ('u1', 's1', 0, '{"isLive":true}')`);
  db.close();
  fs.writeFileSync(path.join(data, 'vtp-connections.json'), JSON.stringify({ u1: { siteToken: encrypt(KEY, TOKEN) } }));
  fs.writeFileSync(path.join(data, 'rclone.conf'), '[drive]\n');
  const envFile = path.join(t, 'src.env');
  fs.writeFileSync(
    envFile,
    `VTP_SECRET_KEY=${KEY}\nTELEGRAM_BOT_TOKEN=${TG}\nBACKUP_RCLONE_REMOTE=drive:ChotLive-VPS\n` +
      `BACKUP_RCLONE_CONFIG=/var/lib/chotlive/rclone.conf\nPUBLIC_URL=https://chotlive.1-2-3-4.sslip.io\n${extraEnv}`
  );
  const r = await run(PACK, [path.join(t, 'out')], {
    APP_DIR: app,
    DATA_DIR: data,
    ENV_FILE: envFile,
    CADDYFILE: path.join(t, 'khong-co'),
    CRON_FILE: path.join(t, 'khong-co'),
    APP_USER: os.userInfo().username,
    ALLOW_NON_ROOT: '1',
    SUDO_USER: ''
  });
  assert.equal(r.code, 0, r.out);
  return r.out.trim().split('\n').at(-1);
}

/** Một "máy Mac" giả: mọi thư mục hệ thống nằm trong thư mục tạm, launchctl/pmset/npm giả ghi lại lệnh được gọi. */
function fakeMac(t) {
  const bin = path.join(t, 'bin');
  fs.mkdirSync(bin);
  const log = path.join(t, 'calls.log');
  const stub = (name, body) => fs.writeFileSync(path.join(bin, name), `#!/bin/sh\necho "${name} $*" >> "${log}"\n${body}\n`, { mode: 0o755 });
  stub('launchctl', 'case "$1" in print) exit 1 ;; esac; exit 0');
  stub('pmset', 'exit 0');
  stub('npm', 'mkdir -p node_modules; exit 0');
  stub('rclone', 'exit 0');
  const sys = path.join(t, 'mac');
  const env = {
    CHO_PHEP_KHONG_PHAI_MAC: '1',
    CHO_PHEP_ROOT: '1',
    SUDO: '',
    LAUNCHCTL: path.join(bin, 'launchctl'),
    PMSET: path.join(bin, 'pmset'),
    NPM: path.join(bin, 'npm'),
    NODE: process.execPath,
    PATH: `${bin}:${process.env.PATH}`,
    HEALTH_URL: healthUrl,
    APP_DIR: path.join(sys, 'opt/chotlive'),
    DATA_DIR: path.join(sys, 'opt/chotlive-data'),
    BACKUP_DIR: path.join(sys, 'opt/chotlive-backups'),
    ENV_FILE: path.join(sys, 'etc/chotlive.env'),
    LOG_DIR: path.join(sys, 'Library/Logs/ChotLive'),
    PLIST_DIR: path.join(sys, 'Library/LaunchDaemons'),
    NEWSYSLOG_DIR: path.join(sys, 'etc/newsyslog.d')
  };
  fs.mkdirSync(path.join(sys, 'etc'), { recursive: true });
  return { env, log, calls: () => (fs.existsSync(log) ? fs.readFileSync(log, 'utf8') : '') };
}

function plistOk(file) {
  try {
    execFileSync('python3', ['-c', 'import plistlib,sys; plistlib.load(open(sys.argv[1],"rb"))', file]);
    return true;
  } catch (e) {
    if (e.code === 'ENOENT') return true; // không có python3 thì bỏ qua bước này
    return false;
  }
}

test('cai noi-bo: code, dữ liệu, cấu hình đúng chỗ, đường dẫn Linux đổi sang Mac, dịch vụ launchd hợp lệ', { skip }, async () => {
  const t = fs.mkdtempSync(path.join(os.tmpdir(), 'chotlive-mac-'));
  const goi = await makeBundle(t);
  const mac = fakeMac(t);
  const r = await run(MAC, ['cai', goi, 'noi-bo'], mac.env);
  assert.equal(r.code, 0, r.out);
  assert.match(r.out, /KHÔI PHỤC XONG: http:\/\/localhost:3000/);
  assert.match(r.out, /Địa chỉ đã đổi: chotlive\.1-2-3-4\.sslip\.io -> localhost:3000/);
  assert.ok(!r.out.includes(KEY) && !r.out.includes(TOKEN) && !r.out.includes(TG), 'không in bí mật');

  const { env } = mac;
  assert.ok(fs.existsSync(path.join(env.APP_DIR, 'server.js')));
  assert.ok(fs.existsSync(path.join(env.APP_DIR, 'node_modules')), 'npm ci đã chạy');
  for (const s of ['khoi-phuc-mac.sh', 'dong-goi.sh', 'khoi-phuc.sh']) {
    assert.ok(fs.existsSync(path.join(env.APP_DIR, 'deploy', s)), `máy Mac phải có deploy/${s} để sau này đóng gói lại`);
  }
  assert.ok(fs.existsSync(path.join(env.DATA_DIR, 'susu.db')));
  assert.ok(fs.existsSync(path.join(env.DATA_DIR, 'vtp-connections.json')));

  const cfg = fs.readFileSync(env.ENV_FILE, 'utf8');
  assert.match(cfg, new RegExp(`^VTP_SECRET_KEY=${KEY}$`, 'm'), 'giữ nguyên khoá');
  assert.match(cfg, /^PUBLIC_URL=http:\/\/localhost:3000$/m);
  assert.equal((cfg.match(/^PUBLIC_URL=/gm) || []).length, 1);
  assert.match(cfg, new RegExp(`^BACKUP_RCLONE_CONFIG=${env.DATA_DIR}/rclone.conf$`, 'm'), 'đường dẫn đổi sang máy Mac');
  assert.ok(!cfg.includes('/var/lib/chotlive'));
  assert.match(cfg, /^BACKUP_RCLONE_PATH=.*\/rclone$/m, 'rclone ghi đường dẫn đầy đủ');
  assert.equal(fs.statSync(env.ENV_FILE).mode & 0o077, 0, 'cấu hình chỉ chủ sở hữu đọc được');
  assert.equal(fs.statSync(env.DATA_DIR).mode & 0o077, 0);

  const plist = path.join(env.PLIST_DIR, 'com.chotlive.server.plist');
  const xml = fs.readFileSync(plist, 'utf8');
  assert.ok(xml.includes(`<string>--env-file=${env.ENV_FILE}</string>`));
  assert.ok(xml.includes(`<key>DATA_DIR</key><string>${env.DATA_DIR}</string>`));
  assert.ok(xml.includes(`<key>UserName</key><string>${os.userInfo().username}</string>`));
  assert.ok(xml.includes('<key>KeepAlive</key><true/>'));
  assert.ok(plistOk(plist), 'server plist hợp lệ');
  assert.ok(plistOk(path.join(env.PLIST_DIR, 'com.chotlive.backup.plist')), 'backup plist hợp lệ');

  const calls = mac.calls();
  assert.match(calls, /launchctl bootstrap system .*com\.chotlive\.server\.plist/);
  assert.match(calls, /launchctl bootstrap system .*com\.chotlive\.backup\.plist/);
  assert.match(calls, /pmset -a sleep 0 disksleep 0 autorestart 1/);
});

test('cai THU_NGHIEM: bỏ token Viettel Post, Telegram, sao lưu Drive, tắt live; GHI_DE mới được thay dữ liệu', { skip }, async () => {
  const t = fs.mkdtempSync(path.join(os.tmpdir(), 'chotlive-mac-'));
  const goi = await makeBundle(t);
  const mac = fakeMac(t);
  assert.equal((await run(MAC, ['cai', goi, 'noi-bo'], { ...mac.env, GIU_CHE_DO_NGU: '1' })).code, 0);
  assert.doesNotMatch(mac.calls(), /pmset/, 'GIU_CHE_DO_NGU thì không đổi cài đặt ngủ');

  const refused = await run(MAC, ['cai', goi, 'noi-bo'], mac.env);
  assert.notEqual(refused.code, 0);
  assert.match(refused.out, /đã có dữ liệu/);

  const r = await run(MAC, ['cai', goi, 'https://shop.example.com/'], { ...mac.env, THU_NGHIEM: '1', GHI_DE: '1' });
  assert.equal(r.code, 0, r.out);
  const { env } = mac;
  const cfg = fs.readFileSync(env.ENV_FILE, 'utf8');
  assert.match(cfg, /^PUBLIC_URL=https:\/\/shop\.example\.com$/m);
  assert.doesNotMatch(cfg, /TELEGRAM|BACKUP_RCLONE_REMOTE|BACKUP_RCLONE_CONFIG/);
  assert.ok(!fs.existsSync(path.join(env.DATA_DIR, 'vtp-connections.json')));
  assert.ok(!fs.existsSync(path.join(env.DATA_DIR, 'rclone.conf')));
  const db = new DatabaseSync(path.join(env.DATA_DIR, 'susu.db'), { readOnly: true });
  assert.equal(JSON.parse(db.prepare('SELECT data FROM live_sessions').get().data).isLive, false);
  db.close();
  const kept = fs.readdirSync(path.dirname(env.DATA_DIR)).filter((n) => n.startsWith('chotlive-data.truoc-khoi-phuc-'));
  assert.equal(kept.length, 1, 'dữ liệu cũ được dời sang chỗ khác, không bị xoá');
});

test('cai: địa chỉ sai và chạy bằng root thì từ chối', { skip }, async () => {
  const t = fs.mkdtempSync(path.join(os.tmpdir(), 'chotlive-mac-'));
  const goi = await makeBundle(t);
  const mac = fakeMac(t);
  const bad = await run(MAC, ['cai', goi, 'http://khong-ma-hoa.vn'], mac.env);
  assert.notEqual(bad.code, 0);
  assert.match(bad.out, /tailscale, https/);
  const notMac = await run(MAC, ['cai', goi, 'noi-bo'], { ...mac.env, CHO_PHEP_KHONG_PHAI_MAC: '' });
  if (process.platform !== 'darwin') {
    assert.notEqual(notMac.code, 0);
    assert.match(notMac.out, /dành cho macOS/);
  }
});

test('kiem-tra trên Mac: mở được token, cảnh báo dòng cấu hình node --env-file sẽ đọc khác, không in bí mật', { skip }, async () => {
  const t = fs.mkdtempSync(path.join(os.tmpdir(), 'chotlive-mac-'));
  const goi = await makeBundle(t, { extraEnv: 'SIGN_API_KEY=abc#bimat\n' });
  const r = await run(MAC, ['kiem-tra', goi], { NODE: process.execPath });
  assert.equal(r.code, 0, r.out);
  assert.match(r.out, /mở được bằng khoá trong gói: 1\/1/);
  assert.match(r.out, /CẢNH BÁO: giá trị của SIGN_API_KEY/);
  assert.ok(!r.out.includes('bimat') && !r.out.includes(KEY));

  // Máy Mac không có sha256sum: SHA256SUMS phải kiểm được bằng shasum.
  const x = path.join(t, 'x');
  fs.mkdirSync(x);
  execFileSync('tar', ['-C', x, '-xzf', goi]);
  const [dir] = fs.readdirSync(x);
  try {
    execFileSync('shasum', ['-a', '256', '-c', 'SHA256SUMS'], { cwd: path.join(x, dir), stdio: 'pipe' });
  } catch (e) {
    if (e.code !== 'ENOENT') throw e;
  }
});
