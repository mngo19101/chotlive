import Foundation

/// Bắt giá từ bình luận (port từ public/js/price.js). "59" -> 59.000, "5k" -> 5.000, "1tr2" -> 1.200.000.
enum PriceParser {
    /// Chữ dính liền trước hoặc sau số vẫn bắt được giá: "l40", "m39", "cb200", "30l", "30d", "30f", "30xl".
    /// Chữ kẹp giữa hai số thì không ("8h30", "1m2", "2kg50").
    /// Giá có thể dính "x" số lượng phía sau: "150kx2", "150x2", "30lx2".
    /// Sau "tr", "triệu", "củ" được cách một dấu cách trước phần lẻ: "1 triệu 2" = 1.200.000,
    /// trừ khi số đó là số lượng hoặc một giá khác ("1tr 2 cái", "1tr 200k"). Giống RE của public/js/price.js.
    private static let regex = try! NSRegularExpression(
        pattern: #"(?<!\d)(?<!\d[a-z]{1,30})(\d{1,3}(?:[.,]\d{3})+|\d+(?:[.,]\d+)?)(?:\s*(k|tr(?:ieu)?|cu|nghin|ngan|vnd|d)(?:(?![a-z])|(?=x\s?\d)))?(?:(?<=tr|ieu|cu)\s(?=\d{1,3}(?!\d)(?![.,]\d)(?!\s*(?:cai|chiec|doi|bo|hop|set|kg|sp|goi|cap|chai|tui|lo|cuon|k|tr|cu|nghin|ngan|d|vnd)(?![a-z]))))?(?:(?:(?<!\s)|(?<=tr\s|ieu\s|cu\s))(\d{1,3}))?(?:(?![a-z]{0,30}\d|[.,]\d)|(?=[a-z]?x\s?\d))"#
    )
    private static let grouped = try! NSRegularExpression(pattern: #"^\d{1,3}(?:[.,]\d{3})+$"#)
    /// Số điện thoại Việt Nam (0… hoặc +84…), kể cả viết tách: "0912 345 678", "098.812.3456".
    /// Phải đủ 10-11 số. Giống PHONE_RE của public/js/price.js.
    private static let phone = try! NSRegularExpression(
        pattern: #"(?<!\d)(?:\+84[\s.-]{0,3}|0)\d{2,3}[\s.-]{0,3}\d{3,4}[\s.-]{0,3}\d{3,4}(?!\d)"#
    )
    /// Số điện thoại gõ thiếu 1-2 số: "0912 345 67", "0912 3456" (đủ 8-9 số). Giống SHORT_PHONE_RE của public/js/price.js.
    private static let shortPhone = try! NSRegularExpression(pattern: #"(?<!\d)0\d{3}(?:[\s.-]{0,3}\d{2,4}){1,2}(?!\d)"#)
    /// Ngày tháng, có hoặc không có năm: "29/11/2026", "29/11" không phải giá. Giống DATE_RE của public/js/price.js.
    private static let date = try! NSRegularExpression(pattern: #"(?<!\d)(?:0?[1-9]|[12]\d|3[01])/(?:0?[1-9]|1[0-2])(?:/\d{2,4})?(?!\d)"#)

    /// Thay số điện thoại và ngày tháng bằng "#" (giữ nguyên độ dài) để phần bắt giá không đọc nhầm thành giá.
    private static func maskPhones(_ s: String) -> String {
        let ns = NSMutableString(string: s)
        func mask(_ re: NSRegularExpression, when keep: (_ raw: String, _ digits: Int) -> Bool) {
            let now = ns as String
            for m in re.matches(in: now, range: NSRange(location: 0, length: ns.length)) {
                let raw = ns.substring(with: m.range)
                let digits = raw.filter { $0.isASCII && $0.isNumber }.count
                if keep(raw, digits) {
                    ns.replaceCharacters(in: m.range, with: String(repeating: "#", count: m.range.length))
                }
            }
        }
        mask(phone) { raw, digits in
            let n = digits - (raw.hasPrefix("+") ? 1 : 0)
            return n == 10 || n == 11
        }
        mask(shortPhone) { _, digits in digits >= 8 }
        mask(date) { _, _ in true }
        return ns as String
    }

    /// Số ngay sau "size", "sz", "sl", "số lượng" và một dấu cách hoặc ":" là size/số lượng: "size 38", "sl: 2".
    /// Viết dính liền ("size38", "sl40") thì là mã như mọi chữ dính số khác.
    private static let sizeQtyBefore = try! NSRegularExpression(pattern: #"(?<![a-z\d])(?:size|sz|sl|so luong)(?:\s*:\s*|\s+)$"#)
    /// Số 1-2 chữ số ngay trước "cái", "đôi", "kg"... là số lượng/cân nặng: "lấy 2 cái", "50 kg".
    private static let qtyAfter = try! NSRegularExpression(
        pattern: #"^\s*(?:cai|chiec|doi|bo|hop|set|kg|sp|goi|cap|chai|tui|lo|cuon)(?![a-z\d])"#
    )
    /// Có "mã" đứng trước thì vẫn là mã: "mã 99 bộ đồ".
    private static let codeBefore = try! NSRegularExpression(pattern: #"(?<![a-z\d])ma\s*$"#)
    private static let oneOrTwoDigits = try! NSRegularExpression(pattern: #"^\d{1,2}$"#)
    /// Một chữ cái đứng riêng, cách một dấu cách trước số: "x 2", "s 2". "mã 5" không tính.
    private static let spacedLetterBefore = try! NSRegularExpression(pattern: #"(?<![a-z\d])[a-z]\s$"#)
    private static let oneDigit = try! NSRegularExpression(pattern: #"^\d$"#)

    /// Chữ dính liền trước số mà không thuộc mã: "chốt150" đọc như "chốt 150". Giống NOT_CODE_WORD của public/js/price.js.
    private static let notCodeWords: Set<String> = ["ma", "chot", "lay", "mua", "gia", "order", "ship"]
    /// Chữ dính liền sau số mà không thuộc mã (câu hỏi, tiếng đệm, đơn vị đếm). Giống NOT_CODE_TAIL của public/js/price.js.
    private static let notCodeTails: Set<String> = [
        "khong", "ko", "sao", "bn", "gi", "vay", "ha", "nha", "nhe", "shop", "oi",
        "cai", "chiec", "doi", "bo", "hop", "set", "kg", "sp", "goi", "cap", "chai", "tui", "lo", "cuon"
    ]
    private static let timesAfter = try! NSRegularExpression(pattern: #"^x\s?\d"#)
    private static let letterTimesAfter = try! NSRegularExpression(pattern: #"^[a-z]x\s?\d"#)

    /// Các chữ dính liền ngay trước cuối `before` và thuộc mã: "cb" trong "chốt cb|200". Không có thì "".
    /// Giống codeLetters của public/js/price.js.
    private static func codeLetters(_ before: String) -> String {
        var word = String.UnicodeScalarView()
        for u in before.unicodeScalars.reversed() {
            guard u.value >= 97 && u.value <= 122 else { break }
            word.insert(u, at: word.startIndex)
        }
        let s = String(word)
        return notCodeWords.contains(s) ? "" : s
    }

    /// Các chữ dính liền ngay ở đầu `after` và thuộc mã/đuôi giá: "l" trong "30|l", "f" trong "30|f".
    /// Giống codeTail của public/js/price.js.
    private static func codeTail(_ after: String) -> String {
        if has(timesAfter, after) { return "" }
        if has(letterTimesAfter, after), let first = after.first { return String(first) }
        var word = String.UnicodeScalarView()
        var iter = after.unicodeScalars.makeIterator()
        var nextScalar: UnicodeScalar?
        while let u = iter.next() {
            if u.value >= 97 && u.value <= 122 {
                word.append(u)
            } else {
                nextScalar = u
                break
            }
        }
        if word.isEmpty { return "" }
        if let n = nextScalar, n.value >= 48 && n.value <= 57 { return "" }
        let s = String(word)
        return notCodeTails.contains(s) ? "" : s
    }

    /// Số nằm trong một tên được tag: "@maily3983", "@ngoc_anh95". "@30" không có chữ nên vẫn là giá.
    /// Giống isMention của public/js/price.js.
    private static func isMention(_ before: String) -> Bool {
        let chunk = before.split(omittingEmptySubsequences: false, whereSeparator: \.isWhitespace).last.map(String.init) ?? ""
        return chunk.hasPrefix("@") && chunk.unicodeScalars.contains { $0.value >= 97 && $0.value <= 122 }
    }

    private static func has(_ re: NSRegularExpression, _ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil
    }

    /// Số ở vị trí `range` của ns là size hoặc số lượng, không phải giá. Giống isSizeOrQty của public/js/price.js.
    private static func isSizeOrQty(_ ns: NSString, _ range: NSRange, rawNum: String, unit: String) -> Bool {
        if !unit.isEmpty { return false }
        let before = ns.substring(to: range.location)
        if has(sizeQtyBefore, before) { return true }
        return has(oneOrTwoDigits, rawNum) && has(qtyAfter, ns.substring(from: range.location + range.length))
            && !has(codeBefore, before)
    }

    private static let enLocale = Locale(identifier: "en")

    static func stripAccents(_ s: String) -> String {
        s.folding(options: .diacriticInsensitive, locale: enLocale)
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "D")
    }

    /// Một số/giá tìm thấy trong bình luận.
    struct Token {
        var range: NSRange
        var code: String
        var price: Int
    }

    /// Trả về giá (đồng) hoặc 0 nếu không có giá.
    static func parse(_ text: String, multiplier: Double = 1000, minPrice: Double = 1, maxPrice: Double = 50_000_000) -> Int {
        tokens(text, multiplier: multiplier, minPrice: minPrice, maxPrice: maxPrice).map(\.price).max() ?? 0
    }

    private static func folded(_ text: String) -> String { stripAccents(text.precomposedStringWithCanonicalMapping.lowercased()) }

    /// Mọi số/giá trong bình luận, theo thứ tự xuất hiện.
    static func tokens(_ text: String, multiplier: Double = 1000, minPrice: Double = 1, maxPrice: Double = 50_000_000) -> [Token] {
        let s = maskPhones(folded(text))
        let ns = s as NSString
        var found: [Token] = []

        for m in regex.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            func group(_ i: Int) -> String {
                let r = m.range(at: i)
                return r.location == NSNotFound ? "" : ns.substring(with: r)
            }
            let rawNum = group(1), unit = group(2), trail = group(3)
            let digitsOnly = rawNum.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: "")
            if digitsOnly.count >= 9 { continue } // số điện thoại / mã đơn
            // Số 0 đứng đầu và từ 4 chữ số là số điện thoại dở dang: "0912".
            if digitsOnly.count >= 4 && digitsOnly.hasPrefix("0") { continue }
            let before = ns.substring(to: m.range.location)
            if isMention(before) { continue }
            let letters = codeLetters(before)
            // Từ hai chữ trở lên dính số 0 đứng đầu là số thứ tự mã hàng, không phải giá: "MH01", "VE01". "B03" vẫn là 3k.
            if letters.count >= 2 && digitsOnly.hasPrefix("0") { continue }
            if isSizeOrQty(ns, m.range, rawNum: rawNum, unit: unit) { continue }
            // Chữ đứng trước một chữ số là số lượng/size, không phải giá: "x2", "s2", "mix2", "x 2".
            if unit.isEmpty && has(oneDigit, rawNum) && (!letters.isEmpty || has(spacedLetterBefore, before)) { continue }

            let isGrouped = grouped.firstMatch(in: rawNum, range: NSRange(location: 0, length: (rawNum as NSString).length)) != nil
            // "2.500k" là 2.500 nghìn; riêng "1.500tr" vẫn đọc là 1,5 triệu.
            let bigUnit = ["tr", "trieu", "cu"].contains(unit)
            let n: Double
            if isGrouped && !bigUnit {
                n = Double(digitsOnly) ?? 0
            } else {
                n = Double(rawNum.replacingOccurrences(of: ",", with: ".")) ?? .nan
            }
            if n.isNaN { continue }

            var v: Double
            switch unit {
            case "k", "nghin", "ngan":
                if !trail.isEmpty { continue }
                v = n * 1000
            case "tr", "trieu", "cu":
                v = n * 1_000_000 + (trail.isEmpty ? 0 : (Double("0." + trail) ?? 0) * 1_000_000)
            default:
                if !trail.isEmpty { continue }
                // Số thuần dưới 10.000 là nghìn: "150" = 150k, "1500" = "1.500" = 1,5 triệu.
                v = n >= 10000 ? n : n * multiplier
            }
            v = v.rounded()
            if v < minPrice || v > maxPrice { continue }
            let rawEnd = m.range.location + m.range.length
            let tail = unit.isEmpty ? codeTail(ns.substring(from: rawEnd)) : ""
            let range = NSRange(location: m.range.location, length: m.range.length + (tail as NSString).length)
            // Chữ dính liền là một phần của mã: "cb200" ghi "CB200", "30l" ghi "30l".
            found.append(Token(range: range, code: letters.uppercased() + rawNum + unit + trail + tail, price: Int(v)))
        }
        return found
    }

    /// Các số đi liền nhau chỉ cách bởi "với", "và", dấu phẩy... ("120 với 180").
    private static let connector = try! NSRegularExpression(
        pattern: #"^\s*(?:[,;+&/-]|va|voi)?\s*(?:ma\s*|l\s*|(?!(?:chot|lay|mua|gia|order|ship)$)[a-z]+)?$"#
    )
    /// Phần đứng trước mã được tô cùng mã: "mã ", "L ", hoặc các chữ dính liền ("m39", "cb200").
    private static let codePrefix = try! NSRegularExpression(
        pattern: #"(?<![a-z\d])(?:ma\s*|l\s*|(?!(?:chot|lay|mua|gia|order|ship)$)[a-z]+)$"#
    )
    /// Phần đứng ngay trước một số và đi cùng số đó, thêm "x " số lượng. Giống CODE_PREFIX của public/js/price.js.
    private static let codeLead = try! NSRegularExpression(
        pattern: #"(?<![a-z\d])(?:ma\s*|[lx]\s*|(?!(?:chot|lay|mua|gia|order|ship)$)[a-z]+)$"#
    )
    /// Chữ nối giữa các mã và số lượng "x2" ngay sau giá ("150kx2"). Giống CODE_FILLERS của public/js/price.js.
    private static let fillers = try! NSRegularExpression(pattern: #"(?<![a-z\d])(?:ma|va|voi|[x×]\s?\d{1,2})(?![a-z\d])|[\s,;+&/.-]"#)

    /// Các mã khách chốt trong 1 bình luận: số có giá lớn nhất và các số nối liền với nó.
    /// Số nhỏ hơn 10k không tính vì thường là số lượng hoặc size ("lấy 2 cái 150").
    static func orderTokens(_ text: String) -> [Token] {
        let all = tokens(text)
        guard let best = all.indices.max(by: { all[$0].price < all[$1].price }) else { return [] }
        let ns = folded(text) as NSString
        func linked(_ a: Token, _ b: Token) -> Bool {
            let start = a.range.location + a.range.length
            let gap = ns.substring(with: NSRange(location: start, length: b.range.location - start))
            return connector.firstMatch(in: gap, range: NSRange(location: 0, length: (gap as NSString).length)) != nil
        }
        var from = best, to = best
        while from > 0, all[from - 1].price >= 10_000, linked(all[from - 1], all[from]) { from -= 1 }
        while to < all.count - 1, all[to + 1].price >= 10_000, linked(all[to], all[to + 1]) { to += 1 }
        return Array(all[from...to])
    }

    /// Bình luận chỉ ghi mã/giá, không có chữ nào khác ("280", "mã 150, 180", "m39", "150kx2").
    static func isOnlyCodes(_ text: String) -> Bool {
        let all = tokens(text)
        guard !all.isEmpty else { return false }
        let ns = folded(text) as NSString
        var rest = ""
        var cursor = 0
        for t in all {
            let gap = ns.substring(with: NSRange(location: cursor, length: t.range.location - cursor))
            rest += codeLead.stringByReplacingMatches(in: gap, range: NSRange(location: 0, length: (gap as NSString).length), withTemplate: "") + " "
            cursor = t.range.location + t.range.length
        }
        rest += ns.substring(from: cursor)
        let left = fillers.stringByReplacingMatches(in: rest, range: NSRange(location: 0, length: (rest as NSString).length), withTemplate: "")
        return left.isEmpty
    }

    struct Segment: Hashable {
        var text: String
        var isCode: Bool
    }

    /// Tách bình luận thành từng từ, phần mã ("Mã 150", "120") đứng riêng để tô nền.
    static func segments(_ text: String) -> [Segment] {
        let original = text.precomposedStringWithCanonicalMapping
        let s = folded(text)
        let words: (String) -> [Segment] = { $0.split(whereSeparator: \.isWhitespace).map { Segment(text: String($0), isCode: false) } }
        // Bỏ dấu làm đổi độ dài (rất hiếm) thì không tô để khỏi tô lệch chữ.
        guard s.utf16.count == original.utf16.count else { return words(original) }
        let ns = s as NSString, source = original as NSString
        var result: [Segment] = []
        var cursor = 0
        for t in orderTokens(text) {
            var start = t.range.location
            let before = ns.substring(with: NSRange(location: cursor, length: start - cursor))
            if let m = codePrefix.firstMatch(in: before, range: NSRange(location: 0, length: (before as NSString).length)) {
                start = cursor + m.range.location
            }
            result += words(source.substring(with: NSRange(location: cursor, length: start - cursor)))
            let end = t.range.location + t.range.length
            result.append(Segment(text: source.substring(with: NSRange(location: start, length: end - start)), isCode: true))
            cursor = end
        }
        return result + words(source.substring(from: cursor))
    }
}

private let groupedNumberLock = NSLock()
private let groupedNumberFormatter: NumberFormatter = {
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.usesGroupingSeparator = true
    f.groupingSeparator = "."
    return f
}()

private func groupedNumber(_ n: Int) -> String {
    groupedNumberLock.lock()
    defer { groupedNumberLock.unlock() }
    return groupedNumberFormatter.string(from: NSNumber(value: n)) ?? "\(n)"
}

/// Dùng trên tem in.
func vnd(_ n: Int) -> String { groupedNumber(n) + "đ" }

/// Dùng trên giao diện: "4.860.000 ₫".
func money(_ n: Int) -> String { groupedNumber(n) + " ₫" }
