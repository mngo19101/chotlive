package com.chotlive.app.ui

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color as AColor
import android.graphics.Matrix
import android.graphics.Rect
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.ParcelFileDescriptor
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import com.chotlive.app.ChotLiveApp
import com.chotlive.app.net.vtpPrintUrl
import com.chotlive.app.print.TicketRenderer
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.util.concurrent.TimeUnit

/**
 * Bấm "In tem" ở đơn Đang giao: lấy tem Viettel Post (khổ chọn ở Tôi › ViettelPost), vẽ thành ảnh đúng khổ giấy
 * máy in đã nối ở Tôi › Máy in rồi in luôn, không mở trình duyệt. Nhớ vận đơn nào đã in để nút đổi từ cam sang trắng.
 */
object VtpLabelPrinter {
    private const val KEY = "vtpLabelPrinted"
    private const val KEEP = 3000
    private const val SEP = "\n"

    var printed by mutableStateOf(setOf<String>()); private set
    var printing by mutableStateOf(setOf<String>()); private set
    private var loaded = false

    private val http = OkHttpClient.Builder().connectTimeout(30, TimeUnit.SECONDS).readTimeout(30, TimeUnit.SECONDS).build()

    private fun prefs(c: Context) = c.getSharedPreferences("settings", Context.MODE_PRIVATE)

    private fun load(c: Context) {
        if (loaded) return
        loaded = true
        printed = list(c).toSet()
    }

    private fun list(c: Context): List<String> = prefs(c).getString(KEY, null)?.split(SEP)?.filter { it.isNotEmpty() } ?: emptyList()

    fun isPrinted(c: Context, code: String): Boolean { load(c); return printed.contains(code) }

    private fun remember(c: Context, codes: List<String>) {
        var l = list(c).filter { it !in codes } + codes
        if (l.size > KEEP) l = l.takeLast(KEEP)
        prefs(c).edit().putString(KEY, l.joinToString(SEP)).apply()
        printed = l.toSet()
    }

    /** In tem các vận đơn. Chưa nối máy in thì hỏi có mở tem trên trình duyệt (cách cũ) không. */
    fun printLabels(codes: List<String>, app: ChotLiveApp, ui: AppUI) {
        load(app)
        val list = codes.filter { it.isNotEmpty() }.distinct()
        if (list.isEmpty() || list.any { printing.contains(it) }) return
        val size = app.settings.vtpLabelSize
        if (!app.printer.isConnected) {
            ui.confirm = ConfirmItem("Chưa kết nối máy in",
                "Kết nối máy in ở Tôi › Máy in để bấm In tem là in ra luôn. Hoặc mở tem Viettel Post để in bằng cách khác.",
                "Mở tem", cancel = "Để sau", destructive = false) {
                app.scope.launch {
                    val (e, url) = app.client.vtpPrintUrl(list, size)
                    if (e != null) return@launch ui.notify(e)
                    if (url != null) open(app, url, ui)
                }
            }
            return
        }
        printing = printing + list
        app.scope.launch {
            try {
                val (e, url) = app.client.vtpPrintUrl(list, size)
                if (e != null) return@launch ui.notify(e)
                if (url == null) return@launch ui.notify("Không lấy được tem Viettel Post.")
                val data = download(url) ?: return@launch ui.notify("Không tải được tem Viettel Post. Kiểm tra mạng rồi thử lại.")
                if (!isPdf(data)) {
                    // Viettel Post trả trang web (link hết hạn, lỗi…) chứ không phải tem: không in trang đó ra giấy.
                    ui.notify("Viettel Post chưa trả tem dạng in được nên chưa in thẳng. Đã mở tem để bạn xem và in.")
                    open(app, url, ui)
                    return@launch
                }
                val pages = withContext(Dispatchers.Default) { render(app, data, app.settings.paperWidth) }
                if (pages.isEmpty()) return@launch ui.notify("Tem Viettel Post trống, chưa in được. Thử lại sau ít phút.")
                for ((i, page) in pages.withIndex()) {
                    val bytes = withContext(Dispatchers.Default) { TicketRenderer.escpos(page) }
                    val err = app.printer.sendAndWait(bytes)
                    if (err != null) {
                        ui.notify(if (i == 0) "Chưa in được tem. $err" else "Mới in được $i/${pages.size} tem. $err")
                        return@launch
                    }
                }
                remember(app, list)
            } finally {
                printing = printing - list.toSet()
            }
        }
    }

    private fun open(c: Context, url: String, ui: AppUI) {
        try {
            c.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (e: Exception) {
            ui.notify("Không mở được trình duyệt trên máy này.")
        }
    }

    private suspend fun download(url: String): ByteArray? = withContext(Dispatchers.IO) {
        try {
            http.newCall(Request.Builder().url(url).header("Cache-Control", "no-cache").build()).execute().use { r ->
                if (r.code != 200) null else r.body?.bytes()?.takeIf { it.isNotEmpty() }
            }
        } catch (e: Exception) {
            null
        }
    }

    /** Tệp có đầu "%PDF-" trong 1KB đầu. */
    fun isPdf(data: ByteArray): Boolean {
        val head = String(data, 0, minOf(1024, data.size), Charsets.ISO_8859_1)
        return head.contains("%PDF-")
    }

    /**
     * Mỗi trang PDF thành một ảnh rộng đúng `width` chấm: cắt bỏ lề trắng quanh tem rồi phóng vừa khổ giấy.
     * Trang trắng bị bỏ qua.
     */
    private fun render(c: Context, data: ByteArray, width: Int, maxPages: Int = 50): List<Bitmap> {
        val f = File.createTempFile("vtp-label", ".pdf", c.cacheDir)
        val out = mutableListOf<Bitmap>()
        try {
            f.writeBytes(data)
            ParcelFileDescriptor.open(f, ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
                PdfRenderer(fd).use { doc ->
                    for (n in 0 until minOf(doc.pageCount, maxPages)) {
                        doc.openPage(n).use { page -> renderPage(page, width)?.let { out.add(it) } }
                    }
                }
            }
        } catch (e: Exception) {
        } finally {
            f.delete()
        }
        return out
    }

    private fun renderPage(page: PdfRenderer.Page, width: Int): Bitmap? {
        if (page.width < 1 || page.height < 1 || width <= 0) return null
        // Lượt 1: vẽ cả trang rộng 800 chấm để tìm khung có mực.
        val w1 = 800
        val h1 = maxOf(1, Math.round(w1.toFloat() * page.height / page.width))
        if (h1 > 8000) return null
        val probe = Bitmap.createBitmap(w1, h1, Bitmap.Config.ARGB_8888)
        probe.eraseColor(AColor.WHITE)
        page.render(probe, null, null, PdfRenderer.Page.RENDER_MODE_FOR_PRINT)
        val ink = inkBounds(probe) ?: return null.also { probe.recycle() }
        probe.recycle()
        val pad = 4
        val left = maxOf(0, ink.left - pad)
        val right = minOf(w1 - 1, ink.right + pad)
        val top = maxOf(0, ink.top - pad)
        val bottom = minOf(h1 - 1, ink.bottom + pad)
        val cropW = (right - left + 1).toFloat()
        val cropH = (bottom - top + 1).toFloat()
        // Lượt 2: vẽ riêng khung tem, rộng đúng khổ giấy máy in.
        val k = width / cropW
        val outH = maxOf(1, Math.round(cropH * k))
        if (outH > 12000) return null
        val bmp = Bitmap.createBitmap(width, outH, Bitmap.Config.ARGB_8888)
        bmp.eraseColor(AColor.WHITE)
        val s = k * w1 / page.width
        val m = Matrix().apply {
            postScale(s, s)
            postTranslate(-left * k, -top * k)
        }
        page.render(bmp, null, m, PdfRenderer.Page.RENDER_MODE_FOR_PRINT)
        // Nền trong suốt của PDF đã là trắng; ghép lên nền trắng chắc chắn để máy in không ra đen.
        val flat = Bitmap.createBitmap(width, outH, Bitmap.Config.ARGB_8888)
        Canvas(flat).apply { drawColor(AColor.WHITE); drawBitmap(bmp, 0f, 0f, null) }
        bmp.recycle()
        return flat
    }

    /** Khung chấm có mực (sáng < 200). null là trang trắng. */
    private fun inkBounds(b: Bitmap): Rect? {
        val w = b.width
        val h = b.height
        val row = IntArray(w)
        var minX = w; var maxX = -1; var minY = h; var maxY = -1
        for (y in 0 until h) {
            b.getPixels(row, 0, w, 0, y, w, 1)
            for (x in 0 until w) {
                val c = row[x]
                val a = (c ushr 24) and 0xFF
                if (a < 128) continue
                val lum = (((c shr 16) and 0xFF) * 299 + ((c shr 8) and 0xFF) * 587 + (c and 0xFF) * 114) / 1000
                if (lum < 200) {
                    if (x < minX) minX = x
                    if (x > maxX) maxX = x
                    if (y < minY) minY = y
                    if (y > maxY) maxY = y
                }
            }
        }
        return if (maxX < 0) null else Rect(minX, minY, maxX, maxY)
    }
}

/** Nút "In tem" / "In lại tem" / "Đang in…": cam khi chưa in trên máy này, trắng khi đã in. */
@Composable
fun VtpLabelButton(code: String, modifier: Modifier = Modifier) {
    val app = LocalApp.current
    val ui = LocalAppUI.current
    val busy = VtpLabelPrinter.printing.contains(code)
    val done = VtpLabelPrinter.isPrinted(app, code)
    OutlineButton(if (busy) "Đang in…" else if (done) "In lại tem" else "In tem", modifier, IconName.PRINTER,
        filled = !done, enabled = !busy) { VtpLabelPrinter.printLabels(listOf(code), app, ui) }
}
