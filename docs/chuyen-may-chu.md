# Chuyển ChốtLive sang máy khác, cứu hộ khi máy chủ sập

Hướng dẫn này dành cho người dùng và cho AI làm thay. Nó áp dụng cho ba việc:

- **Chuyển chủ động**: máy chủ cũ còn chạy, ví dụ AWS sắp hết hạn miễn phí.
- **Cứu hộ**: máy chủ cũ đã chết, phải dựng lại từ các bản sao lưu.
- **Dựng lại trên loại máy khác**: Ubuntu (AWS mới, VPS bất kỳ), Windows 10/11, hoặc macOS (Mac mini, iMac, MacBook).

Toàn bộ những gì đang chạy trên máy chủ (code, dữ liệu, cấu hình, khoá) được đóng vào **một file**:
`chotlive-goi-<ngày>-<giờ>.tar.gz`, gọi tắt là **gói**. Có gói và một máy mới là dựng lại được y như cũ bằng một lệnh.

## 0. LUẬT CHO AI (đọc trước khi làm bất cứ gì)

1. **Gói chứa bí mật**: khoá giải mã token Viettel Post, token bot Telegram, đăng nhập Google Drive, mật khẩu sao lưu.
   Không in nội dung `etc/chotlive.env`, `data/vtp-connections.json`, `data/rclone.conf`, `.env` ra màn hình, không dán vào chat,
   không đưa gói lên chỗ công khai (GitHub, link chia sẻ). Chỉ chép gói thẳng từ máy người dùng sang máy mới (`scp`, USB, mạng nội bộ).
2. **Không bao giờ để hai máy chủ cùng chạy thật.** Đơn hàng sẽ bị chia đôi, bot Telegram tranh nhau tin nhắn.
   Trước khi cài thật, phải chắc máy cũ đã TẮT (hỏi người dùng; với AWS: Stop instance trong trang quản lý).
   Muốn thử khi máy cũ vẫn chạy thì dùng chế độ thử nghiệm (mục 11).
3. Không tắt máy cũ khi có shop đang live. Hỏi người dùng giờ nào không có live rồi mới làm.
4. Không xoá máy cũ, gói cũ hay bản sao lưu cũ. Việc đó người dùng tự làm sau khi máy mới chạy ổn vài ngày.
5. Mỗi bước có tác động ra ngoài (tắt máy cũ, thuê máy, đổi DNS, đổi webhook, build app) phải hỏi người dùng trước.
6. Luôn dựng lại từ **bản mới nhất** (mục 2). Script báo `LỖI` thì dừng lại, đọc lỗi, báo người dùng. Không chắc thì hỏi, không đoán.
7. CSDL lấy về từ Google Drive (lệnh `backup:export`) **không mã hoá**: chỉ để trong `data\` của dự án hoặc thư mục tạm, xoá sau khi khôi phục xong.

## 1. Các bản sao lưu đang có

| Bản sao | Nằm ở đâu | Có gì | Khi nào tạo | Giữ |
|---|---|---|---|---|
| **Gói** `chotlive-goi-*.tar.gz` | Laptop, `data\goi-chuyen-may\` trong thư mục dự án | **Tất cả**: code, CSDL, khoá, token Viettel Post, cấu hình | Chủ nhật 10 giờ sáng (tác vụ `ChotLive Dong Goi May Chu`) | 4 gói |
| **CSDL hằng ngày** `susu-*.db` | Laptop, `data\aws-backups\` | Chỉ CSDL (tài khoản, đơn, khách, bình luận). Kèm `vtp-connections.json` mới nhất | Máy chủ chụp 3 giờ sáng, laptop tải về lúc 9 giờ (tác vụ `ChotLive AWS Backup`) | 30 bản |
| **Bản trên Google Drive** `chotlive-*.db.gz.enc` | Google Drive, thư mục `ChotLive-VPS` | Chỉ CSDL, đã mã hoá bằng mật khẩu sao lưu | Máy chủ tự đẩy lên mỗi ngày, khoảng 0 giờ 15 đêm | 30 bản |

Giờ trong **tên** cả ba loại file đều là giờ **UTC** (giờ Việt Nam = UTC + 7 tiếng). So tên với nhau là biết bản nào mới hơn.
Ví dụ `susu-20261205-200001.db` là 20:00 ngày 5/12 UTC, tức 3 giờ sáng ngày 6/12 giờ Việt Nam.

Gói đủ mọi thứ nhưng một tuần mới có một lần. Hai loại kia mới hơn nhưng chỉ có CSDL.
Vì vậy khi máy chủ chết: **dùng gói mới nhất + CSDL mới nhất** (mục 3B). Script khôi phục nhận CSDL mới hơn qua tuỳ chọn `CSDL_MOI`.

## 2. Chọn tình huống

| Tình huống | Làm theo |
|---|---|
| A. Máy chủ cũ **còn vào được** (chuyển chủ động) | Mục 3A, rồi mục của loại máy mới |
| B. Máy chủ cũ **chết**, laptop còn | Mục 3B, rồi mục của loại máy mới |
| C. Máy chủ cũ chết **và** laptop cũng mất | Mục 3C |

| Máy mới | Làm theo |
|---|---|
| Ubuntu 22.04/24.04: AWS mới, VPS bất kỳ | Mục 4 |
| Windows 10/11 (laptop, mini PC, máy bàn) | Mục 5 |
| macOS 13 trở lên (Mac mini, iMac, MacBook) | Mục 6 |

Nên chọn: **Ubuntu** nếu cần chạy ổn định lâu dài có IP công khai. **Mac mini** hoặc **mini PC Windows** đặt ở nhà nếu muốn
không tốn tiền thuê (cần cắm điện, có mạng liên tục, dùng Tailscale Funnel để ra internet).

## 3A. Máy cũ còn sống: tạo gói mới nhất

Trên laptop, PowerShell, ở thư mục dự án (thư mục có `server.js`), lúc không có live:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\dong-goi-may-chu.ps1 -StopServer
```

`-StopServer` tắt hẳn server cũ rồi mới chụp, nên gói có đủ đơn tới giây cuối và không còn hai server cùng chạy.
Gói nằm ở `data\goi-chuyen-may\`. Không cần `CSDL_MOI`. Đi tiếp mục 4, 5 hoặc 6.

Script đọc địa chỉ máy cũ từ `data\aws-host.txt` và khoá `~\.ssh\chotlive-aws.pem`. Máy cũ khác thì thêm
`-Server IP -User ubuntu -Key duong\dan\khoa.pem`. Không có `-StopServer` thì server cũ vẫn chạy (dùng để cất dự phòng).

## 3B. Máy cũ chết, laptop còn: gói mới nhất + CSDL mới nhất

Mọi lệnh chạy trong PowerShell trên laptop, ở thư mục dự án.

**Bước 1. Chắc chắn máy cũ đã tắt.** Hỏi người dùng. Với AWS: vào trang EC2, chọn máy, Instance state > Stop instance.
Máy cũ chỉ treo tạm rồi sống lại trong khi máy mới đã chạy thì thành hai server (luật 2).

**Bước 2. Tìm gói mới nhất:**

```powershell
Get-ChildItem data\goi-chuyen-may\chotlive-goi-*.tar.gz | Sort-Object Name | Select-Object -Last 1 -ExpandProperty Name
```

**Bước 3. Tìm CSDL mới nhất trên laptop:**

```powershell
Get-ChildItem data\aws-backups\susu-*.db | Sort-Object Name | Select-Object -Last 1 -ExpandProperty Name
```

**Bước 4. Xem bản mới nhất trên Google Drive** (dòng đầu tiên là bản mới nhất):

```powershell
$env:BACKUP_RCLONE_REMOTE = "chotlive-vps:ChotLive-VPS"; npm.cmd run backup:list; Remove-Item Env:BACKUP_RCLONE_REMOTE
```

**Bước 5. So giờ trong tên ba file** (đều là UTC) và chọn:

| Mới nhất là | Làm gì |
|---|---|
| Gói | Khôi phục gói như bình thường, không cần `CSDL_MOI` |
| CSDL hằng ngày trên laptop | `CSDL_MOI` = file `data\aws-backups\susu-....db` đó |
| Bản trên Google Drive | Lấy nó về thành file (lệnh dưới), rồi `CSDL_MOI` = file đó |

Lấy bản Drive về (thay `TEN_BAN_DRIVE` bằng tên ở bước 4; bỏ trống thì lấy bản mới nhất):

```powershell
$env:BACKUP_RCLONE_REMOTE = "chotlive-vps:ChotLive-VPS"; npm.cmd run backup:export -- TEN_BAN_DRIVE data\cuu-ho\susu-drive.db; Remove-Item Env:BACKUP_RCLONE_REMOTE
```

Lệnh tải về, giải mã bằng mật khẩu sao lưu trong `.env` của laptop, kiểm tra CSDL, in số tài khoản và đơn. Nó không đụng dữ liệu của laptop.

**Bước 6. Khôi phục** theo mục 4, 5 hoặc 6, thêm `CSDL_MOI`. Script kiểm tra CSDL mới, in số đơn của cả hai để so,
và **dừng lại nếu CSDL mới có ít đơn hơn gói** (dấu hiệu chọn nhầm bản cũ hơn). Chắc chắn vẫn muốn dùng (ví dụ shop vừa xoá bớt đơn)
thì thêm `CHAP_NHAN_IT_DON=1` (Ubuntu, Mac) hoặc `-ChapNhanItDon` (Windows).

Mất gì: đơn tạo sau giờ của bản mới nhất (tối đa khoảng 1 ngày). Shop nào đã dán lại token Viettel Post **sau** ngày tạo gói
thì dán lại một lần nữa trên máy mới. Khôi phục xong xoá `data\cuu-ho\`.

## 3C. Máy cũ chết và laptop cũng mất

Cần những thứ trong "hộp cứu hộ" (mục 10). Có bao nhiêu thứ thì làm theo cách tương ứng.

**Còn một bản gói** (USB, ổ cứng ngoài…) và còn mật khẩu sao lưu: làm như mục 3B trên một máy tính bất kỳ.

1. Cài Node.js 22.13 trở lên (nodejs.org) và rclone (`winget install Rclone.Rclone`, Mac: `brew install rclone`).
2. Tải code: `git clone https://github.com/mngo19101/chotlive.git` rồi `npm ci` trong thư mục đó (Windows gõ `npm.cmd`).
3. Đăng nhập Google Drive cho rclone bằng **đúng tài khoản Google cũ** và **đúng Client ID, Client secret cũ**
   (mã khác thì không thấy các bản sao cũ):
   `rclone config create chotlive-vps drive scope=drive.file client_id=... client_secret=...` (trình duyệt mở ra, bấm Cho phép).
   Lệnh này in ra mã truy cập Drive: không chép kết quả gửi cho ai.
4. Tạo file `.env` trong thư mục code, một dòng `BACKUP_PASSPHRASE=` + mật khẩu sao lưu cũ.
5. Chạy bước 4, 5 của mục 3B (lấy bản Drive mới nhất về thành file), rồi khôi phục gói với `CSDL_MOI`.

**Không còn gói nào**: dựng mới từ code trên GitHub rồi nạp CSDL từ Drive. Mất: kết nối Viettel Post (mỗi shop dán lại token),
bot Telegram và `SIGN_API_KEY` (điền lại nếu còn ghi ở đâu đó). Còn lại đủ: tài khoản, mật khẩu đăng nhập, đơn, khách, bình luận.

1. Lấy bản Drive mới nhất về thành file như các bước 1 đến 5 ở trên, được `susu-drive.db`.
2. Dựng máy Ubuntu (mục 4, bước 1). Tải code (thay `NHANH` bằng nhánh đang dùng; ngày 06/12/2026 là `ten-hang-hoa`, hỏi người dùng nếu đã đổi):

```bash
sudo git clone --branch NHANH https://github.com/mngo19101/chotlive.git /opt/chotlive
```

```bash
sudo bash /opt/chotlive/deploy/setup.sh TEN_MIEN
```

   `setup.sh` cài mọi thứ, tạo cấu hình mới (in ra mật khẩu admin mới) và bật server với dữ liệu trống.
3. Chép `susu-drive.db` lên máy (`scp ... ubuntu@IP:/tmp/`), rồi thay dữ liệu trống bằng nó:

```bash
sudo systemctl stop chotlive && sudo install -o chotlive -g chotlive -m 640 /tmp/susu-drive.db /var/lib/chotlive/susu.db && sudo rm -f /var/lib/chotlive/susu.db-wal /var/lib/chotlive/susu.db-shm /tmp/susu-drive.db && sudo systemctl start chotlive
```

4. Bật lại sao lưu Google Drive theo `backup/README.md`, mục "Cài đặt trên VPS". **Chỉ làm sau bước 3**: bật xong nó sao lưu ngay.
5. Làm mục 7 và 8. Muốn chuyển tiếp sang Windows hay Mac: khi máy Ubuntu này đã chạy, đóng gói nó
   (`sudo DUNG_SERVER=1 bash /opt/chotlive/deploy/dong-goi.sh /tmp`) rồi khôi phục gói sang máy kia.

## 4. Khôi phục lên Ubuntu (AWS mới, VPS)

**Bước 1. Chuẩn bị máy.** Ubuntu 22.04 hoặc 24.04, từ 2 GB RAM (1 GB vẫn chạy, script tự thêm swap), ổ từ 20 GB.
Mở cổng 22, 80, 443 ở tường lửa của nhà cung cấp (AWS: Security group). Biết IP, tên đăng nhập SSH (thường `ubuntu`)
và file khoá SSH (`.pem`). Với AWS: Launch instance, chọn Ubuntu 24.04, loại `t3.small`, tạo hoặc chọn key pair,
cho phép SSH, HTTP, HTTPS. Muốn IP cố định thì gắn Elastic IP (bỏ máy thì nhớ Release, IP không gắn vẫn bị tính tiền).

**Địa chỉ web:** có tên miền riêng thì trỏ bản ghi `A` về IP máy mới và dùng tên miền đó. Không có thì dùng `tu-dong`
(thành `chotlive.<ip>.sslip.io`; địa chỉ này đổi khi IP đổi, nên phải build lại app và đổi webhook, mục 8).

**Bước 2. Đưa gói lên.** Trên laptop, thay `KHOA`, `IP`, `GOI` (đường dẫn file gói), `TEN_GOI` (tên file gói):

```powershell
scp -i KHOA GOI ubuntu@IP:/tmp/
```

Có `CSDL_MOI` (mục 3B) thì chép cả nó: `scp -i KHOA data\aws-backups\susu-....db ubuntu@IP:/tmp/`.

**Bước 3. Lấy script ra khỏi gói và kiểm tra gói:**

```powershell
ssh -i KHOA ubuntu@IP "tar -xzf /tmp/TEN_GOI --wildcards '*/khoi-phuc.sh' -O > /tmp/khoi-phuc.sh && bash /tmp/khoi-phuc.sh kiem-tra /tmp/TEN_GOI"
```

Phải ra `Gói dùng được.` và `Token Viettel Post mở được ... N/N`. Máy mới tinh chưa có Node thì lệnh này báo thiếu node:
bỏ qua, vì `cai` tự cài Node rồi tự kiểm tra gói trước khi đụng vào gì.

**Bước 4. Cài** (thay `TEN_MIEN` bằng tên miền hoặc `tu-dong`):

```powershell
ssh -i KHOA ubuntu@IP "sudo bash /tmp/khoi-phuc.sh cai /tmp/TEN_GOI TEN_MIEN"
```

Có CSDL mới hơn gói:

```powershell
ssh -i KHOA ubuntu@IP "sudo CSDL_MOI=/tmp/susu-....db bash /tmp/khoi-phuc.sh cai /tmp/TEN_GOI TEN_MIEN"
```

Script tự cài Node, Caddy (HTTPS), rclone (sao lưu Drive), tạo dịch vụ tự chạy khi bật máy, lịch sao lưu 3 giờ sáng, mở tường lửa,
đặt code, dữ liệu, cấu hình về đúng chỗ, sửa `PUBLIC_URL` theo địa chỉ mới, rồi bật server. Cuối cùng in `KHÔI PHỤC XONG`
và những việc còn phải làm.

**Bước 5. Dọn:** `ssh -i KHOA ubuntu@IP "rm -f /tmp/chotlive-goi-*.tar.gz /tmp/khoi-phuc.sh /tmp/susu-*.db"`. Rồi làm mục 7 và 8.

| Trên Ubuntu | Đường dẫn |
|---|---|
| Code | `/opt/chotlive` |
| Dữ liệu | `/var/lib/chotlive` |
| Cấu hình (có khoá) | `/etc/chotlive.env` |
| Bản sao lưu hằng đêm | `/var/backups/chotlive` |
| Dịch vụ | `sudo systemctl status chotlive`, nhật ký: `sudo journalctl -u chotlive -n 100` |

## 5. Khôi phục lên Windows 10/11

Server chạy trong `C:\ChotLive` (code, dữ liệu `data\`, cấu hình `.env`) bằng tài khoản Windows đang đăng nhập,
tự chạy khi đăng nhập Windows, ra internet bằng Tailscale Funnel.

**Trước khi cài (người dùng tự làm):**

- Cài app Tailscale từ tailscale.com/download và đăng nhập. Trong menu Tailscale bật **Run unattended**.
  Lần đầu bật Funnel, Tailscale có thể in một đường link để cho phép: mở link, bấm cho phép.
  Hoặc dùng Cloudflare Tunnel (cần tên miền riêng trên Cloudflare) trỏ tới `http://localhost:3000`.
- Máy phải cắm điện, có mạng, luôn bật. Bật tự đăng nhập: chạy `netplwiz`, bỏ dấu "Users must enter a user name and password".
  Trong BIOS bật "Restore on AC power loss" (máy tự bật lại sau mất điện). Đặt "Active hours" cho Windows Update.
- Máy đang là laptop cũ có thư mục dự án: không sao, server mới nằm riêng ở `C:\ChotLive` và thay tác vụ tự chạy cũ.

**Bước 1. Chép gói vào máy**, ví dụ `C:\cuu-ho\` (USB, mạng nội bộ). Có `CSDL_MOI` thì chép cả nó vào đó.

**Bước 2. Lấy script ra khỏi gói** (PowerShell, thay `TEN_GOI`):

```powershell
tar.exe -xzf C:\cuu-ho\TEN_GOI -C C:\cuu-ho --strip-components=1 "*/khoi-phuc-windows.ps1"
```

Gói cũ chưa có script này (`tar` báo không tìm thấy): lấy `deploy\khoi-phuc-windows.ps1` từ code trên GitHub chép vào `C:\cuu-ho\`.

**Bước 3. Kiểm tra gói** (PowerShell thường, không cần "Run as administrator"):

```powershell
powershell -ExecutionPolicy Bypass -File C:\cuu-ho\khoi-phuc-windows.ps1 -Goi C:\cuu-ho\TEN_GOI -KiemTra
```

Máy chưa có Node.js thì script cài Node.js bản LTS bằng `winget` (Windows có thể hỏi cho phép). Phải ra `Goi dung duoc.`

**Bước 4. Cài:**

```powershell
powershell -ExecutionPolicy Bypass -File C:\cuu-ho\khoi-phuc-windows.ps1 -Goi C:\cuu-ho\TEN_GOI -DiaChi tailscale
```

Có CSDL mới hơn gói: thêm `-CsdlMoi C:\cuu-ho\susu-....db`. Dùng Cloudflare Tunnel: `-DiaChi https://ten-mien`.
Chỉ thử trên chính máy đó: `-DiaChi noi-bo`.

Script cài thư viện, viết `.env` (giữ nguyên khoá Viettel Post và mật khẩu cũ, đổi đường dẫn dữ liệu, `HOST=127.0.0.1`),
chép dữ liệu, khoá quyền đọc thư mục dữ liệu, tắt chế độ ngủ khi cắm sạc, cài rclone, cài tác vụ `ChotLive Server`
tự chạy khi đăng nhập, bật server, bật Tailscale Funnel, rồi in `KHOI PHUC XONG` và những việc còn phải làm.

Tuỳ chọn khác: `-ThuNghiem` (bản thử, mục 11), `-GhiDe` (máy đã có `C:\ChotLive`: bản cũ đổi tên thành `C:\ChotLive.truoc-khoi-phuc-<giờ>`),
`-ThuMuc D:\ChotLive`, `-GiuCheDoNgu`, `-KhongTuChay` (chỉ chạy nền một lần, không cài tự chạy).

| Trên Windows | Đường dẫn, lệnh |
|---|---|
| Code, dữ liệu, cấu hình | `C:\ChotLive`, `C:\ChotLive\data`, `C:\ChotLive\.env` |
| Nhật ký | `C:\ChotLive\data\server.log` |
| Tắt server và bỏ tự chạy | `powershell -ExecutionPolicy Bypass -File C:\ChotLive\scripts\cai-tu-chay-server.ps1 -Uninstall` |
| Bật lại và tự chạy | `powershell -ExecutionPolicy Bypass -File C:\ChotLive\scripts\cai-tu-chay-server.ps1` |
| Sao lưu Google Drive | Server tự làm mỗi ngày như trên AWS. Xem: `npm.cmd run backup:status` trong `C:\ChotLive` |

Xong thì xoá `C:\cuu-ho\` (gói và CSDL trong đó chứa bí mật). Rồi làm mục 7 và 8.

## 6. Khôi phục lên Mac (Mac mini, iMac, MacBook)

Dùng `khoi-phuc-mac.sh` (có sẵn trong gói). macOS 13 trở lên, chip Apple (M1, M2…) hoặc Intel. Script tự cài Node.js nếu máy chưa có,
tạo dịch vụ tự bật khi khởi động máy (không cần đăng nhập), lịch sao lưu 3 giờ sáng, và tắt chế độ ngủ của máy.

**Trước khi cài (người dùng tự làm):**

- Chọn cách ra internet, vì mạng nhà thường không có IP công khai:
  - **Tailscale Funnel**: cài app Tailscale từ tailscale.com/download, đăng nhập. Địa chỉ có dạng `https://<tên-máy>.<tailnet>.ts.net`.
    Lần đầu Tailscale có thể đưa một đường link để cho phép Funnel: mở link đó, bấm cho phép.
  - **Cloudflare Tunnel** (cần tên miền riêng đã đưa lên Cloudflare): tạo tunnel trỏ tới `http://localhost:3000`, rồi dùng địa chỉ `https://ten-mien`.
- Bật **Tự động đăng nhập** (Cài đặt hệ thống > Người dùng và nhóm) nếu dùng Tailscale, vì app Tailscale chỉ chạy khi đã đăng nhập.
  Máy bật FileVault thì không tự đăng nhập được: sau khi mất điện phải nhập mật khẩu.
- Máy phải cắm điện, có mạng và luôn bật. MacBook gập nắp vẫn ngủ dù đã tắt chế độ ngủ. Mac mini là lựa chọn tốt nhất.

**Bước 1. Chép gói vào máy Mac**, ví dụ vào thư mục Tải về (`~/Downloads`). Có `CSDL_MOI` thì chép cả nó.

**Bước 2. Lấy script ra và kiểm tra gói** (ứng dụng Terminal, tài khoản thường, KHÔNG gõ `sudo`; script tự hỏi mật khẩu máy khi cần):

```bash
cd ~/Downloads && tar -xzf TEN_GOI --strip-components=1 '*/khoi-phuc-mac.sh' && bash khoi-phuc-mac.sh kiem-tra ~/Downloads/TEN_GOI
```

Máy Mac chưa có Node.js thì bỏ qua lỗi thiếu node: `cai` tự cài Node rồi tự kiểm tra gói.

**Bước 3. Cài:**

```bash
bash khoi-phuc-mac.sh cai ~/Downloads/TEN_GOI tailscale
```

Có CSDL mới hơn gói:

```bash
CSDL_MOI=~/Downloads/susu-....db bash khoi-phuc-mac.sh cai ~/Downloads/TEN_GOI tailscale
```

Thay `tailscale` bằng `https://ten-mien` nếu dùng Cloudflare Tunnel, hoặc `noi-bo` để thử (chỉ mở được trên chính máy đó).
Tuỳ chọn khác đặt phía trước lệnh: `THU_NGHIEM=1` (mục 11), `GHI_DE=1`, `GIU_CHE_DO_NGU=1`, `CHAP_NHAN_IT_DON=1`.

| Trên máy Mac | Đường dẫn |
|---|---|
| Code | `/opt/chotlive` |
| Dữ liệu | `/opt/chotlive-data` |
| Cấu hình (có khoá) | `/etc/chotlive.env` |
| Bản sao lưu hằng đêm | `/opt/chotlive-backups` |
| Nhật ký | `/Library/Logs/ChotLive/server.log` |
| Dịch vụ | `/Library/LaunchDaemons/com.chotlive.server.plist` |

Xem tình trạng, tắt, bật lại: `bash /opt/chotlive/deploy/khoi-phuc-mac.sh trang-thai` (hoặc `dung`, `bat`).
Xong thì xoá gói và CSDL trong Tải về. Rồi làm mục 7 và 8.

**Đóng gói lại từ máy Mac** (để chuyển đi máy khác): `sudo DUNG_SERVER=1 bash /opt/chotlive/deploy/dong-goi.sh ~/Desktop`.
Gói tạo trên Mac khôi phục được lên Ubuntu hay Windows và ngược lại; script tự đổi đường dẫn dữ liệu cho đúng máy mới.

Cập nhật code trên máy Mac chưa có script riêng (`deploy/update.sh` chỉ dành cho Ubuntu): `dung`, thay code trong `/opt/chotlive`
bằng code mới, chạy `npm ci --omit=dev` trong đó, rồi `bat`.

## 7. Kiểm tra sau khi chuyển

- `https://DIA_CHI_MOI/healthz` ra `"ok":true`.
- Đăng nhập web bằng tài khoản cũ, thấy đủ đơn (so với số đơn script in ra). Mở một đơn có vận đơn Viettel Post xem còn kết nối.
- Thử một live TikTok thật: một số nhà cung cấp máy chủ bị TikTok chặn IP.
- Khởi động lại máy mới, server phải tự chạy lại (Ubuntu: `sudo reboot`; Windows, Mac: khởi động lại bình thường).
- Ngày hôm sau xem sao lưu Google Drive còn chạy: bản mới nhất trong `backup:list` (mục 3B bước 4) phải là của hôm nay.

## 8. Việc còn phải làm khi địa chỉ web đổi (script cũng nhắc)

1. Mỗi shop dùng Viettel Post: dán địa chỉ webhook mới (mở mục Viettel Post trong app để xem) vào partner2.viettelpost.vn.
2. Build lại app với địa chỉ mới rồi cài lại: IPA bằng `gh workflow run build-native-ipa.yml --ref <nhánh> -f server_url=https://DIA_CHI_MOI`;
   APK bằng `gradlew.bat assembleRelease -PchotliveServerUrl=https://DIA_CHI_MOI` (trong thư mục `android`).
3. Tác vụ sao lưu trên laptop:
   - Máy mới là Ubuntu: ghi IP mới vào `data\aws-host.txt`. Khoá SSH hay tên đăng nhập khác thì sửa
     `scripts\tai-sao-luu-aws.ps1` và `scripts\dong-goi-may-chu.ps1` cho đúng.
   - Máy mới là Windows hay Mac: hai tác vụ đó không dùng được nữa, tắt đi bằng lệnh dưới (bản trên Google Drive vẫn chạy).
     Mỗi tháng tự tạo một gói trên máy mới (Mac: mục 6; Windows: chép cả thư mục `C:\ChotLive` khi server tắt) và cất vào hộp cứu hộ.
4. Người dùng tự xoá máy cũ sau vài ngày máy mới chạy ổn (AWS: Terminate máy và Release các Elastic IP).

```powershell
Disable-ScheduledTask -TaskName 'ChotLive AWS Backup'; Disable-ScheduledTask -TaskName 'ChotLive Dong Goi May Chu'
```

## 9. Khi AWS miễn phí sắp hết hạn

Tài khoản AWS gói Free có 100 USD tín dụng từ 10/11/2026, máy hiện tại tốn khoảng 0,8 USD một ngày, nên hết vào khoảng giữa tháng 3/2027.
Tài khoản đóng khi hết tín dụng hoặc sau 6 tháng (khoảng 10/05/2027), cái nào tới trước. Nên chuyển trước khoảng 01/03/2027
theo tình huống A (mục 3A): chọn máy mới, tạo gói bằng `-StopServer`, khôi phục, làm mục 7 và 8.
Xem tín dụng còn lại: đăng nhập AWS, mục Billing and Cost Management > Credits.

## 10. Hộp cứu hộ: người dùng tự giữ, NGOÀI laptop

Laptop hỏng cùng lúc với máy chủ thì chỉ còn những thứ này. Cất ở chỗ an toàn (trình quản lý mật khẩu, giấy cất trong nhà, USB cất riêng):

| Thứ | Để làm gì | Lấy ở đâu |
|---|---|---|
| Mật khẩu sao lưu (`BACKUP_PASSPHRASE`) | Giải mã các bản trên Google Drive. Mất là không ai mở được | Dòng `BACKUP_PASSPHRASE` trong `.env` của laptop |
| Tài khoản Google đang chứa thư mục `ChotLive-VPS` | Tải các bản sao | Tài khoản đã đăng nhập khi cài sao lưu |
| Client ID và Client secret của rclone | Đọc lại các bản sao cũ (mã khác thì không thấy) | Google Cloud Console, project đã tạo cho rclone, mục Credentials |
| Một gói mới nhất trên USB, làm mới mỗi tháng | Dựng lại đủ cả token Viettel Post và cấu hình | `data\goi-chuyen-may\` trên laptop. USB này chứa bí mật: cất kỹ |
| Tài khoản AWS, GitHub | Vào trang quản lý máy chủ, tải code | |
| Token bot Telegram, `SIGN_API_KEY` (nếu có) | Điền lại khi dựng mới không có gói | BotFather trên Telegram; tài khoản eulerstream.com |

## 11. Thử gói khi máy cũ vẫn chạy (chế độ thử nghiệm)

Bản thử không có token Viettel Post, bot Telegram, sao lưu Drive và không nối lại live, nên không đụng tới máy thật.
Đăng nhập xem dữ liệu đủ là được, rồi xoá bản thử.

**Ubuntu** (máy tạm, làm bước 1 đến 3 của mục 4 trước):

```powershell
ssh -i KHOA ubuntu@IP "sudo THU_NGHIEM=1 bash /tmp/khoi-phuc.sh cai /tmp/TEN_GOI tu-dong"
```

**Windows** (mở `http://localhost:3999`; xong tắt bằng lệnh `Stop-Process` mà script in ra, rồi xoá `C:\ChotLive-thu`):

```powershell
powershell -ExecutionPolicy Bypass -File C:\cuu-ho\khoi-phuc-windows.ps1 -Goi C:\cuu-ho\TEN_GOI -DiaChi noi-bo -ThuNghiem -KhongTuChay -GiuCheDoNgu -ThuMuc C:\ChotLive-thu -Port 3999
```

**Mac** (mở `http://localhost:3000`; xong `bash /opt/chotlive/deploy/khoi-phuc-mac.sh dung`):

```bash
THU_NGHIEM=1 bash khoi-phuc-mac.sh cai ~/Downloads/TEN_GOI noi-bo
```

Đã thử thật: Ubuntu 24.04 trên AWS ngày 06/12/2026 (khoảng 5 phút, đủ 18 bảng, chạy lại sau khởi động lại máy);
Windows 11 cùng ngày (bản thử trên laptop, đủ tài khoản và đơn, có `CSDL_MOI`). Script Mac đã kiểm tra tự động, chưa chạy trên máy Mac thật.

## 12. Trong gói có gì

| Trong gói | Trên máy chủ |
|---|---|
| `code/` | Code đúng như đang chạy (không có `node_modules`, máy mới tự cài) |
| `data/susu.db` | CSDL, chụp nguyên vẹn bằng `VACUUM INTO` |
| `data/` còn lại | Kết nối Viettel Post (token đã mã hoá), cấu hình rclone, danh mục phường xã |
| `etc/chotlive.env` | Cấu hình: `VTP_SECRET_KEY`, mật khẩu, Telegram, sao lưu |
| `etc/Caddyfile`, `etc/cron-chotlive-backup` | Để tham khảo; máy mới tự tạo lại theo địa chỉ mới |
| `khoi-phuc.sh`, `khoi-phuc-mac.sh`, `khoi-phuc-windows.ps1` | Script khôi phục cho Ubuntu, Mac, Windows |
| `dong-goi.sh`, `DOC-TOI-TRUOC.md` | Script đóng gói và chính hướng dẫn này |
| `THONG-TIN.txt`, `SHA256SUMS` | Giờ tạo, địa chỉ cũ, số dòng từng bảng; mã kiểm tra từng file |

Không có trong gói: các bản sao lưu cũ trên máy chủ (bản hằng ngày đã ở laptop `data\aws-backups` và trên Google Drive).
