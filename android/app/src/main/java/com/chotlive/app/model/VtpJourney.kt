package com.chotlive.app.model

/** Trạng thái vận đơn theo lời thường: chữ ngắn cho nhãn, một câu giải thích, đang ở chặng nào trong 4 chặng. */
data class VtpPlain(
    val title: String,
    val detail: String,
    /** 1 Lấy hàng · 2 Trung chuyển · 3 Đang phát · 4 Đã giao. 0: không đi theo 4 chặng (huỷ, hoàn về). */
    val step: Int,
    val tone: Tone,
) {
    enum class Tone { WAITING, MOVING, GOOD, BAD }
}

/** Một chặng hành trình máy chủ đã lưu từ bản tin Viettel Post. */
data class VtpEvent(
    val at: Long, val status: Int, val statusName: String,
    val location: String = "", val note: String = "", val employee: String = "", val phone: String = "",
) {
    val id: String get() = "$status-$at"
}

data class VtpCourier(val name: String, val phone: String, val role: String)

object VtpJourney {
    val stepNames = listOf("Lấy hàng", "Trung chuyển", "Đang phát", "Đã giao")

    private fun p(t: String, d: String, s: Int, tone: VtpPlain.Tone) = VtpPlain(t, d, s, tone)

    /** Mã trạng thái Viettel Post → lời thường. Mã lạ: giữ chữ của Viettel Post, đoán chặng theo khoảng mã. */
    fun plain(status: Int, name: String): VtpPlain {
        val W = VtpPlain.Tone.WAITING; val M = VtpPlain.Tone.MOVING; val G = VtpPlain.Tone.GOOD; val B = VtpPlain.Tone.BAD
        return when {
            status < 100 -> p("Chờ lấy hàng", "Vận đơn đã tạo, chờ Viettel Post cử bưu tá đến lấy.", 1, W)
            status == 100 -> p("Viettel Post đã nhận đơn", "Đơn đã vào hệ thống Viettel Post, chờ cử bưu tá đến lấy hàng.", 1, W)
            status == 102 -> p("Đơn chờ xử lý", "Viettel Post đang xử lý đơn trước khi cử bưu tá.", 1, W)
            status == 103 -> p("Chuyển về bưu cục gần shop", "Đơn được chuyển cho bưu cục gần shop để cử bưu tá đi lấy.", 1, W)
            status == 104 -> p("Bưu tá đang tới lấy hàng", "Đã có bưu tá nhận việc đến shop lấy hàng.", 1, M)
            status in listOf(101, 107, 201, 503) -> p("Đã huỷ", "Vận đơn đã bị huỷ, hàng không được gửi đi.", 0, B)
            status == 105 || status == 200 -> p("Đã lấy hàng", "Bưu tá đã lấy hàng và mang về bưu cục gốc.", 2, M)
            status == 202 -> p("Viettel Post sửa phiếu gửi", "Viettel Post chỉnh lại thông tin vận đơn (cân lại, sửa cước…).", 2, M)
            status == 300 -> p("Rời bưu cục, đang trung chuyển", "Hàng đã đóng bao (“đóng bảng kê”) và lên xe đi bưu cục tiếp theo.", 2, M)
            status == 400 -> p("Tới bưu cục tiếp theo", "Bao hàng đã tới bưu cục hoặc kho tiếp theo trên đường đi.", 2, M)
            status == 509 -> p("Chuyển sang bưu cục khác giao", "Hàng được chuyển tiếp sang bưu cục khác gần khách hơn.", 2, M)
            status == 500 -> p("Bưu tá đang đi giao", "Hàng đã giao cho bưu tá mang đến khách.", 3, M)
            status == 508 -> p("Đang giao lại", "Bưu tá mang hàng đi giao lại cho khách.", 3, M)
            status == 501 -> p("Khách đã nhận hàng", "Giao thành công, Viettel Post sẽ đối soát tiền thu hộ.", 4, G)
            status == 502 -> p("Đang hoàn về shop", "Hàng đang được chuyển ngược về bưu cục gốc để trả shop.", 0, B)
            status == 504 -> p("Đã hoàn về shop", "Hàng đã trả lại cho shop.", 0, B)
            status == 505 -> p("Sắp hoàn về shop", "Viettel Post báo sẽ chuyển hoàn. Khách vẫn nhận thì gọi bưu tá hoặc yêu cầu phát lại.", 3, B)
            status == 506 -> p("Giao chưa được: khách vắng", "Khách nghỉ hoặc không có nhà, bưu tá sẽ hẹn giao lại.", 3, B)
            status == 507 -> p("Khách hẹn ra bưu cục nhận", "Hàng nằm ở bưu cục chờ khách đến lấy.", 3, B)
            status == 515 -> p("Chờ shop duyệt hoàn", "Viettel Post hỏi shop có đồng ý cho hoàn hàng không.", 3, B)
            else -> {
                val step = if (status < 200) 1 else if (status < 500) 2 else 3
                p(name.ifEmpty { "Viettel Post báo mã $status" }, "Trạng thái Viettel Post ghi: ${name.ifEmpty { status.toString() }}.", step, M)
            }
        }
    }

    /** Trạng thái dễ hiểu của đơn đang có vận đơn (kể cả tình huống do app/máy chủ ghi: cần huỷ, hoàn về, giao xong bấm tay). */
    fun plain(o: Order): VtpPlain {
        if (VtpTrack.needsCancel(o)) {
            return VtpPlain("Cần huỷ vận đơn", o.ship?.vtpNote ?: "Vận đơn tạo sai, cần huỷ rồi tạo lại.", 0, VtpPlain.Tone.BAD)
        }
        if (o.status == OrderStatus.DELIVERED) return plain(501, o.ship?.vtpStatusName ?: "")
        if (VtpTrack.isReturned(o)) return plain(504, o.ship?.vtpStatusName ?: "")
        return plain(o.ship?.vtpStatus ?: 0, o.ship?.vtpStatusName ?: "")
    }

    /** Bưu tá Viettel Post báo kèm gần nhất: tên, số, và là người đi lấy hay đi giao. */
    fun courier(o: Order): VtpCourier? {
        if (VtpTrack.code(o) == null || o.status == OrderStatus.DELIVERED) return null
        val ship = o.ship ?: return null
        val phone = ship.vtpCourierPhone ?: return null
        if (phone.count { it.isDigit() } < 8) return null
        val st = ship.vtpCourierStatus ?: 0
        val role = if (st >= 500) "Bưu tá giao hàng" else "Bưu tá lấy hàng"
        return VtpCourier((ship.vtpCourier ?: "").ifEmpty { "Bưu tá Viettel Post" }, phone, role)
    }

    /** Nên hiện nút gọi ngay trên thẻ đơn: bưu tá đang đi lấy, đang đi giao hoặc giao chưa được. */
    fun callCourierNow(o: Order): Boolean {
        if (courier(o) == null) return false
        val st = o.ship?.vtpStatus ?: 0
        val by = o.ship?.vtpCourierStatus ?: 0
        if (st == 104 || st == 103) return by < 200
        return st in 500..599 && st !in listOf(501, 503, 504) && by >= 500
    }

    /** Bảng giải nghĩa: mã thường gặp theo thứ tự đường đi. */
    val glossary = listOf(
        100 to "Tiếp nhận đơn hàng từ đối tác", 104 to "Giao cho Bưu tá đi nhận", 200 to "Nhận từ bưu tá - Bưu cục gốc",
        202 to "Sửa phiếu gửi", 300 to "Đóng bảng kê đi", 400 to "Nhận bảng kê đến", 509 to "Chuyển tiếp bưu cục khác",
        500 to "Giao bưu tá đi phát", 508 to "Phát tiếp", 501 to "Thành công - Phát thành công",
        506 to "Tồn - Khách hàng nghỉ, không có nhà", 507 to "Tồn - Khách hàng đến bưu cục nhận",
        505 to "Tồn - Thông báo chuyển hoàn bưu cục gốc", 502 to "Chuyển hoàn bưu cục gốc", 504 to "Thành công - Chuyển trả người gửi",
        107 to "Đối tác yêu cầu hủy qua API",
    )

    /** "0905123812" → "0905 123 812" */
    fun phoneText(p: String): String {
        val d = p.filter { it.isDigit() }
        if (d.length != 10) return p
        return "${d.take(4)} ${d.substring(4, 7)} ${d.takeLast(3)}"
    }
}
