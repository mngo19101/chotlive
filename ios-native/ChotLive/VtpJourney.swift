import SwiftUI
import UIKit

// MARK: - Trạng thái Viettel Post viết lại cho dễ hiểu

/// Trạng thái vận đơn theo lời thường: chữ ngắn cho nhãn, một câu giải thích, đang ở chặng nào trong 4 chặng.
struct VtpPlain: Equatable {
    enum Tone { case waiting, moving, good, bad }
    /// "Rời bưu cục, đang trung chuyển"
    let title: String
    /// "Hàng đã đóng bao và lên xe đi bưu cục tiếp theo."
    let detail: String
    /// 1 Lấy hàng · 2 Trung chuyển · 3 Đang phát · 4 Đã giao. 0: không đi theo 4 chặng (huỷ, hoàn về).
    let step: Int
    let tone: Tone
}

/// Một chặng hành trình máy chủ đã lưu từ bản tin Viettel Post.
struct VtpEvent: Identifiable, Equatable {
    let at: Double
    let status: Int
    let statusName: String
    let location: String
    let note: String
    let employee: String
    let phone: String
    var id: String { "\(status)-\(Int64(at))" }

    init(at: Double, status: Int, statusName: String, location: String = "", note: String = "", employee: String = "", phone: String = "") {
        self.at = at; self.status = status; self.statusName = statusName
        self.location = location; self.note = note; self.employee = employee; self.phone = phone
    }

    init?(_ d: [String: Any]) {
        guard let at = (d["at"] as? NSNumber)?.doubleValue, let status = (d["status"] as? NSNumber)?.intValue else { return nil }
        self.init(at: at, status: status, statusName: d["statusName"] as? String ?? "",
                  location: d["location"] as? String ?? "", note: d["note"] as? String ?? "",
                  employee: d["employee"] as? String ?? "", phone: d["phone"] as? String ?? "")
    }
}

extension VtpTrack {
    static let stepNames = ["Lấy hàng", "Trung chuyển", "Đang phát", "Đã giao"]

    /// Mã trạng thái Viettel Post → lời thường. Mã lạ: giữ chữ của Viettel Post, đoán chặng theo khoảng mã.
    static func plain(status: Int, name: String) -> VtpPlain {
        switch status {
        case ..<100:
            return VtpPlain(title: "Chờ lấy hàng", detail: "Vận đơn đã tạo, chờ Viettel Post cử bưu tá đến lấy.", step: 1, tone: .waiting)
        case 100:
            return VtpPlain(title: "Viettel Post đã nhận đơn", detail: "Đơn đã vào hệ thống Viettel Post, chờ cử bưu tá đến lấy hàng.", step: 1, tone: .waiting)
        case 102:
            return VtpPlain(title: "Đơn chờ xử lý", detail: "Viettel Post đang xử lý đơn trước khi cử bưu tá.", step: 1, tone: .waiting)
        case 103:
            return VtpPlain(title: "Chuyển về bưu cục gần shop", detail: "Đơn được chuyển cho bưu cục gần shop để cử bưu tá đi lấy.", step: 1, tone: .waiting)
        case 104:
            return VtpPlain(title: "Bưu tá đang tới lấy hàng", detail: "Đã có bưu tá nhận việc đến shop lấy hàng.", step: 1, tone: .moving)
        case 101, 107, 201, 503:
            return VtpPlain(title: "Đã huỷ", detail: "Vận đơn đã bị huỷ, hàng không được gửi đi.", step: 0, tone: .bad)
        case 105, 200:
            return VtpPlain(title: "Đã lấy hàng", detail: "Bưu tá đã lấy hàng và mang về bưu cục gốc.", step: 2, tone: .moving)
        case 202:
            return VtpPlain(title: "Viettel Post sửa phiếu gửi", detail: "Viettel Post chỉnh lại thông tin vận đơn (cân lại, sửa cước…).", step: 2, tone: .moving)
        case 300:
            return VtpPlain(title: "Rời bưu cục, đang trung chuyển",
                            detail: "Hàng đã đóng bao (“đóng bảng kê”) và lên xe đi bưu cục tiếp theo.", step: 2, tone: .moving)
        case 400:
            return VtpPlain(title: "Tới bưu cục tiếp theo", detail: "Bao hàng đã tới bưu cục hoặc kho tiếp theo trên đường đi.", step: 2, tone: .moving)
        case 509:
            return VtpPlain(title: "Chuyển sang bưu cục khác giao", detail: "Hàng được chuyển tiếp sang bưu cục khác gần khách hơn.", step: 2, tone: .moving)
        case 500:
            return VtpPlain(title: "Bưu tá đang đi giao", detail: "Hàng đã giao cho bưu tá mang đến khách.", step: 3, tone: .moving)
        case 508:
            return VtpPlain(title: "Đang giao lại", detail: "Bưu tá mang hàng đi giao lại cho khách.", step: 3, tone: .moving)
        case 501:
            return VtpPlain(title: "Khách đã nhận hàng", detail: "Giao thành công, Viettel Post sẽ đối soát tiền thu hộ.", step: 4, tone: .good)
        case 502:
            return VtpPlain(title: "Đang hoàn về shop", detail: "Hàng đang được chuyển ngược về bưu cục gốc để trả shop.", step: 0, tone: .bad)
        case 504:
            return VtpPlain(title: "Đã hoàn về shop", detail: "Hàng đã trả lại cho shop.", step: 0, tone: .bad)
        case 505:
            return VtpPlain(title: "Sắp hoàn về shop", detail: "Viettel Post báo sẽ chuyển hoàn. Khách vẫn nhận thì gọi bưu tá hoặc yêu cầu phát lại.", step: 3, tone: .bad)
        case 506:
            return VtpPlain(title: "Giao chưa được: khách vắng", detail: "Khách nghỉ hoặc không có nhà, bưu tá sẽ hẹn giao lại.", step: 3, tone: .bad)
        case 507:
            return VtpPlain(title: "Khách hẹn ra bưu cục nhận", detail: "Hàng nằm ở bưu cục chờ khách đến lấy.", step: 3, tone: .bad)
        case 515:
            return VtpPlain(title: "Chờ shop duyệt hoàn", detail: "Viettel Post hỏi shop có đồng ý cho hoàn hàng không.", step: 3, tone: .bad)
        default:
            let step = status < 200 ? 1 : status < 500 ? 2 : 3
            let title = name.isEmpty ? "Viettel Post báo mã \(status)" : name
            return VtpPlain(title: title, detail: "Trạng thái Viettel Post ghi: \(name.isEmpty ? String(status) : name).",
                            step: step, tone: .moving)
        }
    }

    /// Trạng thái dễ hiểu của đơn đang có vận đơn (kể cả tình huống do app/máy chủ ghi: cần huỷ, hoàn về, giao xong bấm tay).
    static func plain(_ o: Order) -> VtpPlain {
        if needsCancel(o) {
            return VtpPlain(title: "Cần huỷ vận đơn", detail: o.ship?.vtpNote ?? "Vận đơn tạo sai, cần huỷ rồi tạo lại.", step: 0, tone: .bad)
        }
        if o.status == .delivered { return plain(status: 501, name: o.ship?.vtpStatusName ?? "") }
        if isReturned(o) { return plain(status: 504, name: o.ship?.vtpStatusName ?? "") }
        return plain(status: o.ship?.vtpStatus ?? 0, name: o.ship?.vtpStatusName ?? "")
    }

    /// Bưu tá Viettel Post báo kèm gần nhất: tên, số, và là người đi lấy hay đi giao.
    static func courier(_ o: Order) -> (name: String, phone: String, role: String)? {
        guard code(o) != nil, o.status != .delivered,
              let phone = o.ship?.vtpCourierPhone, phone.filter(\.isNumber).count >= 8 else { return nil }
        let st = o.ship?.vtpCourierStatus ?? 0
        let role = st >= 500 ? "Bưu tá giao hàng" : "Bưu tá lấy hàng"
        return ((o.ship?.vtpCourier ?? "").isEmpty ? "Bưu tá Viettel Post" : o.ship?.vtpCourier ?? "", phone, role)
    }

    /// Nên hiện nút gọi ngay trên thẻ đơn: bưu tá đang đi lấy, đang đi giao hoặc giao chưa được.
    static func callCourierNow(_ o: Order) -> Bool {
        guard courier(o) != nil else { return false }
        let st = o.ship?.vtpStatus ?? 0
        let by = o.ship?.vtpCourierStatus ?? 0
        if st == 104 || st == 103 { return by < 200 }
        return (500..<600).contains(st) && ![501, 503, 504].contains(st) && by >= 500
    }

    struct GlossaryRow: Hashable {
        let code: Int
        let vtp: String
    }

    /// Bảng giải nghĩa: mã thường gặp theo thứ tự đường đi.
    static let glossary: [GlossaryRow] = [
        (100, "Tiếp nhận đơn hàng từ đối tác"), (104, "Giao cho Bưu tá đi nhận"), (200, "Nhận từ bưu tá - Bưu cục gốc"),
        (202, "Sửa phiếu gửi"), (300, "Đóng bảng kê đi"), (400, "Nhận bảng kê đến"), (509, "Chuyển tiếp bưu cục khác"),
        (500, "Giao bưu tá đi phát"), (508, "Phát tiếp"), (501, "Thành công - Phát thành công"),
        (506, "Tồn - Khách hàng nghỉ, không có nhà"), (507, "Tồn - Khách hàng đến bưu cục nhận"),
        (505, "Tồn - Thông báo chuyển hoàn bưu cục gốc"), (502, "Chuyển hoàn bưu cục gốc"), (504, "Thành công - Chuyển trả người gửi"),
        (107, "Đối tác yêu cầu hủy qua API")
    ].map { GlossaryRow(code: $0.0, vtp: $0.1) }
}

extension VtpPlain.Tone {
    var ink: Color {
        switch self {
        case .good: return Theme.green
        case .bad: return Theme.red
        case .waiting: return Theme.muted
        case .moving: return Theme.accent
        }
    }
    var fill: Color {
        switch self {
        case .good: return Theme.greenSoft
        case .bad: return Theme.redSoft
        case .waiting: return Theme.grayBadge
        case .moving: return Theme.peachSoft
        }
    }
}

// MARK: - Gọi bưu tá

extension VtpActions {
    static func call(_ phone: String) {
        let digits = phone.filter { $0.isNumber || $0 == "+" }
        if let url = URL(string: "tel://\(digits)") { UIApplication.shared.open(url) }
    }

    static func zalo(_ phone: String) {
        var digits = phone.filter(\.isNumber)
        if digits.hasPrefix("84") { digits = "0" + digits.dropFirst(2) }
        if let url = URL(string: "https://zalo.me/\(digits)") { UIApplication.shared.open(url) }
    }

    static func copyPhone(_ phone: String, ui: AppUI) {
        UIPasteboard.general.string = phone
        ui.notify("Đã sao chép số \(phone).")
    }
}

/// "0905123812" → "0905 123 812"
func phoneText(_ p: String) -> String {
    let d = p.filter(\.isNumber)
    guard d.count == 10 else { return p }
    let a = d.prefix(4), b = d.dropFirst(4).prefix(3), c = d.suffix(3)
    return "\(a) \(b) \(c)"
}

// MARK: - Máy chủ: hành trình

extension LiveClient {
    /// Các chặng máy chủ đã lưu cho một vận đơn, mới nhất trước.
    func vtpEvents(_ code: String) async -> (error: String?, events: [VtpEvent]) {
        let q = code.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? code
        guard let r = await apiCall("/api/vtp/events?code=\(q)", timeout: 20) else {
            return ("Không kết nối được máy chủ ChốtLive.", [])
        }
        if r.0 == 404 { return ("Máy chủ ChốtLive chưa lưu hành trình. Cập nhật máy chủ rồi thử lại.", []) }
        guard r.0 == 200 else { return ((r.1["error"] as? String) ?? "Không lấy được hành trình", []) }
        return (nil, (r.1["events"] as? [[String: Any]] ?? []).compactMap(VtpEvent.init))
    }
}

// MARK: - Thanh 4 chặng

/// Thanh mảnh 4 khúc trên thẻ đơn: khúc đã qua xanh lá, khúc hiện tại theo màu trạng thái.
struct VtpProgressBar: View {
    let plain: VtpPlain

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...4, id: \.self) { i in
                Capsule()
                    .fill(color(i))
                    .frame(height: 5)
            }
        }
        .accessibilityLabel("Chặng \(max(plain.step, 0)) trên 4")
    }

    private func color(_ i: Int) -> Color {
        guard plain.step > 0 else { return i == 1 ? plain.tone.ink : Theme.track }
        if plain.step == 4 { return Theme.green }
        if i < plain.step { return Theme.green }
        if i == plain.step { return plain.tone == .waiting ? Theme.bar : plain.tone.ink }
        return Theme.track
    }
}

/// 4 chấm có tên chặng, trong chi tiết đơn.
struct VtpStepDots: View {
    let plain: VtpPlain

    var body: some View {
        ZStack(alignment: .top) {
            // Đường nối giữa tâm các chấm: mỗi cột rộng 1/4, tâm chấm ở giữa cột.
            GeometryReader { geo in
                let w = geo.size.width / 4
                ForEach(1...3, id: \.self) { i in
                    Rectangle()
                        .fill(i < plain.step || plain.step == 4 ? Theme.green : Theme.track)
                        .frame(width: w - 26, height: 3)
                        .position(x: w * CGFloat(i), y: 11)
                }
            }
            .frame(height: 22)
            HStack(alignment: .top, spacing: 0) {
                ForEach(1...4, id: \.self) { i in
                    VStack(spacing: 5) {
                        ZStack {
                            Circle().fill(fill(i)).frame(width: 22, height: 22)
                            if done(i) {
                                Icon(name: .check, size: 11, weight: 3.2, color: .white)
                            } else if i == plain.step {
                                Circle().fill(Color.white).frame(width: 8, height: 8)
                            }
                        }
                        T(VtpTrack.stepNames[i - 1], 11, i == plain.step ? .bold : .semibold, i <= plain.step ? Theme.ink : Theme.muted)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func done(_ i: Int) -> Bool { plain.step == 4 || i < plain.step }
    private func fill(_ i: Int) -> Color {
        if done(i) { return Theme.green }
        if i == plain.step { return plain.tone == .waiting ? Theme.faint : plain.tone.ink }
        return Theme.track
    }
}

// MARK: - Chi tiết đơn: trạng thái, bưu tá, hành trình

struct VtpJourneySection: View {
    let order: Order
    let code: String
    @EnvironmentObject var client: LiveClient
    @EnvironmentObject var ui: AppUI
    @State private var events: [VtpEvent] = []
    @State private var loadError: String?
    @State private var loaded = false
    @State private var showAll = false

    var body: some View {
        let p = VtpTrack.plain(order)
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    T(p.title, 17, .heavy, p.tone == .waiting ? Theme.ink : p.tone.ink, track: -0.2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button { ui.present(dim: 0.42) { VtpGlossarySheet() } } label: {
                        Icon(name: .help, size: 17, weight: 2.2, color: Theme.muted)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Trạng thái Viettel Post nghĩa là gì")
                }
                T(p.detail, 13, .medium, Theme.muted).fixedSize(horizontal: false, vertical: true)
                if let loc = order.ship?.vtpLocation, !loc.isEmpty, p.step != 4 {
                    HStack(spacing: 5) {
                        Icon(name: .pin, size: 13, weight: 2.3, color: Theme.muted)
                        T("Đang ở: \(loc)", 12.5, .semibold, Theme.ink).lineLimit(2)
                    }
                }
            }
            if p.step > 0 { VtpStepDots(plain: p).padding(.top, 2) }

            if let c = VtpTrack.courier(order) { courierCard(c) }

            timeline
        }
        .task(id: "\(code)|\(order.ship?.vtpStatusAt ?? 0)") { await load() }
    }

    private func courierCard(_ c: (name: String, phone: String, role: String)) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 11) {
                Icon(name: .truck, size: 18, weight: 2.2, color: Theme.accent)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Theme.peachSoft))
                VStack(alignment: .leading, spacing: 2) {
                    T(c.role.uppercased(), 10.5, .heavy, Theme.muted, track: 0.4)
                    T(c.name, 15, .bold).lineLimit(1)
                    T(phoneText(c.phone), 12.5, .semibold, Theme.muted)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Button { VtpActions.call(c.phone) } label: {
                    HStack(spacing: 6) {
                        Icon(name: .phone, size: 15, weight: 2.3, color: .white)
                        T("Gọi", 14, .bold, .white)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(Capsule().fill(Theme.green))
                }
                .buttonStyle(.plain)
                OutlineButton(title: "Zalo", height: 42) { VtpActions.zalo(c.phone) }
                OutlineButton(title: "Sao chép số", height: 42) { VtpActions.copyPhone(c.phone, ui: ui) }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.field))
    }

    @ViewBuilder private var timeline: some View {
        let list = showAll ? events : Array(events.prefix(5))
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                T("HÀNH TRÌNH", 11.5, .heavy, Theme.muted, track: 0.5)
                Spacer()
                if !events.isEmpty { T("mới nhất ở trên", 11.5, .medium, Theme.faint) }
            }
            .padding(.bottom, 10)
            if !loaded {
                T("Đang tải hành trình…", 12.5, .medium, Theme.muted)
            } else if let loadError, events.isEmpty {
                T(loadError, 12.5, .medium, Theme.muted).fixedSize(horizontal: false, vertical: true)
            } else if events.isEmpty {
                T("Chưa có chặng nào được ghi. Các chặng mới sẽ hiện ở đây khi Viettel Post báo về.", 12.5, .medium, Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(Array(list.enumerated()), id: \.element.id) { idx, e in
                    eventRow(e, first: idx == 0, last: idx == list.count - 1)
                }
                if events.count > 5 {
                    Button { withAnimation(.easeOut(duration: 0.2)) { showAll.toggle() } } label: {
                        T(showAll ? "Thu gọn" : "Xem cả \(events.count) chặng", 13, .bold, Theme.accent)
                            .padding(.top, 8)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func eventRow(_ e: VtpEvent, first: Bool, last: Bool) -> some View {
        let p = VtpTrack.plain(status: e.status, name: e.statusName)
        let d = Date(timeIntervalSince1970: e.at / 1000)
        let place = [e.location, e.note].filter { !$0.isEmpty }.joined(separator: " · ")
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .trailing, spacing: 1) {
                T(timeText(d), 12, .heavy)
                T(dayMonth(d), 10.5, .medium, Theme.faint)
            }
            .frame(width: 42, alignment: .trailing)
            VStack(spacing: 3) {
                Circle()
                    .fill(first ? p.tone.ink : Theme.bar)
                    .frame(width: 11, height: 11)
                    .overlay(Circle().strokeBorder(Theme.card, lineWidth: 2))
                    .padding(.top, 2)
                if !last { Rectangle().fill(Theme.line).frame(width: 2).frame(maxHeight: .infinity) }
            }
            .frame(width: 12)
            VStack(alignment: .leading, spacing: 2) {
                T(p.title, 13.5, first ? .heavy : .bold, first ? Theme.ink : Theme.ink.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
                if !place.isEmpty {
                    T(place, 12.5, .medium, Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
                if !e.statusName.isEmpty && e.statusName != p.title {
                    T("Viettel Post ghi: \(e.statusName)", 11, .medium, Theme.faint).lineLimit(2)
                }
                if !e.phone.isEmpty {
                    Button { VtpActions.call(e.phone) } label: {
                        HStack(spacing: 4) {
                            Icon(name: .phone, size: 11, weight: 2.4, color: Theme.green)
                            T("Gọi \(e.employee.isEmpty ? "bưu tá" : e.employee) · \(phoneText(e.phone))", 12, .bold, Theme.green)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 1)
                }
            }
            .padding(.bottom, last ? 0 : 12)
            Spacer(minLength: 0)
        }
    }

    private func load() async {
        #if DEBUG
        if Demo.isActive { events = Demo.events(code); loaded = true; return }
        #endif
        let r = await client.vtpEvents(code)
        if r.error == nil || events.isEmpty {
            events = r.events
            loadError = r.error
        }
        loaded = true
    }
}

// MARK: - Bảng giải nghĩa trạng thái

struct VtpGlossarySheet: View {
    @EnvironmentObject var ui: AppUI

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            T("Viettel Post ghi vậy là sao?", 19, .heavy, Theme.ink, track: -0.3)
                .padding(.top, 6)
            T("Chữ gốc của Viettel Post (xám) và cách app ghi lại cho dễ hiểu.", 12.5, .medium, Theme.muted)
                .padding(.top, 4)
                .padding(.bottom, 10)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(VtpTrack.glossary, id: \.code) { g in
                        let p = VtpTrack.plain(status: g.code, name: g.vtp)
                        HStack(alignment: .top, spacing: 10) {
                            T("\(g.code)", 11, .heavy, Theme.faint).frame(width: 30, alignment: .leading).padding(.top, 2)
                            VStack(alignment: .leading, spacing: 2) {
                                T(g.vtp, 12, .medium, Theme.faint)
                                T(p.title, 14, .bold, p.tone == .waiting ? Theme.ink : p.tone.ink)
                                if g.code == 300 || g.code == 400 {
                                    T(g.code == 300
                                      ? "“Bảng kê” là danh sách các kiện xếp chung một bao, một chuyến xe. Đóng bảng kê đi = hàng đã vào bao và xe đã chở đi bưu cục tiếp theo."
                                      : "Có thể lặp lại 300 → 400 nhiều lần khi hàng đi qua nhiều kho.",
                                      12, .medium, Theme.muted)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 9)
                        .padding(.horizontal, g.code == 300 ? 10 : 0)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(g.code == 300 ? Theme.peachSoft : Color.clear))
                        if g.code != VtpTrack.glossary.last?.code { HairLine() }
                    }
                }
            }
            .frame(maxHeight: Metrics.sheetHeight(top: 180))
            Button { ui.dismissSheet() } label: {
                T("Đóng", 15, .bold)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Capsule().fill(Theme.field))
            }
            .buttonStyle(.plain)
            .padding(.top, 12)
        }
        .padding(.horizontal, Metrics.gutter)
    }
}
