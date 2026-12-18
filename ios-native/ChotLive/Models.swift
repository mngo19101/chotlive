import Foundation

/// Đồng hồ của app. Bản demo chụp màn hình cố định thời gian để so với mẫu thiết kế.
enum Clock {
    static var fixed: Date?
    static var now: Date { fixed ?? Date() }
    static func isToday(_ d: Date) -> Bool { Calendar.current.isDate(d, inSameDayAs: now) }
    static func isYesterday(_ d: Date) -> Bool {
        guard let y = Calendar.current.date(byAdding: .day, value: -1, to: now) else { return false }
        return Calendar.current.isDate(d, inSameDayAs: y)
    }
}

struct LiveComment: Identifiable, Codable, Equatable {
    var id: String
    var uniqueId: String
    var userId: String
    var nickname: String
    var text: String
    var ts: Date
    var price: Int
    var printed: Bool = false
    var sessionId: String? = nil
}

/// Một phiên live đã ghi lại (từ lúc kết nối tới lúc ngắt).
struct LiveSession: Identifiable, Codable, Equatable {
    var id: String
    var tiktok: String
    var start: Date
    var end: Date?
    var commentCount: Int = 0
    var lastActivity: Date?

    var isLive: Bool { end == nil }

    var title: String {
        switch Calendar.current.component(.hour, from: start) {
        case 5..<11: return "Phiên sáng"
        case 11..<14: return "Phiên trưa"
        case 14..<18: return "Phiên chiều"
        default: return "Phiên tối"
        }
    }

    var duration: String {
        let mins = max(Int((end ?? Clock.now).timeIntervalSince(start) / 60), 0)
        return mins >= 60 ? "\(mins / 60)g \(mins % 60)p" : "\(mins)p"
    }
}

struct OrderItem: Identifiable, Codable, Equatable {
    var id: String          // = id bình luận
    var comment: String
    var price: Int
    var ts: Date
    var printed: Bool = false
    var delivered: Bool = false
    var shipping: Bool = false
    var qty: Int = 1
    /// Phiên live mà món này được chốt.
    var sessionId: String? = nil
    /// Các món cùng groupId của 1 khách gộp thành 1 đơn. nil = gộp theo ngày (dữ liệu cũ).
    var groupId: String? = nil
    /// Mã sản phẩm. nil = dữ liệu cũ, lấy từ nội dung bình luận.
    var code: String? = nil
    /// Bình luận sinh ra món này (1 bình luận có thể chốt nhiều mã). nil = dữ liệu cũ: id chính là id bình luận.
    var commentId: String? = nil
    /// Thông tin giao Viettel Post của đơn chứa món này (giống `order.ship` của web); các món cùng đơn giữ cùng giá trị.
    var ship: ShipInfo? = nil
    /// Mã đơn do server cấp ("HD26110901"), ghi vào cột mã đơn của file Viettel Post.
    var orderCode: String? = nil

    var lineTotal: Int { price * max(qty, 1) }

    /// Mã để hiển thị và sửa.
    var codeText: String {
        get { code ?? PriceParser.orderTokens(comment).first?.code ?? comment }
        set { code = newValue }
    }

    /// "Mã 150"; bình luận không có mã thì giữ nguyên nội dung bình luận.
    var productLabel: String {
        let c = codeText
        return c == comment && c.contains(" ") ? c : "Mã \(c)"
    }

    /// Nội dung in trên tem: bình luận chốt nhiều mã thì mỗi tem chỉ ghi mã của tem đó.
    var ticketText: String {
        comment.isEmpty || PriceParser.orderTokens(comment).count > 1 ? productLabel : comment
    }

    init(id: String, comment: String, price: Int, ts: Date, printed: Bool = false, delivered: Bool = false,
         shipping: Bool = false, qty: Int = 1, sessionId: String? = nil, groupId: String? = nil,
         code: String? = nil, commentId: String? = nil) {
        self.id = id; self.comment = comment; self.price = price; self.ts = ts
        self.printed = printed; self.delivered = delivered; self.shipping = shipping
        self.qty = qty; self.sessionId = sessionId; self.groupId = groupId
        self.code = code; self.commentId = commentId
    }

    // Tương thích dữ liệu cũ (chưa có các trường mới)
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        comment = try c.decode(String.self, forKey: .comment)
        price = try c.decode(Int.self, forKey: .price)
        ts = try c.decode(Date.self, forKey: .ts)
        printed = try c.decodeIfPresent(Bool.self, forKey: .printed) ?? false
        delivered = try c.decodeIfPresent(Bool.self, forKey: .delivered) ?? false
        shipping = try c.decodeIfPresent(Bool.self, forKey: .shipping) ?? false
        qty = try c.decodeIfPresent(Int.self, forKey: .qty) ?? 1
        sessionId = try c.decodeIfPresent(String.self, forKey: .sessionId)
        groupId = try c.decodeIfPresent(String.self, forKey: .groupId)
        code = try c.decodeIfPresent(String.self, forKey: .code)
        commentId = try c.decodeIfPresent(String.self, forKey: .commentId)
        ship = try? c.decodeIfPresent(ShipInfo.self, forKey: .ship)
        orderCode = try? c.decodeIfPresent(String.self, forKey: .orderCode)
    }
}

/// Thông tin giao của đơn, cùng JSON với `order.ship` trên web (public/js/vtp-export.js):
/// state ask | hold | ready | exported; pay cod | paid; payer receiver | sender;
/// deposit, shipFee, codOverride, goodsOverride (đồng), weightG (gram), exportedAt (mili giây).
struct ShipInfo: Codable, Equatable {
    var state: String? = nil
    var pay: String? = nil
    var payer: String? = nil
    var deposit: Int? = nil
    var shipFee: Int? = nil
    var codOverride: Int? = nil
    /// Giá trị đơn hàng nhập tay ở bảng Duyệt đơn, thay tổng tiền các đơn (giá trị hàng khai Viettel Post).
    var goodsOverride: Int? = nil
    var weightG: Int? = nil
    var exportedAt: Double? = nil
    var batchId: String? = nil
    /// Lúc đơn vào Chờ gửi (duyệt, hoàn tác xuất, huỷ vận đơn), mili giây: Chờ gửi xếp đơn mới duyệt lên đầu.
    var readyAt: Double? = nil
    /// Kích thước kiện (cm), bắt buộc khi nặng từ 10kg.
    var lengthCm: Int? = nil
    var widthCm: Int? = nil
    var heightCm: Int? = nil
    /// Tên hàng hoá nhập ở bảng Duyệt đơn, chỉ dùng khi tên hàng mặc định trong cài đặt Máy in để trống.
    var goodsName: String? = nil
    /// Dịch vụ cộng thêm chọn ở bảng Duyệt đơn, mã cách nhau dấu phẩy ("GBH,GDK"); nil là không chọn.
    var extras: String? = nil
    /// Tính chất hàng hóa đặc biệt shop tick ở bảng Duyệt đơn ("HGC,PDVCL", VtpSpecial); nil là không tick.
    /// Mã Viettel Post bắt buộc (giá trị cao, quá khổ) không lưu ở đây, Vtp.summarize tự thêm theo đơn.
    var special: String? = nil
    /// Ghi chú vận đơn chọn/gõ ở bảng Duyệt đơn (mẫu + nội dung khác); nil là dùng ghi chú giao hàng của khách.
    var orderNote: String? = nil
    // Vận đơn Viettel Post tạo qua API: máy chủ ghi, app chỉ đọc (gửi lên máy chủ cũng bỏ qua).
    var vtpCode: String? = nil
    /// Mã vận đơn đã huỷ, để tra lại; đơn về Chờ gửi.
    var vtpOldCode: String? = nil
    var vtpFee: Int? = nil
    /// Tiền thu hộ và giá trị hàng máy chủ đã gửi Viettel Post lúc tạo; nil với vận đơn tạo trước khi máy chủ lưu.
    var vtpCod: Int? = nil
    var vtpGoods: Int? = nil
    var vtpService: String? = nil
    var vtpStatus: Int? = nil
    var vtpStatusName: String? = nil
    var vtpStatusAt: Double? = nil
    /// created | moving | delivered | cancelled | returned | attention
    var vtpKind: String? = nil
    var vtpNote: String? = nil
    /// Lý do Viettel Post từ chối lần tạo vận đơn gần nhất.
    var vtpError: String? = nil
    var vtpErrorAt: Double? = nil
    /// Đơn "chưa rõ vận đơn": mã Viettel Post vừa báo qua webhook mà chưa đơn nào nhận (máy chủ gợi ý, shop xác nhận).
    var vtpHint: String? = nil
    var vtpHintCod: Int? = nil
    /// Bưu cục / nơi hàng đang ở theo bản tin gần nhất có ghi nơi.
    var vtpLocation: String? = nil
    /// Bưu tá Viettel Post báo kèm chặng gần nhất (đi lấy hoặc đi giao) và mã chặng đó.
    var vtpCourier: String? = nil
    var vtpCourierPhone: String? = nil
    var vtpCourierStatus: Int? = nil
    // Nháp Viettel Post do app đẩy từ máy (VtpDraftClient). App ghi, máy chủ chỉ lưu và đồng bộ.
    /// Mã nháp Viettel Post cấp (ORDER_NUMBER). Mọi đơn của khách trong cùng nháp mang cùng mã.
    var draftCode: String? = nil
    var draftAt: Double? = nil
    /// Băm nội dung đã đẩy (VtpDraftBody.hash): khác bản hiện tại là nháp trên Viettel Post đã cũ.
    var draftHash: String? = nil
    /// Tài khoản Viettel Post đã đẩy, đã che (0987 *** 321).
    var draftAccount: String? = nil
    var draftError: String? = nil
    var draftErrorAt: Double? = nil
    /// Gói từ máy chủ có mang các trường nháp (kể cả null). Máy chủ bản cũ bỏ hẳn các trường này:
    /// khi đó app giữ nháp đang có trên máy thay vì coi là đã bỏ nhãn. Không ghi ra JSON.
    var draftKnown = false

    init(state: String? = nil, pay: String? = nil, payer: String? = nil, deposit: Int? = nil, shipFee: Int? = nil,
         codOverride: Int? = nil, goodsOverride: Int? = nil, weightG: Int? = nil, exportedAt: Double? = nil,
         batchId: String? = nil, lengthCm: Int? = nil, widthCm: Int? = nil, heightCm: Int? = nil, goodsName: String? = nil,
         extras: String? = nil, special: String? = nil, orderNote: String? = nil) {
        self.state = state; self.pay = pay; self.payer = payer; self.deposit = deposit; self.shipFee = shipFee
        self.codOverride = codOverride; self.goodsOverride = goodsOverride; self.weightG = weightG; self.exportedAt = exportedAt; self.batchId = batchId
        self.lengthCm = lengthCm; self.widthCm = widthCm; self.heightCm = heightCm; self.goodsName = goodsName
        self.extras = extras; self.special = special; self.orderNote = orderNote
    }

    private enum CodingKeys: String, CodingKey {
        case state, pay, payer, deposit, shipFee, codOverride, goodsOverride, weightG, exportedAt, batchId, readyAt, lengthCm, widthCm, heightCm
        case goodsName, extras, special, orderNote
        case vtpCode, vtpOldCode, vtpFee, vtpCod, vtpGoods, vtpService, vtpStatus, vtpStatusName, vtpStatusAt, vtpKind, vtpNote, vtpError, vtpErrorAt
        case vtpHint, vtpHintCod
        case vtpLocation, vtpCourier, vtpCourierPhone, vtpCourierStatus
        case draftCode, draftAt, draftHash, draftAccount, draftError, draftErrorAt
    }

    private static func text(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> String? {
        if let s = try? c.decodeIfPresent(String.self, forKey: key) { return s.isEmpty ? nil : s }
        if let n = try? c.decodeIfPresent(Double.self, forKey: key), n.isFinite, abs(n) < 1e15 { return String(Int64(n)) }
        return nil
    }

    /// Web có thể lưu số dạng chuỗi hoặc số lẻ: đọc được thì lấy, không thì bỏ qua thay vì làm hỏng cả gói.
    private static func number(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Double? {
        if let v = try? c.decodeIfPresent(Double.self, forKey: key) { return v.isFinite ? v : nil }
        if let s = try? c.decodeIfPresent(String.self, forKey: key) { return Double(s.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    private static func money(_ v: Double?) -> Int? { v.map { max(0, Int($0.rounded())) } }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        state = try? c.decodeIfPresent(String.self, forKey: .state)
        pay = try? c.decodeIfPresent(String.self, forKey: .pay)
        payer = try? c.decodeIfPresent(String.self, forKey: .payer)
        deposit = Self.money(Self.number(c, .deposit))
        shipFee = Self.money(Self.number(c, .shipFee))
        codOverride = Self.money(Self.number(c, .codOverride))
        goodsOverride = Self.money(Self.number(c, .goodsOverride))
        weightG = Self.money(Self.number(c, .weightG))
        exportedAt = Self.number(c, .exportedAt)
        batchId = try? c.decodeIfPresent(String.self, forKey: .batchId)
        readyAt = Self.number(c, .readyAt)
        lengthCm = Self.money(Self.number(c, .lengthCm))
        widthCm = Self.money(Self.number(c, .widthCm))
        heightCm = Self.money(Self.number(c, .heightCm))
        goodsName = Self.text(c, .goodsName)
        extras = Self.text(c, .extras)
        special = Self.text(c, .special)
        orderNote = Self.text(c, .orderNote)
        vtpCode = Self.text(c, .vtpCode)
        vtpOldCode = Self.text(c, .vtpOldCode)
        vtpFee = Self.money(Self.number(c, .vtpFee))
        vtpCod = Self.money(Self.number(c, .vtpCod))
        vtpGoods = Self.money(Self.number(c, .vtpGoods))
        vtpService = Self.text(c, .vtpService)
        vtpStatus = Self.number(c, .vtpStatus).flatMap { $0.isFinite && abs($0) < 1e9 ? Int($0) : nil }
        vtpStatusName = Self.text(c, .vtpStatusName)
        vtpStatusAt = Self.number(c, .vtpStatusAt)
        vtpKind = Self.text(c, .vtpKind)
        vtpNote = Self.text(c, .vtpNote)
        vtpError = Self.text(c, .vtpError)
        vtpErrorAt = Self.number(c, .vtpErrorAt)
        vtpHint = Self.text(c, .vtpHint)
        vtpHintCod = Self.money(Self.number(c, .vtpHintCod))
        vtpLocation = Self.text(c, .vtpLocation)
        vtpCourier = Self.text(c, .vtpCourier)
        vtpCourierPhone = Self.text(c, .vtpCourierPhone)
        vtpCourierStatus = Self.number(c, .vtpCourierStatus).flatMap { $0.isFinite && abs($0) < 1e9 ? Int($0) : nil }
        draftCode = Self.text(c, .draftCode)
        draftAt = Self.number(c, .draftAt)
        draftHash = Self.text(c, .draftHash)
        draftAccount = Self.text(c, .draftAccount)
        draftError = Self.text(c, .draftError)
        draftErrorAt = Self.number(c, .draftErrorAt)
        draftKnown = c.contains(.draftCode)
    }

    /// Ghi cả giá trị rỗng (null) để server xoá đúng trường đã bỏ, ví dụ COD nhập tay.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(state, forKey: .state)
        try c.encode(pay, forKey: .pay)
        try c.encode(payer, forKey: .payer)
        try c.encode(deposit, forKey: .deposit)
        try c.encode(shipFee, forKey: .shipFee)
        try c.encode(codOverride, forKey: .codOverride)
        try c.encode(goodsOverride, forKey: .goodsOverride)
        try c.encode(weightG, forKey: .weightG)
        try c.encode(exportedAt, forKey: .exportedAt)
        try c.encode(readyAt, forKey: .readyAt)
        try c.encode(batchId, forKey: .batchId)
        try c.encode(lengthCm, forKey: .lengthCm)
        try c.encode(widthCm, forKey: .widthCm)
        try c.encode(heightCm, forKey: .heightCm)
        try c.encode(goodsName, forKey: .goodsName)
        try c.encode(extras, forKey: .extras)
        try c.encode(special, forKey: .special)
        try c.encode(orderNote, forKey: .orderNote)
        // Máy chủ không nhận các trường vận đơn từ app; chỉ lưu trên máy và để máy chủ biết app đang giữ mã nào.
        try c.encodeIfPresent(vtpCode, forKey: .vtpCode)
        try c.encodeIfPresent(vtpOldCode, forKey: .vtpOldCode)
        try c.encodeIfPresent(vtpFee, forKey: .vtpFee)
        try c.encodeIfPresent(vtpCod, forKey: .vtpCod)
        try c.encodeIfPresent(vtpGoods, forKey: .vtpGoods)
        try c.encodeIfPresent(vtpService, forKey: .vtpService)
        try c.encodeIfPresent(vtpStatus, forKey: .vtpStatus)
        try c.encodeIfPresent(vtpStatusName, forKey: .vtpStatusName)
        try c.encodeIfPresent(vtpStatusAt, forKey: .vtpStatusAt)
        try c.encodeIfPresent(vtpKind, forKey: .vtpKind)
        try c.encodeIfPresent(vtpNote, forKey: .vtpNote)
        try c.encodeIfPresent(vtpError, forKey: .vtpError)
        try c.encodeIfPresent(vtpErrorAt, forKey: .vtpErrorAt)
        try c.encodeIfPresent(vtpLocation, forKey: .vtpLocation)
        try c.encodeIfPresent(vtpCourier, forKey: .vtpCourier)
        try c.encodeIfPresent(vtpCourierPhone, forKey: .vtpCourierPhone)
        try c.encodeIfPresent(vtpCourierStatus, forKey: .vtpCourierStatus)
        // Nháp do app ghi: gửi cả null để "bỏ nhãn nháp" trên máy này cũng xoá trên máy chủ. Chỉ gửi khi đơn
        // từng có nháp, để đơn thường không mang thêm 6 trường rỗng.
        if draftCode != nil || draftAt != nil || draftHash != nil || draftError != nil {
            try c.encode(draftCode, forKey: .draftCode)
            try c.encode(draftAt, forKey: .draftAt)
            try c.encode(draftHash, forKey: .draftHash)
            try c.encode(draftAccount, forKey: .draftAccount)
            try c.encode(draftError, forKey: .draftError)
            try c.encode(draftErrorAt, forKey: .draftErrorAt)
        }
    }
}

enum OrderStatus: Equatable {
    case new, printed, shipping, delivered

    var label: String {
        switch self {
        case .new: return "Đơn mới"
        case .printed: return "Đã in"
        case .shipping: return "Đang giao"
        case .delivered: return "Đã giao"
        }
    }
}

/// Đơn hàng = các món của 1 khách trong 1 phiên live (hoặc 1 đơn tạo tay).
struct Order: Identifiable {
    var key: String
    var customer: Customer
    var items: [OrderItem]

    var id: String { customer.id + "|" + key }
    var total: Int { items.reduce(0) { $0 + $1.lineTotal } }
    var productCount: Int { items.reduce(0) { $0 + max($1.qty, 1) } }
    /// Số món chưa có giá (0 ₫): đơn báo đỏ, tổng tiền chưa đủ.
    var unpricedCount: Int { items.filter { $0.price <= 0 }.count }
    var lastTs: Date { items.map(\.ts).max() ?? .distantPast }
    var firstTs: Date { items.map(\.ts).min() ?? .distantPast }
    var isPrinted: Bool { !items.isEmpty && items.allSatisfy(\.printed) }
    /// Món thêm sau khi duyệt chưa có `ship`: lấy theo món đã có.
    var ship: ShipInfo? { items.first { $0.ship != nil }?.ship }
    var code: String? { items.compactMap(\.orderCode).first }

    var status: OrderStatus {
        guard !items.isEmpty else { return .new }
        if items.allSatisfy(\.delivered) { return .delivered }
        if items.allSatisfy({ $0.shipping || $0.delivered }) { return .shipping }
        if items.allSatisfy(\.printed) { return .printed }
        return .new
    }
}

/// Ngày đầu tháng của `d` (0 giờ).
func monthStart(_ d: Date) -> Date {
    Calendar.current.dateInterval(of: .month, for: d)?.start ?? Calendar.current.startOfDay(for: d)
}

/// Một lượt chốt của khách trong một phiên. Gộp đơn để gửi vẫn giữ phiên gốc trên từng món.
struct SalesOrderKey: Hashable {
    let customerId: String
    let groupId: String
    let sessionId: String?

    init(_ customer: Customer, _ item: OrderItem) {
        customerId = customer.id
        sessionId = item.sessionId
        // Đơn tay dùng nhóm riêng. Dữ liệu cũ thiếu cả nhóm và phiên thì gom theo ngày.
        groupId = item.groupId ?? item.sessionId ?? "day-\(Int(Calendar.current.startOfDay(for: item.ts).timeIntervalSince1970))"
    }
}

/// Số liệu doanh thu của một tháng, một năm hoặc một khoảng ngày (trang Doanh thu theo tháng).
struct SalesSummary {
    struct TopCustomer {
        var customer: Customer
        var total: Int
        var orders: Int
    }

    var revenue = 0
    var orders = 0
    var customers = 0
    var newCustomers = 0
    /// Số ngày có ít nhất một món có giá.
    var daysSold = 0
    /// Khách theo tiền mua giảm dần.
    var top: [TopCustomer] = []
}

/// Dòng doanh thu của một ngày trong bảng "Chi tiết từng ngày".
struct SalesDayRow: Equatable {
    var day: Date
    var revenue: Int
    var orders: Int
    var customers: Int
}

/// Một lượt chốt trong ngày. Chạm vào dòng vẫn mở đúng đơn chứa các món đó.
struct SalesDayOrder: Identifiable {
    var id: SalesOrderKey
    var order: Order
    var dayAmount: Int
    var dayItems: Int
    var latestOnDay: Date
}

struct DeliveryAddress: Codable, Equatable {
    var receiver = ""
    var phone = ""
    var street = ""
    var region = ""
    var note = ""

    /// Các lựa chọn ghi chú giao trên màn Sửa địa chỉ.
    static let noteOptions = ["Giao giờ hành chính", "Gọi trước khi giao", "Cho xem hàng"]

    private static func noteParts(_ note: String) -> [String] {
        note.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    func hasNote(_ option: String) -> Bool {
        Self.noteParts(note).contains { $0.caseInsensitiveCompare(option) == .orderedSame }
    }

    /// Bật / tắt một lựa chọn; ghi chú khác đã có trong dữ liệu vẫn được giữ.
    /// Kết quả dạng "Giao giờ hành chính, gọi trước khi giao".
    mutating func toggleNote(_ option: String) {
        let parts = Self.noteParts(note)
        let isOption: (String) -> Bool = { p in Self.noteOptions.contains { $0.caseInsensitiveCompare(p) == .orderedSame } }
        var chosen = Self.noteOptions.filter { o in parts.contains { $0.caseInsensitiveCompare(o) == .orderedSame } }
        if let i = chosen.firstIndex(of: option) { chosen.remove(at: i) } else { chosen.append(option) }
        let picked = chosen
        let all: [String] = Self.noteOptions.filter { picked.contains($0) } + parts.filter { !isOption($0) }
        var result: [String] = []
        for (i, p) in all.enumerated() {
            if i > 0, isOption(p), let first = p.first {
                result.append(first.lowercased() + String(p.dropFirst()))
            } else {
                result.append(p)
            }
        }
        note = result.joined(separator: ", ")
    }
}

struct Customer: Identifiable, Codable, Equatable {
    var id: String          // uniqueId viết thường (hoặc userId)
    var uniqueId: String
    var userId: String
    var nickname: String
    var items: [OrderItem]
    var address: DeliveryAddress? = nil
    /// Nhãn shop chọn tay trong Hồ sơ khách ("new", "old", "big"). nil hoặc "" là tự tính như cũ.
    /// Gửi "" (không để nil) khi về Tự động để server xoá nhãn cũ.
    var label: String? = nil
    /// Shop đánh dấu khách bom hàng: nhãn "Bom hàng" hiện cạnh tên khi khách bình luận.
    var bom: Bool? = nil
    /// nil khi máy chủ cũ chưa hỗ trợ, false khi shop chủ động gỡ nhãn.
    var chotDao: Bool? = nil

    var total: Int { items.reduce(0) { $0 + $1.lineTotal } }
    var lastTs: Date { items.map(\.ts).max() ?? .distantPast }
    var firstTs: Date { items.map(\.ts).min() ?? .distantPast }
    var itemsToday: [OrderItem] { items.filter { Clock.isToday($0.ts) } }
    var isNewToday: Bool { !items.isEmpty && Clock.isToday(firstTs) }
    var isBigSpender: Bool { total >= Customer.bigSpender }
    var initials: String { initialsOf(displayName) }

    /// Tên hiện trên đơn và hồ sơ khách: họ tên người nhận đã sửa trong "Sửa địa chỉ", chưa có thì lấy tên TikTok.
    /// Cùng một tên với bảng Nháp vận đơn, để đổi tên xong thì mọi ngày, mọi tab đều hiện tên mới.
    var displayName: String {
        let r = (address?.receiver ?? "").trimmingCharacters(in: .whitespaces)
        return r.isEmpty ? nickname : r
    }

    /// Tìm theo cả tên người nhận lẫn tên TikTok cũ.
    func matchesName(_ q: String) -> Bool {
        displayName.lowercased().contains(q) || nickname.lowercased().contains(q) || uniqueId.lowercased().contains(q)
    }

    /// Mức chi tiêu được gắn nhãn "Mua nhiều".
    static let bigSpender = 3_000_000

    /// Nhãn chọn tay; nil là đang để Tự động.
    var manualLabel: CustomerLabel? { CustomerLabel(rawValue: label ?? "") }
    var isBom: Bool { bom == true }
    var isChotDao: Bool { chotDao == true }
    /// Nhãn tự tính như trước khi có chọn tay (Hồ sơ khách): Mua nhiều, Mới hôm nay, còn lại Khách cũ.
    var autoLabel: CustomerLabel? { isBigSpender ? .big : isNewToday ? .new : items.isEmpty ? nil : .old }
    /// Nhãn hiện ở Hồ sơ khách: chọn tay thắng tự tính.
    var shownLabel: CustomerLabel? { manualLabel ?? autoLabel }
}

/// Nhãn khách shop chọn tay được. Giá trị thô gửi lên server, phải khớp NATIVE_LABELS ở native-sync.js.
enum CustomerLabel: String, CaseIterable, Identifiable {
    case new, old, big
    var id: String { rawValue }
    var text: String {
        switch self {
        case .new: return "Mới"
        case .old: return "Khách cũ"
        case .big: return "Mua nhiều"
        }
    }
}

struct TikTokAccount: Identifiable, Codable, Equatable {
    var id: String          // uniqueId viết thường
    var uniqueId: String
    var displayName: String

    var initials: String { initialsOf(displayName) }
}

func initialsOf(_ name: String) -> String {
    let words = name.split(separator: " ")
    if words.count >= 2, let first = words.first?.first, let last = words.last?.first {
        return String([first, last]).uppercased()
    }
    let s = String(name.prefix(2)).uppercased()
    return s.isEmpty ? "?" : s
}

/// Khoảng thời gian đang xem (dùng chung cho Bình luận và Đơn hàng).
struct DateFilter: Equatable {
    enum Preset: Equatable { case today, yesterday, last7, last30, thisMonth, lastMonth, custom }

    var preset: Preset = .today
    var startDay: Date
    var endDay: Date
    var fromMinute = 0
    var toMinute = 1439

    private static var cal: Calendar { Calendar.current }

    static func make(_ preset: Preset, now: Date = Clock.now) -> DateFilter {
        let cal = Self.cal
        let today = cal.startOfDay(for: now)
        func day(_ off: Int) -> Date { cal.date(byAdding: .day, value: off, to: today) ?? today }
        let month = cal.dateInterval(of: .month, for: today)?.start ?? today
        switch preset {
        case .today, .custom:
            return DateFilter(preset: preset, startDay: today, endDay: today)
        case .yesterday:
            return DateFilter(preset: preset, startDay: day(-1), endDay: day(-1))
        case .last7:
            return DateFilter(preset: preset, startDay: day(-6), endDay: today)
        case .last30:
            return DateFilter(preset: preset, startDay: day(-29), endDay: today)
        case .thisMonth:
            return DateFilter(preset: preset, startDay: month, endDay: today)
        case .lastMonth:
            let prev = cal.date(byAdding: .month, value: -1, to: month) ?? month
            let last = cal.date(byAdding: .day, value: -1, to: month) ?? month
            return DateFilter(preset: preset, startDay: prev, endDay: last)
        }
    }

    static func single(_ d: Date) -> DateFilter {
        let day = cal.startOfDay(for: d)
        if Clock.isToday(day) { return make(.today) }
        if Clock.isYesterday(day) { return make(.yesterday) }
        return DateFilter(preset: .custom, startDay: day, endDay: day)
    }

    var isSingleDay: Bool { Self.cal.isDate(startDay, inSameDayAs: endDay) }
    var spanDays: Int { (Self.cal.dateComponents([.day], from: startDay, to: endDay).day ?? 0) + 1 }
    var canGoNext: Bool { Self.cal.startOfDay(for: endDay) < Self.cal.startOfDay(for: Clock.now) }

    /// Lùi / tiến đúng bằng độ dài khoảng đang xem.
    func shifted(_ direction: Int) -> DateFilter {
        let offset = direction * spanDays
        guard let s = Self.cal.date(byAdding: .day, value: offset, to: startDay),
              let e = Self.cal.date(byAdding: .day, value: offset, to: endDay) else { return self }
        var next = isSingleDay ? DateFilter.single(s) : DateFilter(preset: .custom, startDay: s, endDay: e)
        next.fromMinute = fromMinute
        next.toMinute = toMinute
        return next
    }

    private func minutes(_ d: Date) -> Int {
        let c = Self.cal.dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    private func dayInRange(_ d: Date) -> Bool {
        let day = Self.cal.startOfDay(for: d)
        return day >= Self.cal.startOfDay(for: startDay) && day <= Self.cal.startOfDay(for: endDay)
    }

    func contains(_ d: Date) -> Bool {
        guard dayInRange(d) else { return false }
        let m = minutes(d)
        return m >= fromMinute && m <= toMinute
    }

    func overlaps(_ s: LiveSession) -> Bool {
        guard dayInRange(s.start) else { return false }
        let from = minutes(s.start)
        let to = max(minutes(s.end ?? Clock.now), from)
        return from <= toMinute && to >= fromMinute
    }
}

struct Snapshot: Codable {
    var comments: [LiveComment] = []
    var customers: [Customer] = []
    var sessions: [LiveSession] = []
    var accounts: [TikTokAccount] = []
    var activeAccountId: String?
    var keywords: [String]?
    /// nil: file của bản chưa đồng bộ, toàn bộ dữ liệu trên máy sẽ được gửi lên ở lần nối đầu tiên.
    var sync: SyncState?
    /// Thùng rác của máy này (đơn, món đã xoá). nil ở file của bản cũ.
    var trash: [TrashEntry]?

    init(comments: [LiveComment], customers: [Customer], sessions: [LiveSession], accounts: [TikTokAccount],
         activeAccountId: String?, keywords: [String]?, sync: SyncState? = nil, trash: [TrashEntry]? = nil) {
        self.comments = comments; self.customers = customers; self.sessions = sessions
        self.accounts = accounts; self.activeAccountId = activeAccountId; self.keywords = keywords
        self.sync = sync
        self.trash = trash
    }

    // Tương thích file lưu của phiên bản cũ (chỉ có comments + customers)
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        comments = try c.decodeIfPresent([LiveComment].self, forKey: .comments) ?? []
        customers = try c.decodeIfPresent([Customer].self, forKey: .customers) ?? []
        sessions = try c.decodeIfPresent([LiveSession].self, forKey: .sessions) ?? []
        accounts = try c.decodeIfPresent([TikTokAccount].self, forKey: .accounts) ?? []
        activeAccountId = try c.decodeIfPresent(String.self, forKey: .activeAccountId)
        keywords = try c.decodeIfPresent([String].self, forKey: .keywords)
        sync = try c.decodeIfPresent(SyncState.self, forKey: .sync)
        // Thùng rác đọc lỗi thì bỏ thùng rác, không làm hỏng cả file dữ liệu.
        trash = (try? c.decodeIfPresent([TrashEntry].self, forKey: .trash)) ?? nil
    }
}

/// Một lần xoá trong Thùng rác: khách lúc xoá cùng các món bị xoá (`customer.items` chỉ chứa các món đó).
/// Chỉ lưu trên máy này, giữ `Store.trashDays` ngày.
struct TrashEntry: Identifiable, Codable, Equatable {
    enum Kind: String, Codable {
        /// Xoá cả đơn (một hoặc nhiều đơn của khách).
        case order
        /// Bỏ một món, hoặc bớt món khi sửa đơn.
        case item
    }

    var id: String
    var deletedAt: Date
    var kind: Kind
    var customer: Customer

    var items: [OrderItem] { customer.items }
    var total: Int { customer.total }
    var productCount: Int { items.reduce(0) { $0 + max($1.qty, 1) } }
    /// Số đơn trong lần xoá (các món cùng groupId là một đơn).
    var orderCount: Int { Set(items.map { $0.groupId ?? "" }).count }
}
