import XCTest
@testable import ChotLive

/// Đồng bộ với server: gói dữ liệu đúng định dạng, thay đổi chưa gửi không bị mất.
final class SyncTests: XCTestCase {
    private var directory: URL!
    private var suite: String!
    private var defaults: UserDefaults!
    private let account = "https://chotlive.test|shop.a"

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        suite = "chotlive.synctests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeStore() -> Store { Store(account: account, directory: directory, defaults: defaults) }

    private func comment(_ id: String, user: String = "khach", session: String? = "s1") -> LiveComment {
        LiveComment(id: id, uniqueId: user, userId: "", nickname: "Khách", text: "Chốt 150", ts: Date(), price: 150_000, sessionId: session)
    }

    private func serverItem(_ id: String) -> OrderItem {
        OrderItem(id: id, comment: "Mã 150", price: 150_000, ts: Date(timeIntervalSince1970: 1_794_000_000))
    }

    private func serverCustomer(_ id: String, items: [String]) -> Customer {
        Customer(id: id, uniqueId: id, userId: "", nickname: id, items: items.map(serverItem))
    }

    /// Đánh dấu đã đồng bộ lần đầu, để test đi thẳng vào luồng thường ngày.
    private func markSynced(_ store: Store) {
        XCTAssertNotNil(store.makeSyncUpdate())
        store.acknowledgeSync(id: 1)
        XCTAssertTrue(store.syncState.syncedOnce)
    }

    // MARK: - Định dạng dữ liệu server

    func testChotDaoIsIndependentAndSurvivesLegacySnapshots() throws {
        let store = makeStore()
        markSynced(store)
        var customer = serverCustomer("linh", items: ["i1"])
        customer.label = "old"
        customer.bom = true
        store.applyServer(ServerSnapshot(customers: [customer]))
        XCTAssertFalse(store.customers[0].isChotDao)
        store.setChotDao(true, customerId: customer.id)
        let update = try XCTUnwrap(store.makeSyncUpdate())
        XCTAssertTrue(try XCTUnwrap(update.customers.first).isChotDao)
        store.acknowledgeSync(id: update.id)
        store.applyServer(ServerSnapshot(customers: [customer]))
        store.save()
        let reloaded = makeStore()
        XCTAssertTrue(try XCTUnwrap(reloaded.customers.first).isChotDao)
        reloaded.setChotDao(false, customerId: customer.id)
        let off = try XCTUnwrap(reloaded.makeSyncUpdate())
        XCTAssertEqual(off.customers.first?.chotDao, false)
        XCTAssertEqual(off.customers.first?.label, "old")
        XCTAssertEqual(off.customers.first?.bom, true)
        reloaded.acknowledgeSync(id: off.id)
        for value in [true, false] {
            customer.chotDao = value
            reloaded.applyServer(ServerSnapshot(customers: [customer]))
            XCTAssertEqual(reloaded.customers.first?.chotDao, value)
        }
    }

    func testDecodesServerSnapshot() throws {
        let json = """
        {"customers":[{"id":"linh","uniqueId":"Linh","userId":"719","nickname":"Linh","address":null,
          "items":[{"id":"it1","comment":"Chốt 150","price":150000,"ts":1794000000000,"printed":true,"delivered":false,
                    "shipping":true,"qty":2,"sessionId":null,"groupId":"o_1","code":"150","commentId":null}]}],
         "sessions":[{"id":"s1","tiktok":"shop","start":1794000000000,"end":null,"commentCount":12,"lastActivity":1794000100000}],
         "accounts":[{"id":"shop","uniqueId":"Shop","displayName":"Shop"}],
         "activeAccountId":"shop","printedCommentIds":["c1"]}
        """
        let snap = try ServerSync.decoder.decode(ServerSnapshot.self, from: Data(json.utf8))
        XCTAssertEqual(snap.customers[0].items[0].qty, 2)
        XCTAssertEqual(snap.customers[0].items[0].ts.timeIntervalSince1970, 1_794_000_000, accuracy: 0.001)
        XCTAssertTrue(snap.sessions[0].isLive)
        XCTAssertEqual(snap.sessions[0].commentCount, 12)
        XCTAssertEqual(snap.accounts[0].id, "shop")
        XCTAssertEqual(snap.printedCommentIds, ["c1"])
    }

    func testDecodesServerCommentsPage() throws {
        let json = """
        {"ok":true,"hasMore":false,"comments":[{"id":"c1","uniqueId":"k","userId":"","nickname":"K","text":"xin chào",
          "ts":1794000000000,"price":0,"printed":false,"sessionId":"s1"}]}
        """
        let page = try ServerSync.decoder.decode(CommentsPage.self, from: Data(json.utf8))
        XCTAssertEqual(page.comments[0].sessionId, "s1")
        XCTAssertFalse(page.hasMore)
    }

    func testUpdateEncodesWhatServerExpects() throws {
        let store = makeStore()
        store.addAccount(uniqueId: "Shop.A", displayName: "", activate: true)
        _ = store.saveToCustomer(comment("c1"))
        let update = try XCTUnwrap(store.makeSyncUpdate())
        let data = try ServerSync.encoder.encode(update)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["type"] as? String, "native_update")
        XCTAssertEqual(json["id"] as? Int, update.id)
        let customers = try XCTUnwrap(json["customers"] as? [[String: Any]])
        let item = try XCTUnwrap((customers[0]["items"] as? [[String: Any]])?.first)
        XCTAssertEqual(item["commentId"] as? String, "c1")
        // Mốc thời gian phải là mili giây.
        XCTAssertGreaterThan(try XCTUnwrap(item["ts"] as? Double), 1_000_000_000_000)
        XCTAssertEqual((json["accounts"] as? [[String: Any]])?.first?["uniqueId"] as? String, "Shop.A")
    }

    // MARK: - Lần đồng bộ đầu tiên

    func testFirstSyncUploadsLocalHistoryAndKeepsItUntilAck() {
        let store = makeStore()
        store.addComment(comment("c1", session: nil), tiktok: "shop")
        _ = store.saveToCustomer(store.comments[0])

        // Server chưa có khách này: không được làm mất dữ liệu trên máy.
        store.applyServer(ServerSnapshot(customers: [serverCustomer("web.only", items: ["w1"])]))
        XCTAssertEqual(Set(store.customers.map(\.id)), ["khach", "web.only"])

        let update = store.makeSyncUpdate()
        XCTAssertEqual(update?.comments?.map(\.id), ["c1"])
        XCTAssertEqual(update?.sessions?.count, 1)
        XCTAssertTrue(update?.customers.contains { $0.id == "khach" } ?? false)
        XCTAssertNil(store.makeSyncUpdate(), "chỉ gửi một gói mỗi lúc")

        store.acknowledgeSync(id: update?.id ?? 0)
        XCTAssertTrue(store.syncState.syncedOnce)
        XCTAssertNil(store.makeSyncUpdate(), "không còn gì để gửi")
    }

    func testOldFileWithoutSyncStateIsUploadedOnce() throws {
        let store = makeStore()
        _ = store.saveToCustomer(comment("c1"))
        store.save()
        let reopened = makeStore()
        XCTAssertFalse(reopened.syncState.syncedOnce)
        XCTAssertNotNil(reopened.makeSyncUpdate())
    }

    // MARK: - Thay đổi hằng ngày

    func testServerStateReplacesCleanCustomersButKeepsUnsentChanges() {
        let store = makeStore()
        markSynced(store)
        store.applyServer(ServerSnapshot(customers: [serverCustomer("a", items: ["a1"]), serverCustomer("b", items: ["b1"])]))
        XCTAssertEqual(store.customers.count, 2)

        // Sửa khách "a" trên máy, chưa gửi xong thì server gửi bản cũ về.
        store.setAddress(DeliveryAddress(receiver: "A", phone: "09", street: "", region: "", note: ""), customerId: "a")
        store.applyServer(ServerSnapshot(customers: [serverCustomer("a", items: ["a1"]), serverCustomer("b", items: ["b1", "b2"])]))
        XCTAssertEqual(store.customers.first { $0.id == "a" }?.address?.phone, "09", "giữ bản trên máy")
        XCTAssertEqual(store.customers.first { $0.id == "b" }?.items.count, 2, "khách khác vẫn nhận bản mới")

        // Web xoá khách "b".
        store.applyServer(ServerSnapshot(customers: [serverCustomer("a", items: ["a1"])]))
        XCTAssertNil(store.customers.first { $0.id == "b" })
    }

    /// Máy chủ bản cũ lọc bỏ các trường nháp: đồng bộ xong vẫn phải còn nhãn "Nháp VTP" vừa đẩy trên máy.
    func testDraftLabelSurvivesServerWithoutDraftFields() throws {
        let store = makeStore()
        markSynced(store)
        var c = serverCustomer("a", items: ["a1"])
        c.items[0].ship = ShipInfo(state: "ready", pay: "cod")
        store.applyServer(ServerSnapshot(customers: [c]))
        let order = try XCTUnwrap(store.allOrders().first)
        store.markDraft([order], code: "157700000001", hash: "ab12", account: "0987 *** 321")
        let update = try XCTUnwrap(store.makeSyncUpdate())
        store.acknowledgeSync(id: update.id)

        // Máy chủ cũ gửi lại ship không có trường nháp nào.
        store.applyServer(ServerSnapshot(customers: [c]))
        XCTAssertEqual(store.allOrders().first?.ship?.draftCode, "157700000001")
        XCTAssertEqual(store.allOrders().first?.ship?.draftHash, "ab12")

        // Máy chủ mới có mang trường nháp: máy chủ là bản chuẩn (máy khác đã bỏ nhãn thì máy này cũng bỏ).
        var cleared = c
        cleared.items[0].ship?.draftKnown = true
        store.applyServer(ServerSnapshot(customers: [cleared]))
        XCTAssertNil(store.allOrders().first?.ship?.draftCode)
    }

    func testDecodeKnowsWhenServerSendsDraftFields() throws {
        let old = try JSONDecoder().decode(ShipInfo.self, from: Data(#"{"state":"ready"}"#.utf8))
        XCTAssertFalse(old.draftKnown)
        let new = try JSONDecoder().decode(ShipInfo.self, from: Data(#"{"state":"ready","draftCode":null}"#.utf8))
        XCTAssertTrue(new.draftKnown)
        let pushed = try JSONDecoder().decode(ShipInfo.self, from: Data(#"{"state":"ready","draftCode":157700000001}"#.utf8))
        XCTAssertEqual(pushed.draftCode, "157700000001")
    }

    func testOnlyChangedCustomersAreSent() {
        let store = makeStore()
        markSynced(store)
        store.applyServer(ServerSnapshot(customers: [serverCustomer("a", items: ["a1"]), serverCustomer("b", items: ["b1"])]))
        store.markPrinted(itemId: "a1")
        let update = store.makeSyncUpdate()
        XCTAssertEqual(update?.customers.map(\.id), ["a"])
        XCTAssertNil(update?.sessions)
        XCTAssertNil(update?.comments)
    }

    func testDeletedItemStaysDeletedAndIsReported() {
        let store = makeStore()
        markSynced(store)
        store.applyServer(ServerSnapshot(customers: [serverCustomer("a", items: ["a1"])]))
        store.deleteItem(customerId: "a", itemId: "a1")
        XCTAssertTrue(store.customers.isEmpty)

        // Bản cũ từ server về trong lúc chưa gửi lệnh xoá: không được hiện lại.
        store.applyServer(ServerSnapshot(customers: [serverCustomer("a", items: ["a1"])]))
        XCTAssertTrue(store.customers.isEmpty)

        let update = store.makeSyncUpdate()
        XCTAssertEqual(update?.deletedItemIds, ["a1"])
        store.acknowledgeSync(id: update?.id ?? 0)
        XCTAssertNil(store.makeSyncUpdate())
    }

    func testPrintedItemsListOnlyThisCustomersItemsInSession() {
        let store = makeStore()
        _ = store.saveToCustomer(comment("c1"))
        _ = store.saveToCustomer(comment("c2"))
        _ = store.saveToCustomer(comment("c3", session: "s0"))
        _ = store.saveToCustomer(comment("k1", user: "khac"))
        let ids = store.printedItems(of: comment("c9"), sessionId: "s1").map(\.id)
        XCTAssertEqual(Set(ids), ["c1", "c2"])
    }

    func testRemovePrintedItemThenUndoSendsItemBack() throws {
        let store = makeStore()
        markSynced(store)
        _ = store.saveToCustomer(comment("c1"))
        let removed = try XCTUnwrap(store.removePrintedItem(customerId: "khach", itemId: "c1"))
        XCTAssertTrue(store.customers.isEmpty)
        XCTAssertEqual(store.syncState.deletedItems, ["c1"])

        store.restore(removed)
        XCTAssertEqual(store.customers.first?.items.map(\.id), ["c1"])
        // Hoàn tác trước khi gửi: không được báo server xoá món này nữa.
        let update = try XCTUnwrap(store.makeSyncUpdate())
        XCTAssertEqual(update.deletedItemIds, [])
        XCTAssertEqual(update.customers.first?.items.map(\.id), ["c1"])
    }

    func testUndoKeepsItemPlaceAmongOtherItems() throws {
        let store = makeStore()
        _ = store.saveToCustomer(comment("c1"))
        _ = store.saveToCustomer(comment("c2"))
        _ = store.saveToCustomer(comment("c3"))
        let removed = try XCTUnwrap(store.removePrintedItem(customerId: "khach", itemId: "c2"))
        XCTAssertEqual(store.customers[0].items.map(\.id), ["c1", "c3"])
        store.restore(removed)
        store.restore(removed)
        XCTAssertEqual(store.customers[0].items.map(\.id), ["c1", "c2", "c3"])
    }

    func testChangeWhileSendingIsSentAgain() {
        let store = makeStore()
        markSynced(store)
        store.applyServer(ServerSnapshot(customers: [serverCustomer("a", items: ["a1"])]))
        store.markPrinted(itemId: "a1")
        let first = store.makeSyncUpdate()
        store.setAddress(DeliveryAddress(receiver: "A", phone: "09", street: "", region: "", note: ""), customerId: "a")
        XCTAssertTrue(store.acknowledgeSync(id: first?.id ?? 0), "còn thay đổi mới")
        XCTAssertEqual(store.makeSyncUpdate()?.customers.first?.address?.phone, "09")
    }

    func testConnectionLossKeepsChangesForNextConnection() {
        let store = makeStore()
        markSynced(store)
        store.applyServer(ServerSnapshot(customers: [serverCustomer("a", items: ["a1"])]))
        store.markPrinted(itemId: "a1")
        XCTAssertNotNil(store.makeSyncUpdate())
        store.syncInterrupted()
        XCTAssertEqual(store.makeSyncUpdate()?.customers.map(\.id), ["a"])
    }

    func testServerRejectionKeepsChangesAndAllowsResend() {
        let store = makeStore()
        markSynced(store)
        store.applyServer(ServerSnapshot(customers: [serverCustomer("a", items: ["a1"])]))
        store.markPrinted(itemId: "a1")
        let first = store.makeSyncUpdate()
        XCTAssertNil(store.makeSyncUpdate(), "đang chờ xác nhận")
        XCTAssertFalse(store.syncRejected(id: (first?.id ?? 0) + 7), "lời từ chối của gói khác thì bỏ qua")
        XCTAssertTrue(store.syncRejected(id: first?.id))
        XCTAssertEqual(store.makeSyncUpdate()?.customers.map(\.id), ["a"], "gửi lại được, không mất thay đổi")
    }

    func testUnsentChangesSurviveRestart() {
        let store = makeStore()
        markSynced(store)
        store.applyServer(ServerSnapshot(customers: [serverCustomer("a", items: ["a1"])]))
        store.deleteItem(customerId: "a", itemId: "a1")
        store.save()
        let reopened = makeStore()
        XCTAssertEqual(reopened.makeSyncUpdate()?.deletedItemIds, ["a1"])
    }

    // MARK: - Phiên và bình luận

    func testServerSessionsKeepSeveralLivesOpenAtOnce() {
        let store = makeStore()
        markSynced(store)
        let start = Date()
        store.applyServer(ServerSnapshot(sessions: [
            LiveSession(id: "s1", tiktok: "shop.a", start: start),
            LiveSession(id: "s2", tiktok: "shop.b", start: start.addingTimeInterval(1))
        ]))
        XCTAssertEqual(store.sessions.filter(\.isLive).count, 2)

        store.addComment(comment("c1", session: "s1"), tiktok: "ignored")
        store.addComment(comment("c2", session: "s2"), tiktok: "ignored")
        XCTAssertEqual(store.sessions.first { $0.id == "s1" }?.commentCount, 1)
        XCTAssertEqual(store.sessions.first { $0.id == "s2" }?.commentCount, 1)
        XCTAssertEqual(store.comments(session: "s1").map(\.id), ["c1"])
        XCTAssertEqual(store.sessions.count, 2, "không tự tạo phiên trên máy")
    }

    func testLocalOpenSessionUnknownToServerGetsClosed() {
        let store = makeStore()
        store.addComment(comment("c1", session: nil), tiktok: "shop")
        XCTAssertNotNil(store.openSession)
        store.applyServer(ServerSnapshot())
        XCTAssertNil(store.openSession)
        XCTAssertEqual(store.sessions.count, 1, "phiên cũ vẫn còn trong lịch sử")
    }

    func testCatchUpCommentsAreNotDuplicatedAndKeepNewestFirst() {
        let store = makeStore()
        var older = comment("old")
        older.ts = Date(timeIntervalSinceNow: -60)
        var newer = comment("new")
        newer.ts = Date()
        store.addComment(newer, tiktok: "")
        store.addComments([older, newer])
        XCTAssertEqual(store.comments.map(\.id), ["new", "old"])
        store.addComment(older, tiktok: "")
        XCTAssertEqual(store.comments.count, 2)
    }

    // MARK: - Xem bình luận cũ từ server

    func testOlderPageStartsAfterLastCommentInServerOrder() {
        var a = comment("b")
        var b = comment("a")
        var c = comment("c")
        let ts = Date(timeIntervalSince1970: 1_794_000_000.123)
        a.ts = ts
        b.ts = ts
        c.ts = ts.addingTimeInterval(1)
        let cursor = CommentCursor.oldest(in: [c, a, b])
        XCTAssertEqual(cursor, CommentCursor(ms: 1_794_000_000_123, id: "a"), "trùng thời gian thì xét id, không lệch mili giây")
        XCTAssertEqual(cursor?.queryItems.map(\.name), ["before", "beforeId"])
        XCTAssertNil(CommentCursor.oldest(in: []))
    }

    func testOlderCommentsShowInOrderWithoutDuplicates() {
        let store = makeStore()
        var kept = comment("kept")
        kept.ts = Date(timeIntervalSince1970: 1_794_000_100)
        store.addComment(kept, tiktok: "")
        var old = comment("old")
        old.ts = Date(timeIntervalSince1970: 1_794_000_000)

        XCTAssertEqual(store.sessionComments("s1", older: [old, kept]).map(\.id), ["kept", "old"], "mới nhất trên cùng")
    }

    func testOlderCommentsAreNotStoredOnThePhone() {
        let store = makeStore()
        var newest: [LiveComment] = []
        for i in 0..<Store.commentLimit {
            var c = comment("n\(i)")
            c.ts = Date(timeIntervalSince1970: 1_794_000_000 + Double(i))
            newest.append(c)
        }
        store.addComments(newest)
        var old = comment("old")
        old.ts = Date(timeIntervalSince1970: 1_793_000_000)

        XCTAssertEqual(store.sessionComments("s1", older: [old]).count, Store.commentLimit + 1)
        XCTAssertEqual(store.comments.count, Store.commentLimit, "không đẩy bình luận mới ra khỏi máy")
        XCTAssertFalse(store.comments.contains { $0.id == "old" })
    }

    func testPrintingOlderCommentShowsAsClosedAndIsSent() {
        let store = makeStore()
        markSynced(store)
        var old = comment("old")
        old.ts = Date(timeIntervalSince1970: 1_793_000_000)
        XCTAssertFalse(store.sessionComments("s1", older: [old])[0].printed)

        store.saveToCustomer(old)
        XCTAssertTrue(store.sessionComments("s1", older: [old])[0].printed, "hiện đã chốt ngay sau khi in")
        XCTAssertTrue(store.comments.isEmpty, "vẫn không lưu bình luận cũ vào máy")
        let update = store.makeSyncUpdate()
        XCTAssertEqual(update?.customers.first?.items.first?.commentId, "old", "đơn vẫn gửi lên server")
    }

    func testPrintedOnWebShowsOnPhone() {
        let store = makeStore()
        markSynced(store)
        store.addComment(comment("c1"), tiktok: "")
        store.applyServer(ServerSnapshot(printedCommentIds: ["c1"]))
        XCTAssertTrue(store.comments[0].printed)
    }

    func testSavedTikTokIdsFollowServerUnlessChangedHere() {
        let store = makeStore()
        markSynced(store)
        let shop = TikTokAccount(id: "shop", uniqueId: "Shop", displayName: "Shop")
        store.applyServer(ServerSnapshot(accounts: [shop], activeAccountId: "shop"))
        XCTAssertEqual(store.activeAccount?.id, "shop")

        store.removeAccount("shop")
        XCTAssertEqual(store.syncState.deletedAccounts, ["shop"])
        store.applyServer(ServerSnapshot(accounts: [shop], activeAccountId: "shop"))
        XCTAssertTrue(store.accounts.isEmpty, "đã xoá trên máy thì không hiện lại")
        XCTAssertEqual(store.makeSyncUpdate()?.deletedAccountIds, ["shop"])
    }

    /// Nháp đã duyệt thẳng trên máy (giữ nguyên mã, batch `vtpd_`): máy chủ cũ bỏ mất `vtpCode` khi đồng bộ vẫn không làm rơi mã vận đơn,
    /// nhưng khi máy chủ báo huỷ vận đơn (`state = ready`, `vtpOldCode`) hoặc cập nhật mã từ máy chủ thì phải nghe máy chủ.
    func testApprovedDraftWaybillSurvivesOldServerWithoutVtpCode() throws {
        let store = makeStore()
        markSynced(store)
        var c = serverCustomer("a", items: ["a1"])
        var ready = ShipInfo(state: "ready", pay: "cod")
        ready.draftCode = "157700000001"
        ready.draftHash = "ab12"
        ready.draftAccount = "0987 *** 321"
        c.items[0].ship = ready
        store.applyServer(ServerSnapshot(customers: [c]))

        let order = try XCTUnwrap(store.allOrders().first)
        store.applyVtpCreated([order], code: "157700000001", fee: 25000, cod: 150_000, goods: 150_000,
                              service: "VSL9", fromDraft: true, batchId: "vtpd_1")
        XCTAssertNil(store.allOrders().first?.ship?.draftCode)
        XCTAssertEqual(store.allOrders().first?.ship?.vtpCode, "157700000001")

        let update = try XCTUnwrap(store.makeSyncUpdate())
        store.acknowledgeSync(id: update.id)

        // Máy chủ cũ đồng bộ lại: giữ `state = exported`, `batchId = vtpd_1` nhưng lọc bỏ `vtpCode/vtpKind`.
        var oldServer = c
        oldServer.items[0].shipping = true
        oldServer.items[0].ship = ShipInfo(state: "exported", pay: "cod", batchId: "vtpd_1")
        store.applyServer(ServerSnapshot(customers: [oldServer]))
        XCTAssertEqual(store.allOrders().first?.ship?.vtpCode, "157700000001")
        XCTAssertEqual(store.allOrders().first?.ship?.vtpFee, 25000)

        // Máy chủ báo vận đơn đã bị huỷ: máy chủ là bản chuẩn, phải bỏ `vtpCode` và chuyển về Chờ gửi.
        var cancelled = c
        var cs = ShipInfo(state: "ready", pay: "cod")
        cs.vtpOldCode = "157700000001"
        cs.vtpKind = "cancelled"
        cancelled.items[0].shipping = false
        cancelled.items[0].ship = cs
        store.applyServer(ServerSnapshot(customers: [cancelled]))
        XCTAssertNil(store.allOrders().first?.ship?.vtpCode)
        XCTAssertEqual(store.allOrders().first?.ship?.vtpKind, "cancelled")
        XCTAssertEqual(store.allOrders().first?.ship?.vtpOldCode, "157700000001")
    }
}
