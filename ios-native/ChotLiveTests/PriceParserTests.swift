import XCTest
@testable import ChotLive

/// BL-12: bắt giá giống hệt web (PRICE_VECTORS trong test/price.test.js) và Android (LogicTest.kt). 0 ở đây là null bên web.
final class PriceParserTests: XCTestCase {
    private let vectors: [(String, Int)] = [
        ("chốt mã 150 sđt 0912 345 678", 150000), ("lấy 150 0912.345.678", 150000), ("150 sđt 0912-345-678", 150000),
        ("sđt 098.812.3456 lấy 250", 250000), ("0988 123 456 mã 99", 99000), ("024 3826 1234 mã 120", 120000),
        ("+84 912 345 678 mã 150", 150000), ("0912345678 150", 150000), ("0912 345 678", 0),
        ("2.500k", 2500000), ("1,200k", 1200000), ("1.5k", 1500), ("150k", 150000), ("150 k", 150000),
        ("1.5tr", 1500000), ("150,000", 150000), ("150.000đ", 150000), ("1.200.000", 1200000), ("1,5tr", 1500000),
        ("Chốt 120 với 180", 180000), ("lấy 2 cái 150", 150000), ("mã 090 150 180", 180000),
        ("cho em xin giá", 0), ("", 0),
        ("1 triệu 2", 1200000), ("1 triệu 250", 1250000), ("1tr 2 cái", 1000000), ("1tr 200k", 1000000), ("giá 1 triệu.", 1000000),
    ]

    func testPhoneNumbersAndGroupedThousands() {
        for (text, price) in vectors { XCTAssertEqual(PriceParser.parse(text), price, text) }
    }

    /// Size và số lượng không phải giá: cùng danh sách với SIZE_QTY_VECTORS của test/price.test.js.
    private let sizeQty: [(String, Int)] = [
        ("size 38 0912 345 678", 0), ("size 38", 0), ("sz 38 mã 250", 250000), ("size: 40 lấy 150", 150000),
        ("lấy 2 cái", 0), ("chốt 2 cái 150", 150000), ("lấy 2 cái 150", 150000), ("sl 2", 0),
        ("số lượng: 3 mã 120", 120000), ("50 kg", 0), ("nặng 50 kg mã 199", 199000), ("mã 99 bộ đồ", 99000),
        ("150 cái", 150000), ("38", 38000),
    ]

    func testSizeAndQuantityAreNotPrices() {
        for (text, price) in sizeQty { XCTAssertEqual(PriceParser.parse(text), price, text) }
    }

    func testLetterLBeforeNumberIsAPrice() {
        let cases: [(String, Int)] = [("L40", 40000), ("l40", 40000), ("chốt L40", 40000), ("L 40", 40000), ("L150k", 150000), ("sl40", 40000), ("xl40", 40000)]
        for (text, price) in cases { XCTAssertEqual(PriceParser.parse(text), price, text) }
        for text in ["L40", "L 40", "L40, L50"] { XCTAssertTrue(PriceParser.isOnlyCodes(text), text) }
        XCTAssertEqual(PriceParser.orderTokens("L40 L50").map(\.price), [40000, 50000])
        XCTAssertEqual(PriceParser.segments("L40").filter(\.isCode).map(\.text), ["L40"])
    }

    /// Số lượng ngay sau giá không làm mất giá; phần lẻ sau "tr", "triệu", "củ" vẫn đọc như cũ.
    func testQuantityAfterPriceKeepsThePrice() {
        let cases: [(String, Int)] = [("L40 2 cái", 40000), ("L40 2", 40000), ("150 2 cái", 150000), ("chốt 150 2 cái", 150000), ("2 150", 150000),
                                      ("1tr2", 1_200_000), ("1tr 2", 1_200_000), ("1 triệu 2", 1_200_000), ("1 tr 2", 1_200_000),
                                      ("1 củ 5", 1_500_000), ("1tr 2 cái", 1_000_000)]
        for (text, price) in cases { XCTAssertEqual(PriceParser.parse(text), price, text) }
    }

    /// Cùng danh sách với CODE_VECTORS của test/price.test.js.
    private let codeVectors: [(String, Int)] = [
        ("150kx2", 150000), ("150x2", 150000), ("150kx 2", 150000), ("mã150", 150000), ("ma150", 150000), ("m150", 150000),
        ("m39", 39000), ("x40", 40000), ("a12", 12000), ("sl40", 40000), ("xl40", 40000), ("size38", 38000), ("8h30", 0), ("1m2", 0),
        ("1500", 1_500_000), ("1200", 1_200_000), ("1.500", 1_500_000), ("9999", 9_999_000), ("12000", 12000),
        ("0912 345 67", 0), ("0912 345 67 150", 150000), ("0912", 0), ("ngày 29/11/2026 lấy 150", 150000),
        ("x2", 0), ("s2", 0), ("x 2", 0), ("mã 5", 5000), ("29/11", 0), ("5/12", 0), ("29/11 lấy 150", 150000), ("120/180", 180000),
    ]

    func testLetterCodesTimesQuantityAndFourDigits() {
        for (text, price) in codeVectors { XCTAssertEqual(PriceParser.parse(text), price, text) }
        for text in ["m39", "mã150", "m39 m40", "150kx2", "150kx 2", "x40"] { XCTAssertTrue(PriceParser.isOnlyCodes(text), text) }
        for text in ["0912 345 67", "e 150", "x2", "s2", "29/11"] { XCTAssertFalse(PriceParser.isOnlyCodes(text), text) }
        // Chữ dính liền là một phần của mã: L40 và M40 là hai món khác nhau.
        XCTAssertEqual(PriceParser.orderTokens("m39 m40").map(\.code), ["M39", "M40"])
        XCTAssertEqual(PriceParser.orderTokens("mã150").map(\.code), ["150"])
        XCTAssertEqual(PriceParser.segments("chốt m39").filter(\.isCode).map(\.text), ["m39"])
    }

    /// Cùng danh sách với MULTI_LETTER_VECTORS của test/price.test.js.
    private let multiLetter: [(String, Int)] = [
        ("cb200", 200000), ("CB200", 200000), ("chốt cb200", 200000), ("cb200k", 200000), ("xxl150", 150000), ("Hc19", 19000),
        ("chốt200", 200000), ("chốt5", 5000), ("ma5", 5000), ("cb5", 0), ("mix2", 0), ("cb20 cái", 0), ("2kg50", 0),
        ("size 38", 0), ("sl:2", 0), ("Mh01", 0), ("VE01", 0), ("B03", 3000), ("@maily3983", 0), ("@ngoc_anh95", 0),
        ("@m55 dài k c", 0), ("@30", 30000), ("@@ÁNH1008❤️ 15k", 15000),
    ]

    func testManyLettersBeforeNumberAreCodes() {
        for (text, price) in multiLetter { XCTAssertEqual(PriceParser.parse(text), price, text) }
        for text in ["cb200", "CB200", "cb200 cb300", "size38"] { XCTAssertTrue(PriceParser.isOnlyCodes(text), text) }
        for text in ["Mh01", "chốt200", "@maily3983", "cb5"] { XCTAssertFalse(PriceParser.isOnlyCodes(text), text) }
        XCTAssertEqual(PriceParser.orderTokens("cb200 cb300").map(\.code), ["CB200", "CB300"])
        XCTAssertEqual(PriceParser.orderTokens("chốt200").map(\.code), ["200"])
        XCTAssertEqual(PriceParser.segments("chốt cb200").filter(\.isCode).map(\.text), ["cb200"])
    }

    /// Cùng danh sách với TRAILING_LETTER_VECTORS của test/price.test.js.
    private let trailingLetter: [(String, Int)] = [
        ("30l", 30000), ("30L", 30000), ("30d", 30000), ("30đ", 30000), ("30f", 30000), ("30F", 30000),
        ("30s", 30000), ("30xl", 30000), ("chốt 30l", 30000), ("lấy 30f", 30000), ("30đen", 30000), ("30trắng", 30000),
        ("30 cuộn", 0), ("50kg", 0), ("lấy 2cái", 0), ("150.000f", 150000), ("2.500l", 2_500_000),
        ("30lx2", 30000), ("2trl", 2_000_000), ("1.5trnha", 1_500_000), ("1tr2l", 1_200_000), ("35tuổi", 35000), ("50cm", 50000),
        ("150nha", 150000), ("30không", 30000), ("12h30", 0), ("1.5m2", 0),
    ]

    func testLettersAfterNumberArePrices() {
        for (text, price) in trailingLetter { XCTAssertEqual(PriceParser.parse(text), price, text) }
        for text in ["30l", "30L", "30d", "30f", "30xl", "30kl", "30l, 40f", "30lx2", "2trl", "1tr2l"] {
            XCTAssertTrue(PriceParser.isOnlyCodes(text), text)
        }
        for text in ["30không", "150nha", "150cái", "50kg", "35tuổi", "30đẹp", "50cm", "100ml", "1.5trnha"] {
            XCTAssertFalse(PriceParser.isOnlyCodes(text), text)
        }
        XCTAssertEqual(PriceParser.orderTokens("30l, 40f").map(\.price), [30000, 40000])
        XCTAssertEqual(PriceParser.orderTokens("Chốt 30l với 50f").map(\.price), [30000, 50000])
        XCTAssertEqual(PriceParser.segments("chốt 30l").filter(\.isCode).map(\.text), ["30l"])
    }

    func testPhoneIsNotOnlyCodes() {
        for text in ["0912 345 678", "0912.345.678", "150 0912 345 678"] { XCTAssertFalse(PriceParser.isOnlyCodes(text), text) }
        XCTAssertTrue(PriceParser.isOnlyCodes("mã 150"))
        XCTAssertEqual(PriceParser.orderTokens("chốt mã 150 sđt 0912 345 678").map(\.price), [150000])
    }

    /// Ô nhập tiền: gõ tới đâu chèn dấu "." mỗi 3 số tới đó.
    func testMoneyInputGroupsThousandsWhileTyping() {
        XCTAssertEqual(moneyInput("300"), "300")
        XCTAssertEqual(moneyInput("3000"), "3.000")
        XCTAssertEqual(moneyInput("300.0000"), "3.000.000")
        XCTAssertEqual(moneyInput("1234567"), "1.234.567")
        XCTAssertEqual(moneyInput("007"), "7")
        XCTAssertEqual(moneyInput("0"), "0")
        XCTAssertEqual(moneyInput(""), "")
        XCTAssertEqual(moneyInput("55.000"), "55.000", "đã đúng dạng thì giữ nguyên")
    }
}
