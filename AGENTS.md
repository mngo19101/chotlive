# Hướng dẫn cho AI làm việc trên repo này

- Mọi việc liên quan **Viettel Post** (tạo vận đơn, in tem, theo dõi, webhook, mã PIN, mã hoá thông tin đơn hàng):
  **đọc và làm đúng theo `docs/viettelpost-ma-hoa-7-12.md`** trước khi sửa bất cứ gì. Tuân thủ mục 0 "LUẬT CHO AI" trong đó.
- Kiểm tra nhanh phần Viettel Post: `npm run vtp:selftest` (phải ra `# fail 0`). Kiểm tra toàn bộ: `npm ci && npm test`.
- Chuyển máy chủ / dựng lại server từ gói `chotlive-goi-*.tar.gz` (trong `data/goi-chuyen-may/`): **làm đúng theo `docs/chuyen-may-chu.md`**, tuân thủ mục 0 "LUẬT CHO AI" trong đó.
- Không in, ghi hay gửi đi token Viettel Post, `data/`, `.env`.
- Không chắc thì hỏi người dùng, không đoán.
