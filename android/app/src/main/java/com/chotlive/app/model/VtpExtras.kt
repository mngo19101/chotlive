package com.chotlive.app.model

import com.chotlive.app.net.VtpJ
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/** Dịch vụ cộng thêm và ghi chú vận đơn chọn ở bảng Duyệt đơn, làm giống trang tạo đơn viettelpost.vn. Giống VtpExtras.swift. */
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
    fun joined(codes: List<String>): String? = clean(codes).takeIf { it.isNotEmpty() }?.joinToString(",")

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

    private val spaces = Regex("(?U)\\s+")

    fun cleanText(s: String): String = s.split(spaces).filter { it.isNotEmpty() }.joinToString(" ")

    /** Mẫu đã tick (theo thứ tự danh sách mẫu) rồi tới nội dung tự gõ, nối bằng "; ". */
    fun compose(picks: List<String>, templates: List<String>, other: String): String {
        val chosen = templates.filter { picks.contains(it) } + picks.filter { !templates.contains(it) }
        val parts = chosen.map(::cleanText) + cleanText(other)
        return parts.filter { it.isNotEmpty() }.joinToString(SEPARATOR)
    }

    /** Tách ghi chú đã lưu: phần nào trùng một mẫu là mẫu đã tick, còn lại là nội dung khác. */
    fun split(note: String, templates: List<String>): Pair<List<String>, String> {
        val parts = note.split(";").map(::cleanText).filter { it.isNotEmpty() }
        val keys = LinkedHashMap<String, String>()
        for (t in templates) keys.putIfAbsent(cleanText(t).lowercase(), t)
        val picks = mutableListOf<String>()
        val rest = mutableListOf<String>()
        for (p in parts) {
            val t = keys[p.lowercase()]
            if (t != null && !picks.contains(t)) picks += t else rest += p
        }
        return picks to rest.joinToString(SEPARATOR)
    }

    /** Nối các phần ghi chú bằng "; ", bỏ phần trống và phần trùng (không phân biệt hoa thường). */
    fun joinNote(parts: List<String>): String {
        val out = mutableListOf<String>()
        for (p in parts.flatMap { it.split(";") }.map(::cleanText)) {
            if (p.isNotEmpty() && out.none { it.lowercase() == p.lowercase() }) out += p
        }
        return out.joinToString(SEPARATOR)
    }

    /** Ghi chú nhớ làm mặc định cho đơn sau: bỏ phần là ghi chú giao hàng riêng của khách này. */
    fun rememberedNote(note: String, customerNote: String): String {
        val own = cleanText(customerNote).lowercase()
        return note.split(";").map(::cleanText)
            .filter { it.isNotEmpty() && (own.isEmpty() || it.lowercase() != own) }
            .joinToString(SEPARATOR)
    }

    /** Đọc danh sách mẫu từ trả lời GET /api/user-notes/v1: [{ note, selected }] trong `data`. */
    fun parseTemplates(json: JsonElement?): Pair<List<String>, List<String>>? {
        val d = json as? JsonObject ?: return null
        if (VtpJ.bool(d["error"])) return null
        val arr = d["data"] as? JsonArray ?: return null
        val list = mutableListOf<String>()
        val selected = mutableListOf<String>()
        for (e in arr) {
            val item = e as? JsonObject ?: continue
            if (VtpJ.bool(item["deleted"])) continue
            val t = cleanText(VtpJ.str(item["note"]) ?: "")
            if (t.isEmpty() || list.contains(t)) continue
            list += t
            if (VtpJ.bool(item["selected"])) selected += t
        }
        return list to selected
    }
}
