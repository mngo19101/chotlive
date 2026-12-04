import CryptoKit
import Foundation

/// Dựng nội dung nháp Viettel Post (InsertOrderDraftForWeb) từ một khách đã gom (Vtp.Group) và biết nháp
/// trên Viettel Post còn khớp đơn hiện tại không.
///
/// Tiền thu hộ, ai trả cước, cân nặng, người nhận lấy NGUYÊN từ `Vtp.summarize` (cùng cách tính với file Excel
/// và vận đơn API đối tác), không tính lại ở đây.
enum VtpDraftBody {
    /// 1: không thu hộ; 2: thu hộ tiền hàng + cước (người nhận trả); 3: thu hộ tiền hàng; 4: chỉ thu hộ cước.
    /// Giống vtpCreateOrder trên máy chủ (vtp.js).
    static func payment(cod: Int, senderPays: Bool) -> Int {
        cod > 0 ? (senderPays ? 3 : 2) : (senderPays ? 1 : 4)
    }

    /// Lý do không đẩy nháp được (trống = đẩy được). Thêm vào các lỗi sẵn có của bản tóm tắt.
    static func problems(_ g: Vtp.Group) -> [String] {
        var p = g.summary.problems
        if g.orders.contains(where: { !($0.ship?.vtpCode ?? "").isEmpty }) { p.append("Khách đã có vận đơn") }
        return p
    }

    /// Địa chỉ đưa cho dịch vụ tra mã của Viettel Post (`VtpDraftClient.locate`).
    static func addressLine(_ g: Vtp.Group) -> String { g.summary.address.line }

    static func make(_ g: Vtp.Group, kho: VtpDraftKho, place: VtpDraftPlace, service: String,
                     now: Date = Clock.now) -> [String: Any] {
        let s = g.summary
        let quantity = max(1, s.qty)
        let (len, wid, hei) = s.size ?? (0, 0, 0)
        let svc = service.isEmpty ? Vtp.defaultService : service
        // Ghép từng phần cho trình biên dịch Swift khỏi chậm với một từ điển quá lớn.
        var b: [String: Any] = [:]
        b["ORDER_NUMBER"] = ""
        b["ORDER_REFERENCE"] = ""
        b["ORDER_TYPE"] = 1
        b["TYPE"] = 12
        b["DELIVERY_DATE"] = VtpDraftClient.dateText(now)
        b["GROUPADDRESS_ID"] = kho.id
        b["CUS_ID"] = kho.cusId
        b["SENDER_FULLNAME"] = clip(kho.name)
        b["SENDER_ADDRESS"] = clip(kho.address)
        b["SENDER_PHONE"] = kho.phone
        b["SENDER_EMAIL"] = ""
        b["SENDER_PROVINCE"] = String(kho.province)
        b["SENDER_DISTRICT"] = String(kho.district)
        b["SENDER_WARD"] = String(kho.ward)
        b["SENDER_LATITUDE"] = 0
        b["SENDER_LONGITUDE"] = 0
        b["RECEIVER_FULLNAME"] = clip(s.receiver)
        b["RECEIVER_ADDRESS"] = clip(s.address.line)
        b["RECEIVER_PHONE"] = s.phone
        b["RECEIVER_EMAIL"] = ""
        b["RECEIVER_PROVINCE"] = place.province
        b["RECEIVER_DISTRICT"] = place.district
        b["RECEIVER_WARD"] = place.ward
        b["RECEIVER_LATITUDE"] = 0
        b["RECEIVER_LONGITUDE"] = 0
        b["PRODUCT_NAME"] = clip(s.goodsName)
        b["PRODUCT_DESCRIPTION"] = ""
        b["PRODUCT_QUANTITY"] = quantity
        b["PRODUCT_PRICE"] = s.goods
        b["PRODUCT_WEIGHT"] = max(1, s.weightG)
        b["PRODUCT_LENGTH"] = len
        b["PRODUCT_WIDTH"] = wid
        b["PRODUCT_HEIGHT"] = hei
        b["PRODUCT_TYPE"] = "HH"
        b["ORDER_PAYMENT"] = payment(cod: s.cod, senderPays: s.senderPays)
        b["ORDER_SERVICE"] = svc
        // Dịch vụ cộng thêm chọn ở bảng Duyệt đơn (Khai giá, Đồng kiểm…), mã cách nhau dấu phẩy như web.
        b["ORDER_SERVICE_ADD"] = s.extras.joined(separator: ",")
        // Tính chất hàng hóa đặc biệt (Giá trị cao, Dễ vỡ…): trang web gửi trong trường riêng này, không lẫn vào
        // dịch vụ cộng thêm. Thiếu HGC khi giá trị từ 3 triệu là Viettel Post từ chối.
        b["ORDER_TYPE_ADD"] = s.special.joined(separator: ",")
        b["ORDER_VOUCHER"] = ""
        b["ORDER_NOTE"] = clip(s.note)
        b["DELIVERY_CODE"] = -1
        b["MONEY_COLLECTION"] = s.cod
        for k in ["MONEY_TOTALFEE", "MONEY_FEECOD", "MONEY_FEEVAS", "MONEY_FEEINSURRANCE", "MONEY_FEE",
                  "MONEY_FEEOTHER", "MONEY_TOTALVAT", "MONEY_TOTAL"] {
            b[k] = 0
        }
        var item: [String: Any] = [:]
        item["ORDER_NUMBER_ITEM"] = 1
        item["PRODUCT_NAME"] = clip(s.goodsName)
        item["PRODUCT_QUANTITY"] = quantity
        item["PRODUCT_WEIGHT"] = max(1, s.weightG)
        item["PRODUCT_PRICE"] = s.goods
        b["LIST_ITEM"] = [item]
        b["OPTION_LOCATION"] = 0
        b["REMOVE_PICKUP_DATE"] = true
        b["XMG_EXTRA_MONEY"] = 0
        return b
    }

    // MARK: - Cước theo giá của tài khoản (trang web Viettel Post)

    /// Hỏi cước như ô "Tổng cước" trên trang tạo đơn viettelpost.vn (getPriceWithExchangeWeightForWeb): đúng kho,
    /// đúng mã tỉnh/quận/phường người nhận, nên ra giá ưu đãi riêng của tài khoản. API đối tác (máy chủ) chỉ báo
    /// giá thường, cao hơn với tài khoản đã đăng ký ưu đãi.
    /// `type`: 12 (giao hàng trong nước, như nháp) hoặc 1 (kiểu cũ của trang web).
    static func priceBody(_ g: Vtp.Group, kho: VtpDraftKho, place: VtpDraftPlace, service: String,
                          type: Int = 12) -> [String: Any] {
        // Bản tạm tính: cùng số thu hộ đã dùng để hỏi cước, không đổi khi cước thật được áp vào.
        let s = g.baseSummary ?? g.summary
        let (len, wid, hei) = s.size ?? (0, 0, 0)
        var b: [String: Any] = [:]
        b["SENDER_PROVINCE"] = kho.province
        b["SENDER_DISTRICT"] = kho.district
        b["SENDER_WARD"] = kho.ward
        b["SENDER_PHONE"] = kho.phone
        b["RECEIVER_PROVINCE"] = place.province
        b["RECEIVER_DISTRICT"] = place.district
        b["RECEIVER_WARD"] = place.ward
        b["RECEIVER_PHONE"] = s.phone
        b["PRODUCT_TYPE"] = "HH"
        b["PRODUCT_WEIGHT"] = max(1, s.weightG)
        b["PRODUCT_PRICE"] = s.goods
        b["MONEY_COLLECTION"] = s.cod
        b["TYPE"] = type
        b["IS_BUUCUC"] = false
        b["CUSTOMER_CODE"] = NSNull()
        b["ORDER_SERVICE"] = service.isEmpty ? Vtp.defaultService : service
        b["ORDER_SERVICE_ADD"] = s.extras.joined(separator: ",")
        if !s.special.isEmpty { b["ORDER_TYPE_ADD"] = s.special.joined(separator: ",") }
        b["PRODUCT_LENGTH"] = len
        b["PRODUCT_WIDTH"] = wid
        b["PRODUCT_HEIGHT"] = hei
        return b
    }

    /// Đọc câu trả lời giá: danh sách { SERVICE_CODE, PRICE }, dòng "ALL" là tổng cước (đã gồm VAT, phụ phí).
    /// Trả .success(tổng cước) hoặc .failure(lời Viettel Post báo).
    static func parsePrice(_ json: Any?) -> Result<Int, VtpDraftError> {
        let d = VtpJ.dict(json)
        let list = (json as? [[String: Any]]) ?? (d?["data"] as? [[String: Any]])
        if let list, let all = list.first(where: { VtpJ.str($0["SERVICE_CODE"]) == "ALL" }),
           let fee = moneyValue(all["PRICE"]), fee > 0 {
            return .success(fee)
        }
        return .failure(.server(VtpJ.str(d?["message"]) ?? "Viettel Post không báo cước"))
    }

    /// Tiền Viettel Post trả về: số, hoặc chuỗi đã định dạng ("36.301", "36,301 đ").
    static func moneyValue(_ v: Any?) -> Int? {
        if let n = v as? NSNumber { return VtpJ.int(n) }
        guard let s = v as? String else { return nil }
        let digits = s.filter(\.isNumber)
        return digits.isEmpty ? nil : Int(digits)
    }

    /// Viettel Post giới hạn 150 BYTE: cắt theo byte, không cắt giữa ký tự.
    static func clip(_ s: String, _ max: Int = 150) -> String {
        var out = ""
        var bytes = 0
        for ch in s {
            let n = String(ch).utf8.count
            if bytes + n > max { break }
            out.append(ch)
            bytes += n
        }
        return out
    }

    // MARK: - Nháp còn khớp đơn không

    /// Băm những gì quyết định nội dung nháp: người nhận, địa chỉ, tiền, ai trả cước, cân nặng, kích thước,
    /// dịch vụ, dịch vụ cộng thêm, tính chất hàng, ghi chú, tên hàng và danh sách đơn. Đổi một trong số đó là nháp trên Viettel Post đã cũ.
    static func hash(_ g: Vtp.Group, service: String) -> String {
        // Bản tạm tính (chưa áp cước thật) cho các phần chung; thu hộ thật thêm riêng ở dưới khi có cộng cước.
        let s = g.baseSummary ?? g.summary
        let size = s.size.map { "\($0.0)x\($0.1)x\($0.2)" } ?? ""
        var parts: [String] = [
            s.receiver, s.phone, s.address.line, String(s.goods), String(s.cod), s.senderPays ? "S" : "R",
            String(s.weightG), size, String(max(1, s.qty)), service.isEmpty ? Vtp.defaultService : service, s.note,
            g.orders.map(\.id).sorted().joined(separator: ",")
        ]
        // Tên hàng mặc định không đưa vào băm: nháp đẩy trước khi có cài đặt tên hàng vẫn còn khớp.
        if s.goodsName != Vtp.defaultGoodsName { parts.append(s.goodsName) }
        // Dịch vụ cộng thêm cũng vậy: chỉ đưa vào băm khi có chọn, nháp đẩy trước khi có tính năng này vẫn khớp.
        if !s.extras.isEmpty { parts.append("+" + s.extras.joined(separator: ",")) }
        // Tính chất hàng hóa đặc biệt: tương tự, chỉ khi có mã.
        if !s.special.isEmpty { parts.append("#" + s.special.joined(separator: ",")) }
        // Thu hộ đã cộng cước thật (giá theo tài khoản, hoặc giá máy chủ khi chưa có): nháp phải mang đúng số này.
        // Cước đổi (vd. từ giá thường sang giá ưu đãi) thì nháp cũ thành cũ, cần đẩy lại. Chỉ đưa vào khi khác
        // bản tạm tính, nên nháp không cộng cước vẫn khớp như trước.
        if g.summary.cod != s.cod { parts.append("=" + String(g.summary.cod)) }
        let digest = SHA256.hash(data: Data(parts.joined(separator: "|").utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// Đầu lời báo trong draftError khi nháp bị xoá trên Viettel Post (để tách khỏi lỗi đẩy nháp).
    static let goneMark = "[gone] "

    enum Status: Equatable {
        /// Chưa đẩy lần nào (hoặc đã bỏ nhãn).
        case notPushed
        /// Đã có nháp trên Viettel Post, khớp đơn hiện tại.
        case pushed(code: String, at: Double?)
        /// Có nháp nhưng đơn đã sửa / thêm đơn sau khi đẩy: cần đẩy lại.
        case stale(code: String)
        /// Lần đẩy gần nhất lỗi và chưa có nháp nào.
        case failed(String)
        /// Nháp đã đẩy bị xoá / huỷ trên Viettel Post (app tự tra ra): đơn coi như chưa đẩy.
        case gone(String)
    }

    static func status(_ g: Vtp.Group, service: String) -> Status {
        let ships = g.orders.map { $0.ship }
        let codes = Set(ships.compactMap { $0?.draftCode }.filter { !$0.isEmpty })
        if let code = codes.sorted().last {
            let current = hash(g, service: service)
            let allSame = codes.count == 1 && ships.allSatisfy { $0?.draftCode == code && $0?.draftHash == current }
            if allSame { return .pushed(code: code, at: ships.compactMap { $0?.draftAt }.max()) }
            return .stale(code: code)
        }
        if let e = ships.compactMap({ $0?.draftError }).last, !e.isEmpty {
            if e.hasPrefix(goneMark) { return .gone(String(e.dropFirst(goneMark.count))) }
            return .failed(e)
        }
        return .notPushed
    }

    /// Mọi mã nháp đang gắn với khách (thường 1; nhiều hơn khi có đơn đẩy riêng trước đó): để xoá hết khi đẩy lại.
    static func codes(_ g: Vtp.Group) -> [String] {
        Array(Set(g.orders.compactMap { $0.ship?.draftCode }.filter { !$0.isEmpty })).sorted()
    }
}
