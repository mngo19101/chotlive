# Chuyển ChốtLive sang máy chủ khác

Toàn bộ những gì đang chạy trên máy chủ (code, dữ liệu, cấu hình, khoá) được đóng vào **một file**
`chotlive-goi-<ngày giờ>.tar.gz`. Trên laptop, các gói nằm ở `data\goi-chuyen-may\`.
Có file đó và một máy Ubuntu mới (hoặc một máy Mac, xem mục "Chạy trên máy Mac") là dựng lại được y như cũ.

## 0. LUẬT CHO AI (đọc trước khi làm bất cứ gì)

1. **Gói chứa bí mật**: khoá giải mã token Viettel Post, token bot Telegram, đăng nhập Google Drive, mật khẩu sao lưu.
   Không in nội dung `etc/chotlive.env`, `data/vtp-connections.json`, `data/rclone.conf` ra màn hình, không dán vào chat,
   không đưa gói lên chỗ công khai (GitHub, link chia sẻ). Chỉ chép gói thẳng từ máy người dùng sang máy chủ mới bằng `scp`.
2. **Không bao giờ để hai máy chủ cùng chạy thật.** Đơn hàng sẽ bị chia đôi, bot Telegram tranh nhau tin nhắn.
   Máy cũ phải TẮT trước khi tạo gói để chuyển thật (bước 2). Muốn thử khi máy cũ vẫn chạy thì dùng `THU_NGHIEM=1`.
3. Không tắt máy cũ khi có shop đang live. Hỏi người dùng giờ nào không có live rồi mới làm.
4. Không xoá máy cũ hay gói cũ. Việc đó người dùng tự làm sau khi máy mới chạy ổn vài ngày.
5. Mỗi bước có tác động ra ngoài (tắt máy cũ, mua/thuê máy, đổi DNS, đổi webhook) phải hỏi người dùng trước.
6. Không chắc thì hỏi, không đoán. Script báo LỖI thì dừng lại, đọc lỗi, báo người dùng.

## 1. Chuẩn bị máy mới

- Ubuntu 22.04 hoặc 24.04, từ 2 GB RAM (1 GB vẫn chạy, script tự thêm swap), mở cổng 22, 80, 443 ở tường lửa của nhà cung cấp.
- Biết IP, tên đăng nhập SSH (thường `ubuntu` hoặc `root`) và file khoá SSH của máy mới.
- Địa chỉ web: nếu người dùng có tên miền riêng thì trỏ bản ghi `A` về IP máy mới. Không có thì dùng `tu-dong`
  (thành `chotlive.<ip>.sslip.io`, nhưng địa chỉ này đổi khi IP đổi, nên phải build lại app và đổi webhook).

## 2. Tạo gói mới nhất từ máy cũ (trên laptop, PowerShell, ở thư mục dự án)

Lúc không có live:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\dong-goi-may-chu.ps1 -StopServer
```

`-StopServer` tắt hẳn server cũ rồi mới chụp, nên gói có đủ đơn tới giây cuối. Không có `-StopServer` thì server vẫn chạy
(dùng để cất dự phòng). Máy cũ không còn vào được nữa thì dùng gói mới nhất có sẵn trong `data\goi-chuyen-may\`,
đơn tạo sau giờ ghi trong tên gói sẽ không có.

Script đọc địa chỉ máy cũ từ `data\aws-host.txt` và khoá `~\.ssh\chotlive-aws.pem`. Máy cũ khác thì thêm
`-Server IP -User ubuntu -Key duong\dan\khoa.pem`.

## 3. Đưa gói lên máy mới và cài

Thay `KHOA`, `IP`, `GOI` (đường dẫn file gói trên laptop), `TEN_GOI` (tên file gói), `TEN_MIEN` (hoặc `tu-dong`):

```powershell
scp -i KHOA GOI ubuntu@IP:/tmp/
```

Script khôi phục nằm sẵn trong gói. Lấy nó ra và kiểm tra gói:

```powershell
ssh -i KHOA ubuntu@IP "tar -xzf /tmp/TEN_GOI --wildcards '*/khoi-phuc.sh' -O > /tmp/khoi-phuc.sh && bash /tmp/khoi-phuc.sh kiem-tra /tmp/TEN_GOI"
```

Kiểm tra phải ra `Gói dùng được.` và `Token Viettel Post mở được ... N/N`. Rồi cài:

```powershell
ssh -i KHOA ubuntu@IP "sudo bash /tmp/khoi-phuc.sh cai /tmp/TEN_GOI TEN_MIEN"
```

Script tự cài Node, Caddy (HTTPS), rclone nếu có sao lưu Drive, tạo dịch vụ tự chạy, lịch sao lưu 3 giờ sáng, mở tường lửa,
đặt code, dữ liệu, cấu hình về đúng chỗ, sửa `PUBLIC_URL` theo địa chỉ mới, rồi bật server. Cuối cùng nó in
`KHÔI PHỤC XONG` và những việc còn phải làm.

Kiểm tra `kiem-tra` cần Node trên máy mới. Máy mới tinh chưa có Node thì bỏ qua lệnh `kiem-tra`: `cai` tự cài Node
rồi tự kiểm tra gói trước khi đụng vào gì.

Xong thì xoá file gói trên máy mới: `ssh ... "rm -f /tmp/chotlive-goi-*.tar.gz /tmp/khoi-phuc.sh"`.

## 4. Kiểm tra sau khi chuyển

- `https://TEN_MIEN/healthz` ra `"ok":true`.
- Đăng nhập web bằng tài khoản cũ, thấy đủ đơn. Mở một đơn có vận đơn Viettel Post xem còn kết nối.
- Thử một live TikTok thật: một số nhà cung cấp máy chủ bị TikTok chặn IP.
- Khởi động lại máy mới (`sudo reboot`), server phải tự chạy lại.

## 5. Nếu địa chỉ web đổi (script cũng nhắc)

1. Mỗi shop dùng Viettel Post: dán địa chỉ webhook mới vào partner2.viettelpost.vn.
2. Build lại app: IPA theo `gh workflow run build-native-ipa.yml --ref <nhánh> -f server_url=https://TEN_MIEN`;
   APK theo `gradlew.bat assembleRelease -PchotliveServerUrl=https://TEN_MIEN`.
3. Ghi IP máy mới vào `data\aws-host.txt` (sao lưu hằng ngày về laptop dùng nó). Khoá SSH khác thì sửa
   `scripts\tai-sao-luu-aws.ps1` và `scripts\dong-goi-may-chu.ps1` cho đúng khoá và tên đăng nhập.
4. Người dùng xoá máy cũ sau vài ngày (với AWS: Terminate máy và Release các Elastic IP, vì IP không gắn vẫn bị tính tiền).

## Thử gói khi máy cũ vẫn chạy

Trên một máy tạm: như bước 3 nhưng thêm `THU_NGHIEM=1`:

```powershell
ssh -i KHOA ubuntu@IP "sudo THU_NGHIEM=1 bash /tmp/khoi-phuc.sh cai /tmp/TEN_GOI tu-dong"
```

Bản thử không có token Viettel Post, bot Telegram, sao lưu Drive và không nối lại live, nên không đụng tới máy thật.
Đăng nhập xem dữ liệu đủ là được, rồi xoá máy tạm.

## Chạy trên máy Mac (không cần máy ảo)

Dùng `khoi-phuc-mac.sh` (có sẵn trong gói, hoặc `deploy/khoi-phuc-mac.sh` trong repo) thay cho `khoi-phuc.sh`.
Chạy được trên macOS 13 trở lên, chip Apple (M1, M2…) hoặc Intel. Script tự cài Node.js nếu máy chưa có,
tạo dịch vụ tự bật khi khởi động máy (không cần đăng nhập), lịch sao lưu 3 giờ sáng, và tắt chế độ ngủ của máy.

**Trước khi cài (người dùng tự làm):**
- Chọn cách mở server ra internet, vì mạng nhà thường không có IP công khai:
  - **Tailscale Funnel**: cài app Tailscale từ tailscale.com/download, đăng nhập. Địa chỉ có dạng `https://<tên-máy>.<tailnet>.ts.net`.
    Lần đầu Tailscale có thể đưa một đường link để cho phép Funnel: mở link đó, bấm cho phép.
  - **Cloudflare Tunnel** (cần tên miền riêng đã đưa lên Cloudflare): tạo tunnel trỏ tới `http://localhost:3000`, rồi dùng địa chỉ `https://ten-mien`.
- Bật **Tự động đăng nhập** cho tài khoản sẽ chạy server (Cài đặt hệ thống > Người dùng và nhóm) nếu dùng Tailscale,
  vì app Tailscale chỉ chạy khi đã đăng nhập. Máy bật FileVault thì không tự đăng nhập được: sau khi mất điện phải nhập mật khẩu.
- Máy Mac phải cắm điện, có mạng và luôn bật. MacBook gập nắp vẫn ngủ dù đã tắt chế độ ngủ.

**Cài** (trong ứng dụng Terminal trên máy Mac, bằng tài khoản thường, KHÔNG gõ `sudo`; script tự hỏi mật khẩu máy):

```bash
bash khoi-phuc-mac.sh kiem-tra ~/Downloads/TEN_GOI
```

```bash
bash khoi-phuc-mac.sh cai ~/Downloads/TEN_GOI tailscale
```

Thay `tailscale` bằng `https://ten-mien` nếu dùng Cloudflare Tunnel, hoặc `noi-bo` để thử (chỉ mở được trên chính máy đó).
Thêm `THU_NGHIEM=1` phía trước để cài bản thử như trên Ubuntu. Máy Mac chưa có Node.js thì bỏ qua `kiem-tra`: `cai` tự cài Node rồi tự kiểm tra gói.

| Trên máy Mac | Đường dẫn |
|---|---|
| Code | `/opt/chotlive` |
| Dữ liệu | `/opt/chotlive-data` |
| Cấu hình (có khoá) | `/etc/chotlive.env` |
| Bản sao lưu hằng đêm | `/opt/chotlive-backups` |
| Nhật ký | `/Library/Logs/ChotLive/server.log` |
| Dịch vụ | `/Library/LaunchDaemons/com.chotlive.server.plist` |

Xem tình trạng, tắt, bật lại: `bash /opt/chotlive/deploy/khoi-phuc-mac.sh trang-thai` (hoặc `dung`, `bat`).

**Đóng gói lại từ máy Mac** (để chuyển đi máy khác): `sudo DUNG_SERVER=1 bash /opt/chotlive/deploy/dong-goi.sh ~/Desktop`.
Gói tạo trên Mac khôi phục được lên Ubuntu bằng `khoi-phuc.sh` và ngược lại. Script tự đổi đường dẫn dữ liệu cho đúng máy mới.

Cập nhật code trên máy Mac chưa có script riêng (`deploy/update.sh` chỉ dành cho Ubuntu): `dung`, thay code trong `/opt/chotlive`
bằng code mới, chạy `npm ci --omit=dev` trong đó, rồi `bat`.

## Trong gói có gì

| Trong gói | Trên máy chủ |
|---|---|
| `code/` | `/opt/chotlive` đúng như đang chạy (không có `node_modules`, máy mới tự cài) |
| `data/susu.db` | CSDL, chụp nguyên vẹn bằng `VACUUM INTO` |
| `data/` còn lại | `/var/lib/chotlive`: kết nối Viettel Post (token đã mã hoá), cấu hình rclone, danh mục phường xã |
| `etc/chotlive.env` | `/etc/chotlive.env`: `VTP_SECRET_KEY`, mật khẩu, Telegram, sao lưu |
| `etc/Caddyfile`, `etc/cron-chotlive-backup` | để tham khảo; `setup.sh` tự tạo lại theo địa chỉ mới |
| `khoi-phuc.sh`, `khoi-phuc-mac.sh`, `dong-goi.sh`, `DOC-TOI-TRUOC.md` | script khôi phục (Ubuntu, Mac), script đóng gói và chính hướng dẫn này |
| `THONG-TIN.txt`, `SHA256SUMS` | giờ tạo, địa chỉ cũ, số dòng từng bảng; mã kiểm tra từng file |

Không có trong gói: các bản sao lưu cũ trong `/var/backups/chotlive` (bản hằng ngày đã được tải về laptop ở
`data\aws-backups` và lên Google Drive).
