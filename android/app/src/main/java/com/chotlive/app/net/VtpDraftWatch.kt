package com.chotlive.app.net

import com.chotlive.app.data.Store
import com.chotlive.app.model.Order
import com.chotlive.app.model.VtpDraftBody
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** Kết quả tra một mã nháp trên Viettel Post. */
sealed class VtpDraftLookup {
    /** Còn là nháp (Mới tạo -100, Yêu cầu gửi -101). */
    object Draft : VtpDraftLookup()
    /** Đã duyệt thành vận đơn (máy chủ nhận tin của Viettel Post và tự chuyển đơn sang Đang giao). */
    data class Approved(val status: Int) : VtpDraftLookup()
    /** Không còn: đã xoá hoặc đã huỷ trên Viettel Post. */
    data class Gone(val why: String) : VtpDraftLookup()
    /** Chưa chắc (lỗi, trả lạ): giữ nguyên nhãn nháp. */
    data class Unknown(val why: String) : VtpDraftLookup()

    val label: String get() = when (this) {
        Draft -> "còn nháp"
        is Approved -> "đã duyệt ($status)"
        is Gone -> "không còn ($why)"
        is Unknown -> "chưa rõ ($why)"
    }

    companion object {
        private fun notFound(text: String): Boolean {
            val t = text.lowercase()
            return listOf("không tồn tại", "không tìm thấy", "not found", "not exist", "notfound").any { t.contains(it) }
        }

        /**
         * Đọc trả lời của getOrderDetailForWeb. Trang web lấy phần tử đầu của mảng; app chấp nhận cả dạng {data: …}.
         * Rỗng chỉ tính là "không còn" khi tài khoản này đã từng tra ra một nháp còn sống (`seesDrafts`),
         * để lỡ Viettel Post không cho tra nháp bằng đường này thì app không gỡ nhầm nhãn.
         */
        fun parse(status: Int, json: JsonElement?, text: String, code: String, seesDrafts: Boolean): VtpDraftLookup {
            val top = VtpJ.obj(json)
            val message = VtpJ.str(top?.get("message")) ?: ""
            if (status == 404 || notFound(message)) return Gone("Viettel Post báo không có mã này")
            if (status != 200) return Unknown("HTTP $status")
            if (top != null) {
                val err = top["error"]
                if ((err as? JsonPrimitive)?.content == "true") return Unknown(message.ifEmpty { "Viettel Post báo lỗi" })
            }

            var rows: List<JsonObject> = emptyList()
            var emptyAnswer = false
            if (json is JsonArray) {
                rows = json.mapNotNull { it as? JsonObject }
                emptyAnswer = json.isEmpty()
            } else if (top != null) {
                val data = top["data"]
                when {
                    data is JsonArray -> { rows = data.mapNotNull { it as? JsonObject }; emptyAnswer = data.isEmpty() }
                    data is JsonObject -> rows = listOf(data)
                    top["ORDER_NUMBER"] != null || top["ORDER_STATUS"] != null -> rows = listOf(top)
                    else -> emptyAnswer = data == null || data is JsonNull
                }
            } else {
                val t = text.trim()
                emptyAnswer = t.isEmpty() || t == "null"
            }

            val row = rows.firstOrNull { (VtpJ.str(it["ORDER_NUMBER"]) ?: "").trim() == code }
                ?: (if (rows.size == 1 && rows[0]["ORDER_NUMBER"] == null) rows[0] else null)
            if (row == null) {
                if (rows.isEmpty() && emptyAnswer) {
                    return if (seesDrafts) Gone("không còn trên Viettel Post") else Unknown("trả rỗng, chưa đủ chắc")
                }
                return Unknown("không thấy đúng mã")
            }
            val st = VtpJ.int(row["ORDER_STATUS"]) ?: return Unknown("không có trạng thái")
            return when (st) {
                -101, -100 -> Draft
                107, 201, 503 -> Gone("đã huỷ trên Viettel Post")
                else -> if (st >= 100 || st <= -102) Approved(st) else Unknown("trạng thái $st")
            }
        }
    }
}

/**
 * Nháp đẩy từ app mà bị xoá trên Viettel Post: Viettel Post không báo, nên app tự hỏi khi mở app,
 * mở tab Chờ gửi và vài phút một lần lúc app đang mở. Nháp không còn thì đơn về "Chưa đẩy" kèm lời báo.
 */
object VtpDraftWatcher {
    data class Draft(val code: String, val account: String, val orders: List<Order>, val customer: String)

    /** Mỗi lần kiểm tra cách nhau ít nhất chừng này (trừ khi ép). */
    var minIntervalMs = 60_000L
    /** Tối đa số mã tra trong một lần, để không gửi dồn Viettel Post. */
    var maxPerRun = 30
    private var lastRun: Long? = null
    private var running = false

    /** Các mã nháp đang mở: đơn có mã nháp mà chưa có vận đơn. */
    fun openDrafts(orders: List<Order>): List<Draft> {
        val byCode = LinkedHashMap<String, MutableList<Order>>()
        for (o in orders) {
            val s = o.ship ?: continue
            if (!s.vtpCode.isNullOrEmpty()) continue
            val code = s.draftCode?.trim() ?: continue
            if (code.isEmpty()) continue
            byCode.getOrPut(code) { mutableListOf() }.add(o)
        }
        return byCode.map { (code, list) ->
            val acc = list.mapNotNull { it.ship?.draftAccount }.firstOrNull { it.isNotEmpty() } ?: ""
            val who = list.firstOrNull()?.let { o -> (o.customer.address?.receiver ?: "").ifEmpty { o.customer.displayName } } ?: ""
            Draft(code, acc, list, who)
        }
    }

    fun goneMessage(code: String, why: String) = VtpDraftBody.GONE_MARK + "Nháp $code $why. Bấm Đẩy nháp để tạo lại."

    /** Tra mọi nháp đang mở; nháp không còn thì gỡ nhãn và ghi lời báo lên đơn. Trả các mã đã gỡ. Chạy trên luồng chính. */
    suspend fun check(store: Store, hub: VtpDraftHub, force: Boolean = false, now: Long = System.currentTimeMillis()): List<Draft> {
        if (running) return emptyList()
        val last = lastRun
        if (!force && last != null && now - last < minIntervalMs) return emptyList()
        val drafts = openDrafts(store.allOrders()).take(maxPerRun)
        if (drafts.isEmpty() || !hub.anyLoggedIn) return emptyList()
        running = true
        lastRun = now
        val gone = mutableListOf<Draft>()
        try {
            val stopped = HashSet<String>()
            for (d in drafts) {
                val c = hub.client(d.account) ?: continue
                if (!c.loggedIn || c.sessionExpired || stopped.contains(c.accountId)) continue
                try {
                    val r = c.lookupDraft(d.code) as? VtpDraftLookup.Gone ?: continue
                    // Đơn có thể đã đổi trong lúc chờ: chỉ gỡ khi đơn vẫn mang đúng mã này.
                    val still = d.orders.mapNotNull { store.order(it.id) }.filter { it.ship?.draftCode == d.code }
                    if (still.isEmpty()) continue
                    store.clearDraft(still)
                    store.markDraftError(still, goneMessage(d.code, r.why))
                    gone.add(d)
                } catch (e: VtpDraftError) {
                    if (e is VtpDraftError.Blocked || e is VtpDraftError.SessionExpired || e is VtpDraftError.NotLoggedIn) stopped.add(c.accountId)
                } catch (e: Exception) {
                }
            }
        } finally {
            running = false
        }
        return gone
    }
}
