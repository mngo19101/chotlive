package com.chotlive.app.model

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull

/** Dịch vụ cộng thêm và ghi chú vận đơn chọn ở bảng Duyệt đơn, làm giống trang tạo đơn viettelpost.vn. */
object VtpExtras {
    data class Service(val code: String, val name: String)

    /**
     * Đúng 11 dịch vụ trang tạo đơn viettelpost.vn cho shop tick, cùng thứ tự với app Viettel Post.
     * Cùng danh sách với máy chủ (VTP_EXTRAS trong public/js/vtp-export.js); mã ngoài danh sách bị bỏ.
     */
    val all = listOf(
        Service("GBH", "Khai giá"),
        Service("GBP", "Báo phát"),
        Service("GDK", "Đồng kiểm"),
        Service("GG1P", "Giao một phần"),
        Service("GGC", "Gia cố hàng hóa"),
        Service("GGDH", "Đổi hàng"),
        Service("GST", "Giao hàng đặc thù"),
        Service("GTT", "Phát tận tay"),
        Service("PTTX", "Phát tận tay xác thực"),
        Service("SMS", "SMS thông báo đơn hàng"),
        Service("ZNS", "Zalo thông báo đơn hàng"),
    )

    fun name(code: String): String = all.firstOrNull { it.code == code }?.name ?: code

    /** "sms, GBH,xyz" → ["GBH", "SMS"]: chỉ mã trong danh sách, không trùng, theo thứ tự danh sách. */
    fun clean(raw: String?): List<String> {
        val picked = (raw ?: "").split(",").map { it.trim().uppercase() }.toSet()
        return all.map { it.code }.filter { picked.contains(it) }
    }

    fun clean(codes: List<String>): List<String> = clean(codes.joinToString(","))

    /** Chuỗi lưu vào đơn và gửi Viettel Post; null khi không chọn gì. */
    fun joined(codes: List<String>): String? = clean(codes).ifEmpty { null }?.joinToString(",")

    /** "Khai giá · Đồng kiểm · SMS" */
    fun names(codes: List<String>): String =
        clean(codes).joinToString(" · ") { if (it == "SMS") "SMS" else if (it == "ZNS") "Zalo" else name(it) }

    // MARK: - Mặc định cho đơn sau

    /** Bật "Mặc định chọn cho các đơn tiếp theo": đơn chưa duyệt lần nào được tick sẵn đúng các dịch vụ này. */
    const val REMEMBER_KEY = "vtpExtrasRemember"
    const val DEFAULT_KEY = "vtpExtrasDefault"
    const val NOTE_REMEMBER_KEY = "vtpNoteRemember"
    const val NOTE_DEFAULT_KEY = "vtpNoteDefault"

    // MARK: - Ghi chú

    /** 5 ghi chú mẫu Viettel Post cho mọi tài khoản; dùng khi chưa đăng nhập phần 2 nên chưa đọc được mẫu của tài khoản. */
    val defaultTemplates = listOf(
        "Giao hàng một phần, nhận lại sản phẩm từ khách",
        "Hàng dễ vỡ, vui lòng nhẹ tay",
        "Gọi điện cho khách trước khi giao",
        "Giao hàng vào giờ hành chính",
        "Cho khách xem hàng",
    )

    /** Mẫu đọc được lần gần nhất từ tài khoản Viettel Post (phần 2), để lần sau mở bảng có ngay. */
    const val TEMPLATES_KEY = "vtpNoteTemplates"
    /** Viettel Post nối các mẫu đã chọn bằng "; " vào ô ghi chú. */
    const val SEPARATOR = "; "
    /** Viettel Post giới hạn ghi chú 150 BYTE (chữ có dấu tốn 2-3 byte), giống VtpDraftBody.clip. */
    const val MAX_NOTE_BYTES = 150

    fun bytes(s: String): Int = s.toByteArray(Charsets.UTF_8).size

    private val spaces = Regex("\\s+")

    fun cleanText(s: String): String = s.trim().split(spaces).filter { it.isNotEmpty() }.joinToString(" ")

    /** Mẫu đã tick (theo thứ tự danh sách mẫu) rồi tới nội dung tự gõ, nối bằng "; ". */
    fun compose(picks: List<String>, templates: List<String>, other: String): String {
        val chosen = templates.filter { picks.contains(it) } + picks.filter { !templates.contains(it) }
        val parts = chosen.map { cleanText(it) } + cleanText(other)
        return parts.filter { it.isNotEmpty() }.joinToString(SEPARATOR)
    }

    /** Tách ghi chú đã lưu: phần nào trùng một mẫu là mẫu đã tick, còn lại là nội dung khác. */
    fun split(note: String, templates: List<String>): Pair<List<String>, String> {
        val parts = note.split(";").map { cleanText(it) }.filter { it.isNotEmpty() }
        val keys = LinkedHashMap<String, String>()
        for (t in templates) keys.putIfAbsent(cleanText(t).lowercase(), t)
        val picks = mutableListOf<String>()
        val rest = mutableListOf<String>()
        for (p in parts) {
            val t = keys[p.lowercase()]
            if (t != null && !picks.contains(t)) picks.add(t) else rest.add(p)
        }
        return picks to rest.joinToString(SEPARATOR)
    }

    private fun str(e: JsonElement?): String? = (e as? JsonPrimitive)?.contentOrNull

    private fun bool(e: JsonElement?): Boolean {
        val p = e as? JsonPrimitive ?: return false
        p.booleanOrNull?.let { return it }
        return p.contentOrNull == "1" || p.contentOrNull.equals("true", true)
    }

    /** Đọc danh sách mẫu từ trả lời GET /api/user-notes/v1: [{ note, selected }] trong `data`. */
    fun parseTemplates(json: JsonElement?): Pair<List<String>, List<String>>? {
        val d = json as? JsonObject ?: return null
        if (bool(d["error"])) return null
        val arr = d["data"] as? JsonArray ?: return null
        val list = mutableListOf<String>()
        val selected = mutableListOf<String>()
        for (raw in arr) {
            val item = raw as? JsonObject ?: continue
            if (bool(item["deleted"])) continue
            val t = cleanText(str(item["note"]) ?: "")
            if (t.isEmpty() || list.contains(t)) continue
            list.add(t)
            if (bool(item["selected"])) selected.add(t)
        }
        return list to selected
    }
}

/**
 * "Tính chất hàng hóa đặc biệt" ở bảng Duyệt đơn, đúng 4 ô trên trang tạo đơn viettelpost.vn (kiểm 29/11/2026).
 *
 * Trang web gửi các mã này trong trường riêng ORDER_TYPE_ADD (nháp đẩy từ máy, VtpDraftBody); API đối tác
 * (phần 1, máy chủ) nhận chúng trong ORDER_SERVICE_ADD cùng dịch vụ cộng thêm, cước khớp web từng đồng.
 * Phụ phí tính theo cước/giá trị từng đơn, nên giá luôn lấy từ Viettel Post, không ghi cứng ở đây.
 */
object VtpSpecial {
    /** `hint`: lời giải thích dưới tên (giống chú thích trên web), rỗng khi không có. */
    data class Item(val code: String, val name: String, val hint: String)

    /** Cùng thứ tự với trang web. Cùng danh sách với máy chủ (VTP_SPECIAL trong public/js/vtp-export.js). */
    val all = listOf(
        Item("HGC", "Giá trị cao", "Bắt buộc khi giá trị hàng hoặc thu hộ từ 3.000.000đ"),
        Item("PQKQT", "Hàng quá khổ, quá tải", "Từ 100kg hoặc một cạnh từ 1,5m"),
        Item("PDVCL", "Hàng dễ vỡ, chất lỏng", ""),
        Item("PDK", "Hàng gửi có điều kiện", "Pin, hoá chất, động vật sống…"),
    )

    /** Ngưỡng Viettel Post tự tick và khoá ô (trả lỗi tính cước nếu thiếu): kiểm trực tiếp trên viettelpost.vn. */
    const val HIGH_VALUE = 3_000_000
    const val HEAVY_G = 100_000
    const val LONG_SIDE_CM = 150

    fun name(code: String): String = all.firstOrNull { it.code == code }?.name ?: code

    /** "pdvcl, HGC,xyz" → ["HGC", "PDVCL"]: chỉ mã trong danh sách, không trùng, theo thứ tự danh sách. */
    fun clean(raw: String?): List<String> {
        val picked = (raw ?: "").split(",").map { it.trim().uppercase() }.toSet()
        return all.map { it.code }.filter { picked.contains(it) }
    }

    fun clean(codes: List<String>): List<String> = clean(codes.joinToString(","))

    /** Chuỗi lưu vào đơn; null khi không chọn gì. */
    fun joined(codes: List<String>): String? = clean(codes).ifEmpty { null }?.joinToString(",")

    /**
     * Mã Viettel Post bắt buộc với đơn này (web tick sẵn và không cho bỏ):
     * giá trị hàng hoặc thu hộ từ 3 triệu → HGC; nặng từ 100kg hoặc một cạnh từ 150cm → PQKQT.
     */
    fun required(goods: Int, cod: Int, weightG: Int, size: Triple<Int, Int, Int>?): List<String> {
        val out = mutableListOf<String>()
        if (goods >= HIGH_VALUE || cod >= HIGH_VALUE) out.add("HGC")
        val long = size?.let { maxOf(it.first, it.second, it.third) >= LONG_SIDE_CM } ?: false
        if (weightG >= HEAVY_G || long) out.add("PQKQT")
        return out
    }

    /** "Giá trị cao · Hàng dễ vỡ, chất lỏng" */
    fun names(codes: List<String>): String = clean(codes).joinToString(" · ") { name(it) }
}
