import XCTest
@testable import ChotLive

/// Doanh thu theo tháng (trang Doanh thu theo tháng và nút "Tháng" ở tab Doanh số).
final class SalesMonthTests: XCTestCase {
    private let cal = Calendar.current

    private func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 20) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h)) ?? Date()
    }

    private func item(_ id: String, _ price: Int, _ ts: Date, qty: Int = 1, group: String? = nil) -> OrderItem {
        OrderItem(id: id, comment: "chốt", price: price, ts: ts, qty: qty, groupId: group)
    }

    private func makeStore() throws -> (Store, () -> Void) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("chotlive-month-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let suite = "chotlive.monthtests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let store = Store(account: "acc1", directory: dir, defaults: defaults)
        store.persistEnabled = false
        return (store, {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: dir)
        })
    }

    func testMonthlyRevenuesAndSummary() throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        store.customers = [
            // Khách cũ: mua từ tháng 10, tháng 11 có 2 đơn (2 nhóm khác nhau).
            Customer(id: "ha", uniqueId: "ha", userId: "", nickname: "Hà", items: [
                item("h1", 100_000, day(2026, 10, 5), group: "g1"),
                item("h2", 200_000, day(2026, 11, 29), qty: 2, group: "g2"),
                item("h3", 50_000, day(2026, 11, 30), group: "g3"),
            ]),
            // Khách mới tháng 11.
            Customer(id: "anh", uniqueId: "anh", userId: "", nickname: "Anh", items: [
                item("a1", 300_000, day(2026, 11, 29), group: "g4"),
                item("a2", 80_000, day(2026, 12, 2), group: "g5"),
            ]),
        ]

        XCTAssertEqual(store.monthlyRevenues(months: 3, through: day(2026, 12, 4)).map(\.1), [100_000, 750_000, 80_000])
        XCTAssertEqual(store.monthlyRevenues(months: 3, through: day(2026, 12, 4)).map(\.0),
                       [day(2026, 10, 1, 0), day(2026, 11, 1, 0), day(2026, 12, 1, 0)])
        XCTAssertEqual(store.firstSaleMonth, day(2026, 10, 1, 0))

        let nov = store.salesSummary(from: day(2026, 11, 1, 0), to: day(2026, 12, 1, 0))
        XCTAssertEqual(nov.revenue, 750_000)
        XCTAssertEqual(nov.orders, 3)
        XCTAssertEqual(nov.customers, 2)
        XCTAssertEqual(nov.newCustomers, 1)
        XCTAssertEqual(nov.daysSold, 2)
        XCTAssertEqual(nov.top.map(\.customer.id), ["ha", "anh"])
        XCTAssertEqual(nov.top.map(\.total), [450_000, 300_000])

        let sep = store.salesSummary(from: day(2026, 9, 1, 0), to: day(2026, 10, 1, 0))
        XCTAssertEqual(sep.revenue, 0)
        XCTAssertTrue(sep.top.isEmpty)
    }

    func testMergingOrdersKeepsSalesPerSession() throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        func live(_ id: String, _ session: String, _ d: Int, _ h: Int) -> OrderItem {
            OrderItem(id: id, comment: "chốt", price: 50_000, ts: day(2026, 12, d, h),
                      sessionId: session, groupId: session)
        }
        store.customers = [
            Customer(id: "ha", uniqueId: "ha", userId: "", nickname: "Hà", items: [
                live("1", "a", 6, 9), live("2", "a", 6, 10),
                live("3", "b", 6, 20), live("4", "c", 7, 10)
            ])
        ]
        let start = day(2026, 12, 6, 0), end = day(2026, 12, 8, 0)
        let before = store.salesSummary(from: start, to: end)
        let mergedId = try XCTUnwrap(store.mergeOrders(store.allOrders()))
        XCTAssertEqual(store.allOrders().count, 1)
        let summary = store.salesSummary(from: start, to: end)
        XCTAssertEqual(summary.orders, 3)
        XCTAssertEqual(summary.orders, before.orders)
        XCTAssertEqual(summary.revenue, 200_000)
        XCTAssertEqual(summary.customers, 1)
        XCTAssertEqual(summary.top.first?.orders, 3)
        XCTAssertEqual(store.salesSummary(from: start, to: day(2026, 12, 7, 0)).orders, 2)
        let rows = store.salesDailyRows(from: start, through: day(2026, 12, 7), now: end)
        XCTAssertEqual(rows.map(\.orders), [1, 2])
        let entries = store.salesOrders(on: start)
        XCTAssertEqual(entries.map(\.dayAmount), [50_000, 100_000])
        XCTAssertEqual(entries.map(\.dayItems), [1, 2])
        XCTAssertEqual(Set(entries.map(\.id)).count, 2)
        XCTAssertTrue(entries.allSatisfy { $0.order.id == mergedId })
    }

    func testSeparateOrdersInOneSessionAndManualOrders() throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        let ts = day(2026, 12, 6)
        store.customers = [
            Customer(id: "ha", uniqueId: "ha", userId: "", nickname: "Hà", items: [
                OrderItem(id: "1", comment: "", price: 1, ts: ts, sessionId: "s", groupId: "s"),
                OrderItem(id: "2", comment: "", price: 1, ts: ts, sessionId: "s", groupId: "s~2"),
                item("3", 1, ts, group: "manual-1"), item("4", 1, ts, group: "manual-1"),
                item("5", 1, ts), item("6", 1, ts)
            ])
        ]
        XCTAssertEqual(store.sessionOrderCount("s"), 2)
        XCTAssertEqual(store.salesSummary(from: day(2026, 12, 6, 0), to: day(2026, 12, 7, 0)).orders, 4)
        XCTAssertEqual(store.salesOrders(on: ts).count, 4)
    }

    func testCrossMonthDailyBreakdownAndDayOrders() throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        // Một đơn mở của Hà kéo dài từ 29/11 sang 02/12 (cùng groupId "g-span"), và một đơn riêng của Anh ngày 05/12.
        store.customers = [
            Customer(id: "ha", uniqueId: "ha", userId: "", nickname: "Hà", items: [
                item("h1", 200_000, day(2026, 11, 29, 19), qty: 2, group: "g-span"),
                item("h2", 150_000, day(2026, 12, 2, 21), group: "g-span"),
            ]),
            Customer(id: "anh", uniqueId: "anh", userId: "", nickname: "Anh", items: [
                item("a1", 320_000, day(2026, 12, 5, 20), group: "g2"),
            ]),
        ]

        // Chọn vắt từ 28/11 qua 06/12 (9 ngày): tổng tiền các dòng từng ngày phải khớp đúng salesSummary.
        let rows = store.salesDailyRows(from: day(2026, 11, 28), through: day(2026, 12, 6), now: day(2026, 12, 8))
        XCTAssertEqual(rows.count, 9)
        // Mới nhất lên đầu: 06/12 -> 28/11
        XCTAssertEqual(rows.first?.day, day(2026, 12, 6, 0))
        XCTAssertEqual(rows.last?.day, day(2026, 11, 28, 0))

        let summary = store.salesSummary(from: day(2026, 11, 28, 0), to: day(2026, 12, 7, 0))
        XCTAssertEqual(summary.revenue, 400_000 + 150_000 + 320_000)
        XCTAssertEqual(rows.reduce(0) { $0 + $1.revenue }, summary.revenue)
        XCTAssertEqual(rows.filter { $0.revenue > 0 }.count, summary.daysSold)

        // Ngày 02/12: món h2 (150k) của đơn kéo dài từ 29/11 vẫn hiện đúng trong ngày 02/12.
        let dec2 = rows.first { $0.day == day(2026, 12, 2, 0) }
        XCTAssertEqual(dec2?.revenue, 150_000)
        XCTAssertEqual(dec2?.orders, 1)
        XCTAssertEqual(dec2?.customers, 1)

        let dec2Orders = store.salesOrders(on: day(2026, 12, 2))
        XCTAssertEqual(dec2Orders.count, 1)
        XCTAssertEqual(dec2Orders.first?.dayAmount, 150_000)
        XCTAssertEqual(dec2Orders.first?.dayItems, 1)

        // saleDays chỉ chứa đúng 3 ngày có bán.
        XCTAssertEqual(store.saleDays, Set([day(2026, 11, 29, 0), day(2026, 12, 2, 0), day(2026, 12, 5, 0)]))

        // Gom theo tháng trong khoảng cắt (29/11 -> 05/12): tháng 11 = 400k, tháng 12 = 470k.
        let clipped = store.monthlyRevenuesClipped(from: day(2026, 11, 29), through: day(2026, 12, 5))
        XCTAssertEqual(clipped.map(\.1), [400_000, 470_000])
    }
}
