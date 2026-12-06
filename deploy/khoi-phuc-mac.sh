#!/bin/bash
# Dựng lại ChốtLive chạy THẲNG trên một máy Mac (macOS 13 trở lên, chip Apple hoặc Intel) từ một gói chotlive-goi-*.tar.gz.
# Không cần máy ảo. Server tự bật khi khởi động máy (không cần đăng nhập), tự chạy lại nếu bị tắt, sao lưu 3 giờ sáng.
# Xem docs/chuyen-may-chu.md, mục "Chạy trên máy Mac". Viết cho bash 3.2 có sẵn trên macOS.
#
#   bash khoi-phuc-mac.sh kiem-tra GOI.tar.gz        chỉ kiểm tra gói, không cài gì (cần node >= 22.13)
#   bash khoi-phuc-mac.sh cai GOI.tar.gz DIA_CHI     cài và chạy. DIA_CHI là một trong:
#        tailscale     mở ra internet bằng Tailscale Funnel (cài app Tailscale và đăng nhập trước)
#        https://...   địa chỉ bạn đã tự trỏ về máy này, ví dụ Cloudflare Tunnel trỏ tới http://localhost:3000
#        noi-bo        chỉ mở được trên chính máy Mac này (http://localhost:3000), dùng để thử
#   bash khoi-phuc-mac.sh trang-thai | dung | bat    xem tình trạng, tắt, bật lại server
#
# Chạy bằng tài khoản thường, KHÔNG gõ sudo: script tự hỏi mật khẩu máy Mac một lần khi cần quyền quản trị.
# Biến tuỳ chọn khi cai: THU_NGHIEM=1 (bản thử: không token Viettel Post, Telegram, sao lưu Drive, không nối lại live),
# GHI_DE=1 (máy đã có dữ liệu ChốtLive: vẫn cài, dữ liệu cũ dời sang *.truoc-khoi-phuc-*),
# GIU_CHE_DO_NGU=1 (không đổi cài đặt ngủ của máy),
# CSDL_MOI=/duong/dan/susu-....db (dùng CSDL này thay cho CSDL trong gói, khi có bản mới hơn gói;
# ít đơn hơn CSDL trong gói thì dừng, trừ khi thêm CHAP_NHAN_IT_DON=1).
set -euo pipefail

APP_DIR="${APP_DIR:-/opt/chotlive}"
DATA_DIR="${DATA_DIR:-/opt/chotlive-data}"
BACKUP_DIR="${BACKUP_DIR:-/opt/chotlive-backups}"
ENV_FILE="${ENV_FILE:-/etc/chotlive.env}"
LOG_DIR="${LOG_DIR:-/Library/Logs/ChotLive}"
PLIST_DIR="${PLIST_DIR:-/Library/LaunchDaemons}"
NEWSYSLOG_DIR="${NEWSYSLOG_DIR:-/etc/newsyslog.d}"
LABEL="${LABEL:-com.chotlive.server}"
BACKUP_LABEL="${BACKUP_LABEL:-com.chotlive.backup}"
PORT="${PORT:-3000}"
HEALTH_URL="${HEALTH_URL:-http://127.0.0.1:$PORT/healthz}"
SUDO="${SUDO-sudo}"
LAUNCHCTL="${LAUNCHCTL:-launchctl}"
PMSET="${PMSET:-pmset}"
RUN_USER="${RUN_USER:-$(id -un)}"
RUN_GROUP="${RUN_GROUP:-$(id -gn "$RUN_USER" 2>/dev/null || echo staff)}"
PLIST="$PLIST_DIR/$LABEL.plist"
BACKUP_PLIST="$PLIST_DIR/$BACKUP_LABEL.plist"
LOG_FILE="$LOG_DIR/server.log"
STAMP="$(date +%Y%m%d-%H%M%S)"

say() { echo "==> $*"; }
die() { echo "LỖI: $*" >&2; exit 1; }
as_root() { if [ -n "$SUDO" ]; then $SUDO "$@"; else "$@"; fi; }

node_ok() {
  [ -x "$1" ] && "$1" -e 'const [a,b]=process.versions.node.split(".").map(Number);process.exit(a>22||(a===22&&b>=13)?0:1)' 2>/dev/null
}
find_node() {
  local n
  for n in "${NODE:-}" "$(command -v node 2>/dev/null || true)" /opt/homebrew/opt/node@22/bin/node /usr/local/opt/node@22/bin/node \
    /usr/local/bin/node /opt/homebrew/bin/node; do
    if [ -n "$n" ] && node_ok "$n"; then echo "$n"; return 0; fi
  done
  return 1
}

sha_check() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum --quiet -c SHA256SUMS; else shasum -a 256 -c SHA256SUMS >/dev/null; fi
}

T="$(mktemp -d /tmp/chotlive-khoi-phuc.XXXXXX)"
chmod 700 "$T"
trap 'rm -rf "$T"' EXIT

unpack() {
  [ -f "$1" ] || die "Không thấy file gói: $1"
  tar -C "$T" -xzf "$1" || die "Không giải nén được $1 (file hỏng hoặc chưa tải xong?)."
  local d n=0 found=""
  for d in "$T"/chotlive-goi-*; do
    [ -d "$d" ] && { found="$d"; n=$((n + 1)); }
  done
  [ "$n" -eq 1 ] || die "$1 không phải gói ChốtLive (thiếu thư mục chotlive-goi-*)."
  echo "$found"
}

check() {
  local G="$1" NODE_BIN="$2" f
  say "Kiểm tra gói $(basename "$G")"
  for f in code/server.js code/package.json code/package-lock.json data/susu.db etc/chotlive.env SHA256SUMS; do
    [ -f "$G/$f" ] || die "Gói thiếu $f."
  done
  (cd "$G" && sha_check) || die "Gói bị sai lệch so với lúc đóng (mã kiểm tra không khớp)."
  # Không in token hay khoá: chỉ đếm.
  "$NODE_BIN" --no-warnings -e '
    const fs = require("fs"), path = require("path"), crypto = require("crypto"), util = require("util");
    const { DatabaseSync } = require("node:sqlite");
    const dir = process.argv[1];
    const db = new DatabaseSync(path.join(dir, "data/susu.db"), { readOnly: true });
    if (db.prepare("PRAGMA integrity_check").get().integrity_check !== "ok") {
      console.error("LỖI: CSDL trong gói bị hỏng.");
      process.exit(1);
    }
    const users = db.prepare("SELECT count(*) AS n FROM users").get().n;
    db.close();
    const text = fs.readFileSync(path.join(dir, "etc/chotlive.env"), "utf8").replace(/\r/g, "");
    const env = {};
    for (const line of text.split("\n")) {
      const m = line.match(/^([A-Za-z0-9_]+)=(.*)$/);
      if (m) env[m[1]] = m[2].trim();
    }
    // Trên Mac, server đọc cấu hình bằng node --env-file: báo những dòng node sẽ đọc khác đi (dấu #, dấu nháy).
    if (util.parseEnv) {
      const parsed = util.parseEnv(text);
      const odd = Object.keys(env).filter((k) => parsed[k] !== env[k]);
      if (odd.length) console.log(`    CẢNH BÁO: giá trị của ${odd.join(", ")} có ký tự đặc biệt, có thể bị đọc sai trên Mac.`);
    }
    const sha = (s) => crypto.createHash("sha256").update(String(s)).digest();
    const keys = [];
    if (env.VTP_SECRET_KEY) keys.push(sha(env.VTP_SECRET_KEY));
    try {
      const f = fs.readFileSync(path.join(dir, "data/vtp-secret.key"), "utf8").trim();
      if (f) keys.push(sha(f));
    } catch {}
    const opens = (v) => {
      const raw = Buffer.from(v.slice(7), "base64");
      return keys.some((k) => {
        try {
          const d = crypto.createDecipheriv("aes-256-gcm", k, raw.subarray(0, 12));
          d.setAuthTag(raw.subarray(12, 28));
          d.update(raw.subarray(28));
          d.final();
          return true;
        } catch { return false; }
      });
    };
    let total = 0, good = 0;
    const file = path.join(dir, "data/vtp-connections.json");
    if (fs.existsSync(file)) {
      for (const conn of Object.values(JSON.parse(fs.readFileSync(file, "utf8")) || {})) {
        for (const f of ["siteToken", "partnerToken"]) {
          const v = conn && conn[f];
          if (typeof v !== "string" || !v) continue;
          total++;
          if (!v.startsWith("enc:v1:") || opens(v)) good++;
        }
      }
    }
    console.log(`    Tài khoản: ${users}`);
    console.log(`    Token Viettel Post mở được bằng khoá trong gói: ${good}/${total}`);
    if (good < total) {
      console.error("LỖI: khoá VTP_SECRET_KEY trong gói không mở được token. Khôi phục bằng gói này thì các shop phải dán lại token Viettel Post.");
      process.exit(2);
    }
  ' "$G"
  [ -f "$G/THONG-TIN.txt" ] && sed -n '1,4p' "$G/THONG-TIN.txt" | sed 's/^/    /'
  say "Gói dùng được."
}

# Địa chỉ cũ của gói: tên miền trong Caddyfile (máy Linux) hoặc PUBLIC_URL (máy Mac).
old_address() {
  local G="$1" a=""
  [ -f "$G/etc/Caddyfile" ] && a="$(grep -m1 -E '^[^#[:space:]][^[:space:]]* *\{' "$G/etc/Caddyfile" | awk '{print $1}' || true)"
  [ -z "$a" ] && a="$(tr -d '\r' <"$G/etc/chotlive.env" | sed -n 's#^PUBLIC_URL=https\{0,1\}://##p' | sed 's#/.*##' | head -1)"
  echo "$a"
}

install_node() {
  say "Cài Node.js 22 (bản chính thức từ nodejs.org)"
  local base=https://nodejs.org/dist/latest-v22.x line name sum
  line="$(curl -fsSL "$base/SHASUMS256.txt" | grep -E ' node-v22\.[0-9.]+\.pkg$' | head -1)" || die "Không tải được danh sách Node.js."
  sum="${line%% *}"
  name="${line##* }"
  curl -fsSL -o "$T/$name" "$base/$name" || die "Không tải được $name."
  [ "$(shasum -a 256 "$T/$name" | awk '{print $1}')" = "$sum" ] || die "File $name tải về bị sai mã kiểm tra."
  as_root installer -pkg "$T/$name" -target / >/dev/null
}

# CSDL_MOI: CSDL mới hơn bản trong gói (bản sao hằng ngày tải về laptop, hoặc bản lấy từ Google Drive đã giải mã).
# Kiểm tra trước khi đụng vào gì, in số tài khoản và đơn của cả hai để so.
check_newer_db() {
  local NODE_BIN="$1" G="$2"
  [ -f "$CSDL_MOI" ] || die "Không thấy CSDL_MOI: $CSDL_MOI"
  "$NODE_BIN" --no-warnings -e '
    const { DatabaseSync } = require("node:sqlite");
    const info = (f) => {
      const db = new DatabaseSync(f, { readOnly: true });
      if (db.prepare("PRAGMA integrity_check").get().integrity_check !== "ok") throw new Error(f + " bị hỏng");
      const n = (t) => { try { return db.prepare(`SELECT count(*) AS n FROM "${t}"`).get().n; } catch { return "?"; } };
      const r = { text: `${n("users")} tài khoản, ${n("orders")} đơn, ${n("customers")} khách`, orders: n("orders") };
      db.close();
      return r;
    };
    let a, b;
    try { a = info(process.argv[1]); b = info(process.argv[2]); } catch (e) { console.error("LỖI: " + e.message); process.exit(1); }
    console.log(`    CSDL trong gói: ${a.text}`);
    console.log(`    CSDL_MOI:       ${b.text}`);
    if (typeof a.orders === "number" && typeof b.orders === "number" && b.orders < a.orders && process.env.CHAP_NHAN_IT_DON !== "1") {
      console.error(`LỖI: CSDL_MOI có ít đơn hơn CSDL trong gói (${b.orders} < ${a.orders}): nhiều khả năng nó CŨ hơn gói. Chỉ dùng CSDL_MOI khi nó mới hơn gói. Chắc chắn vẫn dùng (ví dụ đã xoá bớt đơn) thì thêm CHAP_NHAN_IT_DON=1.`);
      process.exit(3);
    }
  ' "$G/data/susu.db" "$CSDL_MOI" || die "CSDL_MOI không dùng được."
}

xml() { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }

write_plists() {
  local NODE_BIN="$1" NODE_DIR
  NODE_DIR="$(dirname "$NODE_BIN")"
  cat >"$T/server.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key><string>$LABEL</string>
	<key>UserName</key><string>$(xml "$RUN_USER")</string>
	<key>WorkingDirectory</key><string>$(xml "$APP_DIR")</string>
	<key>ProgramArguments</key>
	<array>
		<string>$(xml "$NODE_BIN")</string>
		<string>--env-file=$(xml "$ENV_FILE")</string>
		<string>--no-warnings</string>
		<string>server.js</string>
	</array>
	<key>EnvironmentVariables</key>
	<dict>
		<key>NODE_ENV</key><string>production</string>
		<key>HOST</key><string>127.0.0.1</string>
		<key>PORT</key><string>$PORT</string>
		<key>DATA_DIR</key><string>$(xml "$DATA_DIR")</string>
		<key>PATH</key><string>$(xml "$NODE_DIR"):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
	</dict>
	<key>RunAtLoad</key><true/>
	<key>KeepAlive</key><true/>
	<key>ThrottleInterval</key><integer>5</integer>
	<key>ExitTimeOut</key><integer>20</integer>
	<key>SoftResourceLimits</key><dict><key>NumberOfFiles</key><integer>65535</integer></dict>
	<key>StandardOutPath</key><string>$(xml "$LOG_FILE")</string>
	<key>StandardErrorPath</key><string>$(xml "$LOG_FILE")</string>
</dict>
</plist>
EOF
  cat >"$T/backup.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key><string>$BACKUP_LABEL</string>
	<key>UserName</key><string>$(xml "$RUN_USER")</string>
	<key>WorkingDirectory</key><string>$(xml "$APP_DIR")</string>
	<key>ProgramArguments</key>
	<array>
		<string>$(xml "$NODE_BIN")</string>
		<string>--no-warnings</string>
		<string>deploy/backup.mjs</string>
		<string>$(xml "$DATA_DIR")</string>
		<string>$(xml "$BACKUP_DIR")</string>
		<string>5</string>
	</array>
	<key>StartCalendarInterval</key><dict><key>Hour</key><integer>3</integer><key>Minute</key><integer>0</integer></dict>
	<key>StandardOutPath</key><string>$(xml "$LOG_DIR/backup.log")</string>
	<key>StandardErrorPath</key><string>$(xml "$LOG_DIR/backup.log")</string>
</dict>
</plist>
EOF
  if command -v plutil >/dev/null 2>&1; then
    plutil -lint "$T/server.plist" "$T/backup.plist" >/dev/null || die "File cấu hình dịch vụ bị lỗi."
  fi
  as_root mkdir -p "$PLIST_DIR"
  as_root install -m 644 "$T/server.plist" "$PLIST"
  as_root install -m 644 "$T/backup.plist" "$BACKUP_PLIST"
  # Nhật ký server: xoay vòng khi quá 10 MB, giữ 7 bản.
  printf '%s %s:%s 640 7 10240 * J\n%s %s:%s 640 3 1024 * J\n' "$LOG_FILE" "$RUN_USER" "$RUN_GROUP" \
    "$LOG_DIR/backup.log" "$RUN_USER" "$RUN_GROUP" >"$T/newsyslog.conf"
  as_root mkdir -p "$NEWSYSLOG_DIR"
  as_root install -m 644 "$T/newsyslog.conf" "$NEWSYSLOG_DIR/chotlive.conf"
}

loaded() { as_root "$LAUNCHCTL" print "system/$1" >/dev/null 2>&1; }
start_service() {
  local label="$1" plist="$2"
  loaded "$label" && as_root "$LAUNCHCTL" bootout "system/$label" 2>/dev/null || true
  as_root "$LAUNCHCTL" enable "system/$label" 2>/dev/null || true
  as_root "$LAUNCHCTL" bootstrap system "$plist"
}

wait_healthy() {
  local i
  for i in $(seq 1 30); do
    curl -fsS --max-time 3 "$HEALTH_URL" >/dev/null 2>&1 && return 0
    sleep 2
  done
  return 1
}

tailscale_bin() {
  if command -v tailscale >/dev/null 2>&1; then command -v tailscale
  elif [ -x /Applications/Tailscale.app/Contents/MacOS/Tailscale ]; then echo /Applications/Tailscale.app/Contents/MacOS/Tailscale
  else return 1
  fi
}

cai_dat() {
  local GOI="$1" DIA_CHI="$2" PUBLIC_URL="" TS="" NODE_BIN NPM_BIN G OLD
  if [ "$(uname -s)" != Darwin ] && [ "${CHO_PHEP_KHONG_PHAI_MAC:-}" != 1 ]; then
    die "Script này dành cho macOS. Trên Ubuntu dùng khoi-phuc.sh."
  fi
  if [ "$(id -u)" -eq 0 ] && [ "${CHO_PHEP_ROOT:-}" != 1 ]; then
    die "Đừng gõ sudo. Chạy bằng tài khoản thường, script tự hỏi mật khẩu khi cần."
  fi

  case "$DIA_CHI" in
    tailscale)
      TS="$(tailscale_bin)" || die "Chưa có Tailscale. Cài app từ https://tailscale.com/download, đăng nhập, rồi chạy lại."
      ;;
    https://*)
      [[ "$DIA_CHI" =~ ^https://[A-Za-z0-9.-]+(:[0-9]+)?/?$ ]] || die "Địa chỉ không hợp lệ: $DIA_CHI"
      PUBLIC_URL="${DIA_CHI%/}"
      ;;
    noi-bo) PUBLIC_URL="http://localhost:$PORT" ;;
    *) die "DIA_CHI phải là tailscale, https://... hoặc noi-bo." ;;
  esac

  if [ -n "$SUDO" ]; then
    say "Cần quyền quản trị: nhập mật khẩu đăng nhập máy Mac nếu được hỏi"
    $SUDO -v || die "Không có quyền quản trị."
  fi
  if loaded "$LABEL"; then
    die "Máy này đang chạy ChốtLive. Muốn tắt trước: bash khoi-phuc-mac.sh dung"
  fi
  if [ -f "$DATA_DIR/susu.db" ] && [ "${GHI_DE:-}" != 1 ]; then
    die "Máy này đã có dữ liệu ở $DATA_DIR. Chắc chắn muốn thay bằng dữ liệu trong gói thì chạy lại với GHI_DE=1."
  fi

  NODE_BIN="$(find_node || true)"
  if [ -z "$NODE_BIN" ]; then
    install_node
    NODE_BIN="$(find_node)" || die "Đã cài Node.js nhưng không tìm thấy."
  fi
  NPM_BIN="${NPM:-$(dirname "$NODE_BIN")/npm}"
  export PATH="$(dirname "$NODE_BIN"):$PATH"
  say "Dùng Node $("$NODE_BIN" -v) ở $NODE_BIN"

  G="$(unpack "$GOI")"
  check "$G" "$NODE_BIN"
  if [ -n "${CSDL_MOI:-}" ]; then check_newer_db "$NODE_BIN" "$G"; fi
  OLD="$(old_address "$G")"

  if [ -n "$TS" ]; then
    local dns
    dns="$("$TS" status --json 2>/dev/null | "$NODE_BIN" -e '
      let s = ""; process.stdin.on("data", (d) => (s += d)).on("end", () => {
        try { console.log(String(JSON.parse(s).Self.DNSName || "").replace(/\.$/, "")); } catch { console.log(""); }
      });')" || dns=""
    [ -n "$dns" ] || die "Tailscale chưa đăng nhập hoặc chưa chạy. Mở app Tailscale, đăng nhập, rồi chạy lại."
    PUBLIC_URL="https://$dns"
  fi
  say "Địa chỉ web: $PUBLIC_URL"

  say "Cài thư viện"
  # Cài bằng tài khoản thường trong thư mục tạm (npm chạy bằng quyền quản trị làm hỏng thư mục ~/.npm), rồi mới chép vào chỗ.
  mkdir "$T/app"
  cp -Rp "$G/code/." "$T/app/"
  # Script chuyển máy của gói (bản trong code có thể cũ hơn): đặt vào deploy/ để sau này đóng gói lại từ máy Mac.
  local s
  for s in dong-goi.sh khoi-phuc.sh khoi-phuc-mac.sh; do
    if [ -f "$G/$s" ]; then cp "$G/$s" "$T/app/deploy/$s"; fi
  done
  (cd "$T/app" && "$NPM_BIN" ci --omit=dev --no-audit --no-fund >/dev/null)
  say "Đặt code vào $APP_DIR"
  if [ -e "$APP_DIR" ]; then as_root mv "$APP_DIR" "$APP_DIR.truoc-khoi-phuc-$STAMP"; fi
  as_root mkdir -p "$APP_DIR"
  as_root cp -Rp "$T/app/." "$APP_DIR/"
  if [ -n "$SUDO" ] || [ "$(id -u)" -eq 0 ]; then as_root chown -R 0:0 "$APP_DIR"; fi
  as_root chmod -R a+rX "$APP_DIR"

  say "Đặt cấu hình $ENV_FILE (giữ nguyên khoá Viettel Post và các mật khẩu cũ)"
  # Đường dẫn dữ liệu của máy Linux đổi sang của máy Mac; rclone tìm lại ở bước sau.
  tr -d '\r' <"$G/etc/chotlive.env" |
    grep -v -E '^(PUBLIC_URL|BACKUP_RCLONE_PATH)=' |
    sed -e "s#/var/lib/chotlive#$DATA_DIR#g" >"$T/chotlive.env" || true
  if [ "${THU_NGHIEM:-}" = 1 ]; then
    grep -v -E '^(TELEGRAM_BOT_TOKEN|TELEGRAM_ADMIN_CHAT_ID|BACKUP_PASSPHRASE|BACKUP_RCLONE_REMOTE|BACKUP_RCLONE_CONFIG)=' \
      "$T/chotlive.env" >"$T/chotlive.env.2" || true
    mv "$T/chotlive.env.2" "$T/chotlive.env"
    say "THỬ NGHIỆM: đã bỏ bot Telegram và sao lưu Google Drive khỏi cấu hình máy này."
  fi
  echo "PUBLIC_URL=$PUBLIC_URL" >>"$T/chotlive.env"

  if grep -q '^BACKUP_RCLONE_REMOTE=.' "$T/chotlive.env"; then
    local rc
    rc="$(command -v rclone || true)"
    if [ -z "$rc" ]; then
      say "Cài rclone (sao lưu lên Google Drive)"
      if command -v brew >/dev/null 2>&1; then brew install rclone >/dev/null; else curl -fsSL https://rclone.org/install.sh | as_root bash >/dev/null; fi
      rc="$(command -v rclone || true)"
    fi
    if [ -n "$rc" ]; then echo "BACKUP_RCLONE_PATH=$rc" >>"$T/chotlive.env"; else echo "CẢNH BÁO: không cài được rclone, sao lưu Google Drive sẽ báo lỗi." >&2; fi
  fi
  if [ -f "$ENV_FILE" ]; then as_root cp -p "$ENV_FILE" "$ENV_FILE.truoc-khoi-phuc-$STAMP"; fi
  as_root install -m 600 -o "$RUN_USER" -g "$RUN_GROUP" "$T/chotlive.env" "$ENV_FILE"

  say "Đặt dữ liệu vào $DATA_DIR"
  if [ -d "$DATA_DIR" ] && [ -n "$(ls -A "$DATA_DIR" 2>/dev/null)" ]; then as_root mv "$DATA_DIR" "$DATA_DIR.truoc-khoi-phuc-$STAMP"; fi
  as_root mkdir -p "$DATA_DIR" "$BACKUP_DIR" "$LOG_DIR"
  as_root cp -Rp "$G/data/." "$DATA_DIR/"
  as_root chown -R "$RUN_USER:$RUN_GROUP" "$DATA_DIR" "$BACKUP_DIR" "$LOG_DIR"
  as_root chmod 700 "$DATA_DIR" "$BACKUP_DIR"
  for s in vtp-connections.json rclone.conf vtp-secret.key; do
    if [ -f "$DATA_DIR/$s" ]; then as_root chmod 600 "$DATA_DIR/$s"; fi
  done
  if [ -n "${CSDL_MOI:-}" ]; then
    as_root install -m 600 -o "$RUN_USER" -g "$RUN_GROUP" "$CSDL_MOI" "$DATA_DIR/susu.db"
    as_root rm -f "$DATA_DIR/susu.db-wal" "$DATA_DIR/susu.db-shm"
    say "Dùng CSDL mới hơn: $(basename "$CSDL_MOI")"
  fi
  if [ "${THU_NGHIEM:-}" = 1 ]; then
    as_root rm -f "$DATA_DIR/vtp-connections.json" "$DATA_DIR/rclone.conf" "$DATA_DIR/vtp-secret.key"
    "$NODE_BIN" --no-warnings - "$DATA_DIR/susu.db" <<'JS'
const { DatabaseSync } = require("node:sqlite");
const db = new DatabaseSync(process.argv.at(-1));
const has = db.prepare("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'live_sessions'").get();
if (has) db.exec("UPDATE live_sessions SET data = json_set(data, '$.isLive', json('false')) WHERE json_extract(data, '$.isLive')");
db.close();
JS
    say "THỬ NGHIỆM: đã bỏ token Viettel Post và tắt các live đang theo dõi trong bản dữ liệu của máy này."
  fi

  say "Tạo dịch vụ tự chạy khi bật máy và lịch sao lưu 3 giờ sáng"
  write_plists "$NODE_BIN"
  if [ "${GIU_CHE_DO_NGU:-}" != 1 ]; then
    say "Không cho máy tự ngủ, tự bật lại sau khi mất điện"
    as_root "$PMSET" -a sleep 0 disksleep 0 autorestart 1 >/dev/null 2>&1 ||
      echo "CẢNH BÁO: không đổi được cài đặt ngủ. Hãy tắt chế độ ngủ trong Cài đặt hệ thống > Năng lượng." >&2
  fi

  say "Khởi động"
  start_service "$LABEL" "$PLIST"
  start_service "$BACKUP_LABEL" "$BACKUP_PLIST"
  wait_healthy || { tail -n 30 "$LOG_FILE" 2>/dev/null >&2 || true; die "Server chưa lên. Xem nhật ký: $LOG_FILE"; }
  if grep -q 'Không giải mã được token' "$LOG_FILE" 2>/dev/null; then
    echo "CẢNH BÁO: server báo không giải mã được token Viettel Post của một số shop. Bản gốc vẫn còn trong file gói." >&2
  fi

  if [ -n "$TS" ]; then
    say "Mở ra internet bằng Tailscale Funnel"
    if "$TS" funnel --bg "$PORT"; then
      curl -fsS --max-time 20 "$PUBLIC_URL/healthz" >/dev/null 2>&1 ||
        echo "CẢNH BÁO: chưa mở được $PUBLIC_URL từ internet. Đợi một phút rồi thử lại trên điện thoại (tắt Wi-Fi)." >&2
    else
      echo "CẢNH BÁO: Tailscale Funnel chưa bật được. Làm theo đường link Tailscale vừa in ra để cho phép Funnel, rồi chạy: $TS funnel --bg $PORT" >&2
    fi
  fi

  echo
  say "KHÔI PHỤC XONG: $PUBLIC_URL"
  echo "    Server chạy nền, tự bật khi khởi động máy. Nhật ký: $LOG_FILE"
  echo "    Xem tình trạng / tắt / bật: bash $APP_DIR/deploy/khoi-phuc-mac.sh trang-thai | dung | bat"
  echo "    Máy Mac phải luôn bật và có mạng. Nếu bật FileVault, sau khi mất điện máy chờ nhập mật khẩu rồi server mới chạy."
  [ -n "$TS" ] && echo "    Tailscale là app: bật 'Tự động đăng nhập' cho tài khoản này để Funnel chạy lại sau khi khởi động máy."
  if [ "${THU_NGHIEM:-}" = 1 ]; then
    echo "    Đây là bản THỬ NGHIỆM: không có token Viettel Post, Telegram, sao lưu Drive, không nối lại live."
  elif [ -n "$OLD" ] && [ "${PUBLIC_URL#*://}" != "$OLD" ]; then
    echo
    echo "    Địa chỉ đã đổi: $OLD -> ${PUBLIC_URL#*://}. Còn phải làm:"
    echo "    1. Mỗi shop dùng Viettel Post: dán địa chỉ webhook mới (mở mục Viettel Post trong app để xem) vào partner2.viettelpost.vn."
    echo "    2. Build lại app iOS và Android với địa chỉ $PUBLIC_URL rồi cài lại."
    echo "    3. Tắt hẳn và xoá máy chủ cũ sau vài ngày chạy ổn (không bao giờ để hai server cùng chạy)."
  fi
}

case "${1:-}" in
  kiem-tra)
    [ -n "${2:-}" ] || die "Dùng: bash khoi-phuc-mac.sh kiem-tra GOI.tar.gz"
    NODE_BIN="$(find_node)" || die "Cần node >= 22.13 để kiểm tra gói."
    G="$(unpack "$2")"
    check "$G" "$NODE_BIN"
    if [ -n "${CSDL_MOI:-}" ]; then check_newer_db "$NODE_BIN" "$G"; fi
    ;;
  cai)
    [ -n "${2:-}" ] && [ -n "${3:-}" ] || die "Dùng: bash khoi-phuc-mac.sh cai GOI.tar.gz tailscale|https://...|noi-bo"
    cai_dat "$2" "$3"
    ;;
  trang-thai)
    if loaded "$LABEL"; then echo "Dịch vụ: đã nạp"; else echo "Dịch vụ: CHƯA chạy"; fi
    if curl -fsS --max-time 3 "$HEALTH_URL" >/dev/null 2>&1; then echo "Server: trả lời bình thường"; else echo "Server: KHÔNG trả lời"; fi
    tail -n 15 "$LOG_FILE" 2>/dev/null || true
    ;;
  dung)
    as_root "$LAUNCHCTL" bootout "system/$LABEL" 2>/dev/null || true
    as_root "$LAUNCHCTL" disable "system/$LABEL" 2>/dev/null || true
    say "Đã tắt server (không tự bật lại khi khởi động máy). Bật lại: bash khoi-phuc-mac.sh bat"
    ;;
  bat)
    start_service "$LABEL" "$PLIST"
    wait_healthy && say "Server đang chạy." || die "Server chưa lên. Xem nhật ký: $LOG_FILE"
    ;;
  *) die "Dùng: khoi-phuc-mac.sh kiem-tra GOI | cai GOI tailscale|https://...|noi-bo | trang-thai | dung | bat" ;;
esac
