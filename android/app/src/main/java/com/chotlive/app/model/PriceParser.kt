package com.chotlive.app.model

import java.text.Normalizer
import kotlin.math.roundToLong

/** Bắt giá từ bình luận (port từ public/js/price.js). "59" -> 59.000, "5k" -> 5.000, "1tr2" -> 1.200.000. */
object PriceParser {
    /** Chữ dính liền trước hoặc sau số vẫn bắt được giá: "l40", "m39", "cb200", "30l", "30d", "30f", "30xl".
     *  Chữ kẹp giữa hai số thì không ("8h30", "1m2", "2kg50").
     *  Giá có thể dính "x" số lượng phía sau: "150kx2", "150x2", "30lx2".
     *  Sau "tr", "triệu", "củ" được cách một dấu cách trước phần lẻ: "1 triệu 2" = 1.200.000,
     *  trừ khi số đó là số lượng hoặc một giá khác ("1tr 2 cái", "1tr 200k"). Giống RE của public/js/price.js. */
    private val regex = Regex(
        """(?<!\d)(?<!\d[a-z]{1,30})(\d{1,3}(?:[.,]\d{3})+|\d+(?:[.,]\d+)?)(?:\s*(k|tr(?:ieu)?|cu|nghin|ngan|vnd|d)(?:(?![a-z])|(?=x\s?\d)))?(?:(?<=tr|ieu|cu)\s(?=\d{1,3}(?!\d)(?![.,]\d)(?!\s*(?:cai|chiec|doi|bo|hop|set|kg|sp|goi|cap|chai|tui|lo|cuon|k|tr|cu|nghin|ngan|d|vnd)(?![a-z]))))?(?:(?:(?<!\s)|(?<=tr\s|ieu\s|cu\s))(\d{1,3}))?(?:(?![a-z]{0,30}\d|[.,]\d)|(?=[a-z]?x\s?\d))"""
    )
    private val grouped = Regex("""^\d{1,3}(?:[.,]\d{3})+$""")
    private val marks = Regex("""\p{Mn}+""")

    /** Số điện thoại Việt Nam (0… hoặc +84…), kể cả viết tách: "0912 345 678", "098.812.3456".
     *  Phải đủ 10-11 số. Giống PHONE_RE của public/js/price.js. */
    private val phone = Regex("""(?<!\d)(?:\+84[\s.-]{0,3}|0)\d{2,3}[\s.-]{0,3}\d{3,4}[\s.-]{0,3}\d{3,4}(?!\d)""")

    /** Số điện thoại gõ thiếu 1-2 số: "0912 345 67", "0912 3456" (đủ 8-9 số). Giống SHORT_PHONE_RE của public/js/price.js. */
    private val shortPhone = Regex("""(?<!\d)0\d{3}(?:[\s.-]{0,3}\d{2,4}){1,2}(?!\d)""")
    /** Ngày tháng, có hoặc không có năm: "29/11/2026", "29/11" không phải giá. Giống DATE_RE của public/js/price.js. */
    private val date = Regex("""(?<!\d)(?:0?[1-9]|[12]\d|3[01])/(?:0?[1-9]|1[0-2])(?:/\d{2,4})?(?!\d)""")

    /** Thay số điện thoại và ngày tháng bằng "#" (giữ nguyên độ dài) để phần bắt giá không đọc nhầm thành giá. */
    private fun maskPhones(s: String): String {
        fun digits(v: String) = v.count { it in '0'..'9' }
        val phones = phone.replace(s) { m ->
            val n = digits(m.value) - (if (m.value.startsWith("+")) 1 else 0)
            if (n == 10 || n == 11) "#".repeat(m.value.length) else m.value
        }
        val short = shortPhone.replace(phones) { m -> if (digits(m.value) >= 8) "#".repeat(m.value.length) else m.value }
        return date.replace(short) { m -> "#".repeat(m.value.length) }
    }

    fun stripAccents(s: String): String =
        marks.replace(Normalizer.normalize(s, Normalizer.Form.NFD), "")
            .replace("đ", "d").replace("Đ", "D")
            .let { Normalizer.normalize(it, Normalizer.Form.NFC) }

    /** Số ngay sau "size", "sz", "sl", "số lượng" và một dấu cách hoặc ":" là size/số lượng: "size 38", "sl: 2".
     *  Viết dính liền ("size38", "sl40") thì là mã như mọi chữ dính số khác. */
    private val sizeQtyBefore = Regex("""(?<![a-z\d])(?:size|sz|sl|so luong)(?:\s*:\s*|\s+)$""")
    /** Số 1-2 chữ số ngay trước "cái", "đôi", "kg"... là số lượng/cân nặng: "lấy 2 cái", "50 kg". */
    private val qtyAfter = Regex("""^\s*(?:cai|chiec|doi|bo|hop|set|kg|sp|goi|cap|chai|tui|lo|cuon)(?![a-z\d])""")
    /** Có "mã" đứng trước thì vẫn là mã: "mã 99 bộ đồ". */
    private val codeBefore = Regex("""(?<![a-z\d])ma\s*$""")
    private val oneOrTwoDigits = Regex("""^\d{1,2}$""")
    /** Một chữ cái đứng riêng, cách một dấu cách trước số: "x 2", "s 2". "mã 5" không tính. */
    private val spacedLetterBefore = Regex("""(?<![a-z\d])[a-z]\s$""")

    /** Chữ dính liền trước số mà không thuộc mã: "chốt150" đọc như "chốt 150". Giống NOT_CODE_WORD của public/js/price.js. */
    private val notCodeWords = setOf("ma", "chot", "lay", "mua", "gia", "order", "ship")
    /** Chữ dính liền sau số mà không thuộc mã (câu hỏi, tiếng đệm, đơn vị đếm). Giống NOT_CODE_TAIL của public/js/price.js. */
    private val notCodeTails = setOf(
        "khong", "ko", "sao", "bn", "gi", "vay", "ha", "nha", "nhe", "shop", "oi",
        "cai", "chiec", "doi", "bo", "hop", "set", "kg", "sp", "goi", "cap", "chai", "tui", "lo", "cuon",
    )
    private val timesAfter = Regex("""^x\s?\d""")
    private val letterTimesAfter = Regex("""^[a-z]x\s?\d""")

    /** Các chữ dính liền ngay trước cuối `before` và thuộc mã: "cb" trong "chốt cb|200". Không có thì "".
     *  Giống codeLetters của public/js/price.js. */
    private fun codeLetters(before: String): String {
        val word = before.takeLastWhile { it in 'a'..'z' }
        return if (word in notCodeWords) "" else word
    }

    /** Các chữ dính liền ngay ở đầu `after` và thuộc mã/đuôi giá: "l" trong "30|l", "f" trong "30|f".
     *  Giống codeTail của public/js/price.js. */
    private fun codeTail(after: String): String {
        if (timesAfter.containsMatchIn(after)) return ""
        if (letterTimesAfter.containsMatchIn(after)) return after.substring(0, 1)
        val word = after.takeWhile { it in 'a'..'z' }
        if (word.isEmpty()) return ""
        if (word.length < after.length && after[word.length] in '0'..'9') return ""
        return if (word in notCodeTails) "" else word
    }

    /** Số nằm trong một tên được tag: "@maily3983", "@ngoc_anh95". "@30" không có chữ nên vẫn là giá.
     *  Giống isMention của public/js/price.js. */
    private fun isMention(before: String): Boolean {
        val chunk = before.takeLastWhile { !it.isWhitespace() }
        return chunk.startsWith("@") && chunk.any { it in 'a'..'z' }
    }

    /** Số ở vị trí [start, end) của s là size hoặc số lượng, không phải giá. Giống isSizeOrQty của public/js/price.js. */
    private fun isSizeOrQty(s: String, start: Int, end: Int, rawNum: String, unit: String): Boolean {
        if (unit.isNotEmpty()) return false
        val before = s.substring(0, start)
        if (sizeQtyBefore.containsMatchIn(before)) return true
        return oneOrTwoDigits.matches(rawNum) && qtyAfter.containsMatchIn(s.substring(end)) && !codeBefore.containsMatchIn(before)
    }

    /** Một số/giá tìm thấy trong bình luận. `start`/`end` là vị trí trong chuỗi đã bỏ dấu. */
    data class Token(val start: Int, val end: Int, val code: String, val price: Int)

    /** Trả về giá (đồng) hoặc 0 nếu không có giá. */
    fun parse(text: String): Int = tokens(text).maxOfOrNull { it.price } ?: 0

    private fun folded(text: String): String =
        stripAccents(Normalizer.normalize(text, Normalizer.Form.NFC).lowercase())

    /** Mọi số/giá trong bình luận, theo thứ tự xuất hiện. */
    fun tokens(text: String, multiplier: Double = 1000.0, minPrice: Double = 1.0, maxPrice: Double = 50_000_000.0): List<Token> {
        val s = maskPhones(folded(text))
        val found = mutableListOf<Token>()
        for (m in regex.findAll(s)) {
            val rawNum = m.groupValues[1]
            val unit = m.groupValues[2]
            val trail = m.groupValues[3]
            val digitsOnly = rawNum.replace(".", "").replace(",", "")
            if (digitsOnly.length >= 9) continue // số điện thoại / mã đơn
            // Số 0 đứng đầu và từ 4 chữ số là số điện thoại dở dang: "0912".
            if (digitsOnly.length >= 4 && digitsOnly.startsWith("0")) continue
            val before = s.substring(0, m.range.first)
            if (isMention(before)) continue
            val letters = codeLetters(before)
            // Từ hai chữ trở lên dính số 0 đứng đầu là số thứ tự mã hàng, không phải giá: "MH01", "VE01". "B03" vẫn là 3k.
            if (letters.length >= 2 && digitsOnly.startsWith("0")) continue
            if (isSizeOrQty(s, m.range.first, m.range.last + 1, rawNum, unit)) continue
            // Chữ đứng trước một chữ số là số lượng/size, không phải giá: "x2", "s2", "mix2", "x 2".
            if (unit.isEmpty() && rawNum.length == 1 && (letters.isNotEmpty() || spacedLetterBefore.containsMatchIn(before))) continue

            val isGrouped = grouped.matches(rawNum)
            // "2.500k" là 2.500 nghìn; riêng "1.500tr" vẫn đọc là 1,5 triệu.
            val bigUnit = unit in setOf("tr", "trieu", "cu")
            val n: Double = if (isGrouped && !bigUnit) {
                digitsOnly.toDoubleOrNull() ?: 0.0
            } else {
                rawNum.replace(",", ".").toDoubleOrNull() ?: Double.NaN
            }
            if (n.isNaN()) continue

            var v: Double = when (unit) {
                "k", "nghin", "ngan" -> {
                    if (trail.isNotEmpty()) continue
                    n * 1000
                }
                "tr", "trieu", "cu" ->
                    n * 1_000_000 + (if (trail.isEmpty()) 0.0 else ("0.$trail".toDoubleOrNull() ?: 0.0) * 1_000_000)
                else -> {
                    if (trail.isNotEmpty()) continue
                    // Số thuần dưới 10.000 là nghìn: "150" = 150k, "1500" = "1.500" = 1,5 triệu.
                    if (n >= 10000) n else n * multiplier
                }
            }
            v = Math.round(v).toDouble()
            if (v < minPrice || v > maxPrice) continue
            val rawEnd = m.range.last + 1
            val tail = if (unit.isEmpty()) codeTail(s.substring(rawEnd)) else ""
            // Chữ dính liền là một phần của mã: "cb200" ghi "CB200", "30l" ghi "30l".
            found.add(Token(m.range.first, rawEnd + tail.length, letters.uppercase() + rawNum + unit + trail + tail, v.roundToLong().toInt()))
        }
        return found
    }

    /** Các số đi liền nhau chỉ cách bởi "với", "và", dấu phẩy... ("120 với 180"). */
    private val connector = Regex("""^\s*(?:[,;+&/-]|va|voi)?\s*(?:ma\s*|l\s*|(?!(?:chot|lay|mua|gia|order|ship)$)[a-z]+)?$""")
    /** Phần đứng trước mã được tô cùng mã: "mã ", "L ", hoặc các chữ dính liền ("m39", "cb200"). */
    private val codePrefix = Regex("""(?<![a-z\d])(?:ma\s*|l\s*|(?!(?:chot|lay|mua|gia|order|ship)$)[a-z]+)$""")
    /** Phần đứng ngay trước một số và đi cùng số đó, thêm "x " số lượng. Giống CODE_PREFIX của public/js/price.js. */
    private val codeLead = Regex("""(?<![a-z\d])(?:ma\s*|[lx]\s*|(?!(?:chot|lay|mua|gia|order|ship)$)[a-z]+)$""")
    /** Chữ nối giữa các mã và số lượng "x2" ngay sau giá ("150kx2"). Giống CODE_FILLERS của public/js/price.js. */
    private val fillers = Regex("""(?<![a-z\d])(?:ma|va|voi|[x×]\s?\d{1,2})(?![a-z\d])|[\s,;+&/.-]""")

    /** Các mã khách chốt trong 1 bình luận: số có giá lớn nhất và các số nối liền với nó.
     *  Số nhỏ hơn 10k không tính vì thường là số lượng hoặc size ("lấy 2 cái 150"). */
    fun orderTokens(text: String): List<Token> {
        val all = tokens(text)
        if (all.isEmpty()) return emptyList()
        val best = all.indices.maxByOrNull { all[it].price } ?: return emptyList()
        val s = folded(text)
        fun linked(a: Token, b: Token): Boolean = connector.matches(s.substring(a.end, b.start))
        var from = best
        var to = best
        while (from > 0 && all[from - 1].price >= 10_000 && linked(all[from - 1], all[from])) from--
        while (to < all.size - 1 && all[to + 1].price >= 10_000 && linked(all[to], all[to + 1])) to++
        return all.subList(from, to + 1).toList()
    }

    /** Bình luận chỉ ghi mã/giá, không có chữ nào khác ("280", "mã 150, 180", "m39", "150kx2"). */
    fun isOnlyCodes(text: String): Boolean {
        val all = tokens(text)
        if (all.isEmpty()) return false
        val s = folded(text)
        val rest = StringBuilder()
        var cursor = 0
        for (t in all) {
            rest.append(codeLead.replace(s.substring(cursor, t.start), "")).append(' ')
            cursor = t.end
        }
        rest.append(s.substring(cursor))
        return fillers.replace(rest, "").isEmpty()
    }

    data class Segment(val text: String, val isCode: Boolean)

    /** Tách bình luận thành từng từ, phần mã ("Mã 150", "120") đứng riêng để tô nền. */
    fun segments(text: String): List<Segment> {
        val original = Normalizer.normalize(text, Normalizer.Form.NFC)
        val s = folded(text)
        fun words(x: String) = x.split(Regex("\\s+")).filter { it.isNotEmpty() }.map { Segment(it, false) }
        // Bỏ dấu làm đổi độ dài (rất hiếm) thì không tô để khỏi tô lệch chữ.
        if (s.length != original.length) return words(original)
        val result = mutableListOf<Segment>()
        var cursor = 0
        for (t in orderTokens(text)) {
            var start = t.start
            val before = s.substring(cursor, start)
            codePrefix.find(before)?.let { start = cursor + it.range.first }
            result += words(original.substring(cursor, start))
            result += Segment(original.substring(start, t.end), true)
            cursor = t.end
        }
        return result + words(original.substring(cursor))
    }
}

/** "419.000": số tiền không kèm đơn vị (dùng trong ô nhập). */
fun groupedNumber(n: Int): String {
    val neg = n < 0
    val digits = kotlin.math.abs(n.toLong()).toString()
    val sb = StringBuilder()
    digits.forEachIndexed { i, c ->
        if (i > 0 && (digits.length - i) % 3 == 0) sb.append('.')
        sb.append(c)
    }
    return (if (neg) "-" else "") + sb
}

/** Dùng trên tem in. */
fun vnd(n: Int): String = groupedNumber(n) + "đ"

/** Dùng trên giao diện: "4.860.000 ₫". */
fun money(n: Int): String = groupedNumber(n) + " ₫"
