#!/usr/bin/env bash
# Cập nhật code ChốtLive trên VPS mà không đụng tới dữ liệu. Xem "Cập nhật code" trong deploy/README.md.
#
# Code mới được giải nén sẵn vào /opt/chotlive-new (từ `git archive` trên máy tính), rồi:
#   sudo bash /opt/chotlive-new/deploy/update.sh prepare   cài thư viện, chụp bản sao, chuẩn bị khoá. Server vẫn chạy.
#   sudo bash /opt/chotlive-new/deploy/update.sh switch    tắt server, đổi sang code mới, bật lại. Lỗi thì tự quay lại.
#   sudo bash /opt/chotlive/deploy/update.sh rollback      quay về code trước lần switch gần nhất.
#   sudo bash /opt/chotlive/deploy/update.sh finish        code mới chạy ổn: xoá bản token Viettel Post chưa mã hoá.
set -euo pipefail

APP_DIR="${APP_DIR:-/opt/chotlive}"
NEW_DIR="${NEW_DIR:-/opt/chotlive-new}"
OLD_DIR="${OLD_DIR:-/opt/chotlive-old}"
DATA_DIR="${DATA_DIR:-/var/lib/chotlive}"
BACKUP_DIR="${BACKUP_DIR:-/var/backups/chotlive}"
ENV_FILE="${ENV_FILE:-/etc/chotlive.env}"
SERVICE="${SERVICE:-chotlive}"
APP_USER="${APP_USER:-chotlive}"
HEALTH_URL="${HEALTH_URL:-http://127.0.0.1:3000/healthz}"
SYSTEMCTL="${SYSTEMCTL:-systemctl}"
PLAIN_VTP="$BACKUP_DIR/vtp-connections.truoc-khi-ma-hoa.json"

say() { echo "==> $*"; }
die() { echo "LỖI: $*" >&2; exit 1; }
as_app() { if [ "$(id -un)" = "$APP_USER" ]; then "$@"; else sudo -u "$APP_USER" "$@"; fi; }

[ "$(id -u)" -eq 0 ] || [ "${ALLOW_NON_ROOT:-}" = 1 ] || die "Hãy chạy bằng sudo."

restarts() { $SYSTEMCTL show -p NRestarts --value "$SERVICE" 2>/dev/null || echo 0; }

# Server trả lời /healthz, và vẫn đứng vững vài giây sau đó: dịch vụ đang chạy, không bị systemd bật lại liên tục
# (code mới lỗi lúc khởi động thì Restart=always bật lại mãi, giữa hai lần có thể vẫn lọt một câu trả lời).
healthy() {
  local before ok=""
  before="$(restarts)"
  for _ in $(seq 1 30); do
    if curl -fsS -m 2 "$HEALTH_URL" >/dev/null 2>&1; then ok=1; break; fi
    sleep 1
  done
  [ -n "$ok" ] || return 1
  sleep "${STABLE_SECONDS:-8}"
  $SYSTEMCTL is-active --quiet "$SERVICE" || return 1
  [ "$(restarts)" = "$before" ] || return 1
  curl -fsS -m 2 "$HEALTH_URL" >/dev/null 2>&1
}

show_log() {
  if command -v journalctl >/dev/null 2>&1; then journalctl -u "$SERVICE" -n "${1:-15}" --no-pager -o cat || true; fi
}

# Code ở thư mục $1 đọc được token Viettel Post đã mã hoá (có từ bản mã hoá token trở đi).
reads_encrypted_vtp() { grep -qsF 'enc:v1:' "$1/vtp.js"; }

vtp_file_encrypted() { grep -qs 'enc:v1:' "$DATA_DIR/vtp-connections.json"; }

# Code mới mã hoá token Viettel Post khi khởi động. Quay về code chưa biết mã hoá thì phải trả lại bản
# chưa mã hoá, vì code đó không đọc được bản đã mã hoá. Code cũ đã biết mã hoá thì giữ nguyên file đang dùng:
# chép bản chưa mã hoá lên sẽ xoá mất các kết nối Viettel Post shop thêm hoặc đổi sau lần cập nhật đó.
# Gọi sau khi code cũ đã về lại $APP_DIR.
restore_plain_vtp() {
  reads_encrypted_vtp "$APP_DIR" && return 0
  if [ -f "$PLAIN_VTP" ] && vtp_file_encrypted; then
    cp -p "$PLAIN_VTP" "$DATA_DIR/vtp-connections.json"
    say "Đã trả lại kết nối Viettel Post chưa mã hoá cho code cũ."
  fi
}

# Xoá bản token Viettel Post chưa mã hoá (ghi đè trước khi xoá nếu có shred). Không in nội dung file.
drop_plain_vtp() {
  [ -f "$PLAIN_VTP" ] || return 0
  shred -u "$PLAIN_VTP" 2>/dev/null || rm -f "$PLAIN_VTP"
  say "Đã xoá bản kết nối Viettel Post chưa mã hoá ($PLAIN_VTP)."
}

prepare() {
  [ -f "$NEW_DIR/server/config.js" ] || die "Chưa có code mới trong $NEW_DIR."
  say "Cài thư viện cho code mới"
  (cd "$NEW_DIR" && npm ci --omit=dev --no-audit --no-fund)
  chmod -R a+rX "$NEW_DIR"
  as_app test -r "$NEW_DIR/server.js" || die "Người dùng $APP_USER không đọc được $NEW_DIR."

  say "Chụp một bản sao CSDL trước khi cập nhật"
  as_app node --no-warnings "$NEW_DIR/deploy/backup.mjs" "$DATA_DIR" "$BACKUP_DIR" 5

  # Chỉ cần khi code đang chạy (sẽ là code để quay lại) chưa biết mã hoá token.
  if ! reads_encrypted_vtp "$APP_DIR" && [ -f "$DATA_DIR/vtp-connections.json" ] && ! vtp_file_encrypted; then
    cp -p "$DATA_DIR/vtp-connections.json" "$PLAIN_VTP"
    chmod 600 "$PLAIN_VTP"
    say "Đã giữ một bản kết nối Viettel Post chưa mã hoá để quay lại được: $PLAIN_VTP"
  fi

  if ! grep -q '^VTP_SECRET_KEY=.' "$ENV_FILE"; then
    sed -i '/^VTP_SECRET_KEY=/d' "$ENV_FILE"
    echo "VTP_SECRET_KEY=$(head -c 32 /dev/urandom | base64 | tr -d '/+=')" >>"$ENV_FILE"
    say "Đã tạo khoá mã hoá token Viettel Post trong $ENV_FILE"
  fi
  chown "root:$APP_USER" "$ENV_FILE"
  chmod 640 "$ENV_FILE"

  say "SẴN SÀNG. Lúc không có live, chạy: sudo bash $NEW_DIR/deploy/update.sh switch"
}

switch() {
  [ -d "$NEW_DIR/node_modules" ] || die "Code mới chưa được chuẩn bị. Chạy prepare trước."
  say "Tắt server"
  $SYSTEMCTL stop "$SERVICE"
  rm -rf "$OLD_DIR"
  mv "$APP_DIR" "$OLD_DIR"
  mv "$NEW_DIR" "$APP_DIR"
  say "Bật server bằng code mới"
  $SYSTEMCTL start "$SERVICE"
  if healthy; then
    show_log 12
    say "XONG: server đang chạy code mới. Code cũ giữ ở $OLD_DIR."
    say "Có gì không ổn thì quay lại: sudo bash $APP_DIR/deploy/update.sh rollback"
    if reads_encrypted_vtp "$OLD_DIR"; then
      # Code để quay lại đã đọc được token mã hoá: bản chưa mã hoá (nếu còn từ lần trước) không còn cần.
      drop_plain_vtp
    elif [ -f "$PLAIN_VTP" ]; then
      say "Còn giữ bản kết nối Viettel Post CHƯA MÃ HOÁ ở $PLAIN_VTP để quay lại được."
      say "Chạy ổn vài ngày thì xoá nó: sudo bash $APP_DIR/deploy/update.sh finish"
    fi
    return 0
  fi
  echo "Server không lên với code mới. Nhật ký:" >&2
  show_log 40 >&2
  say "Tự quay về code cũ"
  $SYSTEMCTL stop "$SERVICE" || true
  rm -rf "$APP_DIR.failed"
  mv "$APP_DIR" "$APP_DIR.failed"
  mv "$OLD_DIR" "$APP_DIR"
  restore_plain_vtp
  $SYSTEMCTL start "$SERVICE"
  healthy && die "Đã quay về code cũ, server chạy lại bình thường. Code mới lỗi giữ ở $APP_DIR.failed."
  die "Đã quay về code cũ nhưng server vẫn chưa lên. Xem: journalctl -u $SERVICE -n 50"
}

rollback() {
  [ -d "$OLD_DIR" ] || die "Không có code cũ ở $OLD_DIR để quay lại."
  if ! reads_encrypted_vtp "$OLD_DIR" && vtp_file_encrypted && [ ! -f "$PLAIN_VTP" ] && [ "${FORCE_ROLLBACK:-}" != 1 ]; then
    die "Code cũ ở $OLD_DIR không đọc được token Viettel Post đã mã hoá, và bản chưa mã hoá đã xoá (lệnh finish). \
Quay lại thì mọi shop phải dán lại token Viettel Post. Vẫn muốn quay lại: thêm FORCE_ROLLBACK=1 trước lệnh."
  fi
  say "Quay về code cũ"
  $SYSTEMCTL stop "$SERVICE"
  rm -rf "$APP_DIR.failed"
  mv "$APP_DIR" "$APP_DIR.failed"
  mv "$OLD_DIR" "$APP_DIR"
  restore_plain_vtp
  $SYSTEMCTL start "$SERVICE"
  healthy || die "Server chưa lên. Xem: journalctl -u $SERVICE -n 50"
  say "XONG: server đang chạy code cũ. Code mới giữ ở $APP_DIR.failed."
}

# Code mới đã chạy ổn: không cần quay về code chưa biết mã hoá nữa, xoá bản token chưa mã hoá.
finish() {
  if [ -f "$PLAIN_VTP" ] && [ -d "$OLD_DIR" ] && ! reads_encrypted_vtp "$OLD_DIR"; then
    say "Từ giờ không quay về được code cũ ở $OLD_DIR mà giữ kết nối Viettel Post (code đó không đọc được token đã mã hoá)."
  fi
  drop_plain_vtp
  say "XONG: không còn bản token Viettel Post chưa mã hoá trên VPS."
}

case "${1:-}" in
  prepare) prepare ;;
  switch) switch ;;
  rollback) rollback ;;
  finish) finish ;;
  *) die "Dùng: update.sh prepare | switch | rollback | finish" ;;
esac
