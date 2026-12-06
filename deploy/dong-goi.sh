#!/usr/bin/env bash
# Đóng gói toàn bộ ChốtLive đang chạy trên máy chủ này thành MỘT file .tar.gz để chuyển sang máy chủ khác.
# Gói gồm: code đúng như đang chạy, toàn bộ dữ liệu (CSDL chụp nguyên vẹn, kết nối Viettel Post, cấu hình sao lưu),
# file cấu hình /etc/chotlive.env (có khoá giải mã token Viettel Post), Caddyfile, lịch sao lưu, và script khôi phục.
# Xem docs/chuyen-may-chu.md. Thường không chạy tay: scripts/dong-goi-may-chu.ps1 trên laptop gọi nó rồi tải gói về.
#
#   sudo bash dong-goi.sh [thư mục ra]                 server vẫn chạy (dùng để cất dự phòng)
#   sudo DUNG_SERVER=1 bash dong-goi.sh [thư mục ra]   tắt hẳn server trước rồi mới chụp (dùng lúc chuyển máy thật)
#
# Dòng cuối cùng in ra là đường dẫn file gói. Gói CHỨA BÍ MẬT (token, khoá): chỉ cất ở chỗ riêng tư.
set -euo pipefail

APP_DIR="${APP_DIR:-/opt/chotlive}"
DATA_DIR="${DATA_DIR:-/var/lib/chotlive}"
ENV_FILE="${ENV_FILE:-/etc/chotlive.env}"
CADDYFILE="${CADDYFILE:-/etc/caddy/Caddyfile}"
CRON_FILE="${CRON_FILE:-/etc/cron.d/chotlive-backup}"
SERVICE="${SERVICE:-chotlive}"
APP_USER="${APP_USER:-chotlive}"
SYSTEMCTL="${SYSTEMCTL:-systemctl}"
OUT_DIR="${1:-/tmp}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

say() { echo "==> $*"; }
die() { echo "LỖI: $*" >&2; exit 1; }
as_app() { if [ "$(id -un)" = "$APP_USER" ]; then "$@"; else sudo -u "$APP_USER" "$@"; fi; }

[ "$(id -u)" -eq 0 ] || [ "${ALLOW_NON_ROOT:-}" = 1 ] || die "Hãy chạy bằng sudo."
[ -f "$APP_DIR/server.js" ] || die "Không thấy code ở $APP_DIR."
[ -f "$DATA_DIR/susu.db" ] || die "Không thấy CSDL ở $DATA_DIR/susu.db."
[ -f "$ENV_FILE" ] || die "Không thấy $ENV_FILE."
[ -f "$HERE/khoi-phuc.sh" ] || die "Thiếu khoi-phuc.sh cạnh dong-goi.sh (gói phải mang theo script khôi phục)."
command -v node >/dev/null 2>&1 || die "Không có node."
mkdir -p "$OUT_DIR"

STAMP="$(date -u +%Y%m%d-%H%M%S)"
NAME="chotlive-goi-$STAMP"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
chmod 711 "$WORK" # người dùng dịch vụ cần đi qua được để ghi bản chụp CSDL
G="$WORK/$NAME"
mkdir -p "$G/code" "$G/data" "$G/etc"
chmod 700 "$G"

if [ "${DUNG_SERVER:-}" = 1 ]; then
  say "Tắt hẳn server (kể cả sau khi khởi động lại máy) để không còn đơn mới nào ghi vào máy này"
  $SYSTEMCTL disable --now "$SERVICE" >/dev/null 2>&1 || $SYSTEMCTL stop "$SERVICE"
  STOPPED=1
else
  STOPPED=""
fi

say "Chép code đang chạy (bỏ node_modules, máy mới tự cài lại)"
tar -C "$APP_DIR" --exclude=./node_modules -cf - . | tar -C "$G/code" -xf -

say "Chụp CSDL nguyên vẹn"
install -d -m 700 -o "$APP_USER" "$WORK/db"
as_app node --no-warnings "$APP_DIR/deploy/backup.mjs" "$DATA_DIR" "$WORK/db" 1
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
[ -f "$HERE/DOC-TOI-TRUOC.md" ] && cp "$HERE/DOC-TOI-TRUOC.md" "$G/DOC-TOI-TRUOC.md"

DOMAIN=""
[ -f "$G/etc/Caddyfile" ] && DOMAIN="$(grep -m1 -E '^[^#[:space:]][^[:space:]]* *\{' "$G/etc/Caddyfile" | awk '{print $1}')"

# Số dòng trong từng bảng: để sau khi khôi phục so lại cho chắc là đủ.
TABLES="$(node --no-warnings -e '
  const { DatabaseSync } = require("node:sqlite");
  const db = new DatabaseSync(process.argv[1], { readOnly: true });
  for (const { name } of db.prepare("SELECT name FROM sqlite_master WHERE type = ? ORDER BY name").all("table"))
    console.log(`  ${name}: ${db.prepare(`SELECT count(*) AS n FROM "${name}"`).get().n}`);
' "$G/data/susu.db")"

{
  echo "Gói ChốtLive"
  echo "Tạo lúc: $(date -u '+%Y-%m-%d %H:%M:%S') UTC ($(TZ=Asia/Ho_Chi_Minh date '+%Y-%m-%d %H:%M') giờ Việt Nam)"
  echo "Từ máy: $(hostname) ($(. /etc/os-release 2>/dev/null && echo "$PRETTY_NAME"))"
  echo "Địa chỉ cũ: ${DOMAIN:-không rõ}"
  echo "Node: $(node -v)"
  echo "Server đã tắt trước khi chụp: $([ -n "$STOPPED" ] && echo có || echo 'không (đơn tạo sau giờ chụp không có trong gói)')"
  echo "Số dòng trong CSDL:"
  echo "$TABLES"
} >"$G/THONG-TIN.txt"

(cd "$G" && find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum >SHA256SUMS)

OUT="$OUT_DIR/$NAME.tar.gz"
(umask 077 && tar -C "$WORK" -czf "$OUT.tmp" "$NAME")
mv "$OUT.tmp" "$OUT"
chmod 600 "$OUT"
[ -n "${SUDO_USER:-}" ] && chown "$SUDO_USER" "$OUT"
say "XONG: $(du -h "$OUT" | cut -f1)"
[ -n "$STOPPED" ] && say "Server trên máy này đang TẮT. Bật lại (nếu chưa chuyển): sudo systemctl enable --now $SERVICE"
echo "$OUT"
