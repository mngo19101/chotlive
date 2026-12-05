package com.chotlive.app.print

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.util.concurrent.TimeUnit

/**
 * In tem Viettel Post thẳng ra máy in (giống VtpLabelPrint.swift): lấy tem theo khổ chọn ở Tôi › ViettelPost,
 * vẽ thành ảnh đúng khổ giấy máy in đã nối ở Tôi › Máy in rồi in luôn, không mở trình duyệt.
 * Nhớ vận đơn nào đã in để nút đổi từ cam sang trắng ("In lại tem").
 */
class VtpLabelPrinter(private val context: Context) {
    private val prefs = context.getSharedPreferences("settings", Context.MODE_PRIVATE)

    /** Mã vận đơn đã in tem trên máy này (lưu cũ nhất trước, giữ tối đa KEEP mã). */
    var printed by mutableStateOf(load().toSet()); private set
    /** Mã đang lấy tem / đang gửi ra máy in: nút hiện "Đang in…" và không bấm lại được. */
    var printing by mutableStateOf(setOf<String>()); private set

    fun isPrinted(code: String) = printed.contains(code)
    fun isPrinting(code: String) = printing.contains(code)

    private fun load(): List<String> = prefs.getString(KEY, null)?.split(",")?.filter { it.isNotEmpty() } ?: emptyList()

    fun remember(codes: List<String>) {
        val list = load().filter { !codes.contains(it) } + codes
        val kept = if (list.size > KEEP) list.takeLast(KEEP) else list
        prefs.edit().putString(KEY, kept.joinToString(",")).apply()
        printed = kept.toSet()
    }

    /** Bắt đầu in các mã này; false khi có mã đang in dở (bấm lại khi chưa xong). */
    fun begin(codes: List<String>): Boolean {
        if (codes.any { printing.contains(it) }) return false
        printing = printing + codes
        return true
    }

    fun end(codes: List<String>) {
        printing = printing - codes.toSet()
    }

    /** Tải tem về máy; null khi lỗi mạng, mã HTTP khác 200 hoặc tệp rỗng. */
    suspend fun download(url: String): ByteArray? = withContext(Dispatchers.IO) {
        try {
            val req = Request.Builder().url(url).header("Cache-Control", "no-cache").build()
            http.newCall(req).execute().use { r ->
                if (r.code != 200) return@use null
                r.body?.bytes()?.takeIf { it.isNotEmpty() }
            }
        } catch (e: Exception) {
            null
        }
    }

    /** Vẽ từng trang PDF tem thành ảnh rộng đúng `width` chấm (xem VtpLabelRender). */
    suspend fun pages(pdf: ByteArray, width: Int): List<Bitmap> = withContext(Dispatchers.Default) {
        val dir = File(context.cacheDir, "labels").apply { mkdirs() }
        val file = File.createTempFile("tem", ".pdf", dir)
        try {
            file.writeBytes(pdf)
            ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
                PdfRenderer(fd).use { doc -> VtpLabelRender.images(doc, width) }
            }
        } catch (e: Exception) {
            emptyList()
        } finally {
            file.delete()
        }
    }

    companion object {
        const val KEY = "vtpLabelPrinted"
        const val KEEP = 3000
        private val http = OkHttpClient.Builder()
            .connectTimeout(30, TimeUnit.SECONDS)
            .readTimeout(30, TimeUnit.SECONDS)
            .build()
    }
}

// MARK: - PDF tem → ảnh đen trắng cho máy in nhiệt

object VtpLabelRender {
    /** Tệp có đầu "%PDF-" trong 1KB đầu. */
    fun isPDF(data: ByteArray): Boolean {
        val head = data.copyOfRange(0, minOf(data.size, 1024))
        val sig = "%PDF-".toByteArray()
        if (head.size < sig.size) return false
        for (i in 0..head.size - sig.size) {
            if ((sig.indices).all { head[i + it] == sig[it] }) return true
        }
        return false
    }

    /** Khung chấm có mực (xám < 200) của ảnh `width` × `height` (ARGB). null là trang trắng. */
    fun inkBounds(px: IntArray, width: Int, height: Int): IntArray? {
        var minX = width
        var maxX = -1
        var minY = height
        var maxY = -1
        for (y in 0 until height) {
            val row = y * width
            for (x in 0 until width) {
                val c = px[row + x]
                // Pixel trong suốt coi như giấy trắng.
                if ((c ushr 24) < 128) continue
                val gray = (((c shr 16) and 0xFF) * 299 + ((c shr 8) and 0xFF) * 587 + (c and 0xFF) * 114) / 1000
                if (gray < 200) {
                    if (x < minX) minX = x
                    if (x > maxX) maxX = x
                    if (y < minY) minY = y
                    if (y > maxY) maxY = y
                }
            }
        }
        return if (maxX < 0) null else intArrayOf(minX, maxX, minY, maxY)
    }

    /**
     * Mỗi trang PDF thành một ảnh rộng đúng `width` chấm: cắt bỏ lề trắng quanh tem rồi phóng vừa khổ giấy.
     * Vẽ thẳng từ PDF ở độ phân giải in (không phóng ảnh) để mã vạch sắc nét, quét được. Trang trắng bị bỏ qua.
     */
    fun images(doc: PdfRenderer, width: Int, maxPages: Int = 50): List<Bitmap> {
        if (width <= 0 || maxPages <= 0) return emptyList()
        val out = mutableListOf<Bitmap>()
        for (i in 0 until minOf(doc.pageCount, maxPages)) {
            doc.openPage(i).use { page -> render(page, width)?.let { out += it } }
        }
        return out
    }

    private fun white(w: Int, h: Int): Bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).apply { eraseColor(Color.WHITE) }

    private fun render(page: PdfRenderer.Page, width: Int): Bitmap? {
        val pageW = page.width.toFloat()
        val pageH = page.height.toFloat()
        if (pageW <= 1 || pageH <= 1) return null

        // Lượt 1: vẽ cả trang rộng 800 chấm để tìm khung có mực.
        val w1 = 800
        val s1 = w1 / pageW
        val h1 = maxOf(1, Math.round(pageH * s1))
        if (h1 > 8000) return null
        val probe = white(w1, h1)
        page.render(probe, null, Matrix().apply { setScale(s1, s1) }, PdfRenderer.Page.RENDER_MODE_FOR_PRINT)
        val px = IntArray(w1 * h1)
        probe.getPixels(px, 0, w1, 0, 0, w1, h1)
        probe.recycle()
        val ink = inkBounds(px, w1, h1) ?: return null

        // Chừa 4 chấm (lượt 1) quanh khung mực.
        val pad = 4
        val left = maxOf(0, ink[0] - pad)
        val right = minOf(w1 - 1, ink[1] + pad)
        val top = maxOf(0, ink[2] - pad)
        val bottom = minOf(h1 - 1, ink[3] + pad)
        val cropW = (right - left + 1).toFloat()
        val cropH = (bottom - top + 1).toFloat()

        // Lượt 2: vẽ riêng khung tem, rộng đúng khổ giấy máy in.
        val k = width / cropW
        val outH = maxOf(1, Math.round(cropH * k))
        if (outH > 12000) return null
        val bmp = white(width, outH)
        val m = Matrix().apply {
            setScale(s1 * k, s1 * k)
            postTranslate(-left * k, -top * k)
        }
        page.render(bmp, null, m, PdfRenderer.Page.RENDER_MODE_FOR_PRINT)
        return bmp
    }
}
