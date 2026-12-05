# Viettel Post mã hoá thông tin đơn hàng (từ 7/12/2026): xử lý thế nào

Viettel Post ẩn **số điện thoại, địa chỉ người nhận và tiền thu hộ (COD)** trên app và web viettelpost.vn.
Muốn xem phải nhập **mã PIN 6 số** của tài khoản Viettel Post.

## App ChốtLive đã sẵn sàng

| Phần | Có bị ảnh hưởng không | Ghi chú |
|---|---|---|
| Tạo / huỷ / duyệt vận đơn | Không | App chỉ **gửi** SĐT, địa chỉ, COD đi, không đọc lại |
| Đẩy đơn nháp từ điện thoại | Không (theo những gì đọc được trong code) | Chỉ gửi đi. Đây là API nội bộ của web Viettel Post nên dễ đổi hơn, xem mục C bên dưới |
| Webhook cập nhật trạng thái | Không | Đã có test `test/vtp-masked.test.js`: COD bị ẩn (`***`) thì app vẫn cập nhật trạng thái bình thường |
| Nút "Theo dõi" (mở viettelpost.vn) | **Có, chỉ phần hiển thị** | Trang có thể hỏi mã PIN. Bản web của app đã có thông báo nhắc |
| Tem in | Gần như không | Tem do Viettel Post tạo. App chỉ mở link |

## Việc cần làm sáng 7/12 (khoảng 10 phút)

Tạo **1 đơn thật** (hoặc đơn thử rồi huỷ), rồi kiểm tra:

1. Tạo vận đơn trong app **thành công**, có mã vận đơn.
2. Bấm **In tem**: tem có đủ tên, SĐT, địa chỉ người nhận.
3. Bấm **Theo dõi**: trang Viettel Post mở ra (hỏi PIN là bình thường).
4. Khi bưu tá lấy hàng, trạng thái trong app **tự đổi** (webhook vẫn chạy).
5. Trên điện thoại: thử **đẩy 1 đơn nháp**.

Cả 5 bước đều ổn thì không cần làm gì thêm.

## Nếu có lỗi: cách xử lý tạm, không cần sửa code

**A. Tạo vận đơn trong app báo lỗi mới** (ví dụ nhắc tới PIN, xác thực, "không có quyền")
→ Ở màn **Nháp vận đơn**, bấm **"Hoặc xuất Excel như cũ"** → vào viettelpost.vn › **Nhập excel** › chọn file.
Hoặc bấm **Ngắt kết nối** Viettel Post trong phần cài đặt: app quay về xuất Excel. Vận đơn đã tạo vẫn giữ nguyên.

**B. Trạng thái đơn trong app không tự cập nhật nữa**
→ Theo dõi tạm trên viettelpost.vn › Quản lý đơn hàng.
Xem log máy chủ, tìm các dòng bắt đầu bằng `[vtp] webhook`. Không có dòng nào thì Viettel Post đã ngừng gửi webhook.

**C. Đẩy đơn nháp trên điện thoại lỗi**
→ Thẻ đơn sẽ hiện nguyên văn lỗi của Viettel Post. Tạm thời làm cách A trên bản web của app.

**D. Tem in thiếu SĐT / địa chỉ**
→ In tem trên viettelpost.vn › Quản lý đơn hàng (nhập PIN nếu được hỏi).

**E. Trang theo dõi hỏi PIN**
→ Bình thường. Nhập PIN 6 số đã đặt trong tài khoản Viettel Post. Quên PIN thì lấy lại trong app Viettel Post.

## Khi cần nhờ người sửa code

Đưa người đó file này cùng **nguyên văn thông báo lỗi** (chụp màn hình hoặc dòng log `[vtp] …`). Các chỗ liên quan:

- Máy chủ gọi API đối tác (`partner.viettelpost.vn`): `vtp.js` (tạo đơn ~dòng 374, in tem ~624, huỷ/duyệt ~642, webhook ~692)
- Route máy chủ: `server/routes/vtp.js` (webhook ~dòng 602)
- Đơn nháp trên điện thoại: `ios-native/ChotLive/VtpDraftPush.swift`, `android/app/src/main/java/com/chotlive/app/net/VtpDraftClient.kt`
- Chạy test: `npm ci && npm test`

Sửa trên máy chủ / bản web thì có hiệu lực ngay sau khi deploy.
Sửa app iOS/Android thì phải chờ App Store / Google Play duyệt (thường vài ngày). Vì vậy mọi cách xử lý tạm ở trên đều dùng bản web hoặc viettelpost.vn.
