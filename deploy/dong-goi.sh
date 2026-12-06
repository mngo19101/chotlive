#!/usr/bin/env bash
# Đóng gói toàn bộ ChốtLive đang chạy trên máy chủ này thành MỘT file .tar.gz để chuyển sang máy chủ khác.
# Gói gồm: code đúng như đang chạy, toàn bộ dữ liệu (CSDL chụp nguyên vẹn, kết nối Viettel Post, cấu hình sao lưu),
# file cấu hình /etc/chotlive.env (có khoá giải mã token Viettel Post), Caddyfile, lịch sao lưu, và script khôi phục.
# Xem docs/chuyen-may-chu.md. Thường không chạy tay: scripts/dong-goi-may-chu.ps1 trên laptop gọi nó rồi tải gói về.
#
#   sudo bash dong-goi.sh [thư mục ra]                 server vẫn chạy (dùng để cất dự phòng)
#   sudo DUNG_SERVER=1 bash dong-goi.sh [thư mục ra]   tắt hẳn server trước rồi mới chụp (dùng lúc chuyển máy thật)
#
# Chạy được trên cả máy Ubuntu (cài bằng setup.sh / khoi-phuc.sh) lẫn máy Mac (cài bằng khoi-phuc-mac.sh): trên Mac
# đường dẫn và cách tắt server tự đổi theo.
# Dòng cuối cùng in ra là đường dẫn file gói. Gói CHỨA BÍ MẬT (token, khoá): chỉ cất ở chỗ riêng tư.
set -euo pipefail

MAC=""
[ "$(uname -s)" = Darwin ] && MAC=1
# Không để tar của macOS chèn các file "._*" vào gói.
export COPYFILE_DISABLE=1
APP_DIR="${APP_DIR:-/opt/chotlive}"
ENV_FILE="${ENV_FILE:-/etc/chotlive.env}"
if [ -n "$MAC" ]; then
  DATA_DIR="${DATA_DIR:-/opt/chotlive-data}"
  CADDYFILE="${CADDYFILE:-/nonexistent}"
  CRON_FILE="${CRON_FILE:-/nonexistent}"
  SERVICE="${SERVICE:-com.chotlive.server}"
  APP_USER="${APP_USER:-$(stat -f %Su "$DATA_DIR" 2>/dev/null || echo root)}"
  PLIST="/Library/LaunchDaemons/$SERVICE.plist"
  # Node mà dịch vụ đang dùng (Node cài qua Homebrew có thể không nằm trong PATH của sudo).
  NODE="${NODE:-$(/usr/libexec/PlistBuddy -c 'Print :ProgramArguments:0' "$PLIST" 2>/dev/null || command -v node || true)}"
else
  DATA_DIR="${DATA_DIR:-/var/lib/chotlive}"
  CADDYFILE="${CADDYFILE:-/etc/caddy/Caddyfile}"
  CRON_FILE="${CRON_FILE:-/etc/cron.d/chotlive-backup}"
  SERVICE="${SERVICE:-chotlive}"
  APP_USER="${APP_USER:-chotlive}"
  NODE="${NODE:-$(command -v node || true)}"
fi
SYSTEMCTL="${SYSTEMCTL:-systemctl}"
OUT_DIR="${1:-/tmp}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if command -v sha256sum >/dev/null 2>&1; then SHA="sha256sum"; else SHA="shasum -a 256"; fi

say() { echo "==> $*"; }
die() { echo "LỖI: $*" >&2; exit 1; }
as_app() { if [ "$(id -un)" = "$APP_USER" ]; then "$@"; else sudo -u "$APP_USER" "$@"; fi; }

[ "$(id -u)" -eq 0 ] || [ "${ALLOW_NON_ROOT:-}" = 1 ] || die "Hãy chạy bằng sudo."
[ -f "$APP_DIR/server.js" ] || die "Không thấy code ở $APP_DIR."
[ -f "$DATA_DIR/susu.db" ] || die "Không thấy CSDL ở $DATA_DIR/susu.db."
[ -f "$ENV_FILE" ] || die "Không thấy $ENV_FILE."
[ -f "$HERE/khoi-phuc.sh" ] || die "Thiếu khoi-phuc.sh cạnh dong-goi.sh (gói phải mang theo script khôi phục)."
[ -n "$NODE" ] && [ -x "$NODE" ] || die "Không có node."
mkdir -p "$OUT_DIR"

STAMP="$(date -u +%Y%m%d-%H%M%S)"
NAME="chotlive-goi-$STAMP"
WORK="$(mktemp -d /tmp/chotlive-goi.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
chmod 711 "$WORK" # người dùng dịch vụ cần đi qua được để ghi bản chụp CSDL
G="$WORK/$NAME"
mkdir -p "$G/code" "$G/data" "$G/etc"
chmod 700 "$G"

if [ "${DUNG_SERVER:-}" = 1 ]; then
  say "Tắt hẳn server (kể cả sau khi khởi động lại máy) để không còn đơn mới nào ghi vào máy này"
  if [ -n "$MAC" ]; then
    launchctl bootout "system/$SERVICE" 2>/dev/null || true
    launchctl disable "system/$SERVICE" 2>/dev/null || true
  else
    $SYSTEMCTL disable --now "$SERVICE" >/dev/null 2>&1 || $SYSTEMCTL stop "$SERVICE"
  fi
  STOPPED=1
else
  STOPPED=""
fi

say "Chép code đang chạy (bỏ node_modules, máy mới tự cài lại)"
tar -C "$APP_DIR" --exclude=./node_modules -cf - . | tar -C "$G/code" -xf -

say "Chụp CSDL nguyên vẹn"
install -d -m 700 -o "$APP_USER" "$WORK/db"
as_app "$NODE" --no-warnings "$APP_DIR/deploy/backup.mjs" "$DATA_DIR" "$WORK/db" 1
DB_COPY="$(ls "$WORK"/db/susu-*.db | tail -1)"
[ -f "$DB_COPY" ] || die "Không chụp được CSDL."
cp "$DB_COPY" "$G/data/susu.db"

say "Chép các file dữ liệu còn lại"
for f in "$DATA_DIR"/* "$DATA_DIR"/.[!.]*; do
  [ -e "$f" ] || continue
  case "$(basename "$f")" in
    susu.db | susu.db-wal | susu.db-shm | *.tmp) continue ;;
  esac
  cp -a "$f" "$G/data/"
done

say "Chép cấu hình"
cp "$ENV_FILE" "$G/etc/chotlive.env"
[ -f "$CADDYFILE" ] && cp "$CADDYFILE" "$G/etc/Caddyfile"
[ -f "$CRON_FILE" ] && cp "$CRON_FILE" "$G/etc/cron-chotlive-backup"
cp "$HERE/khoi-phuc.sh" "$G/khoi-phuc.sh"
for s in khoi-phuc-mac.sh khoi-phuc-windows.ps1 dong-goi.sh; do
  [ -f "$HERE/$s" ] && cp "$HERE/$s" "$G/$s"
done
[ -f "$HERE/DOC-TOI-TRUOC.md" ] && cp "$HERE/DOC-TOI-TRUOC.md" "$G/DOC-TOI-TRUOC.md"

DOMAIN=""
[ -f "$G/etc/Caddyfile" ] && DOMAIN="$(grep -m1 -E '^[^#[:space:]][^[:space:]]* *\{' "$G/etc/Caddyfile" | awk '{print $1}')"
[ -z "$DOMAIN" ] && DOMAIN="$(tr -d '\r' <"$G/etc/chotlive.env" | sed -n 's#^PUBLIC_URL=https\{0,1\}://##p' | sed 's#/.*##' | head -1)"

# Số dòng trong từng bảng: để sau khi khôi phục so lại cho chắc là đủ.
TABLES="$("$NODE" --no-warnings -e '
  const { DatabaseSync } = require("node:sqlite");
  const db = new DatabaseSync(process.argv[1], { readOnly: true });
  for (const { name } of db.prepare("SELECT name FROM sqlite_master WHERE type = ? ORDER BY name").all("table"))
    console.log(`  ${name}: ${db.prepare(`SELECT count(*) AS n FROM "${name}"`).get().n}`);
' "$G/data/susu.db")"

{
  echo "Gói ChốtLive"
  echo "Tạo lúc: $(date -u '+%Y-%m-%d %H:%M:%S') UTC ($(TZ=Asia/Ho_Chi_Minh date '+%Y-%m-%d %H:%M') giờ Việt Nam)"
  echo "Từ máy: $(hostname) ($(if [ -n "$MAC" ]; then echo "macOS $(sw_vers -productVersion)"; else . /etc/os-release 2>/dev/null && echo "$PRETTY_NAME"; fi))"
  echo "Địa chỉ cũ: ${DOMAIN:-không rõ}"
  echo "Node: $("$NODE" -v)"
  echo "Server đã tắt trước khi chụp: $([ -n "$STOPPED" ] && echo có || echo 'không (đơn tạo sau giờ chụp không có trong gói)')"
  echo "Số dòng trong CSDL:"
  echo "$TABLES"
} >"$G/THONG-TIN.txt"

(cd "$G" && find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 $SHA >SHA256SUMS)

OUT="$OUT_DIR/$NAME.tar.gz"
(umask 077 && tar -C "$WORK" -czf "$OUT.tmp" "$NAME")
mv "$OUT.tmp" "$OUT"
chmod 600 "$OUT"
[ -n "${SUDO_USER:-}" ] && chown "$SUDO_USER" "$OUT"
say "XONG: $(du -h "$OUT" | cut -f1)"
if [ -n "$STOPPED" ] && [ -n "$MAC" ]; then
  say "Server trên máy này đang TẮT. Bật lại (nếu chưa chuyển): bash $APP_DIR/deploy/khoi-phuc-mac.sh bat"
elif [ -n "$STOPPED" ]; then
  say "Server trên máy này đang TẮT. Bật lại (nếu chưa chuyển): sudo systemctl enable --now $SERVICE"
fi
echo "$OUT"
