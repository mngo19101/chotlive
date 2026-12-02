import XCTest
@testable import ChotLive

/// Dán địa chỉ: khu vực máy chủ trả (test/vtp-parse-address.test.js, từ câu trả lời thật của Viettel Post ngày 02/12/2026)
/// phải khớp danh mục Viettel Post trong app, để lưu xong là xuất / tạo vận đơn được ngay.
final class VtpParseAddressTests: XCTestCase {
    func testServerRegionsResolveInAppCatalog() {
        let cases: [(region: String, old: Bool)] = [
            ("P.Nghĩa Đô, Q.Cầu Giấy, TP.Hà Nội", true),
            ("Phường Nghĩa Đô, TP.Hà Nội", false),
            ("P.Định Công, Q.Hoàng Mai, TP.Hà Nội", true),
            ("P.Bến Nghé, Q.1, TP.Hồ Chí Minh", true),
            ("P.02, Q.3, TP.Hồ Chí Minh", true),
            ("Phường Sài Gòn, TP.Hồ Chí Minh", false),
            ("X.Ea Kao, TP.Buôn Ma Thuột, T.Đăk Lăk", true),
            ("X.Tân Thành, TP.Đồng Xoài, T.Bình Phước", true),
            ("P.Tràng Tiền, Q.Hoàn Kiếm, TP.Hà Nội", true),
            ("Phường Láng, TP.Hà Nội", false),
            ("P.1, Q.5, TP.Hồ Chí Minh", true)
        ]
        for c in cases {
            let r = VtpAddress.resolve(DeliveryAddress(street: "12 Lê Lợi", region: c.region))
            XCTAssertTrue(r.ok, "\(c.region): \(r.reason)")
            XCTAssertEqual(r.isOld, c.old, c.region)
        }
    }

    func testOldRegionKeepsNewWardViettelPostMergedInto() {
        let r = VtpAddress.resolve(DeliveryAddress(street: "12 ngõ 5 Trần Quốc Hoàn", region: "P.Nghĩa Đô, Q.Cầu Giấy, TP.Hà Nội"))
        XCTAssertEqual(r.newWard, "Phường Ngọc Hà")
        XCTAssertEqual(r.newProvince, "TP.Hà Nội")
    }

    func testDecodesServerReply() {
        let ok = VtpParsedAddress([
            "ok": true, "status": "ok", "phone": "0905123456", "street": "12 ngõ 5 Trần Quốc Hoàn",
            "region": "P.Nghĩa Đô, Q.Cầu Giấy, TP.Hà Nội", "place": "P.Nghĩa Đô, Q.Cầu Giấy, TP.Hà Nội",
            "newPlace": "Phường Ngọc Hà, TP.Hà Nội", "message": ""
        ])
        XCTAssertEqual(ok.status, .ok)
        XCTAssertEqual(ok.phone, "0905123456")
        XCTAssertEqual(ok.region, "P.Nghĩa Đô, Q.Cầu Giấy, TP.Hà Nội")
        XCTAssertEqual(ok.newPlace, "Phường Ngọc Hà, TP.Hà Nội")

        let guess = VtpParsedAddress(["status": "guess", "street": "12 Hàng Bài", "region": "",
                                      "guessRegion": "P.Tràng Tiền, Q.Hoàn Kiếm, TP.Hà Nội", "message": "Viettel Post đoán là P.Tràng Tiền"])
        XCTAssertEqual(guess.status, .guess)
        // Đoán thì không tự điền: khu vực chỉ nằm ở guessRegion, chờ shop bấm "Dùng kết quả này".
        XCTAssertEqual(guess.region, "")
        XCTAssertEqual(guess.guessRegion, "P.Tràng Tiền, Q.Hoàn Kiếm, TP.Hà Nội")
        XCTAssertFalse(guess.accepted)
        // Trạng thái lạ (máy chủ bản khác): coi như không hiểu, không điền khu vực.
        XCTAssertEqual(VtpParsedAddress(["status": "weird"]).status, .notFound)
    }
}
