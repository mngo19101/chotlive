#!/usr/bin/env bash
# Dựng lại ChốtLive trên một máy chủ Ubuntu MỚI từ một gói do dong-goi.sh tạo (chotlive-goi-*.tar.gz).
# Xem docs/chuyen-may-chu.md (trong gói là DOC-TOI-TRUOC.md).
#
#   bash khoi-phuc.sh kiem-tra GOI.tar.gz              chỉ kiểm tra gói (đủ file, CSDL nguyên vẹn, khoá mở được token
#                                                      Viettel Post). Không cài, không đổi gì. Cần node >= 22.13.
#   sudo bash khoi-phuc.sh cai GOI.tar.gz TEN_MIEN     cài lên máy này và chạy luôn. TEN_MIEN = tên miền đã trỏ về IP
#                                                      máy này, hoặc "tu-dong" để dùng chotlive.<ip>.sslip.io.
#
# Biến tuỳ chọn khi cai:
#   THU_NGHIEM=1  cài thử, KHÔNG đụng tới bên ngoài: bỏ token Viettel Post, bot Telegram, sao lưu Google Drive,
#                 và không nối lại các live. Dùng để thử gói trên một máy tạm khi máy cũ vẫn đang chạy.
#   GHI_DE=1      máy này đã có dữ liệu ChốtLive: vẫn cài, dữ liệu cũ được dời sang thư mục *.truoc-khoi-phuc-*.
#   CSDL_MOI=/duong/dan/susu-....db  dùng CSDL này thay cho CSDL trong gói (khi có bản mới hơn gói, ví dụ máy cũ đã chết
#                 và bản sao hằng ngày trên laptop mới hơn gói hằng tuần). Khoá, token, cấu hình vẫn lấy từ gói.
#                 CSDL_MOI ít đơn hơn CSDL trong gói (có thể cũ hơn gói) thì dừng, trừ khi thêm CHAP_NHAN_IT_DON=1.
set -euo pipefail

APP_DIR="${APP_DIR:-/opt/chotlive}"
DATA_DIR="${DATA_DIR:-/var/lib/chotlive}"
ENV_FILE="${ENV_FILE:-/etc/chotlive.env}"
APP_USER="${APP_USER:-chotlive}"
SERVICE="${SERVICE:-chotlive}"
STAMP="$(date +%Y%m%d-%H%M%S)"

say() { echo "==> $*"; }
die() { echo "LỖI: $*" >&2; exit 1; }

node_ok() {
  command -v node >/dev/null 2>&1 &&
    node -e 'const [a,b]=process.versions.node.split(".").map(Number);process.exit(a>22||(a===22&&b>=13)?0:1)'
}

# Gói giải nén vào thư mục tạm $T (chứa bí mật nên luôn xoá khi script kết thúc).
T="$(mktemp -d)"
chmod 700 "$T"
trap 'rm -rf "$T"' EXIT
# In ra thư mục gốc của gói sau khi giải nén.
unpack() {
  [ -f "$1" ] || die "Không thấy file gói: $1"
  tar -C "$T" -xzf "$1" || die "Không giải nén được $1 (file hỏng hoặc chưa tải xong?)."
  local dirs=("$T"/chotlive-goi-*)
  [ "${#dirs[@]}" -eq 1 ] && [ -d "${dirs[0]}" ] || die "$1 không phải gói ChốtLive (thiếu thư mục chotlive-goi-*)."
  echo "${dirs[0]}"
}

check() {
  local G="$1"
  say "Kiểm tra gói $(basename "$G")"
  for f in code/server.js code/package.json code/package-lock.json code/deploy/setup.sh data/susu.db etc/chotlive.env SHA256SUMS; do
    [ -f "$G/$f" ] || die "Gói thiếu $f."
  done
  (cd "$G" && sha256sum --quiet -c SHA256SUMS) || die "Gói bị sai lệch so với lúc đóng (mã kiểm tra không khớp)."
  node_ok || die "Cần node >= 22.13 để kiểm tra gói."
  # Không in token hay khoá: chỉ đếm số token mở được bằng khoá trong gói.
  node --no-warnings -e '
    const fs = require("fs"), path = require("path"), crypto = require("crypto");
    const { DatabaseSync } = require("node:sqlite");
    const dir = process.argv[1];
    const db = new DatabaseSync(path.join(dir, "data/susu.db"), { readOnly: true });
    if (db.prepare("PRAGMA integrity_check").get().integrity_check !== "ok") {
      console.error("LỖI: CSDL trong gói bị hỏng.");
      process.exit(1);
    }
    const users = db.prepare("SELECT count(*) AS n FROM users").get().n;
    db.close();
    const env = {};
    for (const line of fs.readFileSync(path.join(dir, "etc/chotlive.env"), "utf8").split(/\r?\n/)) {
      const m = line.match(/^([A-Za-z0-9_]+)=(.*)$/);
      if (m) env[m[1]] = m[2].trim();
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
  sed -n '1,4p' "$G/THONG-TIN.txt" 2>/dev/null | sed 's/^/    /'
  say "Gói dùng được."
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

set_env() {
  sed -i "/^$1=/d" "$ENV_FILE"
  printf '%s=%s\n' "$1" "$2" >>"$ENV_FILE"
}

cai_dat() {
  local GOI="$1" DOMAIN="$2"
  [ "$(id -u)" -eq 0 ] || die "Hãy chạy bằng sudo."
  command -v apt-get >/dev/null 2>&1 || die "Chỉ cài được trên Ubuntu hoặc Debian."
  if systemctl is-active --quiet "$SERVICE" 2>/dev/null; then
    die "Máy này đang chạy ChốtLive. Muốn cập nhật code thì dùng deploy/update.sh, không dùng khôi phục."
  fi
  if [ -f "$DATA_DIR/susu.db" ] && [ "${GHI_DE:-}" != 1 ]; then
    die "Máy này đã có dữ liệu ở $DATA_DIR. Chắc chắn muốn thay bằng dữ liệu trong gói thì chạy lại với GHI_DE=1."
  fi

  say "Cài công cụ cần thiết"
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -y >/dev/null
  apt-get install -y curl ca-certificates tar >/dev/null
  if ! node_ok; then
    say "Cài Node.js 22"
    curl -fsSL https://deb.nodesource.com/setup_22.x | bash - >/dev/null
    apt-get install -y nodejs >/dev/null
  fi

  if [ "$DOMAIN" = tu-dong ]; then
    local ip
    ip="$(curl -4 -fsS --max-time 10 https://checkip.amazonaws.com || curl -4 -fsS --max-time 10 https://api.ipify.org)" ||
      die "Không tìm được IP công khai của máy này. Hãy ghi rõ tên miền."
    ip="$(echo "$ip" | tr -d '[:space:]')"
    DOMAIN="chotlive.${ip//./-}.sslip.io"
    say "Dùng địa chỉ $DOMAIN"
  fi
  [[ "$DOMAIN" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?\.[A-Za-z]{2,}$ ]] || die "Tên miền không hợp lệ: $DOMAIN"

  local G
  G="$(unpack "$GOI")"
  check "$G"
  if [ -n "${CSDL_MOI:-}" ]; then check_newer_db node "$G"; fi
  local OLD_DOMAIN=""
  [ -f "$G/etc/Caddyfile" ] && OLD_DOMAIN="$(grep -m1 -E '^[^#[:space:]][^[:space:]]* *\{' "$G/etc/Caddyfile" | awk '{print $1}')"
  [ -z "$OLD_DOMAIN" ] && OLD_DOMAIN="$(sed -n 's/\r$//; s#^PUBLIC_URL=https\{0,1\}://##p' "$G/etc/chotlive.env" | sed 's#/.*##' | head -1)"

  say "Đặt code vào $APP_DIR"
  [ -e "$APP_DIR" ] && mv "$APP_DIR" "$APP_DIR.truoc-khoi-phuc-$STAMP"
  mkdir -p "$APP_DIR"
  cp -a "$G/code/." "$APP_DIR/"
  chown -R root:root "$APP_DIR"
  chmod -R a+rX "$APP_DIR"

  say "Đặt cấu hình $ENV_FILE (giữ nguyên khoá Viettel Post và các mật khẩu cũ)"
  [ -f "$ENV_FILE" ] && cp -p "$ENV_FILE" "$ENV_FILE.truoc-khoi-phuc-$STAMP"
  # Gói tạo trên máy Mac: đổi đường dẫn dữ liệu sang của máy Linux; rclone ở đây tìm theo PATH.
  (umask 077 && sed -e 's/\r$//' -e "s#/opt/chotlive-data#$DATA_DIR#g" -e '/^BACKUP_RCLONE_PATH=/d' "$G/etc/chotlive.env" >"$ENV_FILE")
  set_env PUBLIC_URL "https://$DOMAIN"
  if [ "${THU_NGHIEM:-}" = 1 ]; then
    sed -i -E '/^(TELEGRAM_BOT_TOKEN|TELEGRAM_ADMIN_CHAT_ID|BACKUP_PASSPHRASE|BACKUP_RCLONE_REMOTE|BACKUP_RCLONE_CONFIG)=/d' "$ENV_FILE"
    say "THỬ NGHIỆM: đã bỏ bot Telegram và sao lưu Google Drive khỏi cấu hình máy này."
  fi

  say "Đặt dữ liệu vào $DATA_DIR"
  id "$APP_USER" >/dev/null 2>&1 || useradd --system --home-dir "$DATA_DIR" --shell /usr/sbin/nologin "$APP_USER"
  if [ -d "$DATA_DIR" ] && [ -n "$(ls -A "$DATA_DIR")" ]; then mv "$DATA_DIR" "$DATA_DIR.truoc-khoi-phuc-$STAMP"; fi
  install -d -o "$APP_USER" -g "$APP_USER" -m 750 "$DATA_DIR"
  cp -a "$G/data/." "$DATA_DIR/"
  chown -R "$APP_USER:$APP_USER" "$DATA_DIR"
  chmod 640 "$DATA_DIR/susu.db"
  for f in vtp-connections.json rclone.conf vtp-secret.key; do [ -f "$DATA_DIR/$f" ] && chmod 600 "$DATA_DIR/$f"; done
  if [ -n "${CSDL_MOI:-}" ]; then
    install -o "$APP_USER" -g "$APP_USER" -m 640 "$CSDL_MOI" "$DATA_DIR/susu.db"
    rm -f "$DATA_DIR/susu.db-wal" "$DATA_DIR/susu.db-shm"
    say "Dùng CSDL mới hơn: $(basename "$CSDL_MOI")"
  fi
  if [ "${THU_NGHIEM:-}" = 1 ]; then
    rm -f "$DATA_DIR/vtp-connections.json" "$DATA_DIR/rclone.conf" "$DATA_DIR/vtp-secret.key"
    sudo -u "$APP_USER" node --no-warnings --input-type=commonjs - "$DATA_DIR/susu.db" <<'JS'
const { DatabaseSync } = require("node:sqlite");
const db = new DatabaseSync(process.argv.at(-1));
const has = db.prepare("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'live_sessions'").get();
if (has) db.exec("UPDATE live_sessions SET data = json_set(data, '$.isLive', json('false')) WHERE json_extract(data, '$.isLive')");
db.close();
JS
    say "THỬ NGHIỆM: đã bỏ token Viettel Post và tắt các live đang theo dõi trong bản dữ liệu của máy này."
  fi

  if grep -q '^BACKUP_RCLONE_REMOTE=.' "$ENV_FILE" && ! command -v rclone >/dev/null 2>&1; then
    say "Cài rclone (sao lưu lên Google Drive)"
    command -v unzip >/dev/null 2>&1 || apt-get install -y unzip >/dev/null
    curl -fsSL https://rclone.org/install.sh | bash >/dev/null
  fi

  say "Cài đặt và khởi động (deploy/setup.sh)"
  bash "$APP_DIR/deploy/setup.sh" "$DOMAIN"

  local ok=""
  for _ in $(seq 1 30); do
    if curl -fsS --max-time 3 http://127.0.0.1:3000/healthz >/dev/null 2>&1; then ok=1; break; fi
    sleep 2
  done
  [ -n "$ok" ] || die "Server chưa lên. Xem: journalctl -u $SERVICE -n 50"
  if sudo -u "$APP_USER" test -f "$DATA_DIR/vtp-connections.json" &&
    journalctl -u "$SERVICE" --since "-5 min" --no-pager -o cat 2>/dev/null | grep -q 'Không giải mã được token'; then
    echo "CẢNH BÁO: server báo không giải mã được token Viettel Post của một số shop. Bản gốc vẫn còn trong file gói." >&2
  fi

  echo
  say "KHÔI PHỤC XONG: https://$DOMAIN"
  echo "    Code và dữ liệu cũ của máy này (nếu có) giữ ở các thư mục *.truoc-khoi-phuc-$STAMP."
  if [ "${THU_NGHIEM:-}" = 1 ]; then
    echo "    Đây là bản THỬ NGHIỆM: không có token Viettel Post, Telegram, sao lưu Drive, không nối lại live."
    echo "    Muốn chạy thật trên máy này: tắt server cũ, tạo gói mới, rồi chạy lại khoi-phuc.sh cai với GHI_DE=1 (không THU_NGHIEM)."
  elif [ -n "$OLD_DOMAIN" ] && [ "$OLD_DOMAIN" != "$DOMAIN" ]; then
    echo
    echo "    Địa chỉ đã đổi: $OLD_DOMAIN -> $DOMAIN. Còn phải làm:"
    echo "    1. Mỗi shop dùng Viettel Post: dán địa chỉ webhook mới (mở mục Viettel Post trong app để xem) vào partner2.viettelpost.vn."
    echo "    2. Build lại app iOS và Android với địa chỉ https://$DOMAIN rồi cài lại."
    echo "    3. Trên laptop: ghi IP máy mới vào data/aws-host.txt để tác vụ sao lưu hằng ngày tải từ máy mới."
    echo "    4. Xoá máy chủ cũ sau vài ngày chạy ổn (nhớ giải phóng IP tĩnh nếu có, vì nó vẫn bị tính tiền)."
  else
    echo "    Địa chỉ giữ nguyên. Nhớ trỏ tên miền về IP máy này nếu chưa trỏ."
  fi
}

case "${1:-}" in
  kiem-tra)
    [ -n "${2:-}" ] || die "Dùng: bash khoi-phuc.sh kiem-tra GOI.tar.gz"
    G="$(unpack "$2")"
    check "$G"
    if [ -n "${CSDL_MOI:-}" ]; then check_newer_db node "$G"; fi
    ;;
  cai)
    [ -n "${2:-}" ] && [ -n "${3:-}" ] || die "Dùng: sudo bash khoi-phuc.sh cai GOI.tar.gz TEN_MIEN|tu-dong"
    cai_dat "$2" "$3"
    ;;
  *) die "Dùng: khoi-phuc.sh kiem-tra GOI.tar.gz | cai GOI.tar.gz TEN_MIEN|tu-dong" ;;
esac
