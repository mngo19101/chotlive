import XCTest
import UIKit
@testable import ChotLive

/// Duyệt thẳng Đang giao khi chưa kết nối Viettel Post, và in tem Viettel Post thẳng ra máy in nhiệt.
final class VtpFlowTests: XCTestCase {
    private var dir: URL!
    private var suite = ""
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("chotlive-flow-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        suite = "chotlive.flowtests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() {
        defaults?.removePersistentDomain(forName: suite)
        if let dir { try? FileManager.default.removeItem(at: dir) }
    }

    // MARK: Duyệt thẳng Đang giao

    func testApproveAndShipSkipsReadyAndCanBeUndone() throws {
        let store = Store(account: "acc1", directory: dir, defaults: defaults)
        defer { store.save() }
        let c = LiveComment(id: "c1", uniqueId: "khach1", userId: "", nickname: "Khách 1", text: "Chốt 150", ts: Date(), price: 150_000)
        XCTAssertEqual(store.saveToCustomer(c).count, 1)
        let o = try XCTUnwrap(store.allOrders().first)
        XCTAssertEqual(Vtp.state(o), .ask)

        store.approveAndShip([o.id], base: ShipInfo(pay: "cod", deposit: 20_000))
        let shipped = try XCTUnwrap(store.order(id: o.id))
        XCTAssertEqual(shipped.status, .shipping)
        XCTAssertEqual(Vtp.state(shipped), .exported)
        XCTAssertTrue(Vtp.isSelfShipped(shipped))
        XCTAssertNotNil(shipped.ship?.exportedAt)
        // Giữ thông tin vừa duyệt (cọc) chứ không ghi đè bằng ship rỗng.
        XCTAssertEqual(shipped.ship?.deposit, 20_000)
        XCTAssertTrue(store.readyGroups().isEmpty, "Không qua Chờ gửi")

        store.undoExport(shipped)
        let back = try XCTUnwrap(store.order(id: o.id))
        XCTAssertEqual(Vtp.state(back), .ready)
        XCTAssertNotEqual(back.status, .shipping)
        XCTAssertEqual(store.readyGroups().count, 1)
    }

    func testExcelExportIsNotSelfShipped() throws {
        let store = Store(account: "acc1", directory: dir, defaults: defaults)
        defer { store.save() }
        let c = LiveComment(id: "c1", uniqueId: "khach1", userId: "", nickname: "Khách 1", text: "Chốt 150", ts: Date(), price: 150_000)
        _ = store.saveToCustomer(c)
        let o = try XCTUnwrap(store.allOrders().first)
        store.approve([o.id], state: .ready, base: ShipInfo(pay: "cod"))
        let approved = try XCTUnwrap(store.order(id: o.id))
        store.markExported([approved])
        let exported = try XCTUnwrap(store.order(id: o.id))
        XCTAssertEqual(Vtp.state(exported), .exported)
        XCTAssertFalse(Vtp.isSelfShipped(exported))
    }

    // MARK: Vuốt thẻ ở Chờ gửi

    func testHoldFromReadyKeepsApprovedInfoAndDraft() throws {
        let store = Store(account: "acc1", directory: dir, defaults: defaults)
        defer { store.save() }
        let c = LiveComment(id: "c1", uniqueId: "khach1", userId: "", nickname: "Khách 1", text: "Chốt 150", ts: Date(), price: 150_000)
        _ = store.saveToCustomer(c)
        let o = try XCTUnwrap(store.allOrders().first)
        store.approve([o.id], state: .ready, base: ShipInfo(pay: "cod", deposit: 20_000))
        store.markDraft([try XCTUnwrap(store.order(id: o.id))], code: "NHAP1", hash: "h", account: "tk")
        XCTAssertEqual(store.readyGroups().count, 1)

        store.holdOrders(store.readyGroups()[0].orders)
        let held = try XCTUnwrap(store.order(id: o.id))
        XCTAssertEqual(Vtp.state(held), .hold)
        XCTAssertNil(held.ship?.readyAt)
        XCTAssertEqual(held.ship?.deposit, 20_000)
        XCTAssertEqual(held.ship?.draftCode, "NHAP1", "Giữ mã nháp để còn xoá hoặc đẩy lại")
        XCTAssertTrue(store.readyGroups().isEmpty)
    }

    func testDeleteOrdersRemovesWholeReadyGroup() throws {
        let store = Store(account: "acc1", directory: dir, defaults: defaults)
        defer { store.save() }
        _ = store.saveToCustomer(LiveComment(id: "c1", uniqueId: "khach1", userId: "", nickname: "Khách 1", text: "Chốt 150", ts: Date(), price: 150_000))
        _ = store.saveToCustomer(LiveComment(id: "c2", uniqueId: "khach2", userId: "", nickname: "Khách 2", text: "Chốt 90", ts: Date(), price: 90_000))
        let ids = store.allOrders().map(\.id)
        store.approve(ids, state: .ready, base: ShipInfo(pay: "cod"))
        let groups = store.readyGroups()
        XCTAssertEqual(groups.count, 2)
        let gone = try XCTUnwrap(groups.first { $0.customer.uniqueId == "khach1" })

        store.deleteOrders(gone.orders)
        XCTAssertEqual(store.readyGroups().map(\.customer.uniqueId), ["khach2"])
        XCTAssertNil(store.customers.first { $0.uniqueId == "khach1" }, "Hết đơn thì bỏ luôn khách")
    }

    /// Hồ sơ khách: gộp 2 ngày thành 1 đơn (giữ cài đặt đã duyệt, cọc không nhân đôi), rồi tách lại theo ngày.
    func testMergeTwoDaysThenSplitBack() throws {
        let store = Store(account: "acc1", directory: dir, defaults: defaults)
        defer { store.save() }
        let today = Date()
        let yesterday = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -1, to: today))
        _ = store.saveToCustomer(LiveComment(id: "m1", uniqueId: "khach1", userId: "", nickname: "Khách 1", text: "Chốt 75", ts: yesterday, price: 75_000))
        _ = store.saveToCustomer(LiveComment(id: "m2", uniqueId: "khach1", userId: "", nickname: "Khách 1", text: "Chốt 40", ts: today, price: 40_000))
        let before = store.allOrders()
        XCTAssertEqual(before.count, 2, "Hai ngày là hai đơn")
        let older = try XCTUnwrap(before.first { $0.total == 75_000 })
        var base = ShipInfo(pay: "cod")
        base.deposit = 10_000
        store.approve([older.id], state: .ready, base: base)

        let mergedId = try XCTUnwrap(store.mergeOrders(store.allOrders()))
        let merged = store.allOrders()
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged.first?.id, mergedId)
        XCTAssertTrue(mergedId.contains("|" + Store.mergePrefix))
        XCTAssertEqual(merged.first?.total, 115_000)
        XCTAssertEqual(merged.first.map { Vtp.state($0) }, .ready, "Đơn gộp theo đơn đã duyệt: vào Chờ gửi")
        XCTAssertEqual(merged.first?.items.compactMap { $0.ship?.deposit }, [10_000, 10_000], "Cùng một cọc trên mọi món của đơn")
        XCTAssertEqual(store.readyGroups().first?.orders.count, 1)

        XCTAssertTrue(store.splitByDay(try XCTUnwrap(merged.first)))
        let back = store.allOrders().sorted { $0.lastTs < $1.lastTs }
        XCTAssertEqual(back.map(\.total), [75_000, 40_000])
        XCTAssertEqual(back.map { $0.ship?.deposit ?? 0 }, [0, 10_000], "Cọc giữ ở ngày mới nhất, không nhân đôi")
        XCTAssertFalse(store.splitByDay(back[0]), "Đơn một ngày không có gì để tách")
    }

    // MARK: Tem PDF → ảnh máy in

    /// PDF khổ A4 có một khối đen cỡ tem A6 ở giữa trang.
    private func pdf(page: CGSize = CGSize(width: 595, height: 842), ink: CGRect?) -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: page)).pdfData { ctx in
            ctx.beginPage()
            if let ink {
                UIColor.black.setFill()
                UIRectFill(ink)
            }
        }
    }

    /// Độ xám (0 đen, 255 trắng) của một chấm, hàng 0 là mép trên ảnh.
    private func gray(_ image: UIImage, x: Int, y: Int) -> UInt8 {
        guard let cg = image.cgImage else { return 0 }
        var px = [UInt8](repeating: 0, count: cg.width * cg.height)
        px.withUnsafeMutableBytes { ptr in
            let ctx = CGContext(data: ptr.baseAddress, width: cg.width, height: cg.height, bitsPerComponent: 8,
                                bytesPerRow: cg.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            ctx?.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        }
        return px[y * cg.width + x]
    }

    func testLabelIsCroppedToInkAndFitsPaperWidth() throws {
        let data = pdf(ink: CGRect(x: 150, y: 200, width: 298, height: 420))
        XCTAssertTrue(VtpLabelRender.isPDF(data))
        let pages = VtpLabelRender.images(fromPDF: data, width: 576)
        XCTAssertEqual(pages.count, 1)
        let img = try XCTUnwrap(pages.first?.cgImage)
        XCTAssertEqual(img.width, 576)
        // Khối 298×420 phóng vừa 576 chấm: cao khoảng 812 chấm (cộng chút lề chừa quanh mực).
        XCTAssertTrue((760...860).contains(img.height), "cao \(img.height)")
        let page = try XCTUnwrap(pages.first)
        XCTAssertEqual(gray(page, x: 288, y: img.height / 2), 0, "giữa tem là mực")
        XCTAssertEqual(gray(page, x: 1, y: 1), 255, "góc là lề trắng chừa lại")

        let bytes = TicketRenderer.escpos(from: page)
        XCTAssertEqual(Array(bytes.prefix(2)), [0x1B, 0x40])
        XCTAssertEqual(Array(bytes.suffix(4)), [0x1D, 0x56, 0x42, 0x00])
    }

    func testBlankPagesAndWebPagesAreNotPrinted() {
        XCTAssertTrue(VtpLabelRender.images(fromPDF: pdf(ink: nil), width: 576).isEmpty)
        let html = Data("<!DOCTYPE html><html><body>Link đã hết hạn</body></html>".utf8)
        XCTAssertFalse(VtpLabelRender.isPDF(html))
        XCTAssertTrue(VtpLabelRender.images(fromPDF: html, width: 576).isEmpty)
    }

    func testNarrowPaperKeepsWholeLabel() throws {
        let data = pdf(page: CGSize(width: 283, height: 425), ink: CGRect(x: 10, y: 10, width: 263, height: 405))
        let img = try XCTUnwrap(VtpLabelRender.images(fromPDF: data, width: 384).first?.cgImage)
        XCTAssertEqual(img.width, 384)
        XCTAssertTrue((560...620).contains(img.height), "cao \(img.height)")
    }
}
