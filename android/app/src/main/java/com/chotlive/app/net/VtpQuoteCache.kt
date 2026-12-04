package com.chotlive.app.net

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.chotlive.app.data.AppJson
import com.chotlive.app.model.Vtp
import com.chotlive.app.model.VtpDraftBody
import com.chotlive.app.model.VtpQuote
import com.chotlive.app.model.VtpTrack
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer

/**
 * Cước Viettel Post đã hỏi qua máy chủ (giá thường), nhớ chung cả app: mở lại tab Chờ gửi không hỏi lại từ đầu.
 * Giá đúng lưu trên máy 30 ngày; lỗi chỉ giữ 90 giây để lần mở sau hỏi lại. Giống VtpQuoteCache bên iPhone.
 */
object VtpQuoteCache {
    @Serializable
    private data class Entry(val quote: VtpQuote, val at: Long)

    const val OK_LIFE_MS = 30L * 24 * 3600 * 1000
    const val ERROR_LIFE_MS = 90_000L
    /** Mỗi lượt gửi máy chủ 4 khách: xong lượt nào hiện giá lượt đó. */
    private const val CHUNK = 4
    private const val DISK_KEY = "vtpQuoteCache.v1"

    private var prefs: SharedPreferences? = null
    private var entries by mutableStateOf(mapOf<String, Entry>())
    var quoting by mutableStateOf(setOf<String>()); private set

    fun init(context: Context) {
        val p = context.getSharedPreferences("vtp_quotes", Context.MODE_PRIVATE)
        prefs = p
        val saved = try {
            p.getString(DISK_KEY, null)?.let { AppJson.decodeFromString(MapSerializer(String.serializer(), Entry.serializer()), it) }
        } catch (e: Exception) { null } ?: return
        val now = System.currentTimeMillis()
        entries = saved.filter { now - it.value.at < OK_LIFE_MS && it.value.quote.ok }
    }

    /** Khoá cước: tài khoản app + điểm lấy hàng + chữ ký nháp (đổi điểm lấy hàng là giá khác). */
    fun key(account: String, sender: String, signature: String) = "$account|$sender|$signature"

    fun quote(key: String): VtpQuote? {
        val e = entries[key] ?: return null
        val life = if (e.quote.ok) OK_LIFE_MS else ERROR_LIFE_MS
        return if (System.currentTimeMillis() - e.at < life) e.quote else null
    }

    fun isQuoting(key: String) = quoting.contains(key)

    /** Hỏi cước những khách chưa có giá, theo đúng thứ tự danh sách. Chạy ở phạm vi app: rời tab thì giá vẫn về và được nhớ. */
    fun fetch(need: List<Pair<String, Vtp.Group>>, service: String, client: LiveClient, scope: CoroutineScope) {
        val todo = need.filter { quote(it.first) == null && !quoting.contains(it.first) }
        if (todo.isEmpty()) return
        quoting = quoting + todo.map { it.first }
        scope.launch {
            for (part in todo.chunked(CHUNK)) {
                val (error, found) = client.vtpQuote(service, part.map { VtpTrack.payload(it.second) })
                val now = System.currentTimeMillis()
                entries = entries + part.map { (k, g) -> k to Entry(found[g.id] ?: VtpQuote.failed(error ?: "Không tính được cước"), now) }
                quoting = quoting - part.map { it.first }.toSet()
            }
            save()
        }
    }

    private fun save() {
        val now = System.currentTimeMillis()
        val keep = entries.filter { it.value.quote.ok && now - it.value.at < OK_LIFE_MS }
        prefs?.edit()?.putString(DISK_KEY, AppJson.encodeToString(MapSerializer(String.serializer(), Entry.serializer()), keep))?.apply()
    }
}

/**
 * Cước theo giá riêng của tài khoản Viettel Post (có ưu đãi), hỏi bằng phiên web trên máy này (`VtpDraftClient.webPrice`).
 * API đối tác qua máy chủ chỉ báo giá thường, nên có giá này thì app cộng giá này vào thu hộ, khớp với cước Viettel Post
 * tính cho nháp và vận đơn. Giống VtpWebFeeCache bên iPhone.
 */
object VtpWebFeeCache {
    @Serializable
    private data class Entry(val fee: Int, val at: Long)

    private const val DISK_KEY = "vtpWebFeeCache.v1"

    private var prefs: SharedPreferences? = null
    private var entries by mutableStateOf(mapOf<String, Entry>())
    private var errors by mutableStateOf(mapOf<String, Pair<String, Long>>())
    var quoting by mutableStateOf(setOf<String>()); private set

    fun init(context: Context) {
        val p = context.getSharedPreferences("vtp_quotes", Context.MODE_PRIVATE)
        prefs = p
        val saved = try {
            p.getString(DISK_KEY, null)?.let { AppJson.decodeFromString(MapSerializer(String.serializer(), Entry.serializer()), it) }
        } catch (e: Exception) { null } ?: return
        val now = System.currentTimeMillis()
        entries = saved.filter { now - it.value.at < VtpQuoteCache.OK_LIFE_MS }
    }

    /** Khoá: tài khoản đẩy nháp + kho lấy hàng + chữ ký nháp (cùng chữ ký với cước máy chủ). */
    fun key(account: String, kho: String, signature: String) = "web|$account|$kho|$signature"

    fun fee(key: String): Int? {
        val e = entries[key] ?: return null
        return if (System.currentTimeMillis() - e.at < VtpQuoteCache.OK_LIFE_MS) e.fee else null
    }

    fun error(key: String): String? {
        val e = errors[key] ?: return null
        return if (System.currentTimeMillis() - e.second < VtpQuoteCache.ERROR_LIFE_MS) e.first else null
    }

    fun isQuoting(key: String) = quoting.contains(key)

    /** Bỏ giá / lỗi đã nhớ của một khách để hỏi lại ngay. */
    fun forget(key: String) {
        entries = entries - key
        errors = errors - key
    }

    /** Hỏi lần lượt từng khách chưa có giá (giãn cách nhỏ, Viettel Post chặn nếu gửi dồn dập). */
    fun fetch(need: List<Pair<String, Vtp.Group>>, service: String, client: VtpDraftClient, kho: VtpDraftKho, scope: CoroutineScope) {
        val todo = need.filter { fee(it.first) == null && error(it.first) == null && !quoting.contains(it.first) }
        if (todo.isEmpty()) return
        quoting = quoting + todo.map { it.first }
        scope.launch {
            var stop = false
            todo.forEachIndexed { i, (k, g) ->
                try {
                    if (stop) return@forEachIndexed
                    if (i > 0) delay(300)
                    val place = client.locate(VtpDraftBody.addressLine(g))
                    val fee = client.webPrice(g, kho, place, service)
                    entries = entries + (k to Entry(fee, System.currentTimeMillis()))
                    errors = errors - k
                } catch (e: VtpDraftError) {
                    errors = errors + (k to ((e.message ?: "Lỗi Viettel Post") to System.currentTimeMillis()))
                    // Hết phiên / bị chặn: các khách sau cũng hỏng, thôi hỏi (dùng tạm giá máy chủ).
                    if (e is VtpDraftError.Blocked || e is VtpDraftError.SessionExpired || e is VtpDraftError.NotLoggedIn) stop = true
                } catch (e: Exception) {
                    errors = errors + (k to ((e.message ?: "Lỗi mạng") to System.currentTimeMillis()))
                } finally {
                    quoting = quoting - k
                }
            }
            val now = System.currentTimeMillis()
            val keep = entries.filter { now - it.value.at < VtpQuoteCache.OK_LIFE_MS }
            prefs?.edit()?.putString(DISK_KEY, AppJson.encodeToString(MapSerializer(String.serializer(), Entry.serializer()), keep))?.apply()
        }
    }
}
