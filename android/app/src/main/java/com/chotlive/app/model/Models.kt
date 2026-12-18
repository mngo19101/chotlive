package com.chotlive.app.model

import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime

/** Đồng hồ của app (mili giây). */
object Clock {
    val now: Long get() = System.currentTimeMillis()
    val zone: ZoneId get() = ZoneId.systemDefault()

    fun date(ms: Long): ZonedDateTime = Instant.ofEpochMilli(ms).atZone(zone)
    fun day(ms: Long): LocalDate = date(ms).toLocalDate()
    fun today(): LocalDate = day(now)
    fun startOfDay(d: LocalDate): Long = d.atStartOfDay(zone).toInstant().toEpochMilli()
    fun isToday(ms: Long) = day(ms) == today()
    fun isYesterday(ms: Long) = day(ms) == today().minusDays(1)
    fun minuteOfDay(ms: Long): Int = date(ms).let { it.hour * 60 + it.minute }
}

@Serializable
data class LiveComment(
    val id: String,
    val uniqueId: String = "",
    val userId: String = "",
    val nickname: String = "",
    val text: String = "",
    val ts: Long = 0,
    val price: Int = 0,
    val printed: Boolean = false,
    val sessionId: String? = null,
)

/** Một phiên live đã ghi lại (từ lúc kết nối tới lúc ngắt). */
@Serializable
data class LiveSession(
    val id: String,
    val tiktok: String = "",
    val start: Long = 0,
    val end: Long? = null,
    val commentCount: Int = 0,
    val lastActivity: Long? = null,
) {
    val isLive: Boolean get() = end == null

    val title: String
        get() = when (Clock.date(start).hour) {
            in 5 until 11 -> "Phiên sáng"
            in 11 until 14 -> "Phiên trưa"
            in 14 until 18 -> "Phiên chiều"
            else -> "Phiên tối"
        }

    val duration: String
        get() {
            val mins = maxOf(((end ?: Clock.now) - start) / 60000, 0).toInt()
            return if (mins >= 60) "${mins / 60}g ${mins % 60}p" else "${mins}p"
        }
}

@Serializable
data class OrderItem(
    val id: String,          // = id bình luận
    val comment: String = "",
    val price: Int = 0,
    val ts: Long = 0,
    val printed: Boolean = false,
    val delivered: Boolean = false,
    val shipping: Boolean = false,
    val qty: Int = 1,
    /** Phiên live mà món này được chốt. */
    val sessionId: String? = null,
    /** Các món cùng groupId của 1 khách gộp thành 1 đơn. null = gộp theo ngày (dữ liệu cũ). */
    val groupId: String? = null,
    /** Mã sản phẩm. null = dữ liệu cũ, lấy từ nội dung bình luận. */
    val code: String? = null,
    /** Bình luận sinh ra món này (1 bình luận có thể chốt nhiều mã). */
    val commentId: String? = null,
    /** Thông tin giao Viettel Post của đơn chứa món này (giống `order.ship` của web); các món cùng đơn giữ cùng giá trị. */
    val ship: ShipInfo? = null,
    /** Mã đơn do server cấp ("HD26110901"), ghi vào cột mã đơn của file Viettel Post. */
    val orderCode: String? = null,
) {
    val lineTotal: Int get() = price * maxOf(qty, 1)

    /** Mã để hiển thị và sửa. */
    val codeText: String get() = code ?: PriceParser.orderTokens(comment).firstOrNull()?.code ?: comment

    /** "Mã 150"; bình luận không có mã thì giữ nguyên nội dung bình luận. */
    val productLabel: String
        get() {
            val c = codeText
            return if (c == comment && c.contains(" ")) c else "Mã $c"
        }

    /** Nội dung in trên tem: bình luận chốt nhiều mã thì mỗi tem chỉ ghi mã của tem đó. */
    val ticketText: String
        get() = if (comment.isEmpty() || PriceParser.orderTokens(comment).size > 1) productLabel else comment
}

/**
 * Thông tin giao của đơn, cùng JSON với `order.ship` trên web (public/js/vtp-export.js):
 * state ask | hold | ready | exported; pay cod | paid; payer receiver | sender;
 * deposit, shipFee, codOverride, goodsOverride (đồng), weightG (gram), exportedAt (mili giây).
 * Trường rỗng không gửi lên; máy chủ coi trường thiếu là đã bỏ (ví dụ COD nhập tay).
 */
@Serializable
data class ShipInfo(
    val state: String? = null,
    val pay: String? = null,
    val payer: String? = null,
    val deposit: Int? = null,
    val shipFee: Int? = null,
    val codOverride: Int? = null,
    /** Giá trị đơn hàng nhập tay ở bảng Duyệt đơn, thay tổng tiền các đơn (giá trị hàng khai Viettel Post). */
    val goodsOverride: Int? = null,
    val weightG: Int? = null,
    val exportedAt: Long? = null,
    val batchId: String? = null,
    /** Lúc đơn vào Chờ gửi (duyệt, hoàn tác xuất, huỷ vận đơn), mili giây: Chờ gửi xếp đơn mới duyệt lên đầu. */
    val readyAt: Long? = null,
    /** Kích thước kiện (cm), bắt buộc khi nặng từ 10kg. */
    val lengthCm: Int? = null,
    val widthCm: Int? = null,
    val heightCm: Int? = null,
    /** Tên hàng hoá nhập ở bảng Duyệt đơn, chỉ dùng khi tên hàng mặc định trong cài đặt Máy in để trống. */
    val goodsName: String? = null,
    /** Dịch vụ cộng thêm chọn ở bảng Duyệt đơn, mã cách nhau dấu phẩy ("GBH,GDK"); null là không chọn. */
    val extras: String? = null,
    /**
     * Tính chất hàng hóa đặc biệt shop tick ở bảng Duyệt đơn ("HGC,PDVCL", VtpSpecial); null là không tick.
     * Mã Viettel Post bắt buộc (giá trị cao, quá khổ) không lưu ở đây, Vtp.summarize tự thêm theo đơn.
     */
    val special: String? = null,
    /** Ghi chú vận đơn chọn/gõ ở bảng Duyệt đơn (mẫu + nội dung khác); null là dùng ghi chú giao hàng của khách. */
    val orderNote: String? = null,
    // Vận đơn Viettel Post tạo qua API: máy chủ ghi, app chỉ đọc (gửi lên máy chủ cũng bỏ qua).
    val vtpCode: String? = null,
    /** Mã vận đơn đã huỷ, để tra lại; đơn về Chờ gửi. */
    val vtpOldCode: String? = null,
    val vtpFee: Int? = null,
    /** Tiền thu hộ và giá trị hàng máy chủ đã gửi Viettel Post lúc tạo; null với vận đơn tạo trước khi máy chủ lưu. */
    val vtpCod: Int? = null,
    val vtpGoods: Int? = null,
    val vtpService: String? = null,
    val vtpStatus: Int? = null,
    val vtpStatusName: String? = null,
    val vtpStatusAt: Long? = null,
    /** created | moving | delivered | cancelled | returned | attention */
    val vtpKind: String? = null,
    val vtpNote: String? = null,
    /** Lý do Viettel Post từ chối lần tạo vận đơn gần nhất. */
    val vtpError: String? = null,
    val vtpErrorAt: Long? = null,
    /** Đơn "chưa rõ vận đơn": mã Viettel Post vừa báo qua webhook mà chưa đơn nào nhận (máy chủ gợi ý, shop xác nhận). */
    val vtpHint: String? = null,
    val vtpHintCod: Int? = null,
    /** Bưu cục / nơi hàng đang ở theo bản tin gần nhất có ghi nơi. */
    val vtpLocation: String? = null,
    /** Bưu tá Viettel Post báo kèm chặng gần nhất (đi lấy hoặc đi giao) và mã chặng đó. */
    val vtpCourier: String? = null,
    val vtpCourierPhone: String? = null,
    val vtpCourierStatus: Int? = null,
    // Nháp Viettel Post do app đẩy từ máy (VtpDraftClient). App ghi, máy chủ chỉ lưu và đồng bộ.
    // Phải có ở đây: thiếu thì sửa đơn trên Android sẽ gửi ship không có các trường này và máy chủ xoá nhãn nháp
    // do iPhone đẩy.
    /** Mã nháp Viettel Post cấp (ORDER_NUMBER). Mọi đơn của khách trong cùng nháp mang cùng mã. */
    val draftCode: String? = null,
    val draftAt: Long? = null,
    /** Băm nội dung đã đẩy (VtpDraftBody.hash): khác bản hiện tại là nháp trên Viettel Post đã cũ. */
    val draftHash: String? = null,
    /** Tài khoản Viettel Post đã đẩy, đã che (0987 *** 321). */
    val draftAccount: String? = null,
    val draftError: String? = null,
    val draftErrorAt: Long? = null,
)

enum class OrderStatus(val label: String) {
    NEW("Đơn mới"), PRINTED("Đã in"), SHIPPING("Đang giao"), DELIVERED("Đã giao")
}

/** Đơn hàng = các món của 1 khách trong 1 phiên live (hoặc 1 đơn tạo tay). */
data class Order(val key: String, val customer: Customer, val items: List<OrderItem>) {
    val id: String get() = customer.id + "|" + key
    val total: Int get() = items.sumOf { it.lineTotal }
    val productCount: Int get() = items.sumOf { maxOf(it.qty, 1) }
    /** Số món chưa có giá (0 ₫): đơn báo đỏ, tổng tiền chưa đủ. */
    val unpricedCount: Int get() = items.count { it.price <= 0 }
    val lastTs: Long get() = items.maxOfOrNull { it.ts } ?: 0
    val firstTs: Long get() = items.minOfOrNull { it.ts } ?: 0
    val isPrinted: Boolean get() = items.isNotEmpty() && items.all { it.printed }
    /** Món thêm sau khi duyệt chưa có `ship`: lấy theo món đã có. */
    val ship: ShipInfo? get() = items.firstOrNull { it.ship != null }?.ship
    val code: String? get() = items.firstNotNullOfOrNull { it.orderCode }

    val status: OrderStatus
        get() {
            if (items.isEmpty()) return OrderStatus.NEW
            if (items.all { it.delivered }) return OrderStatus.DELIVERED
            if (items.all { it.shipping || it.delivered }) return OrderStatus.SHIPPING
            if (items.all { it.printed }) return OrderStatus.PRINTED
            return OrderStatus.NEW
        }
}

@Serializable
data class DeliveryAddress(
    val receiver: String = "",
    val phone: String = "",
    val street: String = "",
    val region: String = "",
    val note: String = "",
) {
    fun hasNote(option: String) = noteParts(note).any { it.equals(option, ignoreCase = true) }

    /** Bật / tắt một lựa chọn; ghi chú khác đã có trong dữ liệu vẫn được giữ. */
    fun toggleNote(option: String): DeliveryAddress {
        val parts = noteParts(note)
        val isOption = { p: String -> noteOptions.any { it.equals(p, ignoreCase = true) } }
        val chosen = noteOptions.filter { o -> parts.any { it.equals(o, ignoreCase = true) } }.toMutableList()
        if (chosen.contains(option)) chosen.remove(option) else chosen.add(option)
        val all = noteOptions.filter { chosen.contains(it) } + parts.filter { !isOption(it) }
        val result = all.mapIndexed { i, p ->
            if (i > 0 && isOption(p) && p.isNotEmpty()) p.first().lowercase() + p.drop(1) else p
        }
        return copy(note = result.joinToString(", "))
    }

    companion object {
        val noteOptions = listOf("Giao giờ hành chính", "Gọi trước khi giao", "Cho xem hàng")
        private fun noteParts(note: String) = note.split(",").map { it.trim() }.filter { it.isNotEmpty() }
    }
}

@Serializable
data class Customer(
    val id: String,          // uniqueId viết thường (hoặc userId)
    val uniqueId: String = "",
    val userId: String = "",
    val nickname: String = "",
    val items: List<OrderItem> = emptyList(),
    val address: DeliveryAddress? = null,
    /**
     * Nhãn shop chọn tay trong Hồ sơ khách ("new", "old", "big"). null hoặc "" là tự tính như cũ.
     * Gửi "" (không để null) khi về Tự động để server xoá nhãn cũ.
     */
    val label: String? = null,
    /** Shop đánh dấu khách bom hàng: nhãn "Bom hàng" hiện cạnh tên khi khách bình luận. */
    val bom: Boolean? = null,
    /** null khi máy chủ cũ chưa hỗ trợ, false khi shop chủ động gỡ nhãn. */
    val chotDao: Boolean? = null,
) {
    val total: Int get() = items.sumOf { it.lineTotal }
    val lastTs: Long get() = items.maxOfOrNull { it.ts } ?: 0
    val firstTs: Long get() = items.minOfOrNull { it.ts } ?: 0
    val itemsToday: List<OrderItem> get() = items.filter { Clock.isToday(it.ts) }
    val isNewToday: Boolean get() = items.isNotEmpty() && Clock.isToday(firstTs)
    val isBigSpender: Boolean get() = total >= BIG_SPENDER
    val initials: String get() = initialsOf(displayName)

    /**
     * Tên hiện trên đơn và hồ sơ khách: họ tên người nhận đã sửa trong "Sửa địa chỉ", chưa có thì lấy tên TikTok.
     * Cùng một tên với bảng Nháp vận đơn, để đổi tên xong thì mọi ngày, mọi tab đều hiện tên mới.
     */
    val displayName: String get() = address?.receiver?.trim().orEmpty().ifEmpty { nickname }

    /** Tìm theo cả tên người nhận lẫn tên TikTok cũ (`q` đã viết thường). */
    fun matchesName(q: String): Boolean =
        displayName.lowercase().contains(q) || nickname.lowercase().contains(q) || uniqueId.lowercase().contains(q)

    /** Nhãn chọn tay; null là đang để Tự động. */
    val manualLabel: CustomerLabel? get() = CustomerLabel.of(label)
    val isBom: Boolean get() = bom == true
    val isChotDao: Boolean get() = chotDao == true
    /** Nhãn tự tính như trước khi có chọn tay (Hồ sơ khách): Mua nhiều, Mới hôm nay, còn lại Khách cũ. */
    val autoLabel: CustomerLabel?
        get() = if (isBigSpender) CustomerLabel.BIG else if (isNewToday) CustomerLabel.NEW else if (items.isEmpty()) null else CustomerLabel.OLD
    /** Nhãn hiện ở Hồ sơ khách: chọn tay thắng tự tính. */
    val shownLabel: CustomerLabel? get() = manualLabel ?: autoLabel

    companion object {
        /** Mức chi tiêu được gắn nhãn "Mua nhiều". */
        const val BIG_SPENDER = 3_000_000
    }
}

/** Nhãn khách shop chọn tay được. Giá trị thô gửi lên server, phải khớp NATIVE_LABELS ở native-sync.js. */
enum class CustomerLabel(val raw: String, val text: String) {
    NEW("new", "Mới"), OLD("old", "Khách cũ"), BIG("big", "Mua nhiều");

    companion object {
        fun of(raw: String?): CustomerLabel? = entries.firstOrNull { it.raw == raw }
    }
}

/** Ngày đầu tháng của `d`. */
fun monthStart(d: LocalDate): LocalDate = d.withDayOfMonth(1)

/** Số liệu doanh thu của một tháng, một năm hoặc một khoảng ngày (trang Doanh thu theo tháng). */
data class SalesSummary(
    val revenue: Int = 0,
    val orders: Int = 0,
    val customers: Int = 0,
    val newCustomers: Int = 0,
    /** Số ngày có ít nhất một món có giá. */
    val daysSold: Int = 0,
    /** Khách theo tiền mua giảm dần. */
    val top: List<TopCustomer> = emptyList(),
) {
    data class TopCustomer(val customer: Customer, val total: Int, val orders: Int)
}

/** Dòng doanh thu của một ngày trong bảng "Chi tiết từng ngày". */
data class SalesDayRow(
    val day: LocalDate,
    val revenue: Int,
    val orders: Int,
    val customers: Int,
)

/** Một đơn có món chốt trong ngày đang xem (trang Đơn theo ngày mở từ bảng Chi tiết từng ngày). */
data class SalesDayOrder(
    val order: Order,
    val dayAmount: Int,
    val dayItems: Int,
    val latestOnDay: Long,
)

/**
 * Một lần xoá trong Thùng rác: khách lúc xoá cùng các món bị xoá (`customer.items` chỉ chứa các món đó).
 * Chỉ lưu trên máy này, giữ `Store.TRASH_DAYS` ngày.
 */
@Serializable
data class TrashEntry(
    val id: String,
    val deletedAt: Long = 0,
    /** "order": xoá cả đơn (một hoặc nhiều đơn của khách). "item": bỏ một món, hoặc bớt món khi sửa đơn. */
    val kind: String = KIND_ORDER,
    val customer: Customer,
) {
    val items: List<OrderItem> get() = customer.items
    val total: Int get() = customer.total
    val productCount: Int get() = items.sumOf { maxOf(it.qty, 1) }
    /** Số đơn trong lần xoá (các món cùng groupId là một đơn). */
    val orderCount: Int get() = items.map { it.groupId ?: "" }.toSet().size

    companion object {
        const val KIND_ORDER = "order"
        const val KIND_ITEM = "item"
    }
}

@Serializable
data class TikTokAccount(
    val id: String,          // uniqueId viết thường
    val uniqueId: String = "",
    val displayName: String = "",
) {
    val initials: String get() = initialsOf(displayName)
}

fun initialsOf(name: String): String {
    // Lấy chữ cái (theo code point) đầu mỗi từ, bỏ qua từ không có chữ như emoji, để không cắt đôi emoji thành "�".
    fun firstLetter(w: String): String? {
        var i = 0
        while (i < w.length) {
            val cp = w.codePointAt(i)
            if (Character.isLetterOrDigit(cp)) return String(Character.toChars(cp))
            i += Character.charCount(cp)
        }
        return null
    }
    val letters = name.split(" ").mapNotNull { firstLetter(it) }
    val s = when {
        letters.size >= 2 -> letters.first() + letters.last()
        else -> name.filter { it.isLetterOrDigit() }.take(2)
    }
    return s.uppercase().ifEmpty { "?" }
}

/** Khoảng thời gian đang xem (dùng chung cho Bình luận và Đơn hàng). */
data class DateFilter(
    val preset: Preset = Preset.TODAY,
    val startDay: LocalDate,
    val endDay: LocalDate,
    val fromMinute: Int = 0,
    val toMinute: Int = 1439,
) {
    enum class Preset { TODAY, YESTERDAY, LAST7, LAST30, THIS_MONTH, LAST_MONTH, CUSTOM }

    val isSingleDay: Boolean get() = startDay == endDay
    val spanDays: Int get() = (endDay.toEpochDay() - startDay.toEpochDay()).toInt() + 1
    val canGoNext: Boolean get() = endDay < Clock.today()

    /** Lùi / tiến đúng bằng độ dài khoảng đang xem. */
    fun shifted(direction: Int): DateFilter {
        val offset = (direction * spanDays).toLong()
        val s = startDay.plusDays(offset)
        val e = endDay.plusDays(offset)
        val next = if (isSingleDay) single(s) else DateFilter(Preset.CUSTOM, s, e)
        return next.copy(fromMinute = fromMinute, toMinute = toMinute)
    }

    private fun dayInRange(ms: Long): Boolean {
        val d = Clock.day(ms)
        return d >= startDay && d <= endDay
    }

    fun contains(ms: Long): Boolean {
        if (!dayInRange(ms)) return false
        val m = Clock.minuteOfDay(ms)
        return m in fromMinute..toMinute
    }

    fun overlaps(s: LiveSession): Boolean {
        if (!dayInRange(s.start)) return false
        val from = Clock.minuteOfDay(s.start)
        val to = maxOf(Clock.minuteOfDay(s.end ?: Clock.now), from)
        return from <= toMinute && to >= fromMinute
    }

    companion object {
        fun make(preset: Preset): DateFilter {
            val today = Clock.today()
            val month = today.withDayOfMonth(1)
            return when (preset) {
                Preset.TODAY, Preset.CUSTOM -> DateFilter(preset, today, today)
                Preset.YESTERDAY -> today.minusDays(1).let { DateFilter(preset, it, it) }
                Preset.LAST7 -> DateFilter(preset, today.minusDays(6), today)
                Preset.LAST30 -> DateFilter(preset, today.minusDays(29), today)
                Preset.THIS_MONTH -> DateFilter(preset, month, today)
                Preset.LAST_MONTH -> DateFilter(preset, month.minusMonths(1), month.minusDays(1))
            }
        }

        fun single(d: LocalDate): DateFilter {
            val today = Clock.today()
            if (d == today) return make(Preset.TODAY)
            if (d == today.minusDays(1)) return make(Preset.YESTERDAY)
            return DateFilter(Preset.CUSTOM, d, d)
        }
    }
}
