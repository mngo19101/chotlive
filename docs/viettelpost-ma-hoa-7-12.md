# SỔ TAY: Viettel Post mã hoá thông tin đơn hàng (từ 7/12/2026)

> **Dành cho người và cho AI.** Làm **đúng thứ tự**, **từng bước một**. Không đoán. Không sửa thêm gì ngoài các bước ghi ở đây.

---

## 0. LUẬT CHO AI (đọc trước khi làm bất cứ gì)

1. **Chỉ sửa đúng file và đúng đoạn** mà bước đó ghi. Không "tiện tay" sửa chỗ khác, không đổi tên, không dọn code.
2. **Tìm code bằng đoạn chữ cho sẵn** (lệnh `grep`), **không** tìm theo số dòng. Số dòng có thể đã lệch.
3. Làm xong mỗi lần sửa thì chạy: `npm run vtp:selftest`. Kết quả phải có dòng **`# fail 0`**. Có `fail` lớn hơn 0 thì **hoàn tác** bằng `git checkout -- <file>` rồi báo lại cho người dùng.
4. **Không bao giờ** in, ghi hay gửi đi token Viettel Post, file `data/vtp-connections.json`, `data/vtp-secret.key` hay `.env`.
5. **Không** sửa app iOS/Android để xử lý gấp. App phải chờ App Store/Google Play duyệt nhiều ngày. Xử lý gấp thì dùng bản web hoặc viettelpost.vn.
6. Không chắc chắn thì **dừng lại và hỏi người dùng**. Đừng tự sáng tạo cách sửa.

---

## 1. Chuyện gì thay đổi

Từ **7/12/2026**, Viettel Post ẩn **số điện thoại, địa chỉ người nhận và tiền thu hộ (COD)** trên app và web viettelpost.vn.
Muốn xem phải nhập **mã PIN 6 số** của tài khoản Viettel Post.

## 2. NHỮNG ĐIỀU KHÔNG PHẢI LỖI (không sửa gì cả)

- Trang Viettel Post **hỏi mã PIN** khi bấm "Theo dõi" → **bình thường**. Nhập PIN của tài khoản Viettel Post.
- Trên trang Viettel Post, SĐT/địa chỉ hiện dạng `09******12` → **bình thường**.
- Trong app ChốtLive, SĐT/địa chỉ khách **vẫn hiện đầy đủ** → **bình thường**. App tự lưu dữ liệu riêng, không lấy từ Viettel Post.
- Số điện thoại **bưu tá** trong trạng thái đơn bị ẩn một phần → **bình thường**. Chỉ là chữ hiển thị.

---

## 3. KIỂM TRA SÁNG 7/12 (người dùng tự làm, khoảng 10 phút)

Tạo **1 đơn thật** trong app, rồi đánh dấu từng ô:

- [ ] **K1.** Bấm tạo vận đơn → app hiện **mã vận đơn**.
- [ ] **K2.** Bấm **In tem** → tem có đủ **tên, SĐT, địa chỉ** người nhận.
- [ ] **K3.** Bấm **Theo dõi** → trang Viettel Post mở ra (hỏi PIN cũng được).
- [ ] **K4.** Khi bưu tá lấy hàng → trạng thái trong app **tự đổi** (ví dụ "Đã lấy hàng").
- [ ] **K5.** Trên điện thoại → **đẩy 1 đơn nháp** thành công.

**Đủ 5 ô → xong, không làm gì thêm.**
Ô nào hỏng → tra **mục 4** theo đúng mã ô đó.

---

## 4. BẢNG TRA LỖI

| Ô hỏng | Triệu chứng | Làm ngay (không cần code) | Sửa code (nếu cần) |
|---|---|---|---|
| K1 | Tạo vận đơn báo lỗi | **Cách tạm T1** | Mục 5.D (không có cách sửa có sẵn) |
| K2 | Tem thiếu SĐT/địa chỉ, hoặc link in tem lỗi | **Cách tạm T2** | Mục 5.B nếu link in tem bị đổi địa chỉ |
| K3 | Trang theo dõi báo "không tìm thấy trang" / 404 | Tra mã vận đơn thẳng trên viettelpost.vn | **Mục 5.A** |
| K4 | Trạng thái không tự đổi | **Cách tạm T3** | Mục 5.C |
| K5 | Đẩy nháp lỗi | **Cách tạm T1** trên bản web | Không sửa gấp được (luật 5) |

### Các cách tạm (không cần sửa code)

**T1. Tạo vận đơn bằng Excel**
1. Trong app (bản web), mở màn **Nháp vận đơn**.
2. Bấm dòng chữ **"Hoặc xuất Excel như cũ"** ở dưới nút tạo vận đơn.
3. Vào viettelpost.vn › **Nhập excel** › chọn file vừa tải về.
4. Nếu không thấy dòng chữ đó: vào phần cài đặt Viettel Post trong app › **Ngắt kết nối**. App quay về xuất Excel. Vận đơn đã tạo vẫn giữ nguyên.

**T2. In tem trên Viettel Post**
viettelpost.vn › **Quản lý đơn hàng** › chọn đơn › **In** (nhập PIN nếu được hỏi).

**T3. Theo dõi trạng thái trên Viettel Post**
viettelpost.vn › **Quản lý đơn hàng**. Trạng thái trong app sẽ không tự cập nhật cho tới khi sửa xong mục 5.C.

---

## 5. SỬA CODE (cho AI hoặc lập trình viên)

Chuẩn bị (chạy một lần):
```bash
npm ci
npm run vtp:selftest      # phải thấy: # fail 0
```

### 5.A. Viettel Post đổi địa chỉ trang theo dõi đơn

Cần biết trước: **địa chỉ trang theo dõi mới** (hỏi người dùng, họ mở viettelpost.vn tra 1 mã rồi chép link trên thanh địa chỉ).
Gọi địa chỉ mới đó là `LINK_MOI`. Phần đuôi chứa mã vận đơn gọi là `MA`.

Có **3 chỗ** chứa link cũ. Tìm bằng lệnh:
```bash
grep -rn "thong-tin-don-hang" public/js ios-native/ChotLive android/app/src/main
```

1. **Bản web** (sửa chỗ này là đủ dùng ngay sau khi deploy): `public/js/app.js`, hàm `vtpTrackUrl`:
   ```js
   function vtpTrackUrl(code) {
     return `https://viettelpost.vn/thong-tin-don-hang?peopleTracking=sender&orderNumber=${encodeURIComponent(code)}`;
   }
   ```
   Chỉ thay phần link trong dấu `` ` ``. Giữ nguyên `${encodeURIComponent(code)}` ở chỗ đặt mã vận đơn.
2. **iOS** (để lần phát hành sau): `ios-native/ChotLive/VtpApi.swift`, hàm `trackURL`.
3. **Android** (để lần phát hành sau): `android/app/src/main/java/com/chotlive/app/model/Vtp.kt`, dòng có `thong-tin-don-hang`.

Kiểm tra: `npm run vtp:selftest` → `# fail 0`.

### 5.B. Viettel Post đổi địa chỉ link in tem

File `vtp.js`. Tìm: `grep -n "DigitalizePrint" vtp.js`. Dòng hiện tại:
```js
const u = (type) => `https://digitalize.viettelpost.vn/DigitalizePrint/report.do?type=${type}&bill=${bill}&showPostage=1`;
```
Chỉ thay phần địa chỉ, giữ nguyên `${type}` và `${bill}`. Cần người dùng cung cấp link in tem mới, lấy từ trang in của viettelpost.vn.
Kiểm tra: `npm run vtp:selftest` → `# fail 0`.

### 5.C. Trạng thái đơn không tự cập nhật (webhook)

**Bước 1: xác định Viettel Post còn gửi webhook không.** Xem log máy chủ, tìm dòng có chữ `[vtp] webhook`:
- Trên VPS: `sudo journalctl -u chotlive --since "2026-12-07" | grep "\[vtp\]"`
- Trên Render: mở dashboard › Logs › tìm `[vtp]`.

**Bước 2: tra kết quả:**
- **Không có dòng nào** → Viettel Post không gửi nữa. **Không sửa code.** Người dùng vào viettelpost.vn › Cấu hình tài khoản › kiểm tra mục webhook còn đúng địa chỉ máy chủ không, hoặc gọi tổng đài Viettel Post.
- **Có dòng nhưng đơn không đổi trạng thái** → tên trường trong bản tin đã đổi. Mở `vtp.js`, tìm `grep -n "export function parseVtpWebhook" vtp.js`. Hàm này đọc các trường:

  | Trường Viettel Post gửi | Ý nghĩa |
  |---|---|
  | `ORDER_NUMBER` | mã vận đơn (**bắt buộc**) |
  | `ORDER_STATUS` | mã trạng thái (số) |
  | `STATUS_NAME` | tên trạng thái |
  | `ORDER_STATUSDATE` | thời gian, dạng `22/01/2026 09:36:53` |
  | `MONEY_COLLECTION` | tiền thu hộ (bị ẩn `***` cũng không sao, đã có test) |
  | `MONEY_TOTAL` | cước |

  Cần người dùng lấy **1 bản tin webhook mẫu** mới của Viettel Post (từ tài liệu API của họ), **xoá SĐT/địa chỉ thật** trước khi gửi cho AI. So tên trường mới với bảng trên. **Chỉ đổi tên trường** trong hàm `parseVtpWebhook`, không đổi gì khác.
  Thêm một ca kiểm tra vào `test/vtp-masked.test.js` theo mẫu ca đầu tiên, dùng bản tin mẫu đó. Rồi chạy `npm run vtp:selftest` → `# fail 0`.

### 5.D. Tạo vận đơn qua API báo lỗi mới

**Không có cách sửa có sẵn.** Lỗi kiểu này thường do Viettel Post đổi API, phải có tài liệu mới của họ.
1. Dùng **cách tạm T1** để shop vẫn gửi hàng được.
2. Chạy công cụ kiểm tra (cần token Viettel Post, người dùng tự nhập, phần A chỉ đọc nên an toàn):
   ```bash
   node scripts/vtp-api-test.mjs
   ```
   Chép **nguyên văn** thông báo lỗi (không chép token).
3. Đưa thông báo lỗi đó + tài liệu API mới của Viettel Post cho lập trình viên hoặc AI mạnh hơn. Code tạo vận đơn ở `vtp.js`, tìm `grep -n "createOrderNlp" vtp.js`.

---

## 6. MẪU CÂU HỎI ĐỂ DÁN CHO AI

Chép nguyên khối dưới đây, điền chỗ `[...]`, rồi dán cho AI (Claude, ChatGPT…), kèm **toàn bộ file này**:

```
Tôi có app bán hàng ChốtLive nối với Viettel Post. Đính kèm là sổ tay xử lý sự cố.
Hãy làm ĐÚNG theo sổ tay, tuân thủ mục 0 "LUẬT CHO AI".

Ô kiểm tra bị hỏng (mục 3): [K1/K2/K3/K4/K5]
Thông báo lỗi nguyên văn: [dán vào đây, ĐÃ XOÁ token, SĐT, địa chỉ khách]
Tôi đang dùng: [bản web / iPhone / Android]
AI có mở được mã nguồn không: [có / không]

Nếu mã nguồn không mở được: chỉ hướng dẫn tôi cách tạm ở mục 4, hoặc chỉ rõ
tôi cần sửa đúng dòng nào, thay bằng gì, theo mục 5.
Nếu sổ tay không có cách cho lỗi này: nói rõ là KHÔNG CÓ, đừng đoán.
```
