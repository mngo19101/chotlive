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
}
