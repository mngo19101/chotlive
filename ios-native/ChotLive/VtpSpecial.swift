import Foundation

/// "Tính chất hàng hóa đặc biệt" ở bảng Duyệt đơn, đúng 4 ô trên trang tạo đơn viettelpost.vn (kiểm 29/11/2026).
///
/// Trang web gửi các mã này trong trường riêng ORDER_TYPE_ADD (nháp đẩy từ máy, VtpDraftBody); API đối tác
/// (phần 1, máy chủ) nhận chúng trong ORDER_SERVICE_ADD cùng dịch vụ cộng thêm, cước khớp web từng đồng.
/// Phụ phí tính theo cước/giá trị từng đơn, nên giá luôn lấy từ Viettel Post, không ghi cứng ở đây.
enum VtpSpecial {
    struct Item: Identifiable, Equatable {
        let code: String
        let name: String
        /// Lời giải thích dưới tên (giống chú thích trên web), rỗng khi không có.
        let hint: String
        var id: String { code }
    }

    /// Cùng thứ tự với trang web. Cùng danh sách với máy chủ (VTP_SPECIAL trong public/js/vtp-export.js).
    static let all: [Item] = [
        Item(code: "HGC", name: "Giá trị cao", hint: "Bắt buộc khi giá trị hàng hoặc thu hộ từ 3.000.000đ"),
        Item(code: "PQKQT", name: "Hàng quá khổ, quá tải", hint: "Từ 100kg hoặc một cạnh từ 1,5m"),
        Item(code: "PDVCL", name: "Hàng dễ vỡ, chất lỏng", hint: ""),
        Item(code: "PDK", name: "Hàng gửi có điều kiện", hint: "Pin, hoá chất, động vật sống…")
    ]

    /// Ngưỡng Viettel Post tự tick và khoá ô (trả lỗi tính cước nếu thiếu): kiểm trực tiếp trên viettelpost.vn.
    static let highValue = 3_000_000
    static let heavyG = 100_000
    static let longSideCm = 150

    static func name(_ code: String) -> String { all.first { $0.code == code }?.name ?? code }

    /// "pdvcl, HGC,xyz" → ["HGC", "PDVCL"]: chỉ mã trong danh sách, không trùng, theo thứ tự danh sách.
    static func clean(_ raw: String?) -> [String] {
        let picked = Set((raw ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).uppercased() })
        return all.map(\.code).filter { picked.contains($0) }
    }

    static func clean(_ codes: [String]) -> [String] { clean(codes.joined(separator: ",")) }

    /// Chuỗi lưu vào đơn; nil khi không chọn gì.
    static func joined(_ codes: [String]) -> String? {
        let c = clean(codes)
        return c.isEmpty ? nil : c.joined(separator: ",")
    }

    /// Mã Viettel Post bắt buộc với đơn này (web tick sẵn và không cho bỏ):
    /// giá trị hàng hoặc thu hộ từ 3 triệu → HGC; nặng từ 100kg hoặc một cạnh từ 150cm → PQKQT.
    static func required(goods: Int, cod: Int, weightG: Int, size: (Int, Int, Int)?) -> [String] {
        var out: [String] = []
        if goods >= highValue || cod >= highValue { out.append("HGC") }
        let long = size.map { max($0.0, $0.1, $0.2) >= longSideCm } ?? false
        if weightG >= heavyG || long { out.append("PQKQT") }
        return out
    }

    /// "Giá trị cao · Hàng dễ vỡ, chất lỏng"
    static func names(_ codes: [String]) -> String {
        clean(codes).map(name).joined(separator: " · ")
    }
}
