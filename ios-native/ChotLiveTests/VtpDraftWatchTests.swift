import XCTest
@testable import ChotLive

/// Nháp đẩy từ app rồi bị xoá trên Viettel Post: app tự tra lại và đưa đơn về "Chưa đẩy".
/// Không gọi Viettel Post thật; số điện thoại và mã là giả.
@MainActor
final class VtpDraftWatchTests: XCTestCase {
    private typealias Secrets = VtpDraftTests.MemorySecrets
    private typealias Mock = VtpDraftTests.MockVtp

    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func jwt() -> String {
        let payload = VtpJ.b64u(VtpJ.data(["exp": Int(Date().timeIntervalSince1970 + 3600), "sub": "shop"]))
        return VtpJ.b64u(Data("{\"alg\":\"none\"}".utf8)) + "." + payload + ".c2ln"
    }

    private func freshDefaults() -> UserDefaults { UserDefaults(suiteName: "vtpdraft-watch-" + UUID().uuidString)! }

    private func hub(_ mock: Mock, defaults: UserDefaults, calibrated: Bool) -> VtpDraftHub {
        let secrets = Secrets()
        secrets.set(Data(jwt().utf8), "token")
        secrets.set(Data("rt".utf8), "refresh")
        if calibrated { defaults.set(true, forKey: "vtpDraft.lookupSeesDrafts") }
        return VtpDraftHub(secrets: secrets, defaults: defaults, transport: mock.transport)
    }

    private func customer(_ id: String, draft: String?) -> Customer {
        var ship = ShipInfo(state: "ready", pay: "cod")
        ship.draftCode = draft
        ship.draftAccount = ""
        ship.draftHash = "h"
        var it = OrderItem(id: "\(id)-1", comment: "Mã 150", price: 150_000, ts: Date(timeIntervalSince1970: 1_794_000_000),
                           groupId: "g-\(id)")
        it.ship = ship
        return Customer(id: id, uniqueId: id, userId: "", nickname: "Khách \(id)", items: [it],
                        address: DeliveryAddress(receiver: "Chị \(id)", phone: "0911111111", street: "1 Lê Lợi",
                                                 region: "Phường Thuận Hoá, TP. Huế"))
    }

    private func store(_ customers: [Customer]) -> Store {
        let s = Store(account: "https://chotlive.test|watch", directory: dir, defaults: freshDefaults())
        s.persistEnabled = false
        s.customers = customers
        return s
    }

    private func ship(_ s: Store, _ customer: String) -> ShipInfo? {
        s.allOrders().first { $0.customer.id == customer }?.ship
    }

    /// Viettel Post giả: tra chi tiết theo mã trong `details`; xoá nháp trả `deleteReply`.
    private func mock(details: [String: String], deleteReply: String = #"{"error":false}"#) -> Mock {
        let m = Mock()
        m.handler = { req in
            let path = req.url?.path ?? ""
            if path == "/api/setting/getOrderDetailForWeb" {
                let code = URLComponents(url: req.url!, resolvingAgainstBaseURL: false)?
                    .queryItems?.first { $0.name == "OrderNumber" }?.value ?? ""
                return (200, details[code] ?? "[]")
            }
            if path == "/api/tmdt/UpdateOrder" { return (200, deleteReply) }
            return (404, "{}")
        }
        return m
    }

    // MARK: - Đọc trả lời

    func testParseReadsDraftApprovedAndCancelled() {
        func parse(_ text: String, status: Int = 200, sees: Bool = true) -> VtpDraftLookup {
            VtpDraftLookup.parse(status: status, json: VtpJ.obj(Data(text.utf8)), text: text, code: "158", seesDrafts: sees)
        }
        XCTAssertEqual(parse(#"[{"ORDER_NUMBER":"158","ORDER_STATUS":-100}]"#), .draft)
        XCTAssertEqual(parse(#"[{"ORDER_NUMBER":"158","ORDER_STATUS":"-101"}]"#), .draft)
        XCTAssertEqual(parse(#"{"error":false,"data":{"ORDER_NUMBER":"158","ORDER_STATUS":-100}}"#), .draft)
        XCTAssertEqual(parse(#"[{"ORDER_NUMBER":"158","ORDER_STATUS":104}]"#), .approved(104))
        XCTAssertEqual(parse(#"[{"ORDER_NUMBER":"158","ORDER_STATUS":-108}]"#), .approved(-108), "-108 là đã duyệt, gửi tại bưu cục")
        XCTAssertTrue(parse(#"[{"ORDER_NUMBER":"158","ORDER_STATUS":107}]"#).isGone)
        XCTAssertTrue(parse(#"{"error":true,"message":"Đơn hàng không tồn tại"}"#, sees: false).isGone)
        XCTAssertTrue(parse("{}", status: 404, sees: false).isGone)
    }

    func testParseKeepsLabelWhenUnsure() {
        func parse(_ text: String, status: Int = 200, sees: Bool) -> VtpDraftLookup {
            VtpDraftLookup.parse(status: status, json: VtpJ.obj(Data(text.utf8)), text: text, code: "158", seesDrafts: sees)
        }
        // Rỗng: chỉ tin là "không còn" khi đường tra này đã từng thấy nháp của tài khoản.
        XCTAssertTrue(parse("[]", sees: false).isUnknown)
        XCTAssertTrue(parse("[]", sees: true).isGone)
        XCTAssertTrue(parse("null", sees: true).isGone)
        XCTAssertTrue(parse(#"{"error":true,"message":"Hệ thống bận"}"#, sees: true).isUnknown)
        XCTAssertTrue(parse("<html>bad gateway</html>", status: 502, sees: true).isUnknown)
        XCTAssertTrue(parse(#"[{"ORDER_NUMBER":"999","ORDER_STATUS":-100}]"#, sees: true).isUnknown, "mã khác: không kết luận")
        XCTAssertTrue(parse(#"[{"ORDER_NUMBER":"158"}]"#, sees: true).isUnknown)
    }

    // MARK: - Gọi Viettel Post

    func testLookupIsSignedGetAndLearnsThatDraftsAreVisible() async throws {
        let defaults = freshDefaults()
        let m = mock(details: ["157491796322": #"[{"ORDER_NUMBER":"157491796322","ORDER_STATUS":-100}]"#])
        let h = hub(m, defaults: defaults, calibrated: false)
        let c = h.current
        XCTAssertFalse(c.lookupSeesDrafts)
        let r = try await c.lookupDraft("157491796322")
        XCTAssertEqual(r, .draft)
        XCTAssertTrue(c.lookupSeesDrafts, "đã thấy một nháp còn sống: từ giờ trả rỗng mới tin được")

        let req = try XCTUnwrap(m.requests.last)
        XCTAssertEqual(req.httpMethod, "GET")
        XCTAssertEqual(req.url?.host, "api.viettelpost.vn")
        XCTAssertEqual(req.url?.path, "/api/setting/getOrderDetailForWeb")
        XCTAssertEqual(req.url?.query, "OrderNumber=157491796322")
        XCTAssertNil(req.httpBody)
        XCTAssertNotNil(req.value(forHTTPHeaderField: "token"))
        XCTAssertNotNil(req.value(forHTTPHeaderField: "X-Token"))
    }

    // MARK: - Tự kiểm tra

    func testOpenDraftsSkipsOrdersThatAlreadyHaveAWaybill() {
        var adopted = customer("c", draft: "333")
        adopted.items[0].ship?.vtpCode = "333"
        let s = store([customer("a", draft: "111"), customer("b", draft: nil), adopted])
        let open = VtpDraftWatcher.openDrafts(s.allOrders())
        XCTAssertEqual(open.map(\.code), ["111"])
        XCTAssertEqual(open.first?.customer, "Chị a")
    }

    func testDeletedDraftGoesBackToNotPushedWithNotice() async {
        let m = mock(details: ["111": #"[{"ORDER_NUMBER":"111","ORDER_STATUS":-100}]"#, "222": "[]"])
        let h = hub(m, defaults: freshDefaults(), calibrated: true)
        let s = store([customer("a", draft: "111"), customer("b", draft: "222")])

        let gone = await VtpDraftWatcher().check(store: s, hub: h, force: true)

        XCTAssertEqual(gone.map(\.code), ["222"])
        XCTAssertEqual(ship(s, "a")?.draftCode, "111", "nháp còn trên Viettel Post: giữ nhãn")
        XCTAssertNil(ship(s, "b")?.draftCode)
        let g = Vtp.readyGroups(s.allOrders()).first { $0.customer.id == "b" }!
        guard case .gone(let msg) = VtpDraftBody.status(g, service: "VSL9") else {
            return XCTFail("đơn b phải hiện 'Nháp đã bị xoá'")
        }
        XCTAssertTrue(msg.contains("222"))
        XCTAssertFalse(msg.hasPrefix(VtpDraftBody.goneMark))
    }

    func testUncalibratedEmptyAnswerKeepsTheLabel() async {
        let m = mock(details: ["222": "[]"])
        let h = hub(m, defaults: freshDefaults(), calibrated: false)
        let s = store([customer("b", draft: "222")])
        let gone = await VtpDraftWatcher().check(store: s, hub: h, force: true)
        XCTAssertTrue(gone.isEmpty)
        XCTAssertEqual(ship(s, "b")?.draftCode, "222")
    }

    func testChecksAreSpacedOutUnlessForced() async {
        let m = mock(details: ["111": #"[{"ORDER_NUMBER":"111","ORDER_STATUS":-100}]"#])
        let h = hub(m, defaults: freshDefaults(), calibrated: true)
        let s = store([customer("a", draft: "111")])
        let w = VtpDraftWatcher()
        let t0 = Date()
        await w.check(store: s, hub: h, now: t0)
        await w.check(store: s, hub: h, now: t0.addingTimeInterval(10))
        XCTAssertEqual(m.requests.count, 1, "trong 60 giây không hỏi lại")
        await w.check(store: s, hub: h, now: t0.addingTimeInterval(61))
        XCTAssertEqual(m.requests.count, 2)
    }

    // MARK: - Xoá nháp đã mất sẵn

    func testDeletingADraftAlreadyGoneOnViettelPostCountsAsDeleted() async {
        let m = mock(details: ["222": #"{"error":true,"message":"Không tìm thấy đơn hàng"}"#],
                     deleteReply: #"{"error":true,"message":"Đơn hàng đang ở trạng thái không cho phép"}"#)
        let h = hub(m, defaults: freshDefaults(), calibrated: false)
        let s = store([customer("b", draft: "222")])
        let g = Vtp.readyGroups(s.allOrders())[0]
        let left = await h.deleteDrafts(of: g)
        XCTAssertTrue(left.isEmpty, "Viettel Post không còn mã này: coi như đã xoá, gỡ được nhãn")
    }

    func testDeleteFailureOnALiveDraftIsStillReported() async {
        let m = mock(details: ["111": #"[{"ORDER_NUMBER":"111","ORDER_STATUS":-100}]"#],
                     deleteReply: #"{"error":true,"message":"Hệ thống bận"}"#)
        let h = hub(m, defaults: freshDefaults(), calibrated: false)
        let s = store([customer("a", draft: "111")])
        let left = await h.deleteDrafts(of: Vtp.readyGroups(s.allOrders())[0])
        XCTAssertEqual(left.map(\.code), ["111"])
        XCTAssertEqual(left.first?.reason, "Hệ thống bận")
    }
}
