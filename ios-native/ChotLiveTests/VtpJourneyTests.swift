import XCTest
@testable import ChotLive

/// Trạng thái Viettel Post viết lại cho dễ hiểu, thanh 4 chặng và nút gọi bưu tá.
@MainActor
final class VtpJourneyTests: XCTestCase {
    private func order(_ ship: ShipInfo, delivered: Bool = false) -> Order {
        var it = OrderItem(id: "i1", comment: "Mã 90", price: 90000, ts: Date(), printed: true,
                           delivered: delivered, shipping: !delivered)
        it.ship = ship
        let c = Customer(id: "nga", uniqueId: "nga", userId: "", nickname: "Nga", items: [it])
        return Order(key: "k", customer: c, items: [it])
    }

    private func ship(status: Int, name: String = "", courierStatus: Int? = nil, phone: String? = nil) -> ShipInfo {
        var s = ShipInfo(state: "exported", pay: "cod")
        s.vtpCode = "158884054041"
        s.vtpStatus = status
        s.vtpStatusName = name
        s.vtpKind = "moving"
        s.vtpCourier = phone == nil ? nil : "Trần Văn Bình"
        s.vtpCourierPhone = phone
        s.vtpCourierStatus = courierStatus
        return s
    }

    func testDongBangKeDiReadsAsInTransit() {
        let p = VtpTrack.plain(status: 300, name: "Đóng bảng kê đi")
        XCTAssertEqual(p.title, "Rời bưu cục, đang trung chuyển")
        XCTAssertEqual(p.step, 2)
        XCTAssertEqual(p.tone, .moving)
        XCTAssertTrue(p.detail.contains("bảng kê"))
    }

    func testStepsFollowTheRoute() {
        XCTAssertEqual(VtpTrack.plain(status: 100, name: "").step, 1)
        XCTAssertEqual(VtpTrack.plain(status: 104, name: "").step, 1)
        XCTAssertEqual(VtpTrack.plain(status: 200, name: "").step, 2)
        XCTAssertEqual(VtpTrack.plain(status: 400, name: "").step, 2)
        XCTAssertEqual(VtpTrack.plain(status: 500, name: "").step, 3)
        XCTAssertEqual(VtpTrack.plain(status: 501, name: "").step, 4)
        XCTAssertEqual(VtpTrack.plain(status: 501, name: "").tone, .good)
        XCTAssertEqual(VtpTrack.plain(status: 506, name: "").tone, .bad)
        XCTAssertEqual(VtpTrack.plain(status: 107, name: "").step, 0)
    }

    func testUnknownCodeKeepsViettelPostWording() {
        let p = VtpTrack.plain(status: 450, name: "Mã lạ của Viettel Post")
        XCTAssertEqual(p.title, "Mã lạ của Viettel Post")
        XCTAssertEqual(p.step, 2)
    }

    func testOrderMarkedDeliveredShowsDone() {
        let o = order(ship(status: 500, name: "Giao bưu tá đi phát"), delivered: true)
        XCTAssertEqual(VtpTrack.plain(o).step, 4)
    }

    func testCallButtonOnlyWhenCourierIsOnTheJob() {
        // Bưu tá đang tới lấy hàng: gọi được ngay từ thẻ.
        let pickup = order(ship(status: 104, courierStatus: 104, phone: "0905123812"))
        XCTAssertTrue(VtpTrack.callCourierNow(pickup))
        XCTAssertEqual(VtpTrack.courier(pickup)?.role, "Bưu tá lấy hàng")

        // Đang trung chuyển: còn số bưu tá lấy hàng nhưng không đẩy nút gọi lên thẻ.
        let transit = order(ship(status: 300, courierStatus: 104, phone: "0905123812"))
        XCTAssertFalse(VtpTrack.callCourierNow(transit))
        XCTAssertNotNil(VtpTrack.courier(transit), "chi tiết đơn vẫn hiện người báo gần nhất")

        // Bưu tá đi giao / giao chưa được: có nút gọi.
        XCTAssertTrue(VtpTrack.callCourierNow(order(ship(status: 500, courierStatus: 500, phone: "0905123812"))))
        XCTAssertTrue(VtpTrack.callCourierNow(order(ship(status: 506, courierStatus: 500, phone: "0905123812"))))
        XCTAssertEqual(VtpTrack.courier(order(ship(status: 500, courierStatus: 500, phone: "0905123812")))?.role, "Bưu tá giao hàng")

        // Không có số, hoặc đã giao xong: không có nút.
        XCTAssertFalse(VtpTrack.callCourierNow(order(ship(status: 500, courierStatus: 500, phone: nil))))
        XCTAssertNil(VtpTrack.courier(order(ship(status: 500, courierStatus: 500, phone: "0905123812"), delivered: true)))
    }

    func testShipDecodesCourierFieldsFromServer() throws {
        let json = #"{"state":"exported","vtpCode":"158884054041","vtpStatus":104,"vtpLocation":"Bưu cục Huế","vtpCourier":"Trần Văn Bình","vtpCourierPhone":"0905123812","vtpCourierStatus":104}"#
        let s = try JSONDecoder().decode(ShipInfo.self, from: Data(json.utf8))
        XCTAssertEqual(s.vtpLocation, "Bưu cục Huế")
        XCTAssertEqual(s.vtpCourier, "Trần Văn Bình")
        XCTAssertEqual(s.vtpCourierPhone, "0905123812")
        XCTAssertEqual(s.vtpCourierStatus, 104)
    }

    func testEventParsesServerRow() {
        let e = VtpEvent(["at": 1796362657000, "status": 300, "statusName": "Đóng bảng kê đi", "location": "Bưu cục Huế",
                          "note": "", "employee": "", "phone": ""])
        XCTAssertEqual(e?.status, 300)
        XCTAssertEqual(e?.location, "Bưu cục Huế")
        XCTAssertNil(VtpEvent(["status": 300]))
    }

    func testPhoneText() {
        XCTAssertEqual(phoneText("0905123812"), "0905 123 812")
        XCTAssertEqual(phoneText("19008095"), "19008095")
    }
}
