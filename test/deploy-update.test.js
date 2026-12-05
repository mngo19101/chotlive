/**
 * deploy/update.sh: bản token Viettel Post chưa mã hoá chỉ được giữ khi code để quay lại chưa đọc được token
 * đã mã hoá, và không bao giờ chép đè lên kết nối mới hơn. Chạy script thật trong thư mục tạm, systemctl giả.
 */
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { after, before, test } from 'node:test';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const SCRIPT = path.join(ROOT, 'deploy', 'update.sh');
const skip = process.platform === 'win32' ? 'cần bash' : false;
const SECRET = 'TOKEN-CHUA-MA-HOA-KHONG-DUOC-IN';

let health;
let healthUrl = '';

before(async () => {
  if (skip) return;
  health = http.createServer((_req, res) => res.end('ok'));
  await new Promise((r) => health.listen(0, '127.0.0.1', r));
  healthUrl = `http://127.0.0.1:${health.address().port}/healthz`;
});

after(() => health?.close());

/** Một thư mục code: `encrypts` là bản đã biết mã hoá token Viettel Post. */
function code(dir, encrypts) {
  fs.mkdirSync(path.join(dir, 'server'), { recursive: true });
  fs.mkdirSync(path.join(dir, 'deploy'), { recursive: true });
  fs.mkdirSync(path.join(dir, 'node_modules'), { recursive: true });
  fs.writeFileSync(path.join(dir, 'vtp.js'), encrypts ? "const ENC_PREFIX = 'enc:v1:';\n" : 'export const vtp = 1;\n');
  fs.writeFileSync(path.join(dir, 'server', 'config.js'), '');
  fs.writeFileSync(path.join(dir, 'server.js'), '');
  fs.copyFileSync(path.join(ROOT, 'deploy', 'backup.mjs'), path.join(dir, 'deploy', 'backup.mjs'));
}

function setup() {
  const t = fs.mkdtempSync(path.join(os.tmpdir(), 'chotlive-update-'));
  const dirs = {
    APP_DIR: path.join(t, 'app'),
    NEW_DIR: path.join(t, 'new'),
    OLD_DIR: path.join(t, 'old'),
    DATA_DIR: path.join(t, 'data'),
    BACKUP_DIR: path.join(t, 'backups'),
    ENV_FILE: path.join(t, 'chotlive.env')
  };
  fs.mkdirSync(dirs.DATA_DIR);
  fs.mkdirSync(dirs.BACKUP_DIR);
  fs.writeFileSync(dirs.ENV_FILE, 'PORT=3000\n');
  const bin = path.join(t, 'bin');
  fs.mkdirSync(bin);
  // systemctl giả: dịch vụ luôn chạy, không bị bật lại; npm giả: không tải gì.
  fs.writeFileSync(path.join(bin, 'systemctl'), '#!/bin/sh\ncase "$1" in show) echo 0 ;; *) exit 0 ;; esac\n', { mode: 0o755 });
  fs.writeFileSync(path.join(bin, 'npm'), '#!/bin/sh\nexit 0\n', { mode: 0o755 });
  const db = new DatabaseSync(path.join(dirs.DATA_DIR, 'susu.db'));
  db.exec('CREATE TABLE t (x)');
  db.close();
  const vtpFile = path.join(dirs.DATA_DIR, 'vtp-connections.json');
  const plainCopy = path.join(dirs.BACKUP_DIR, 'vtp-connections.truoc-khi-ma-hoa.json');
  const run = (cmd, extra = {}) =>
    new Promise((resolve) => {
      execFile(
        'bash',
        [SCRIPT, cmd],
        {
          env: {
            ...process.env,
            ...dirs,
            PATH: `${bin}:${process.env.PATH}`,
            SYSTEMCTL: path.join(bin, 'systemctl'),
            APP_USER: os.userInfo().username,
            ALLOW_NON_ROOT: '1',
            HEALTH_URL: healthUrl,
            STABLE_SECONDS: '0',
            ...extra
          }
        },
        (err, stdout, stderr) => {
          const out = stdout + stderr;
          assert.ok(!out.includes(SECRET), 'script không được in token');
          resolve({ code: err ? err.code : 0, out });
        }
      );
    });
  return { t, dirs, vtpFile, plainCopy, run, cleanup: () => fs.rmSync(t, { recursive: true, force: true }) };
}

const plain = JSON.stringify({ shop1: { token: SECRET } });
const encrypted = (v) => JSON.stringify({ shop1: { token: `enc:v1:${v}` } });

test('lần đầu lên bản mã hoá: giữ bản chưa mã hoá tới khi chạy finish, sau đó không quay về code cũ một cách lặng lẽ', { skip }, async () => {
  const s = setup();
  try {
    code(s.dirs.APP_DIR, false);
    code(s.dirs.NEW_DIR, true);
    fs.writeFileSync(s.vtpFile, plain);
    if (process.getuid?.() === 0) {
      const prep = await s.run('prepare');
      assert.equal(prep.code, 0, prep.out);
      assert.equal(fs.readFileSync(s.plainCopy, 'utf8'), plain);
      assert.equal(fs.statSync(s.plainCopy).mode & 0o777, 0o600);
    } else {
      fs.copyFileSync(s.vtpFile, s.plainCopy);
    }

    const sw = await s.run('switch');
    assert.equal(sw.code, 0, sw.out);
    assert.ok(fs.existsSync(s.plainCopy), 'còn code cũ chưa biết mã hoá: giữ bản chưa mã hoá để quay lại');
    assert.match(sw.out, /update\.sh finish/);
    // Code mới mã hoá token khi khởi động.
    fs.writeFileSync(s.vtpFile, encrypted('moi'));

    const fin = await s.run('finish');
    assert.equal(fin.code, 0, fin.out);
    assert.ok(!fs.existsSync(s.plainCopy), 'finish xoá bản chưa mã hoá');

    const back = await s.run('rollback');
    assert.notEqual(back.code, 0, 'không quay về code không đọc được token khi đã xoá bản chưa mã hoá');
    assert.match(back.out, /FORCE_ROLLBACK=1/);
    assert.equal(fs.readFileSync(path.join(s.dirs.APP_DIR, 'vtp.js'), 'utf8').includes('enc:v1:'), true, 'vẫn chạy code mới');

    const forced = await s.run('rollback', { FORCE_ROLLBACK: '1' });
    assert.equal(forced.code, 0, forced.out);
    assert.equal(fs.readFileSync(path.join(s.dirs.APP_DIR, 'vtp.js'), 'utf8').includes('enc:v1:'), false);
  } finally {
    s.cleanup();
  }
});

test('quay về code chưa biết mã hoá: trả lại bản chưa mã hoá như trước', { skip }, async () => {
  const s = setup();
  try {
    code(s.dirs.APP_DIR, false);
    code(s.dirs.NEW_DIR, true);
    fs.writeFileSync(s.vtpFile, plain);
    fs.copyFileSync(s.vtpFile, s.plainCopy);
    assert.equal((await s.run('switch')).code, 0);
    fs.writeFileSync(s.vtpFile, encrypted('moi'));
    const back = await s.run('rollback');
    assert.equal(back.code, 0, back.out);
    assert.equal(fs.readFileSync(s.vtpFile, 'utf8'), plain);
  } finally {
    s.cleanup();
  }
});

test('lần cập nhật sau (code cũ đã biết mã hoá): xoá bản chưa mã hoá còn sót, quay lại không chép đè kết nối mới', { skip }, async () => {
  const s = setup();
  try {
    code(s.dirs.APP_DIR, true);
    code(s.dirs.NEW_DIR, true);
    // Bản chưa mã hoá còn từ lần lên bản mã hoá; sau đó shop đã đổi token.
    fs.writeFileSync(s.plainCopy, plain);
    fs.writeFileSync(s.vtpFile, encrypted('token-moi-cua-shop'));
    if (process.getuid?.() === 0) {
      const prep = await s.run('prepare');
      assert.equal(prep.code, 0, prep.out);
      assert.equal(fs.readFileSync(s.plainCopy, 'utf8'), plain, 'prepare không chép thêm bản nào');
    }

    const sw = await s.run('switch');
    assert.equal(sw.code, 0, sw.out);
    assert.ok(!fs.existsSync(s.plainCopy), 'code để quay lại đọc được token mã hoá: xoá bản chưa mã hoá');

    // Dù vì lý do gì còn bản cũ, quay lại cũng không được chép đè lên kết nối mới.
    fs.writeFileSync(s.plainCopy, plain);
    const back = await s.run('rollback');
    assert.equal(back.code, 0, back.out);
    assert.equal(fs.readFileSync(s.vtpFile, 'utf8'), encrypted('token-moi-cua-shop'));
  } finally {
    s.cleanup();
  }
});

test('code đang chạy đã biết mã hoá mà file token chưa mã hoá: prepare không giữ bản chưa mã hoá', { skip: skip || (process.getuid?.() !== 0 && 'cần quyền root (chown file môi trường)') }, async () => {
  const s = setup();
  try {
    code(s.dirs.APP_DIR, true);
    code(s.dirs.NEW_DIR, true);
    fs.writeFileSync(s.vtpFile, plain);
    const prep = await s.run('prepare');
    assert.equal(prep.code, 0, prep.out);
    assert.ok(!fs.existsSync(s.plainCopy));
    assert.match(fs.readFileSync(s.dirs.ENV_FILE, 'utf8'), /^VTP_SECRET_KEY=./m);
  } finally {
    s.cleanup();
  }
});
