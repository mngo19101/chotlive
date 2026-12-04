import Foundation
import UIKit

/// Kết quả tra một mã nháp trên Viettel Post.
enum VtpDraftLookup: Equatable {
    /// Còn là nháp (Mới tạo -100, Yêu cầu gửi -101).
    case draft
    /// Đã duyệt thành vận đơn (máy chủ nhận tin của Viettel Post và tự chuyển đơn sang Đang giao).
    case approved(Int)
    /// Không còn: đã xoá hoặc đã huỷ trên Viettel Post.
    case gone(String)
    /// Chưa chắc (lỗi, trả lạ): giữ nguyên nhãn nháp.
    case unknown(String)

    var isGone: Bool { if case .gone = self { return true } else { return false } }
    var isUnknown: Bool { if case .unknown = self { return true } else { return false } }

    var label: String {
        switch self {
        case .draft: return "còn nháp"
        case .approved(let s): return "đã duyệt (\(s))"
        case .gone(let why): return "không còn (\(why))"
        case .unknown(let why): return "chưa rõ (\(why))"
        }
    }

    private static func notFound(_ text: String) -> Bool {
        let t = text.lowercased()
        return ["không tồn tại", "không tìm thấy", "not found", "not exist", "notfound"].contains { t.contains($0) }
    }

    /// Đọc trả lời của getOrderDetailForWeb. Trang web lấy phần tử đầu của mảng; app chấp nhận cả dạng {data: …}.
    /// Rỗng chỉ tính là "không còn" khi tài khoản này đã từng tra ra một nháp còn sống (`seesDrafts`),
    /// để lỡ Viettel Post không cho tra nháp bằng đường này thì app không gỡ nhầm nhãn.
    static func parse(status: Int, json: Any?, text: String, code: String, seesDrafts: Bool) -> VtpDraftLookup {
        let top = VtpJ.dict(json)
        let message = VtpJ.str(top?["message"]) ?? ""
        if status == 404 || notFound(message) { return .gone("Viettel Post báo không có mã này") }
        guard status == 200 else { return .unknown("HTTP \(status)") }
        if let top, top["error"] as? Bool == true || VtpJ.str(top["error"]) == "true" {
            return .unknown(message.isEmpty ? "Viettel Post báo lỗi" : message)
        }

        var rows: [[String: Any]] = []
        var emptyAnswer = false
        if let arr = json as? [Any] {
            rows = arr.compactMap { VtpJ.dict($0) }
            emptyAnswer = arr.isEmpty
        } else if let top {
            if let arr = top["data"] as? [Any] {
                rows = arr.compactMap { VtpJ.dict($0) }
                emptyAnswer = arr.isEmpty
            } else if let one = VtpJ.dict(top["data"]) {
                rows = [one]
            } else if top["ORDER_NUMBER"] != nil || top["ORDER_STATUS"] != nil {
                rows = [top]
            } else {
                emptyAnswer = top["data"] == nil || top["data"] is NSNull
            }
        } else {
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            emptyAnswer = t.isEmpty || t == "null"
        }

        let row = rows.first { (VtpJ.str($0["ORDER_NUMBER"]) ?? "").trimmingCharacters(in: .whitespaces) == code }
            ?? (rows.count == 1 && rows[0]["ORDER_NUMBER"] == nil ? rows[0] : nil)
        guard let row else {
            if rows.isEmpty && emptyAnswer {
                return seesDrafts ? .gone("không còn trên Viettel Post") : .unknown("trả rỗng, chưa đủ chắc")
            }
            return .unknown("không thấy đúng mã")
        }
        guard let st = VtpJ.int(row["ORDER_STATUS"]) else { return .unknown("không có trạng thái") }
        switch st {
        case -101, -100: return .draft
        case 107, 201, 503: return .gone("đã huỷ trên Viettel Post")
        default: return st >= 100 || st <= -102 ? .approved(st) : .unknown("trạng thái \(st)")
        }
    }
}

/// Nháp đẩy từ app mà bị xoá trên Viettel Post: Viettel Post không báo, nên app tự hỏi khi mở app,
/// mở tab Chờ gửi và vài phút một lần lúc app đang mở. Nháp không còn thì đơn về "Chưa đẩy" kèm lời báo.
@MainActor
final class VtpDraftWatcher {
    static let shared = VtpDraftWatcher()

    struct Draft: Equatable {
        let code: String
        let account: String
        let orders: [Order]
        let customer: String

        static func == (a: Draft, b: Draft) -> Bool { a.code == b.code && a.orders.map(\.id) == b.orders.map(\.id) }
    }

    /// Mỗi lần kiểm tra cách nhau ít nhất chừng này (trừ khi ép).
    var minInterval: TimeInterval = 60
    /// Tối đa số mã tra trong một lần, để không gửi dồn Viettel Post.
    var maxPerRun = 30
    private(set) var lastRun: Date?
    private var running = false

    /// Các mã nháp đang mở: đơn có mã nháp mà chưa có vận đơn.
    static func openDrafts(_ orders: [Order]) -> [Draft] {
        var byCode: [String: [Order]] = [:]
        var order: [String] = []
        for o in orders {
            guard let s = o.ship, (s.vtpCode ?? "").isEmpty,
                  let code = s.draftCode?.trimmingCharacters(in: .whitespaces), !code.isEmpty else { continue }
            if byCode[code] == nil { order.append(code) }
            byCode[code, default: []].append(o)
        }
        return order.map { code in
            let list = byCode[code] ?? []
            let acc = list.compactMap { $0.ship?.draftAccount }.first { !$0.isEmpty } ?? ""
            let who = list.first.map { o in
                let r = o.customer.address?.receiver ?? ""
                return r.isEmpty ? o.customer.displayName : r
            } ?? ""
            return Draft(code: code, account: acc, orders: list, customer: who)
        }
    }

    static func goneMessage(_ code: String, _ why: String) -> String {
        VtpDraftBody.goneMark + "Nháp \(code) \(why). Bấm Đẩy nháp để tạo lại."
    }

    /// Tra mọi nháp đang mở; nháp không còn thì gỡ nhãn và ghi lời báo lên đơn. Trả các mã đã gỡ.
    @discardableResult
    func check(store: Store, hub: VtpDraftHub, force: Bool = false, now: Date = Date()) async -> [Draft] {
        #if DEBUG
        if Demo.isActive { return [] }
        #endif
        guard !running else { return [] }
        if !force, let last = lastRun, now.timeIntervalSince(last) < minInterval { return [] }
        let drafts = Array(Self.openDrafts(store.allOrders()).prefix(maxPerRun))
        guard !drafts.isEmpty, hub.anyLoggedIn else { return [] }
        running = true
        lastRun = now
        defer { running = false }

        var gone: [Draft] = []
        var stopped = Set<String>()
        for d in drafts {
            guard let c = hub.client(for: d.account), c.loggedIn, !c.sessionExpired,
                  !stopped.contains(c.accountId) else { continue }
            do {
                let r = try await c.lookupDraft(d.code)
                guard case .gone(let why) = r else { continue }
                // Đơn có thể đã đổi trong lúc chờ: chỉ gỡ khi đơn vẫn mang đúng mã này.
                let still = d.orders.compactMap { store.order(id: $0.id) }.filter { $0.ship?.draftCode == d.code }
                guard !still.isEmpty else { continue }
                store.clearDraft(still)
                store.markDraftError(still, error: Self.goneMessage(d.code, why))
                gone.append(d)
            } catch let e as VtpDraftError {
                if e == .blocked || e == .sessionExpired || e == .notLoggedIn { stopped.insert(c.accountId) }
            } catch {}
        }
        return gone
    }

    /// Kiểm tra lại vài phút một lần khi app đang mở (gắn một lần lúc mở app).
    func loop(store: Store, hub: VtpDraftHub, every seconds: UInt64 = 180) async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            if UIApplication.shared.applicationState == .active {
                await check(store: store, hub: hub)
            }
        }
    }
}
