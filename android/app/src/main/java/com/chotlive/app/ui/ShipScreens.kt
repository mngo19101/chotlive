package com.chotlive.app.ui

import kotlinx.coroutines.delay
import com.chotlive.app.net.VtpQuoteCache
import com.chotlive.app.net.VtpWebFeeCache
import com.chotlive.app.data.Store
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.IntOffset
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import kotlin.math.roundToInt
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.JsonObject
import com.chotlive.app.net.vtpApproveDraft
import com.chotlive.app.net.vtpAdoptDraft
import com.chotlive.app.net.VtpDraftHub
import com.chotlive.app.net.VtpDraftClient
import com.chotlive.app.net.VtpDraftApproveOutcome
import com.chotlive.app.model.VtpDraftBody
import androidx.compose.foundation.horizontalScroll
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.runtime.mutableIntStateOf
import android.content.ClipData
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.widget.Toast
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import com.chotlive.app.ChotLiveApp
import com.chotlive.app.model.Clock
import com.chotlive.app.model.Order
import com.chotlive.app.model.OrderStatus
import com.chotlive.app.model.ShipInfo
import com.chotlive.app.model.ShipState
import com.chotlive.app.model.Vtp
import com.chotlive.app.model.VtpQuote
import com.chotlive.app.model.VtpExtras
import com.chotlive.app.model.VtpSpecial
import com.chotlive.app.net.vtpExtraPrices
import androidx.compose.foundation.layout.heightIn
import com.chotlive.app.model.VtpTrack
import com.chotlive.app.model.dayMonth
import com.chotlive.app.model.groupedNumber
import com.chotlive.app.model.money
import com.chotlive.app.model.timeText
import com.chotlive.app.net.VtpCreateResult
import com.chotlive.app.net.vtpConnected
import com.chotlive.app.net.vtpRunning
import com.chotlive.app.net.refreshVtp
import com.chotlive.app.net.vtpCreate
import com.chotlive.app.net.vtpQuote
import kotlinx.coroutines.launch
import java.io.File
import java.math.BigDecimal
import java.math.RoundingMode

// MARK: - Nhãn và nút dùng chung

/** Chữ trên nút giữa của thẻ đơn và trang chi tiết. */
fun shipButtonLabel(o: Order): String = when (Vtp.state(o)) {
    ShipState.ASK -> "Duyệt đơn"
    ShipState.HOLD -> "Gom sau"
    ShipState.READY -> "Sẵn sàng"
    ShipState.EXPORTED, ShipState.GONE ->
        if (VtpTrack.isReturned(o)) "Hoàn về" else if (o.status == OrderStatus.DELIVERED) "Đã giao" else "Đang giao"
}

@Composable
fun shipButtonColor(o: Order): Color = when (Vtp.state(o)) {
    ShipState.ASK, ShipState.HOLD -> C.ink
    ShipState.READY -> C.accent
    ShipState.EXPORTED, ShipState.GONE ->
        if (VtpTrack.isReturned(o)) C.red else if (o.status == OrderStatus.DELIVERED) C.green else C.accent
}

/** Nhãn trạng thái ở trang chi tiết đơn. */
@Composable
fun ShipBadge(order: Order, fontSize: Float = 12f, height: Float = 25f) {
    when (Vtp.state(order)) {
        ShipState.ASK -> Badge("Đơn mới", fontSize = fontSize, height = height, hPad = 12f)
        ShipState.HOLD -> Badge("Gom sau", C.gomInk, C.gomTag, fontSize, height, 12f)
        ShipState.READY -> Badge("Sẵn sàng", fontSize = fontSize, height = height, hPad = 12f)
        ShipState.EXPORTED, ShipState.GONE ->
            if (VtpTrack.isReturned(order)) Badge("Hoàn về", C.red, C.redSoft, fontSize, height, if (height >= 25) 12f else 8f)
            else StatusBadge(order.status, fontSize, height)
    }
}

/** Nút chọn 2 lựa chọn rộng hết hàng: nền xám, nút đang chọn trắng có bóng nhẹ. */
@Composable
fun SegmentPicker(options: List<Pair<String, String>>, selected: String, enabled: Boolean = true, onSelect: (String) -> Unit) {
    Row(Modifier.fillMaxWidth().height(44.dp).alpha(if (enabled) 1f else 0.6f).capsule(C.segTrack).padding(3.dp)) {
        for ((value, title) in options) {
            val on = value == selected
            Box(
                Modifier.weight(1f).fillMaxSize()
                    .then(if (on) Modifier.shadow(1.5.dp, Capsule) else Modifier)
                    .capsule(if (on) C.segOn else Color.Transparent)
                    .plainTap(enabled) { onSelect(value) },
                contentAlignment = Alignment.Center,
            ) {
                T(title, 14f, if (on) BV.BOLD else BV.SEMIBOLD, if (on) C.ink else C.muted, shrink = true, minScale = 0.85f)
            }
        }
    }
}

/** Nút X tròn 36 ở góc phải bảng dưới. */
@Composable
fun SheetClose(onClick: (() -> Unit)? = null) {
    val ui = LocalAppUI.current
    Box(Modifier.size(36.dp).clip(CircleShape).background(C.field).tap { if (onClick != null) onClick() else ui.dismissSheet() },
        contentAlignment = Alignment.Center) {
        Icon(IconName.CLOSE, 17f, 2.4f)
    }
}

/** Dấu tick tròn cam; rỗng khi chưa chọn hoặc không chọn được. */
@Composable
fun TickCircle(on: Boolean, enabled: Boolean = true) {
    if (on) {
        OnAccent {
            Box(Modifier.size(24.dp).clip(CircleShape).background(C.orange), contentAlignment = Alignment.Center) {
                Icon(IconName.CHECK, 13f, 3f)
            }
        }
    } else {
        Box(Modifier.size(24.dp).border(1.6.dp, if (enabled) C.faint else C.line, CircleShape))
    }
}

@Composable
private fun FieldLabel(s: String) = T(s, 12f, BV.SEMIBOLD, C.muted)

/** "1", "1,5": số gọn, dấu phẩy thập phân. */
private fun plainNumber(v: Double): String =
    BigDecimal(v).setScale(3, RoundingMode.HALF_UP).stripTrailingZeros().toPlainString().replace(".", ",")

/** "1kg", "1,5kg" */
fun weightText(g: Int): String = plainNumber(g / 1000.0) + "kg"

/** Nhãn nhỏ bo tròn trên thẻ ("gộp 2 đơn", "Sẵn sàng gửi"). */
@Composable
fun ShipTag(text: String, color: Color, fill: Color, size: Float = 12f, height: Float = 24f, hPad: Float = 10f, weight: BV = BV.SEMIBOLD) {
    Box(Modifier.height(height.dp).capsule(fill).padding(horizontal = hPad.dp), contentAlignment = Alignment.Center) {
        T(text, size, weight, color, shrink = true, minScale = 0.85f)
    }
}

// MARK: - Thanh Sẵn sàng xuất

/** `connected`: đã kết nối Viettel Post thì soát nháp rồi tạo vận đơn ("Soát & tạo") thay cho xuất Excel ("Xuất VTP"). */
@Composable
fun ReadyExportBanner(groups: List<Vtp.Group>, connected: Boolean, onExport: () -> Unit) {
    val start = Clock.startOfDay(Clock.today())
    val merged = groups.count { it.orders.size > 1 }
    val older = groups.count { g -> g.orders.any { it.lastTs < start } }
    val cod = groups.sumOf { it.summary.cod }
    val failed = if (connected) groups.count { g -> g.orders.any { VtpTrack.lastError(it) != null } } else 0
    val noPhone = if (connected) groups.count { it.summary.problems.contains("Thiếu số điện thoại") } else 0
    val parts = mutableListOf<String>()
    if (failed > 0) parts += "$failed khách tạo vận đơn lỗi"
    if (noPhone > 0) parts += "$noPhone khách thiếu SĐT"
    if (merged > 0) parts += "$merged khách gộp nhiều đơn"
    if (older > 0) parts += "$older khách có đơn duyệt từ ngày trước"
    parts += "Thu hộ ${money(cod)}"

    Row(
        Modifier.fillMaxWidth().cardStyle(18f, C.peachSoft, C.peachLine).padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            // Đã kết nối Viettel Post: đơn ở Chờ gửi là nháp sẵn, bấm Soát & tạo mở bảng nháp.
            T(if (connected) "${groups.size} nháp chờ tạo vận đơn" else "${groups.size} khách sẵn sàng xuất", 14f, BV.BOLD)
            T(parts.joinToString(" · "), 12f, BV.MEDIUM, C.muted, maxLines = 2, lineHeight = 16f)
        }
        OnAccent {
            Row(
                Modifier.height(40.dp).capsule(C.orange).tap(onClick = onExport).padding(horizontal = 15.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Icon(if (connected) IconName.TRUCK else IconName.DOWNLOAD, 15f, 2.4f)
                T(if (connected) "Soát & tạo" else "Xuất VTP", 14f, BV.BOLD, maxLines = 1)
            }
        }
    }
}

// MARK: - Bảng Duyệt đơn

/** Giá trị các ô lúc mở bảng Duyệt đơn, lấy từ cài đặt đã lưu trên các đơn. */
private class ReviewStart(focus: Order?, pending: List<Order>, draftIds: Set<String>?, preselect: Set<String>? = null) {
    // Sửa nháp (hoặc mở từ hồ sơ khách với một đơn): chỉ tick các đơn đó, đơn khác của khách vẫn hiện nhưng không tick sẵn.
    private val own = (draftIds ?: preselect)?.let { ids -> pending.filter { ids.contains(it.id) } } ?: emptyList()
    val list = own.ifEmpty { pending }
    val checked: Set<String> = list.map { it.id }.toSet()
    val pay: String = (list + listOfNotNull(focus)).mapNotNull { it.ship?.pay }.let { pays ->
        if (pays.contains("paid") || pays.contains("shipOnly")) "paid" else "cod"
    }
    val payer: String = list.asReversed().mapNotNull { it.ship?.payer }.firstOrNull { it == "sender" || it == "receiver" }
        ?: if (pay == "cod") "receiver" else "sender"
    val deposit: String = list.sumOf { it.ship?.deposit ?: 0 }.toString()
    val fee: Int? = list.asReversed().firstNotNullOfOrNull { it.ship?.shipFee }
    val weight: String = plainNumber((list.mapNotNull { it.ship?.weightG }.filter { it > 0 }.maxOrNull() ?: Vtp.DEFAULT_WEIGHT_G) / 1000.0)
    private val sized = list.asReversed().mapNotNull { it.ship }.firstOrNull { it.lengthCm != null }
    val length: String = sized?.lengthCm?.toString() ?: ""
    val width: String = sized?.widthCm?.toString() ?: ""
    val height: String = sized?.heightCm?.toString() ?: ""
    /** Sửa nháp: COD đã sửa tay lúc duyệt thì giữ nguyên, không lặng lẽ quay về số tự cộng. */
    val manualCod: Int? = if (draftIds != null) list.asReversed().firstNotNullOfOrNull { it.ship?.codOverride } else null
    /** Giá trị đơn đã sửa tay lúc duyệt trước thì giữ nguyên. */
    val manualGoods: Int? = list.asReversed().firstNotNullOfOrNull { it.ship?.goodsOverride }
    val goodsName: String = list.asReversed().mapNotNull { it.ship?.goodsName }.firstOrNull { it.isNotEmpty() } ?: ""
    private val ships = (list + listOfNotNull(focus)).asReversed().mapNotNull { it.ship }
    /** Đã duyệt lần nào chưa: chưa thì dùng mặc định shop đã bật cho đơn sau. */
    val reviewed = list.any { Vtp.state(it) != ShipState.ASK }
    val savedExtras: String? = ships.firstNotNullOfOrNull { it.extras }
    /** Tính chất hàng tick lần duyệt trước (mã bắt buộc không lưu, tự thêm theo giá trị / cân nặng). */
    val special: List<String> = VtpSpecial.clean(ships.firstNotNullOfOrNull { it.special })
    val savedNote: String? = ships.firstNotNullOfOrNull { it.orderNote }
}

/** Nối các phần ghi chú bằng "; ", bỏ phần trống và phần trùng. */
private fun joinNote(parts: List<String>): String {
    val out = mutableListOf<String>()
    for (p in parts.flatMap { it.split(";") }.map { VtpExtras.cleanText(it) }) {
        if (p.isNotEmpty() && out.none { it.equals(p, ignoreCase = true) }) out.add(p)
    }
    return out.joinToString(VtpExtras.SEPARATOR)
}

private enum class ReviewPicker { EXTRAS, SPECIAL, NOTES }

/**
 * Bảng Duyệt đơn đang dở khi bấm Sửa địa chỉ hay Thêm / sửa sản phẩm. Bảng bị đóng để mở trang sửa, nên lưu các ô
 * đã nhập ở đây theo mã đơn; mở lại bảng thì điền lại rồi xoá (giống ReviewResume bên iPhone).
 */
private object ReviewResume {
    data class Form(
        val checked: Set<String>, val pay: String, val payer: String, val depositText: String, val weightInput: String,
        val lengthText: String, val widthText: String, val heightText: String, val codEdited: Boolean, val codText: String,
        val valueEdited: Boolean, val valueText: String, val goodsText: String, val extras: List<String>,
        val special: List<String>, val notePicks: List<String>, val noteOther: String,
    )

    val forms = HashMap<String, Form>()
}

private const val NO_ADDRESS_TEXT = "Viettel Post chưa đọc được địa chỉ khách nên chưa tính được giá. Nhập đủ số nhà, phường, tỉnh ở mục Người nhận rồi mở lại bảng này."

/** Gõ tới đâu chèn dấu "." tới đó cho dễ đọc: "150000" → "150.000". */
private fun moneyInput(s: String): String {
    val d = s.filter { it.isDigit() }.take(9).trimStart('0')
    return if (d.isEmpty()) (if (s.any { it.isDigit() }) "0" else "") else groupedNumber(d.toInt())
}

/**
 * `draftIds`: mở từ nút Sửa ở "Hàng & tiền" của một nháp vận đơn. Chỉ tick sẵn đúng các đơn của nháp đó,
 * giữ số COD đã sửa tay, và lưu xong thì quay lại nháp. null là duyệt đơn bình thường.
 */
@Composable
fun ShipReviewSheet(orderId: String, draftIds: Set<String>? = null, preselect: Set<String>? = null) {
    val app = LocalApp.current
    val store = app.store
    val settings = app.settings
    val client = app.client
    val ui = LocalAppUI.current
    val all = remember(store.customers) { store.allOrders() }
    val focus = all.firstOrNull { it.id == orderId }
    val pending = remember(all, orderId) { focus?.let { Vtp.pendingOrders(it.customer.id, all) } ?: emptyList() }
    val isSent = focus != null && !Vtp.state(focus).isPending

    val start = remember { ReviewStart(focus, pending, draftIds, preselect) }
    // Vừa sửa địa chỉ / sản phẩm xong quay lại: điền lại đúng những gì đã nhập trước khi bấm Sửa.
    // COD và giá trị hàng chưa sửa tay thì tự cộng lại theo món mới.
    val saved = remember { ReviewResume.forms.remove(orderId) }
    var checked by remember {
        // Đơn đã tick mà nay không còn chờ duyệt thì bỏ; không còn đơn nào thì giữ lựa chọn vừa nạp.
        val still = saved?.checked?.intersect(pending.map { it.id }.toSet()) ?: emptySet()
        mutableStateOf(still.ifEmpty { start.checked })
    }
    var pay by remember { mutableStateOf(saved?.pay ?: start.pay) }
    var payer by remember { mutableStateOf(saved?.payer ?: start.payer) }
    var depositText by remember { mutableStateOf(saved?.depositText ?: start.deposit) }
    var weightInput by remember { mutableStateOf(saved?.weightInput ?: start.weight) }
    var lengthText by remember { mutableStateOf(saved?.lengthText ?: start.length) }
    var widthText by remember { mutableStateOf(saved?.widthText ?: start.width) }
    var heightText by remember { mutableStateOf(saved?.heightText ?: start.height) }
    // Đã sửa tay ô COD: số sửa tay thắng số tự cộng cho tới khi bấm "Tự tính" hoặc đổi lựa chọn khác.
    var codEdited by remember { mutableStateOf(saved?.codEdited ?: (start.manualCod != null)) }
    var codText by remember { mutableStateOf(saved?.codText ?: (start.manualCod?.let { groupedNumber(it) } ?: "")) }
    // Giá trị đơn hàng: ô "Giá trị hàng" khai với Viettel Post. Mặc định là tổng tiền các đơn đang tick,
    // sửa tay được (khách cọc, giảm giá...). Không đổi tiền thu hộ.
    var valueEdited by remember { mutableStateOf(saved?.valueEdited ?: (start.manualGoods != null)) }
    var valueText by remember { mutableStateOf(saved?.valueText ?: (start.manualGoods?.let { groupedNumber(it) } ?: "")) }
    /** Tên hàng khi cài đặt Máy in để trống: bảng có ô nhập tên hàng cho từng lần duyệt. */
    var goodsText by remember { mutableStateOf(saved?.goodsText ?: start.goodsName) }

    // Dịch vụ cộng thêm, tính chất hàng hóa đặc biệt và ghi chú vận đơn, chọn trong bảng con giống trang tạo đơn viettelpost.vn.
    var picker by remember { mutableStateOf<ReviewPicker?>(null) }
    var templates by remember { mutableStateOf(settings.noteTemplates) }
    var templatesFromAccount by remember { mutableStateOf(false) }
    var templatesLoading by remember { mutableStateOf(false) }
    var templatesError by remember { mutableStateOf<String?>(null) }
    var extras by remember {
        mutableStateOf(saved?.extras ?: start.savedExtras?.let { VtpExtras.clean(it) }
            ?: if (!start.reviewed && settings.extrasRemember) VtpExtras.clean(settings.extrasDefault) else emptyList())
    }
    var special by remember { mutableStateOf(saved?.special ?: start.special) }
    /** Đơn đã có ghi chú lưu từ lần duyệt trước: không tự tick mẫu "Mặc định chọn" của Viettel Post đè lên. */
    val noteSaved = start.savedNote != null
    val noteStart = remember {
        val note = start.savedNote ?: joinNote(listOf(if (!start.reviewed && settings.noteRemember) settings.noteDefault else "",
            focus?.customer?.address?.note ?: ""))
        VtpExtras.split(note, templates)
    }
    var notePicks by remember { mutableStateOf(saved?.notePicks ?: noteStart.first) }
    var noteOther by remember { mutableStateOf(saved?.noteOther ?: noteStart.second) }

    /** Các ô đang nhập, để mở lại bảng sau khi sang trang sửa. */
    fun snapshot() = ReviewResume.Form(
        checked, pay, payer, depositText, weightInput, lengthText, widthText, heightText, codEdited, codText,
        valueEdited, valueText, goodsText, extras, special, notePicks, noteOther,
    )
    /** Giá từng dịch vụ cho đơn đang duyệt; null trong bảng là gói đang chọn không nhận dịch vụ đó. */
    var prices by remember { mutableStateOf(mapOf<String, Int?>()) }
    var pricesKey by remember { mutableStateOf("") }
    var pricesLoading by remember { mutableStateOf(false) }
    var pricesError by remember { mutableStateOf<String?>(null) }

    fun digits(s: String): Int? = s.filter { it.isDigit() }.take(9).toIntOrNull()
    fun cm(s: String): Int? = s.filter { it.isDigit() }.take(4).toIntOrNull()?.takeIf { it > 0 }
    val deposit = digits(depositText) ?: 0
    val weightG = (weightInput.replace(",", ".").trim().toDoubleOrNull() ?: 0.0).let { kg ->
        if (kg > 0) Math.round(minOf(kg, 1000.0) * 1000).toInt() else Vtp.DEFAULT_WEIGHT_G
    }
    val codValue = if (codEdited) digits(codText) else null
    // Từ 10kg Viettel Post cần kích thước kiện: hiện 3 ô Dài / Rộng / Cao và bắt buộc nhập.
    val needsSize = weightG >= Vtp.SIZE_REQUIRED_G
    val sizeMissing = needsSize && (cm(lengthText) == null || cm(widthText) == null || cm(heightText) == null)
    val chosen = pending.filter { checked.contains(it.id) }
    val autoGoods = chosen.ifEmpty { listOfNotNull(focus) }.sumOf { maxOf(0, it.total) }
    val goodsValue = if (valueEdited) digits(valueText) ?: 0 else null
    val goodsSetting = Vtp.cleanGoods(settings.goodsName)
    val asksGoods = goodsSetting.isEmpty()
    val goodsMissing = asksGoods && Vtp.cleanGoods(goodsText).isEmpty()
    // Máy chủ đã trả lời là chưa kết nối Viettel Post phần 1: duyệt xong chuyển thẳng Đang giao, không qua Chờ gửi.
    // `vtp` null là chưa hỏi xong thì vẫn vào Chờ gửi như cũ. Sửa Hàng & tiền của nháp thì luôn ở Chờ gửi.
    val shipsDirect = draftIds == null && client.vtp != null && !client.vtpConnected

    // Ghi chú sẽ gửi Viettel Post: mẫu đã tick + nội dung khác, cắt theo giới hạn 150 byte của Viettel Post.
    val noteText = VtpExtras.compose(notePicks, templates, noteOther)
    val noteValue = VtpDraftBody.clip(noteText, VtpExtras.MAX_NOTE_BYTES)
    val noteTooLong = VtpExtras.bytes(noteText) > VtpExtras.MAX_NOTE_BYTES

    /** Cài đặt đang chọn trong bảng, ghi vào đơn khi bấm nút. */
    fun patch(first: Boolean, cod: Int?) = ShipInfo(
        pay = pay, payer = payer, deposit = if (first) deposit else 0, shipFee = start.fee, codOverride = cod,
        goodsOverride = goodsValue, weightG = weightG,
        lengthCm = if (needsSize) cm(lengthText) else null, widthCm = if (needsSize) cm(widthText) else null,
        heightCm = if (needsSize) cm(heightText) else null,
        // Giữ cả khi cài đặt đang có tên hàng, để lỡ xoá trống cài đặt thì tên đã nhập vẫn còn.
        goodsName = Vtp.cleanGoods(goodsText).ifEmpty { null },
        extras = VtpExtras.joined(extras),
        special = VtpSpecial.joined(special),
        orderNote = noteValue.ifEmpty { null },
    )

    // Tính thử đúng như lúc xuất: tiền cọc ở đơn đầu, các cài đặt khác ở mọi đơn. Kèm cả số thu hộ nhập tay,
    // để cảnh báo đơn dưới 17.000đ đúng với số sẽ gửi đi (autoCod không đổi theo số này).
    val trial = focus?.let { f ->
        val list = chosen.ifEmpty { listOf(f) }
        Vtp.summarize(list.mapIndexed { i, o -> Vtp.Line(o.total, o.productCount, patch(i == 0, codValue)) },
            f.customer.address, f.customer.nickname, goodsSetting = goodsSetting)
    }
    // Chưa sửa tay thì ô COD luôn hiện số tự cộng theo các lựa chọn đang có.
    val codShown = if (codEdited) codText else groupedNumber(trial?.autoCod ?: 0)
    val valueShown = if (valueEdited) valueText else groupedNumber(autoGoods)

    /** Mã Viettel Post bắt buộc với đơn đang duyệt (giá trị / thu hộ từ 3 triệu, từ 100kg, cạnh từ 1,5m). */
    val requiredSpecial = trial?.let { VtpSpecial.required(it.goods, it.cod, it.weightG, it.size) } ?: emptyList()
    fun refused(code: String) = prices.containsKey(code) && prices[code] == null
    fun total(codes: List<String>): Int? {
        if (codes.isEmpty()) return 0
        var sum = 0
        for (c in codes) sum += (prices[c] ?: return null)
        return sum
    }
    val extrasTotal = total(extras)
    val specialOn = VtpSpecial.clean(special + requiredSpecial)
    val specialTotal = total(specialOn)

    /** Hỏi máy chủ giá từng dịch vụ cho đúng đơn này (địa chỉ, cân nặng, giá trị, thu hộ, gói). Đơn không đổi thì không hỏi lại. */
    fun loadPrices() {
        val f = focus ?: return
        val t = trial ?: return
        if (!client.vtpConnected) return
        val list = chosen.ifEmpty { listOf(f) }
        val svc = settings.vtpService
        val size = t.size?.let { "${it.first}x${it.second}x${it.third}" } ?: ""
        val key = listOf(t.address.line, "${t.cod}", "${t.goods}", "${t.weightG}", size, svc).joinToString("|")
        if ((key == pricesKey && pricesError == null) || pricesLoading) return
        // Viettel Post chỉ tính giá khi có địa chỉ khách đủ (số nhà, phường, tỉnh): báo rõ ngay, không hỏi máy chủ.
        if (!t.address.ok) {
            prices = emptyMap()
            pricesKey = ""
            pricesError = NO_ADDRESS_TEXT
            return
        }
        val g = Vtp.Group(f.customer, list, emptyList(), t)
        // Giá từng mã tính riêng so với cước không kèm gì, như trang viettelpost.vn hiện.
        val payload = JsonObject(VtpTrack.payload(g) + mapOf("extras" to JsonPrimitive(""), "special" to JsonPrimitive("")))
        pricesLoading = true
        pricesError = null
        app.scope.launch {
            val (e, r) = client.vtpExtraPrices(svc, payload)
            pricesLoading = false
            if (e != null) {
                pricesError = if (e.contains("RECEIVER_ADDRESS")) NO_ADDRESS_TEXT else e
                return@launch
            }
            prices = r
            pricesKey = key
            // Dịch vụ đã chọn mà gói đang chọn không nhận: bỏ tick, kẻo Viettel Post từ chối cả vận đơn.
            val refusedNow = extras.filter { r.containsKey(it) && r[it] == null }
            if (refusedNow.isNotEmpty()) {
                extras = extras - refusedNow.toSet()
                ui.notify("Bỏ chọn ${VtpExtras.names(refusedNow)}: gói đang chọn không nhận.")
            }
        }
    }

    val noteAccount = app.vtpDrafts.current.takeIf { it.loggedIn && !it.sessionExpired }

    /** Ghi chú mẫu lấy thẳng từ tài khoản Viettel Post (phần 2); chưa đăng nhập thì dùng 5 mẫu chung của Viettel Post. */
    fun loadTemplates() {
        val account = noteAccount ?: return
        if (templatesLoading) return
        templatesLoading = true
        templatesError = null
        app.scope.launch {
            try {
                val (list0, selected) = account.noteTemplates()
                val list = list0.ifEmpty { VtpExtras.defaultTemplates }
                val current = VtpExtras.compose(notePicks, templates, noteOther)
                templates = list
                templatesFromAccount = true
                settings.noteTemplates = list
                // Tách lại ghi chú theo mẫu mới; đơn chưa có ghi chú lưu thì tick sẵn mẫu bật "Mặc định chọn".
                val (picks0, other) = VtpExtras.split(current, list)
                var picks = picks0
                if (!noteSaved) for (t in selected) if (!picks.contains(t)) picks = picks + t
                notePicks = picks
                noteOther = other
            } catch (e: Exception) {
                templatesError = e.message ?: "Lỗi không rõ"
            } finally {
                templatesLoading = false
            }
        }
    }

    /** Bấm Xác nhận / Gom sau: bật "mặc định" thì nhớ lựa chọn này cho đơn chưa duyệt lần sau. */
    fun rememberDefaults() {
        if (settings.extrasRemember) settings.updateExtrasDefault(VtpExtras.joined(extras) ?: "")
        if (settings.noteRemember) {
            // Ghi chú giao hàng riêng của khách này không được nhớ sang khách khác.
            val own = VtpExtras.cleanText(focus?.customer?.address?.note ?: "").lowercase()
            val parts = noteValue.split(";").map { VtpExtras.cleanText(it) }
                .filter { it.isNotEmpty() && (own.isEmpty() || it.lowercase() != own) }
            settings.updateNoteDefault(parts.joinToString(VtpExtras.SEPARATOR))
        }
    }

    /** Quay lại tab Chờ gửi (danh sách nháp nằm ngay trong tab); `open` thì mở lại Soát chi tiết của khách này. */
    fun backToDraft(open: Boolean) {
        val customerId = focus?.customer?.id
        ui.onSheetClosed = null
        ui.tab = AppTab.ORDERS
        ui.ordersFilter = 2
        val still = customerId != null && Vtp.readyGroups(store.allOrders()).any { it.id == customerId }
        if (open && still) ui.present(0.42f) { VtpExportSheet(customerId, asSheet = true) } else ui.dismissSheet()
    }

    // Mở từ Soát chi tiết: đóng bảng này kiểu gì (kéo xuống, chạm nền, nút Back...) cũng về lại bảng Soát của khách đó,
    // miễn khách còn ở Chờ gửi.
    LaunchedEffect(Unit) {
        val customerId = focus?.customer?.id
        if (draftIds == null || customerId == null) return@LaunchedEffect
        ui.onSheetClosed = {
            if (Vtp.readyGroups(store.allOrders()).any { it.id == customerId }) {
                ui.tab = AppTab.ORDERS
                ui.ordersFilter = 2
                ui.present(0.42f) { VtpExportSheet(customerId, asSheet = true) }
            }
        }
    }

    /** Sang trang Sửa địa chỉ: nhớ các ô đang nhập, sửa xong (Lưu hoặc quay lại) thì mở lại bảng này cho đơn này. */
    fun editAddress(customerId: String) {
        ReviewResume.forms[orderId] = snapshot()
        val ids = draftIds
        ui.resumeAfterPop { ui.present(0.42f) { ShipReviewSheet(orderId, ids) } }
        // Sang trang sửa địa chỉ: không bật bảng Soát lên đè; sửa xong bảng này tự mở lại.
        ui.onSheetClosed = null
        ui.dismissSheet()
        ui.push(Route.AddressEdit(customerId))
    }

    /** Sang trang Chỉnh sửa đơn (thêm, bớt, sửa giá món). Lưu hoặc quay lại thì mở lại bảng này, giữ các ô đang nhập. */
    fun editItems(o: Order) {
        ReviewResume.forms[orderId] = snapshot()
        val id = orderId
        val ids = draftIds
        val customerId = o.customer.id
        ui.resumeAfterPop {
            // Bỏ hết món thì đơn bị xoá: mở lại theo đơn khác còn chờ duyệt của khách, không còn đơn nào thì thôi.
            var target = id
            if (store.order(id) == null) {
                val next = Vtp.pendingOrders(customerId, store.allOrders()).lastOrNull()
                if (next == null) {
                    ReviewResume.forms.remove(id)
                    return@resumeAfterPop
                }
                target = next.id
                ReviewResume.forms.remove(id)?.let { ReviewResume.forms[target] = it }
            }
            val keep = ids?.filter { store.order(it) != null }?.toSet()
            ui.present(0.42f) { ShipReviewSheet(target, keep) }
        }
        ui.onSheetClosed = null
        ui.dismissSheet()
        ui.push(Route.OrderEdit(o.id))
    }

    /** Xoá hẳn một đơn trong bảng. Còn đơn khác của khách thì bảng ở lại, hết đơn thì đóng. */
    fun deleteOrder(o: Order) {
        val rest = pending.filter { it.id != o.id }.map { it.id }
        val draftCodes = listOfNotNull(o.ship?.draftCode?.takeIf { it.isNotEmpty() })
        confirmDelete(o, store, ui) {
            checked = checked - o.id
            if (draftCodes.isNotEmpty()) {
                ui.notify("Đã xoá đơn. Nháp ${draftCodes.joinToString(", ")} trên Viettel Post vẫn còn: đẩy lại nháp hoặc xoá nháp ở Soát chi tiết.")
            }
            val next = rest.lastOrNull()
            if (next == null) {
                ui.dismissSheet()
            } else if (o.id == orderId) {
                // Đơn đang mở bị xoá: mở lại bảng theo đơn còn lại, giữ các ô đang nhập.
                ReviewResume.forms[next] = snapshot()
                val ids = draftIds?.minus(o.id)
                ui.present(0.42f) { ShipReviewSheet(next, ids) }
            } else {
                valueEdited = false
                codEdited = false
            }
        }
    }

    fun apply(state: ShipState) {
        val ids = chosen.map { it.id }
        if (ids.isEmpty()) return ui.notify("Tick ít nhất một đơn.")
        // Gửi thẳng Đang giao (chưa kết nối Viettel Post) thì không tạo vận đơn: không bắt kích thước, tên hàng.
        val direct = state == ShipState.READY && shipsDirect
        if (state == ShipState.READY && !direct && sizeMissing) return ui.notify("Hàng từ 10kg phải nhập đủ kích thước dài, rộng, cao (cm).")
        if (state == ShipState.READY && !direct && goodsMissing) return ui.notify("Nhập tên hàng trước khi gửi.")
        rememberDefaults()
        // Đơn đang Chờ gửi mà bị bỏ tick: đưa về chưa duyệt, không thì lúc tạo vận đơn vẫn bị gộp chung và cộng tiền.
        val dropped = if (state == ShipState.READY) {
            pending.filter { !checked.contains(it.id) && Vtp.state(it) == ShipState.READY }.map { it.id }
        } else emptyList()
        if (direct) store.approveAndShip(ids, patch(true, codValue), dropped)
        else store.approve(ids, state, patch(true, codValue), dropped)
        // Lưu thì mở lại nháp để soát tiếp.
        if (draftIds != null) backToDraft(state == ShipState.READY) else ui.dismissSheet()
    }

    // Nhớ chỗ đang cuộn ở bảng chính: mở bảng con (dịch vụ, ghi chú) rồi bấm Xong thì về đúng chỗ cũ.
    val reviewScroll = rememberScrollState()
    Column(Modifier.fillMaxWidth().height(sheetHeight(LocalSheetMaxHeight.current * 0.1f))) {
        val p = picker
        if (p != null && focus != null) {
            // Bảng con: dịch vụ cộng thêm, tính chất hàng hoá đặc biệt, ghi chú.
            Row(Modifier.fillMaxWidth().padding(start = Metrics.GUTTER.dp, end = Metrics.GUTTER.dp, bottom = 12.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Box(Modifier.size(36.dp).clip(CircleShape).background(C.field).tap { picker = null }, contentAlignment = Alignment.Center) {
                    Icon(IconName.CHEVRON_LEFT, 17f, 2.4f)
                }
                T(when (p) { ReviewPicker.EXTRAS -> "Dịch vụ cộng thêm"; ReviewPicker.SPECIAL -> "Tính chất hàng hóa đặc biệt"; ReviewPicker.NOTES -> "Ghi chú đơn hàng" },
                    20f, BV.HEAVY, C.ink, Modifier.weight(1f), track = -0.3f, shrink = true, minScale = 0.75f)
                if (p == ReviewPicker.NOTES) {
                    if (templatesLoading) T("Đang tải…", 12f, BV.SEMIBOLD, C.faint)
                    else if (noteAccount != null) T("Tải lại", 13f, BV.BOLD, C.accent, Modifier.plainTap { loadTemplates() })
                } else {
                    if (pricesLoading) T("Đang hỏi giá…", 12f, BV.SEMIBOLD, C.faint)
                    else if (prices.isNotEmpty()) T("giá đã gồm VAT", 12f, BV.SEMIBOLD, C.faint)
                }
            }
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = Metrics.GUTTER.dp, end = Metrics.GUTTER.dp, bottom = 12.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)) {
                when (p) {
                    ReviewPicker.EXTRAS -> {
                        Column(Modifier.fillMaxWidth().cardStyle(16f)) {
                            VtpExtras.all.forEachIndexed { i, svc ->
                                if (i > 0) HairLine(Modifier.padding(start = 50.dp))
                                val on = extras.contains(svc.code)
                                val off = refused(svc.code)
                                val price = prices[svc.code]
                                Row(Modifier.fillMaxWidth().heightIn(min = 50.dp).plainTap {
                                    if (!off) extras = if (on) extras - svc.code else VtpExtras.clean(extras + svc.code)
                                }.padding(horizontal = 14.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                    TickCircle(on && !off, !off)
                                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                        T(svc.name, 15f, BV.SEMIBOLD, if (off) C.faint else C.ink)
                                        if (off) T("Gói đang chọn không nhận", 11.5f, BV.MEDIUM, C.faint)
                                        else if (svc.code == "GBH" && trial != null) T("Theo giá trị đơn ${money(trial.goods)}", 11.5f, BV.MEDIUM, C.muted)
                                    }
                                    if (price != null) T(money(price), 14f, BV.BOLD, if (on) C.ink else C.muted, maxLines = 1)
                                    else if (off) T("—", 14f, BV.BOLD, C.faint)
                                }
                            }
                        }
                        val e = pricesError
                        if (e != null) T("Chưa hỏi được giá: $e", 12.5f, BV.MEDIUM, C.red)
                        else if (!client.vtpConnected) T("Kết nối Viettel Post phần 1 (Tôi › ViettelPost) để xem giá từng dịch vụ.", 12.5f, BV.MEDIUM, C.muted)
                        Row(Modifier.padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                            T("Mặc định chọn cho các đơn tiếp theo", 14f, BV.SEMIBOLD, modifier = Modifier.weight(1f))
                            Toggle(settings.extrasRemember) { settings.updateExtrasRemember(it) }
                        }
                    }
                    ReviewPicker.SPECIAL -> {
                        Column(Modifier.fillMaxWidth().cardStyle(16f)) {
                            VtpSpecial.all.forEachIndexed { i, item ->
                                if (i > 0) HairLine(Modifier.padding(start = 50.dp))
                                val locked = requiredSpecial.contains(item.code)
                                val on = locked || special.contains(item.code)
                                val off = !locked && refused(item.code)
                                val price = prices[item.code]
                                Row(Modifier.fillMaxWidth().heightIn(min = 50.dp).plainTap {
                                    if (locked || off) return@plainTap
                                    special = if (on) special - item.code else VtpSpecial.clean(special + item.code)
                                    // Lần đầu tick: hỏi giá để shop thấy phụ phí ngay.
                                    if (prices.isEmpty()) loadPrices()
                                }.padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                    TickCircle(on && !off, !off && !locked)
                                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                        T(item.name, 15f, BV.SEMIBOLD, if (off) C.faint else C.ink)
                                        when {
                                            off -> T("Gói đang chọn không nhận", 11.5f, BV.MEDIUM, C.faint)
                                            locked -> T("Bắt buộc · ${item.hint}", 11.5f, BV.MEDIUM, C.orange)
                                            item.hint.isNotEmpty() -> T(item.hint, 11.5f, BV.MEDIUM, C.muted)
                                        }
                                    }
                                    if (price != null) T("+" + money(price), 14f, BV.BOLD, if (on) C.ink else C.muted, maxLines = 1)
                                    else if (off) T("—", 14f, BV.BOLD, C.faint)
                                }
                            }
                        }
                        if (requiredSpecial.isNotEmpty()) {
                            T("Viettel Post bắt buộc ${VtpSpecial.names(requiredSpecial)} với đơn này, không bỏ chọn được.", 12.5f, BV.MEDIUM, C.muted)
                        }
                        pricesError?.let { T("Chưa hỏi được giá: $it", 12.5f, BV.MEDIUM, C.red) }
                    }
                    ReviewPicker.NOTES -> {
                        T(if (templatesFromAccount) "GHI CHÚ MẪU · TỪ TÀI KHOẢN VIETTEL POST" else "GHI CHÚ MẪU VIETTEL POST",
                            11.5f, BV.BOLD, C.muted, Modifier.padding(start = 4.dp), track = 0.4f)
                        Column(Modifier.fillMaxWidth().cardStyle(16f)) {
                            templates.forEachIndexed { i, t ->
                                if (i > 0) HairLine(Modifier.padding(start = 50.dp))
                                val on = notePicks.contains(t)
                                Row(Modifier.fillMaxWidth().heightIn(min = 50.dp).plainTap {
                                    notePicks = if (on) notePicks - t else notePicks + t
                                }.padding(horizontal = 14.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                    TickCircle(on)
                                    T(t, 15f, BV.SEMIBOLD, modifier = Modifier.weight(1f))
                                }
                            }
                        }
                        val te = templatesError
                        if (te != null) T("Chưa đọc được mẫu của tài khoản: $te", 12f, BV.MEDIUM, C.red)
                        else if (noteAccount == null) T("Đăng nhập Viettel Post phần 2 để lấy đúng ghi chú mẫu của tài khoản bạn.", 12f, BV.MEDIUM, C.muted)
                        T("NỘI DUNG KHÁC · TỰ ĐIỀN", 11.5f, BV.BOLD, C.muted, Modifier.padding(start = 4.dp, top = 6.dp), track = 0.4f)
                        Box(Modifier.fillMaxWidth().heightIn(min = 64.dp).cardStyle(12f).padding(horizontal = 14.dp, vertical = 12.dp)) {
                            PlainField(noteOther, { noteOther = it }, "Ví dụ: Giao sau 17h giúp shop", 15f, BV.SEMIBOLD,
                                Modifier.fillMaxWidth(), singleLine = false, maxLines = 5)
                        }
                        Row(Modifier.padding(horizontal = 4.dp)) {
                            T("Chữ có dấu tính 2-3 ký tự", 11.5f, BV.MEDIUM, C.faint, Modifier.weight(1f))
                            T("${VtpExtras.bytes(noteText)}/${VtpExtras.MAX_NOTE_BYTES}", 12f, BV.BOLD, if (noteTooLong) C.red else C.muted)
                        }
                        if (noteTooLong) T("Ghi chú dài quá giới hạn Viettel Post, phần cuối sẽ bị cắt.", 12f, BV.MEDIUM, C.red)
                        Row(Modifier.padding(horizontal = 4.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                            T("Mặc định lưu ghi chú này cho các đơn tiếp theo", 14f, BV.SEMIBOLD, modifier = Modifier.weight(1f))
                            Toggle(settings.noteRemember) { settings.updateNoteRemember(it) }
                        }
                    }
                }
            }
            Column(Modifier.fillMaxWidth().padding(start = Metrics.GUTTER.dp, end = Metrics.GUTTER.dp, top = 10.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp)) {
                val (left, right) = when (p) {
                    ReviewPicker.EXTRAS -> (if (extras.isEmpty()) "Chưa chọn dịch vụ" else "${extras.size} dịch vụ") to
                        (extrasTotal?.let { if (it > 0) "+" + money(it) else "" } ?: "")
                    ReviewPicker.SPECIAL -> (if (specialOn.isEmpty()) "Chưa chọn tính chất" else "${specialOn.size} tính chất") to
                        (specialTotal?.let { if (it > 0) "+" + money(it) else "" } ?: "")
                    ReviewPicker.NOTES -> "" to ""
                }
                if (left.isNotEmpty() || right.isNotEmpty()) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        T(left, 13.5f, BV.SEMIBOLD, C.muted, Modifier.weight(1f))
                        T(right, 15f, BV.HEAVY)
                    }
                }
                PrimaryButton("Xong", fontSize = 15f) { picker = null }
            }
            return@Column
        }

        Row(Modifier.fillMaxWidth().padding(start = Metrics.GUTTER.dp, end = Metrics.GUTTER.dp, bottom = 12.dp),
            verticalAlignment = Alignment.CenterVertically) {
            T(if (draftIds == null) "Duyệt đơn" else "Sửa hàng & tiền", 20f, BV.HEAVY, C.ink, Modifier.weight(1f), track = -0.3f)
            // Đóng khi đang sửa nháp: không lưu gì, quay lại đúng nháp đó.
            if (draftIds == null) SheetClose() else SheetClose { backToDraft(true) }
        }
        if (focus == null) {
            Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                T("Đơn không còn tồn tại", 14f, BV.MEDIUM, C.muted)
            }
            return@Column
        }
        Column(
            Modifier.weight(1f).verticalScroll(reviewScroll)
                .padding(start = Metrics.GUTTER.dp, end = Metrics.GUTTER.dp, bottom = 12.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            if (isSent) {
                SentBox(focus)
            } else {
                // Danh sách đơn
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    T(if (pending.size > 1) "GỘP ${pending.size} ĐƠN" else "ĐƠN DUYỆT", 12f, BV.BOLD, C.muted,
                        Modifier.padding(start = 4.dp), track = 0.4f)
                    Column(Modifier.fillMaxWidth().cardStyle(18f)) {
                        pending.forEachIndexed { i, o ->
                            if (i > 0) HairLine(Modifier.padding(start = 50.dp))
                            val on = checked.contains(o.id)
                            ReviewOrderRow(o, on, onEdit = { editItems(o) }, onDelete = { deleteOrder(o) }) {
                                checked = if (on) checked - o.id else checked + o.id
                                valueEdited = false
                                codEdited = false
                            }
                        }
                    }
                    // Thiếu kích thước, tên hàng: báo ngay dưới ô nhập, không ở đây (nút Sửa ở đây là sửa địa chỉ).
                    val warn = trial?.problems?.filter { !it.contains("kích thước") && it != Vtp.GOODS_NAME_MISSING } ?: emptyList()
                    if (warn.isNotEmpty()) {
                        Row(Modifier.padding(horizontal = 4.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            T(warn.joinToString(" · "), 12.5f, BV.MEDIUM, C.red, Modifier.weight(1f, fill = false))
                            T("Sửa", 12.5f, BV.BOLD, C.accent, Modifier.plainTap { editAddress(focus.customer.id) })
                        }
                    }
                }

                // Ô nhập
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    FieldLabel("Tiền hàng")
                    SegmentPicker(listOf("cod" to "Thu tiền hàng", "paid" to "Đã bank đủ"), pay) { v ->
                        pay = v
                        // Thu tiền hàng thì người nhận trả cước, đã bank đủ thì shop trả.
                        payer = if (v == "cod") "receiver" else "sender"
                        codEdited = false
                    }
                }
                if (asksGoods) {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        TA(annotated("Tên hàng " to spanStyle(12f, BV.SEMIBOLD, C.muted), "*" to spanStyle(13f, BV.BOLD, C.red)))
                        Box(Modifier.fillMaxWidth().height(44.dp).cardStyle(12f).padding(horizontal = 14.dp), contentAlignment = Alignment.CenterStart) {
                            PlainField(goodsText, { goodsText = it.take(150) }, "Ví dụ: Giày dép, Mỹ phẩm", 16f, BV.SEMIBOLD, Modifier.fillMaxWidth())
                        }
                        if (goodsMissing) {
                            T("Viettel Post bắt buộc có tên hàng. Đặt tên hàng mặc định ở Tôi → Máy in để khỏi nhập mỗi lần.", 12f, BV.MEDIUM, C.red)
                        }
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        FieldLabel("Khách cọc")
                        ReviewInput(depositText, "0", KeyboardType.Number) {
                            depositText = it
                            codEdited = false
                        }
                    }
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        FieldLabel("Cân nặng (kg)")
                        ReviewInput(weightInput, "1", KeyboardType.Decimal) { weightInput = it }
                    }
                }
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.weight(1f)) { FieldLabel("Giá trị đơn hàng") }
                        if (valueEdited) T("Tổng các đơn", 12f, BV.BOLD, C.accent, Modifier.plainTap { valueEdited = false })
                    }
                    Row(Modifier.fillMaxWidth().height(44.dp).cardStyle(12f).padding(start = 14.dp, end = if (valueShown.isEmpty()) 14.dp else 4.dp),
                        verticalAlignment = Alignment.CenterVertically) {
                        PlainField(valueShown, {
                            valueText = moneyInput(it)
                            valueEdited = true
                        }, "0", 16f, BV.SEMIBOLD, Modifier.weight(1f), KeyboardType.Number, capitalize = false)
                        // Xoá nhanh để gõ lại giá trị mới.
                        if (valueShown.isNotEmpty()) ClearButton(44f) { valueText = ""; valueEdited = true }
                    }
                }
                if (needsSize) {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        TA(annotated("Kích thước " to spanStyle(12f, BV.SEMIBOLD, C.muted), "*" to spanStyle(13f, BV.BOLD, C.red)))
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Box(Modifier.weight(1f)) { ReviewInput(lengthText, "Dài (cm)", KeyboardType.Number, 12f) { lengthText = it } }
                            Box(Modifier.weight(1f)) { ReviewInput(widthText, "Rộng (cm)", KeyboardType.Number, 12f) { widthText = it } }
                            Box(Modifier.weight(1f)) { ReviewInput(heightText, "Cao (cm)", KeyboardType.Number, 12f) { heightText = it } }
                        }
                        if (sizeMissing) T("Hàng từ 10kg phải nhập đủ dài, rộng, cao.", 12f, BV.MEDIUM, C.red)
                    }
                }
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.weight(1f)) { FieldLabel("Thu hộ COD") }
                        if (codEdited) T("Tự tính", 12f, BV.BOLD, C.accent, Modifier.plainTap { codEdited = false })
                    }
                    Row(Modifier.fillMaxWidth().height(50.dp).cardStyle(12f, C.peachSoft, C.peachLine)
                        .padding(start = 14.dp, end = if (codShown.isEmpty()) 14.dp else 4.dp), verticalAlignment = Alignment.CenterVertically) {
                        PlainField(codShown, {
                            codText = moneyInput(it)
                            codEdited = true
                        }, "0", 20f, BV.HEAVY, Modifier.weight(1f), KeyboardType.Number, capitalize = false)
                        // Xoá nhanh để gõ lại số thu hộ mới.
                        if (codShown.isNotEmpty()) ClearButton(50f) { codText = ""; codEdited = true }
                    }
                }
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    FieldLabel("Người trả cước")
                    SegmentPicker(listOf("receiver" to "Người nhận", "sender" to "Người gửi"), payer) { v ->
                        payer = v
                        codEdited = false
                    }
                    // Kể cả khi đã chọn người gửi trả hoặc tự nhập số thu hộ: báo rõ khách sẽ trả bao nhiêu.
                    if (trial != null && !trial.allPaid && (trial.shipFee > 0 || trial.forcedSender)) ForcedSenderWarning(trial)
                }
                // Chưa kết nối Viettel Post thì không tạo vận đơn: không cần dịch vụ cộng thêm, tính chất hàng hay ghi chú vận đơn.
                if (!shipsDirect) {
                    PickerRow("Dịch vụ cộng thêm", IconName.PLUS, if (extras.isEmpty()) "Chưa chọn" else "${extras.size} dịch vụ",
                        if (extras.isEmpty()) null else VtpExtras.names(extras), extrasTotal) {
                        picker = ReviewPicker.EXTRAS
                        loadPrices()
                    }
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        PickerRow("Tính chất hàng hóa đặc biệt", IconName.TAG, if (specialOn.isEmpty()) "Chưa chọn" else "${specialOn.size} tính chất",
                            if (specialOn.isEmpty()) null else VtpSpecial.names(specialOn), specialTotal) {
                            picker = ReviewPicker.SPECIAL
                            loadPrices()
                        }
                        if (requiredSpecial.isNotEmpty()) T("Viettel Post bắt buộc ${VtpSpecial.names(requiredSpecial)} với đơn này.", 12f, BV.MEDIUM, C.muted)
                    }
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        FieldLabel("Ghi chú đơn hàng")
                        Row(Modifier.fillMaxWidth().cardStyle(12f).plainTap {
                            picker = ReviewPicker.NOTES
                            if (!templatesFromAccount) loadTemplates()
                        }.padding(horizontal = 12.dp, vertical = 11.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            Box(Modifier.size(32.dp).clip(rounded(9f)).background(C.orange.copy(alpha = 0.12f)), contentAlignment = Alignment.Center) {
                                Icon(IconName.PENCIL, 15f, 2.2f, C.orange)
                            }
                            T(noteValue.ifEmpty { "Chưa có ghi chú" }, 14f, BV.SEMIBOLD, if (noteValue.isEmpty()) C.muted else C.ink,
                                Modifier.weight(1f).heightIn(min = 32.dp).padding(top = 6.dp), maxLines = 3)
                            Icon(IconName.CHEVRON_RIGHT, 14f, 2.4f, C.faint, Modifier.padding(top = 9.dp))
                        }
                    }
                }
                // Dòng nhắc dưới form: bấm xác nhận thì đơn đi đâu (Đang giao thẳng, hay Chờ gửi để Lên vận đơn).
                if (draftIds == null) {
                    if (shipsDirect) {
                        NextStepNote(IconName.TRUCK, C.muted, C.grayBadge,
                            "Chưa kết nối Viettel Post (Tôi › ViettelPost). Xác nhận xong, đơn chuyển thẳng sang Đang giao, không qua Chờ gửi.")
                    } else if (client.vtpConnected) {
                        NextStepNote(IconName.CHECK, C.green, C.greenSoft,
                            "Đã kết nối Viettel Post phần 1. Xác nhận xong, đơn vào Chờ gửi để bấm Lên vận đơn.")
                    }
                }
            }
        }

        // Nút cuối bảng
        Row(Modifier.fillMaxWidth().padding(start = Metrics.GUTTER.dp, end = Metrics.GUTTER.dp, top = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            if (isSent) {
                // Vận đơn tạo qua API thì huỷ ở phần ViettelPost của chi tiết đơn, không hoàn tác ở đây.
                if (Vtp.state(focus) == ShipState.EXPORTED && focus.status == OrderStatus.SHIPPING && VtpTrack.code(focus) == null) {
                    OutlineButton(if (Vtp.isSelfShipped(focus)) "Về Chờ gửi" else "Hoàn tác xuất", Modifier.weight(1f), height = 52f) {
                        store.undoExport(focus)
                        ui.dismissSheet()
                    }
                }
                if (focus.status == OrderStatus.DELIVERED) {
                    OutlineButton("Chưa giao", Modifier.weight(1f), height = 52f) {
                        store.setDelivered(focus, false)
                        ui.dismissSheet()
                    }
                } else {
                    PrimaryButton("Đã giao", Modifier.weight(1f), fontSize = 15f) {
                        store.setDelivered(focus, true)
                        ui.dismissSheet()
                    }
                }
            } else {
                if (draftIds != null) {
                    // Mở từ nháp vận đơn: không để "Gom sau" ở đây (bấm nhầm là nháp biến mất), chỉ quay lại danh sách nháp.
                    OutlineButton("Quay lại", Modifier.weight(2f), height = 52f) { backToDraft(true) }
                } else {
                    OutlineButton("Gom sau", Modifier.weight(2f), height = 52f) { apply(ShipState.HOLD) }
                }
                PrimaryButton(if (draftIds != null) "Lưu thay đổi" else if (shipsDirect) "Xác nhận · Đang giao" else "Xác nhận gửi",
                    Modifier.weight(3f), icon = if (shipsDirect) IconName.TRUCK else null, fontSize = 15f) {
                    apply(ShipState.READY)
                }
            }
        }
    }
}

/** Nút X nhỏ trong ô tiền để xoá nhanh. */
@Composable
private fun ClearButton(height: Float, onClick: () -> Unit) {
    Box(Modifier.size(40.dp, height.dp).plainTap(onClick = onClick), contentAlignment = Alignment.Center) {
        Box(Modifier.size(20.dp).clip(CircleShape).background(C.faint.copy(alpha = 0.35f)), contentAlignment = Alignment.Center) {
            Icon(IconName.CLOSE, 10f, 3f, C.card)
        }
    }
}

/** Một dòng gọn trong form: bấm vào mở bảng con để tick. */
@Composable
private fun PickerRow(label: String, icon: IconName, title: String, sub: String?, total: Int?, onClick: () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        FieldLabel(label)
        Row(Modifier.fillMaxWidth().heightIn(min = 54.dp).cardStyle(12f).plainTap(onClick = onClick).padding(horizontal = 12.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Box(Modifier.size(32.dp).clip(rounded(9f)).background(C.orange.copy(alpha = 0.12f)), contentAlignment = Alignment.Center) {
                Icon(icon, 15f, 2.4f, C.orange)
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                T(title, 15f, BV.BOLD, if (sub == null) C.muted else C.ink, maxLines = 1)
                if (sub != null) T(sub, 12f, BV.MEDIUM, C.muted, maxLines = 1)
            }
            if (total != null && total > 0) T("+" + money(total), 14f, BV.BOLD, C.orange, maxLines = 1)
            Icon(IconName.CHEVRON_RIGHT, 14f, 2.4f, C.faint)
        }
    }
}

@Composable
private fun NextStepNote(icon: IconName, ink: Color, fill: Color, text: String) {
    Row(Modifier.fillMaxWidth().clip(rounded(14f)).background(fill).padding(horizontal = 13.dp, vertical = 11.dp),
        horizontalArrangement = Arrangement.spacedBy(9.dp)) {
        Icon(icon, 15f, 2.4f, ink, Modifier.padding(top = 1.dp))
        T(text, 12.5f, BV.SEMIBOLD, ink, Modifier.weight(1f))
    }
}

@Composable
private fun ReviewOrderRow(o: Order, on: Boolean, onEdit: () -> Unit, onDelete: () -> Unit, onToggle: () -> Unit) {
    val st = Vtp.state(o)
    val title = if (st == ShipState.HOLD) "Đơn gom ${dayMonth(o.lastTs)}" else if (Clock.isToday(o.lastTs)) "Đơn hôm nay" else "Đơn ${dayMonth(o.lastTs)}"
    val sub = if (st == ShipState.HOLD) "Khách hẹn gom · ${o.productCount} sản phẩm"
    else "${timeText(o.lastTs)} · ${o.productCount} sản phẩm${if (st == ShipState.READY) " · đã duyệt" else ""}"
    var menu by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth().height(60.dp), verticalAlignment = Alignment.CenterVertically) {
        Row(Modifier.weight(1f).fillMaxHeight().plainTap(onClick = onToggle).padding(start = 14.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            TickCircle(on)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                T(title, 15f, BV.BOLD, maxLines = 1)
                T(sub, 12f, BV.MEDIUM, if (st == ShipState.HOLD) C.gomInk else C.muted, maxLines = 1)
            }
            T(money(o.total), 15f, BV.HEAVY, if (on) C.ink else C.muted, maxLines = 1)
        }
        // Sửa đúng đơn này: thêm/bớt/sửa giá món, hoặc xoá hẳn đơn.
        Box(Modifier.fillMaxHeight().plainTap { menu = true }.padding(start = 10.dp, end = 12.dp), contentAlignment = Alignment.Center) {
            Box(Modifier.height(30.dp).capsule(C.field, C.line).padding(horizontal = 12.dp), contentAlignment = Alignment.Center) {
                T("Sửa", 13f, BV.BOLD, C.accent)
            }
            DropdownMenu(expanded = menu, onDismissRequest = { menu = false }, containerColor = C.card) {
                DropdownMenuItem(
                    text = { T("Thêm / sửa sản phẩm", 15f, BV.SEMIBOLD) },
                    leadingIcon = { Icon(IconName.PENCIL, 17f, color = C.ink) },
                    onClick = { menu = false; onEdit() },
                )
                DropdownMenuItem(
                    text = { T("Xoá đơn này", 15f, BV.SEMIBOLD, C.red) },
                    leadingIcon = { Icon(IconName.TRASH, 17f, color = C.red) },
                    onClick = { menu = false; onDelete() },
                )
            }
        }
    }
}

@Composable
private fun SentBox(o: Order) {
    val day = o.ship?.exportedAt?.let { " ngày " + dayMonth(it) } ?: ""
    val code = VtpTrack.code(o)
    val text = when {
        code != null -> "Đã tạo vận đơn ${VtpTrack.pretty(code)}$day. In tem hoặc huỷ vận đơn ở chi tiết đơn."
        Vtp.state(o) == ShipState.EXPORTED -> "Đã xuất Viettel Post$day."
        else -> "Đơn đã chuyển ${if (o.status == OrderStatus.DELIVERED) "Đã giao" else "Đang giao"}."
    }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(Modifier.fillMaxWidth().height(60.dp).cardStyle(18f).padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                T(o.code?.let { "Đơn $it" } ?: "Đơn ${dayMonth(o.lastTs)}", 15f, BV.BOLD, maxLines = 1)
                T("${o.productCount} sản phẩm · ${timeText(o.lastTs)} · ${dayMonth(o.lastTs)}", 12f, BV.MEDIUM, C.muted, maxLines = 1)
            }
            T(money(o.total), 15f, BV.HEAVY, maxLines = 1)
        }
        T(text, 13f, BV.MEDIUM, C.muted, Modifier.padding(horizontal = 4.dp))
    }
}

/** Đơn dưới 17.000đ mà chọn người nhận trả: vẫn cho chọn, khi xuất tự đổi người gửi trả và cộng ship vào COD. */
@Composable
private fun ForcedSenderWarning(t: Vtp.Summary) {
    val shape = rounded(12f)
    Row(
        Modifier.padding(top = 2.dp).fillMaxWidth().clip(shape).background(C.red.copy(alpha = 0.08f), shape)
            .border(1.dp, C.red.copy(alpha = 0.3f), shape).padding(horizontal = 12.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Icon(IconName.ALERT, 15f, 2.2f, C.red, Modifier.padding(top = 1.dp))
        T(
            if (t.shipFee > 0) "Thu hộ thấp hơn tiền ship: người gửi trả ship và cộng tiền ship vào thu hộ. Tạm tính ship ${money(t.shipFee)}, khách trả ${money(t.cod)}. Bước nháp vận đơn sẽ tính lại theo cước thật Viettel Post báo."
            else "Tiền hàng thấp hơn tiền ship: người gửi trả ship. Thu hộ giữ đúng ${money(t.cod)} bạn đã nhập.",
            12.5f, BV.MEDIUM, C.red, Modifier.weight(1f), lineHeight = 17f,
        )
    }
}

@Composable
private fun ReviewInput(value: String, placeholder: String, keyboard: KeyboardType, hPad: Float = 14f, onChange: (String) -> Unit) {
    Box(Modifier.fillMaxWidth().height(44.dp).cardStyle(12f).padding(horizontal = hPad.dp), contentAlignment = Alignment.CenterStart) {
        PlainField(value, onChange, placeholder, 16f, BV.SEMIBOLD, Modifier.fillMaxWidth(), keyboard, capitalize = false)
    }
}

// MARK: - Bảng Xuất Viettel Post / Nháp vận đơn

@Composable
private fun DetailBox(title: String, content: @Composable () -> Unit) {
    Column(Modifier.fillMaxWidth().cardStyle(16f).padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        T(title, 11.5f, BV.BOLD, C.muted, track = 0.4f)
        content()
    }
}

@Composable
private fun KV(k: String, v: String, strong: Boolean = false) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        T(k, 13f, BV.MEDIUM, C.muted, maxLines = 1)
        T(v, if (strong) 15f else 13f, if (strong) BV.HEAVY else BV.SEMIBOLD, C.ink, Modifier.weight(1f), align = TextAlign.End)
    }
}

/** `openDetail`: mở thẳng nháp của khách này (dùng khi vừa sửa Hàng & tiền xong). */
@Composable
/**
 * `embedded`: nằm thẳng trong tab Chờ gửi của Đơn hàng (không tiêu đề, chân gọn, vuốt thẻ). `asSheet`: bảng Soát
 * chi tiết bật lên từ tab đó. `search`: ô tìm của tab Đơn hàng.
 */
fun VtpExportSheet(openDetail: String? = null, embedded: Boolean = false, asSheet: Boolean = false, search: String = "") {
    val app = LocalApp.current
    val store = app.store
    val client = app.client
    val settings = app.settings
    val ui = LocalAppUI.current
    var sending by remember { mutableStateOf(false) }
    // Kết quả lần tạo vận đơn vừa xong (cùng các khách đã gửi), hiện thay cho danh sách.
    var result by remember { mutableStateOf<Pair<List<Vtp.Group>, List<VtpCreateResult>>?>(null) }
    var selected by remember { mutableStateOf(setOf<String>()) }
    var touched by remember { mutableStateOf(false) }
    var picking by remember { mutableStateOf(false) }
    // Thẻ đang mở rộng (tab Chờ gửi mặc định thu gọn), thẻ đang vuốt mở, bảng giải thích nút.
    var expanded by remember { mutableStateOf(setOf<String>()) }
    var swipeOpen by remember { mutableStateOf<String?>(null) }
    var showHelp by remember { mutableStateOf(false) }
    // Nháp đang mở để soát chi tiết (mã khách); null là đang ở danh sách nháp.
    var detailId by remember { mutableStateOf(openDetail) }
    val hub = app.vtpDrafts
    // Lọc nhanh theo nháp: 0 tất cả, 1 chưa đẩy, 2 nháp VTP, 3 cần sửa.
    var draftFilter by remember { mutableIntStateOf(0) }
    var deletingDrafts by remember { mutableStateOf(false) }
    val clipboard = LocalClipboardManager.current
    val uri = LocalUriHandler.current

    val service = settings.vtpService
    val api = client.vtpConnected
    val hasSender = client.vtp?.sender != null
    val base = remember(store.customers) { Vtp.readyGroups(store.allOrders()) }

    // Cước đã hỏi nhớ chung cả app (VtpQuoteCache): mở lại tab không hỏi lại từ đầu.
    val accountKey = client.accountKey
    val senderId = if (api) client.vtp?.sender?.id ?: "" else ""
    fun cacheKey(g: Vtp.Group) = VtpQuoteCache.key(accountKey, senderId, VtpQuote.signature(g, service))
    // Tài khoản Viettel Post (phần 2) dùng để hỏi cước theo giá ưu đãi riêng: phải trùng tài khoản phần 1 (nếu đã
    // kết nối), vì vận đơn tạo qua máy chủ tính tiền theo tài khoản phần 1. Chưa kết nối phần 1 thì dùng tài khoản
    // đang đẩy nháp. Không có thì dùng giá thường của máy chủ như cũ.
    val priceClient: VtpDraftClient? = (if (api) hub.matchingPartner(client.vtp?.phone)
        else hub.current.takeIf { it.loggedIn && !it.sessionExpired })?.takeIf { it.selectedKho != null }
    fun webKey(g: Vtp.Group): String? {
        val c = priceClient ?: return null
        val kho = c.selectedKho ?: return null
        return VtpWebFeeCache.key(c.accountId, kho.id, VtpQuote.signature(g, service))
    }
    fun quote(g: Vtp.Group): VtpQuote? = if (api) VtpQuoteCache.quote(cacheKey(g)) else null
    /** Cước cộng vào thu hộ và hiện ra: giá theo tài khoản (web) nếu có, không thì giá máy chủ báo. */
    fun fee(g: Vtp.Group): Int? {
        webKey(g)?.let { k -> VtpWebFeeCache.fee(k)?.takeIf { it > 0 }?.let { return it } }
        val q = quote(g) ?: return null
        return if (q.ok && q.fee > 0) q.fee else null
    }
    /** Cước đang hiện là giá theo tài khoản (có ưu đãi), không phải giá thường của máy chủ. */
    fun feeIsAccountPrice(g: Vtp.Group) = webKey(g)?.let { VtpWebFeeCache.fee(it) } != null
    fun isQuoting(g: Vtp.Group): Boolean =
        (api && VtpQuoteCache.isQuoting(cacheKey(g))) || webKey(g)?.let { VtpWebFeeCache.isQuoting(it) } == true
    /** Vì sao chưa hỏi được giá theo tài khoản (null = hỏi được). */
    val accountPriceBlocker: String? = if (priceClient != null) null else {
        val logged = hub.loggedInClients.filter { !it.sessionExpired }
        when {
            logged.isEmpty() -> "chưa đăng nhập Viettel Post ở phần 2 (Đẩy nháp) hoặc phiên đã hết."
            api && hub.matchingPartner(client.vtp?.phone) == null ->
                "tài khoản phần 2 (${logged.joinToString(", ") { it.accountLabel }}) không trùng tài khoản phần 1 (${client.vtp?.phone ?: "chưa rõ số"})."
            else -> "phần 2 chưa tải được kho lấy hàng. Mở Tài khoản › ViettelPost › phần 2 để tải lại kho."
        }
    }

    // Đơn ở Chờ gửi là nháp sẵn. Viettel Post hiểu địa chỉ sang phường/tỉnh khác thì nháp đó chưa cho tạo.
    val groups = base.map { g ->
        val q = quote(g)
        var out = g
        // Đã có cước thật: đơn thu hộ thấp hơn cước đó chuyển người gửi trả và cộng đúng cước đó vào thu hộ.
        val f = fee(g)
        if (f != null) {
            out = out.copy(baseSummary = g.summary, summary = Vtp.summarize(Vtp.lines(g.orders), g.customer.address, g.customer.nickname, f))
        }
        if (q != null && q.addrOk == false) {
            out = out.copy(summary = out.summary.copy(
                problems = out.summary.problems + "Viettel Post hiểu \"${q.parsed}\", khác địa chỉ trong app"))
        }
        out
    }.sortedBy { it.isBad } // Đơn sẵn sàng lên đầu, đơn cần sửa xuống cuối; giữ nguyên thứ tự trong từng nhóm.

    /** Khách khớp ô tìm của tab Đơn hàng (tên, SĐT, @tiktok). */
    fun matchesSearch(g: Vtp.Group): Boolean {
        val q = search.trim().lowercase()
        if (q.isEmpty()) return true
        val s = g.summary
        return listOf(s.receiver, s.phone, g.customer.nickname, g.customer.uniqueId).joinToString(" ").lowercase().contains(q)
    }
    val searched = if (embedded) groups.filter { matchesSearch(it) } else groups
    val visible = searched.filter { draftFilterMatches(it, draftFilter, service) }
    val okIds = visible.filter { !it.isBad }.map { it.id }.toSet()
    val chosen = if (touched) selected.intersect(okIds) else okIds

    // Hỏi cước mọi nháp đủ địa chỉ chưa có giá. Khoá theo mọi nháp (không theo cái đang hỏi), để lượt hỏi đang chạy
    // không bị huỷ giữa chừng; việc hỏi chạy ở phạm vi app nên rời tab thì giá vẫn về và được nhớ.
    fun loadQuotes() {
        val ready = base.filter { !it.isBad }
        if (api && hasSender) VtpQuoteCache.fetch(ready.map { cacheKey(it) to it }, service, client, app.scope)
        val c = priceClient
        val kho = c?.selectedKho
        if (c != null && kho != null) VtpWebFeeCache.fetch(ready.mapNotNull { g -> webKey(g)?.let { it to g } }, service, c, kho, app.scope)
    }
    val quoteKey = run {
        val sid = if (api && hasSender) senderId else ""
        val web = priceClient?.let { "${it.accountId}|${it.selectedKho?.id ?: ""}" } ?: ""
        if (sid.isEmpty() && web.isEmpty()) "" else
            (listOf(accountKey, sid, web) + base.filter { !it.isBad }.map { VtpQuote.signature(it, service) }.sorted()).joinToString(",")
    }
    LaunchedEffect(Unit) { if (client.vtpConnected && !client.vtpRunning) client.refreshVtp() }
    LaunchedEffect(quoteKey) { if (quoteKey.isNotEmpty()) loadQuotes() }

    /** Dưới ô cước: giá đang hiện chưa phải giá theo tài khoản thì nói rõ vì sao, kèm nút hỏi lại. */
    @Composable
    fun AccountPriceNote(g: Vtp.Group) {
        if (feeIsAccountPrice(g)) return
        val why = accountPriceBlocker
        if (why != null) {
            T("Chưa dùng giá ưu đãi của tài khoản: $why", 12f, BV.SEMIBOLD, C.red)
            return
        }
        val k = webKey(g) ?: return
        val e = VtpWebFeeCache.error(k)
        T(if (e != null) "Hỏi giá ưu đãi của tài khoản bị lỗi: $e" else "Chưa có giá ưu đãi của tài khoản, đang dùng giá thường.",
            12f, BV.SEMIBOLD, C.red)
        T("Hỏi lại giá ưu đãi", 12.5f, BV.BOLD, C.accent, Modifier.plainTap {
            VtpWebFeeCache.forget(k)
            loadQuotes()
        })
    }

    /** Soát chi tiết một khách. Trong tab Chờ gửi: bật bảng trượt lên như Duyệt đơn, danh sách vẫn nằm dưới. */
    fun openDetail(id: String) {
        if (embedded) ui.present(0.42f) { VtpExportSheet(id, asSheet = true) } else detailId = id
    }

    /**
     * Duyệt một nháp thành vận đơn giữ nguyên mã: ưu tiên dùng đúng phiên phần 2 đã đẩy trên máy; máy này không
     * đăng nhập tài khoản đó mà phần 1 kết nối đúng cùng tài khoản thì nhờ máy chủ duyệt qua API đối tác.
     */
    suspend fun approveOneDraft(g: Vtp.Group, code: String, estimatedFee: Int, batchId: String): Pair<VtpCreateResult, Boolean> {
        when (val outcome = hub.approveDraft(g, code)) {
            is VtpDraftApproveOutcome.Approved -> {
                val approved = outcome.result
                val fee = if (approved.fee > 0) approved.fee else estimatedFee
                store.applyVtpCreated(g.orders, approved.code, fee, service, cod = g.summary.cod, goods = g.summary.goods,
                    fromDraft = true, batchId = batchId)
                val p = JsonObject(VtpTrack.payload(g) + mapOf("code" to JsonPrimitive(approved.code), "fee" to JsonPrimitive(fee),
                    "batchId" to JsonPrimitive(batchId)))
                // Báo máy chủ để đồng bộ, in tem và nhận cập nhật trạng thái; mất mạng thì thử lại một lần.
                if (client.vtpAdoptDraft(service, listOf(p)).first == 0) {
                    delay(1000)
                    client.vtpAdoptDraft(service, listOf(p))
                }
                return VtpCreateResult(g.id, true, approved.code, fee, cod = g.summary.cod, goods = g.summary.goods, fromDraft = true) to false
            }
            is VtpDraftApproveOutcome.Unavailable -> {
                val partner = client.vtp?.phone
                if (client.vtpConnected && !partner.isNullOrEmpty() &&
                    (outcome.account.isEmpty() || VtpDraftClient.phonesMatch(partner, outcome.account) == true)) {
                    val p = JsonObject(VtpTrack.payload(g) + mapOf("code" to JsonPrimitive(code), "fee" to JsonPrimitive(estimatedFee),
                        "batchId" to JsonPrimitive(batchId)))
                    val (status, error, results) = client.vtpApproveDraft(service, listOf(p))
                    val first = results.firstOrNull { it.key == g.id } ?: results.firstOrNull()
                    if (status == 200 && first != null) {
                        return if (first.ok && first.code.isNotEmpty()) {
                            store.applyVtpCreated(g.orders, first.code, first.fee, service, cod = first.cod, goods = first.goods,
                                fromDraft = true, batchId = batchId)
                            first.copy(fromDraft = true) to false
                        } else {
                            store.applyVtpError(g.orders, first.error)
                            first to false
                        }
                    }
                    if (status != 404 && error != null) {
                        store.applyVtpError(g.orders, error)
                        return VtpCreateResult(g.id, false, error = error) to false
                    }
                }
                store.applyVtpError(g.orders, outcome.reason)
                return VtpCreateResult(g.id, false, error = outcome.reason) to false
            }
            is VtpDraftApproveOutcome.Failed -> {
                store.applyVtpError(g.orders, outcome.message)
                return VtpCreateResult(g.id, false, error = outcome.message) to outcome.blocked
            }
        }
    }

    /**
     * Lên vận đơn: khách đã đẩy nháp khớp đơn hiện tại thì duyệt thẳng nháp (giữ nguyên mã nháp đã in); khách
     * chưa có nháp thì tạo vận đơn mới qua API đối tác (máy chủ ChốtLive). Nháp cũ thì báo đẩy lại trước.
     */
    fun create(list: List<Vtp.Group>) {
        if (list.isEmpty() || sending) return
        val draftItems = mutableListOf<Triple<Int, Vtp.Group, String>>()
        val staleItems = mutableListOf<Triple<Int, Vtp.Group, String>>()
        val apiItems = mutableListOf<Pair<Int, Vtp.Group>>()
        list.forEachIndexed { i, g ->
            when (val st = VtpDraftBody.status(g, service)) {
                is VtpDraftBody.Status.Pushed -> draftItems += Triple(i, g, st.code)
                is VtpDraftBody.Status.Stale -> staleItems += Triple(i, g, st.code)
                else -> apiItems += i to g
            }
        }
        if (apiItems.isNotEmpty() && (!api || !hasSender)) {
            ui.dismissSheet()
            ui.push(Route.Vtp)
            ui.notify(if (!api) "Kết nối Viettel Post (phần 1) để tạo vận đơn cho khách chưa đẩy nháp." else "Chọn điểm lấy hàng trước khi gửi.")
            return
        }
        sending = true
        val quoteFees = list.associate { g -> g.id to (fee(g) ?: 0) }
        app.scope.launch {
            client.vtpFlush(store)
            val byIndex = HashMap<Int, VtpCreateResult>()
            for ((i, g, code) in staleItems) {
                val msg = "Nháp $code là bản cũ (đơn đã sửa, thêm món hoặc khác gói dịch vụ). Bấm “Đẩy nháp VTP” để cập nhật nháp, hoặc “Xoá nháp” rồi mới tạo vận đơn."
                store.applyVtpError(g.orders, msg)
                byIndex[i] = VtpCreateResult(g.id, false, error = msg)
            }
            var blocked = false
            val batchPrefix = "vtpd_" + Clock.now.toString(36)
            draftItems.forEachIndexed { offset, (i, g, code) ->
                if (blocked) {
                    byIndex[i] = VtpCreateResult(g.id, false, error = "Viettel Post đang giới hạn gửi liên tục từ máy này, thử lại sau.")
                    return@forEachIndexed
                }
                if (offset > 0) delay(300)
                val (res, wasBlocked) = approveOneDraft(g, code, quoteFees[g.id] ?: 0, "${batchPrefix}_$offset")
                byIndex[i] = res
                if (wasBlocked) blocked = true
            }
            if (apiItems.isNotEmpty()) {
                val (error, results) = client.vtpCreate(service, apiItems.map { VtpTrack.payload(it.second) })
                if (error != null) {
                    if (draftItems.isEmpty() && staleItems.isEmpty()) {
                        sending = false
                        return@launch ui.notify(error)
                    }
                    for ((i, g) in apiItems) byIndex[i] = VtpCreateResult(g.id, false, error = error)
                } else {
                    // Máy chủ đã ghi mã vận đơn vào đơn; ghi luôn trên máy để không phải chờ đồng bộ.
                    for ((i, g) in apiItems) {
                        val res = results.firstOrNull { it.key == g.id }
                        if (res == null) {
                            byIndex[i] = VtpCreateResult(g.id, false, error = "Không nhận được phản hồi từ máy chủ")
                            continue
                        }
                        if (res.ok && res.code.isNotEmpty()) store.applyVtpCreated(g.orders, res.code, res.fee, service, cod = res.cod, goods = res.goods)
                        else if (!res.ok) store.applyVtpError(g.orders, res.error)
                        byIndex[i] = res
                    }
                }
            }
            sending = false
            result = list to list.indices.map { i -> byIndex[i] ?: VtpCreateResult(list[i].id, false, error = "Lỗi không rõ") }
        }
    }

    /** Nhãn nháp Viettel Post của khách: đã đẩy (giờ đẩy), nháp ở tài khoản khác, nháp cũ, lỗi đẩy, chưa đẩy. */
    @Composable
    fun draftTag(g: Vtp.Group): Triple<String, Color, Color>? = when (val st = VtpDraftBody.status(g, service)) {
        is VtpDraftBody.Status.Pushed -> {
            val acc = g.orders.mapNotNull { it.ship?.draftAccount }.firstOrNull { it.isNotEmpty() }
            if (hub.loggedInClients.size > 1 && acc != null && !hub.current.owns(acc)) Triple("Nháp · khác TK", C.gomInk, C.gomTag)
            else Triple("Nháp VTP" + (st.at?.let { " · ${timeText(it)}" } ?: ""), C.vtpInk, C.vtpSoft)
        }
        is VtpDraftBody.Status.Stale -> Triple("Nháp cũ", C.gomInk, C.gomTag)
        is VtpDraftBody.Status.Failed -> Triple("Lỗi đẩy nháp", C.red, C.redSoft)
        is VtpDraftBody.Status.Gone -> Triple("Nháp đã bị xoá", C.gomInk, C.gomTag)
        VtpDraftBody.Status.NotPushed -> if (hub.anyLoggedIn && !g.isBad) Triple("Chưa đẩy", C.muted, C.grayBadge) else null
    }

    fun matchesDraftFilter(g: Vtp.Group, f: Int) = draftFilterMatches(g, f, service)

    /** Đẩy các khách đã chọn vào mục Đơn nháp trên Viettel Post, từ máy này. Chưa đăng nhập phần 2 thì hỏi "Cần đăng nhập phần 2". */
    fun pushDrafts(list: List<Vtp.Group>) {
        if (list.isEmpty()) return
        // Máy chủ đã trả lời là phần 1 chưa "Đang chạy" (vtp null = chưa hỏi xong, không chặn nhầm):
        // mở thẳng phần 2 đang khoá, ở đó ghi rõ cần làm gì ở phần 1.
        if (client.vtp != null && !client.vtpRunning) {
            ui.dismissSheet()
            ui.push(Route.VtpDraft)
            return
        }
        // Tài khoản đang dùng chưa đăng nhập hoặc hết phiên mà có tài khoản khác còn phiên: dùng tài khoản đó.
        if (!hub.current.loggedIn || hub.current.sessionExpired) {
            hub.loggedInClients.firstOrNull { !it.sessionExpired }?.let { hub.select(it.accountId) }
        }
        if (!hub.current.loggedIn || hub.current.sessionExpired) {
            val expired = hub.current.sessionExpired
            val lead = if (expired) "Phiên Viettel Post trên máy này đã hết. Đăng nhập lại ở Tôi › ViettelPost › phần 2 “Đẩy nháp” rồi đẩy nháp."
                       else "Đẩy nháp cần đăng nhập Viettel Post trên máy này ở Tôi › ViettelPost › phần 2 “Đẩy nháp”."
            val tail = if (api) "\n\nBạn vẫn có thể bấm “Lên vận đơn” ngay mà không cần đẩy nháp." else ""
            // Hỏi trước như iPhone, không tự kéo sang trang đăng nhập: shop có thể lên vận đơn luôn.
            ui.confirm = ConfirmItem(if (expired) "Cần đăng nhập lại phần 2" else "Cần đăng nhập phần 2", lead + tail,
                "Đăng nhập phần 2", cancel = "Để sau", destructive = false) {
                ui.dismissSheet()
                ui.push(Route.VtpDraft)
            }
            return
        }
        val svc = service
        ui.present(0.42f) { VtpDraftPushSheet(list, svc) }
    }

    /** Xoá nháp trên Viettel Post. Chỉ bỏ nhãn trong app khi Viettel Post báo xoá được. */
    fun deleteDrafts(list: List<Vtp.Group>) {
        if (list.isEmpty() || deletingDrafts) return
        if (!hub.anyLoggedIn) {
            ui.dismissSheet()
            ui.push(Route.VtpDraft)
            ui.notify("Đăng nhập Viettel Post trên máy này (phần 2 · Đẩy nháp) rồi xoá nháp.")
            return
        }
        val count = list.sumOf { VtpDraftBody.codes(it).size }
        ui.confirm = ConfirmItem("Xoá $count nháp trên Viettel Post?",
            "Nháp bị xoá khỏi mục Đơn nháp trên viettelpost.vn. Đơn trong app vẫn ở Chờ gửi.", "Xoá nháp") {
            deletingDrafts = true
            app.scope.launch {
                val failed = mutableListOf<String>()
                for (g in list) {
                    // Mỗi mã nháp xoá bằng đúng tài khoản đã đẩy mã đó.
                    val left = hub.deleteDrafts(g)
                    val name = g.summary.receiver.ifEmpty { g.customer.nickname }
                    failed += left.map { "$name (${it.first}): ${it.second}" }
                    if (left.isEmpty()) store.clearDraft(g.orders)
                }
                deletingDrafts = false
                ui.notify(if (failed.isEmpty()) "Đã xoá nháp trên Viettel Post."
                          else "Chưa xoá được ${failed.size} nháp:\n" + failed.take(5).joinToString("\n"))
            }
        }
    }

    /** Sao chép mã nháp rồi mở viettelpost.vn để tìm trong mục Đơn nháp. */
    fun viewDraft(codes: List<String>) {
        clipboard.setText(AnnotatedString(codes.joinToString(" ")))
        ui.notify("Đã sao chép mã nháp. Trên viettelpost.vn mở Quản lý vận đơn › Đơn nháp rồi dán mã để tìm.")
        uri.openUri("https://viettelpost.vn/")
    }

    /** Bỏ nhãn nháp trong app, không gọi Viettel Post (dùng khi đã tự xoá nháp trên web). */
    fun clearDraftLabel(g: Vtp.Group) {
        ui.confirm = ConfirmItem("Bỏ nhãn nháp?", "Chỉ bỏ nhãn trong app. Nếu nháp còn trên viettelpost.vn thì phải tự xoá ở đó.", "Bỏ nhãn") {
            store.clearDraft(g.orders)
        }
    }

    fun displayName(g: Vtp.Group) = g.summary.receiver.ifEmpty { g.customer.nickname }

    /** Vuốt "Gom sau": đưa mọi đơn của khách sang tab Gom sau, giữ nguyên thông tin đã duyệt. */
    fun holdGroup(g: Vtp.Group) {
        store.holdOrders(g.orders)
        selected = selected - g.id
        val codes = VtpDraftBody.codes(g)
        ui.notify("Đã chuyển ${displayName(g)} sang Gom sau." +
            (if (codes.isEmpty()) "" else " Nháp ${codes.joinToString(", ")} vẫn còn trên Viettel Post."))
    }

    /**
     * Xoá mọi đơn của khách đang ở Chờ gửi (vuốt "Xoá" hoặc nút cuối Soát chi tiết).
     * Có nháp VTP thì xoá nháp trên Viettel Post trước; xoá nháp lỗi thì giữ nguyên đơn.
     */
    fun deleteGroup(g: Vtp.Group) {
        if (deletingDrafts || sending) return
        val name = displayName(g)
        // Vận đơn còn hiệu lực mà xoá đơn thì bưu tá vẫn tới lấy hàng, app lại không còn gì để theo dõi.
        g.orders.firstOrNull { VtpTrack.code(it) != null && it.status != OrderStatus.DELIVERED }?.let { o ->
            ui.notify("Đơn đang có vận đơn ${VtpTrack.pretty(VtpTrack.code(o) ?: "")}. Huỷ vận đơn ở chi tiết đơn trước rồi mới xoá đơn.")
            return
        }
        val codes = VtpDraftBody.codes(g)
        if (codes.isNotEmpty() && !hub.anyLoggedIn) {
            ui.notify("$name có nháp VTP ${codes.joinToString(", ")}. Đăng nhập Viettel Post (phần 2 · Đẩy nháp) để xoá nháp cùng đơn, " +
                "hoặc bấm “Bỏ nhãn nháp” trong Soát chi tiết rồi xoá đơn.")
            return
        }
        val items = g.orders.sumOf { it.productCount }
        val total = g.orders.sumOf { it.total }
        var message = "${g.orders.size} đơn · $items món · ${money(total)}.\nĐơn mất khỏi Chờ gửi và Tất cả. " +
            "Lỡ tay thì khôi phục ở Tài khoản › Thùng rác (giữ ${Store.TRASH_DAYS} ngày)."
        if (codes.isNotEmpty()) message += "\n\nKhách này có nháp VTP ${codes.joinToString(", ")}. Xoá đơn sẽ xoá luôn nháp trên Viettel Post."
        val ids = g.orders.map { it.id }
        fun finish() {
            store.deleteOrders(ids.mapNotNull { store.order(it) }, draftsGone = codes.isNotEmpty())
            ui.notify("Đã xoá đơn của $name. Khôi phục ở Tài khoản › Thùng rác.")
        }
        ui.confirm = ConfirmItem("Xoá đơn của $name?", message, "Xoá đơn") {
            swipeOpen = null
            selected = selected - g.id
            // Bảng Soát chi tiết của khách này hết việc: đóng luôn, kết quả báo bằng thông báo.
            if (asSheet) ui.dismissSheet()
            if (codes.isEmpty()) {
                finish()
            } else {
                deletingDrafts = true
                app.scope.launch {
                    val left = hub.deleteDrafts(g)
                    deletingDrafts = false
                    if (left.isEmpty()) finish()
                    else ui.notify("Chưa xoá được nháp trên Viettel Post nên chưa xoá đơn của $name:\n" +
                        left.take(5).joinToString("\n") { "${it.first}: ${it.second}" })
                }
            }
        }
    }

    fun export(list: List<Vtp.Group>) {
        if (list.isEmpty()) return
        val now = Clock.now
        val name = Vtp.fileName(now)
        val bytes = Vtp.xlsx(list, service)
        val file = try {
            ShareFile.write(app, name, bytes)
        } catch (e: Exception) {
            return ui.notify("Không tạo được file Excel: ${e.message ?: "lỗi ghi file"}")
        }
        store.markExported(list.flatMap { it.orders }, now)
        ui.dismissSheet()
        if (ShareFile.saveToDownloads(app, name, bytes)) {
            Toast.makeText(app, "Đã lưu $name vào thư mục Tải xuống", Toast.LENGTH_LONG).show()
        }
        ShareFile.present(app, file)
    }

    Box(if (embedded) Modifier.fillMaxSize() else Modifier.fillMaxWidth().height(sheetHeight(LocalSheetMaxHeight.current * (if (asSheet) 0.14f else 0.08f)))) {
        val res = result
        val detail = detailId?.let { id -> groups.firstOrNull { it.id == id } }
        if (res != null) {
            VtpResultView(res.first, res.second, onDone = if (embedded) { { result = null } } else null)
        } else if (detail != null) {
            val pushed = VtpDraftBody.status(detail, service) is VtpDraftBody.Status.Pushed
            DraftDetail(detail, quote(detail), fee(detail), feeIsAccountPrice(detail), isQuoting(detail), service, sending,
                canCreate = api || (pushed && hub.anyLoggedIn), approve = pushed && hub.anyLoggedIn,
                inTab = embedded || asSheet, asSheet = asSheet, deleting = deletingDrafts,
                onBack = { if (asSheet) ui.dismissSheet() else detailId = null },
                onCreate = { create(listOf(detail)) }, onPush = { pushDrafts(listOf(detail)) }, onDelete = { deleteGroup(detail) },
                priceNote = { AccountPriceNote(detail) },
                draftBox = {
                    DraftBox(detail, service, hub, deletingDrafts, onView = { viewDraft(it) }, onDelete = { deleteDrafts(listOf(detail)) },
                        onPush = { pushDrafts(listOf(detail)) }, onClear = { clearDraftLabel(detail) })
                })
        } else if (asSheet) {
            // Khách vừa rời Chờ gửi (đã lên vận đơn ở chỗ khác, bị huỷ...): không hiện cả danh sách trong bảng này.
            Column(Modifier.fillMaxSize()) {
                Row(Modifier.fillMaxWidth().padding(horizontal = Metrics.GUTTER.dp)) {
                    Box(Modifier.weight(1f))
                    SheetClose()
                }
                Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                    T("Khách này không còn ở Chờ gửi.", 14f, BV.MEDIUM, C.muted)
                }
            }
        } else {
            val bad = groups.count { it.isBad }
            Column(Modifier.fillMaxSize()) {
                if (!embedded) {
                    Row(Modifier.fillMaxWidth().padding(horizontal = Metrics.GUTTER.dp), verticalAlignment = Alignment.Top) {
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            T(if (api) "Nháp vận đơn" else "Xuất Viettel Post", 20f, BV.HEAVY, C.ink, track = -0.3f)
                            T(if (api) "${groups.size} nháp · ${groups.size - bad} sẵn sàng${if (bad > 0) " · $bad cần sửa" else ""}"
                            else "${groups.size - bad} khách sẵn sàng gửi${if (bad > 0) " · $bad khách cần sửa" else ""}",
                                13f, BV.MEDIUM, C.muted, shrink = true, minScale = 0.85f)
                        }
                        SheetClose()
                    }
                }
                // Hàng lọc nhanh theo nháp: trong tab luôn hiện; ở bảng thì chỉ khi đã đăng nhập đẩy nháp hoặc có khách mang nhãn nháp.
                val showDrafts = embedded || hub.anyLoggedIn || groups.any { VtpDraftBody.status(it, service) !is VtpDraftBody.Status.NotPushed }
                if (showDrafts) {
                    Row(Modifier.padding(top = if (embedded) 0.dp else 12.dp).fillMaxWidth().horizontalScroll(rememberScrollState())
                        .padding(horizontal = Metrics.GUTTER.dp),
                        horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        for ((id, title) in listOf(0 to "Tất cả", 1 to "Chưa đẩy", 2 to "Nháp VTP", 3 to "Cần sửa")) {
                            val n = if (id == 0) searched.size else searched.count { matchesDraftFilter(it, id) }
                            val on = draftFilter == id
                            Box(Modifier.height(30.dp).capsule(if (on) C.ink else C.card, if (on) null else C.line).plainTap {
                                draftFilter = id
                                touched = false
                            }.padding(horizontal = 12.dp), contentAlignment = Alignment.Center) {
                                T("$title $n", 12.5f, BV.BOLD, if (on) C.card else C.muted, maxLines = 1)
                            }
                        }
                    }
                }
                Row(Modifier.fillMaxWidth().padding(start = (Metrics.GUTTER + 4).dp, end = (Metrics.GUTTER + 4).dp,
                    top = if (embedded) 6.dp else 12.dp, bottom = if (embedded) 6.dp else 8.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        T("ĐÃ CHỌN ${chosen.size}", 12f, BV.BOLD, C.muted, track = 0.4f, maxLines = 1)
                        if (embedded) {
                            // Bảng giải thích hai nút dưới cùng.
                            Box(Modifier.size(20.dp).clip(CircleShape).background(if (showHelp) C.ink else Color.Transparent)
                                .border(1.5.dp, if (showHelp) C.ink else C.placeholder, CircleShape).plainTap { showHelp = !showHelp },
                                contentAlignment = Alignment.Center) {
                                T("?", 11.5f, BV.HEAVY, if (showHelp) C.card else C.muted)
                            }
                        }
                    }
                    val withDraft = visible.filter { chosen.contains(it.id) && VtpDraftBody.codes(it).isNotEmpty() }
                    if (withDraft.isNotEmpty()) {
                        T(if (deletingDrafts) "Đang xoá…" else "Xoá nháp (${withDraft.size})", 13f, BV.BOLD, C.red,
                            Modifier.plainTap(!deletingDrafts) { deleteDrafts(withDraft) })
                    }
                    T(if (chosen.size == okIds.size && chosen.isNotEmpty()) "Bỏ chọn tất cả" else "Chọn tất cả", 13f, BV.BOLD,
                        if (okIds.isEmpty()) C.faint else C.accent, Modifier.plainTap(okIds.isNotEmpty()) {
                            selected = if (chosen.size == okIds.size) emptySet() else okIds
                            touched = true
                        })
                }
                Column(
                    Modifier.weight(1f).verticalScroll(rememberScrollState())
                        .padding(start = Metrics.GUTTER.dp, end = Metrics.GUTTER.dp, bottom = 12.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    if (showHelp) ButtonHelp(api) { showHelp = false }
                    if (groups.isEmpty()) EmptyNote("Chưa có đơn nào đã duyệt.")
                    else if (searched.isEmpty()) EmptyNote("Không có khách nào khớp.", 12f)
                    if (!embedded && api && groups.isNotEmpty()) {
                        T("Viettel Post chưa nhận đơn nào. Soát xong rồi mới bấm Tạo.", 12.5f, BV.MEDIUM, C.muted,
                            Modifier.padding(horizontal = 4.dp))
                    }
                    if (searched.isNotEmpty() && visible.isEmpty()) EmptyNote("Không có khách nào ở mục này.", 12f)
                    for (g in visible) {
                        androidx.compose.runtime.key(g.id) {
                            val on = chosen.contains(g.id)
                            val q = quote(g)
                            val busy = isQuoting(g)
                            // Tab Chờ gửi: vuốt thẻ sang trái lộ "Gom sau" và "Xoá".
                            SwipeCard(g.id, swipeOpen, { swipeOpen = it }, enabled = embedded && !sending, actions = listOf(
                                SwipeAction("Gom sau", IconName.CLOCK, hex(0xE8952B)) { holdGroup(g) },
                                SwipeAction("Xoá", IconName.TRASH, hex(0xE5383B)) { deleteGroup(g) },
                            )) {
                                DraftRow(g, on, api, q, busy, fee(g), draftTag(g), detailLink = api || hub.anyLoggedIn || embedded,
                                    embedded = embedded, expanded = expanded.contains(g.id),
                                    onExpand = { expanded = if (expanded.contains(g.id)) expanded - g.id else expanded + g.id },
                                    onToggle = {
                                        if (!g.isBad) {
                                            selected = if (on) chosen - g.id else chosen + g.id
                                            touched = true
                                        }
                                    }, onDetail = { openDetail(g.id) })
                            }
                        }
                    }
                }

                // Chân bảng. Trong tab Chờ gửi: chân gọn hơn (không nhãn "Dịch vụ", nút thấp hơn) để danh sách có thêm chỗ.
                val picked = visible.filter { chosen.contains(it.id) }
                val total = picked.sumOf { it.summary.cod }
                val busy = api && picked.any { isQuoting(it) }
                val feeTotal = picked.sumOf { fee(it) ?: 0 }
                val serviceName = (Vtp.services.firstOrNull { it.first == service } ?: Vtp.services[0]).let { "${it.first} · ${it.second}" }
                val compact = embedded
                val btnH = if (compact) 42f else 52f
                Column(Modifier.fillMaxWidth().background(C.card)) {
                    HairLine()
                    // Chân Chờ gửi chừa 12 hở dưới để hai nút không sát thanh tab (giống iPhone).
                    Column(Modifier.padding(start = Metrics.GUTTER.dp, end = Metrics.GUTTER.dp, top = if (compact) 9.dp else 14.dp,
                        bottom = if (compact) 12.dp else 0.dp),
                        verticalArrangement = Arrangement.spacedBy(if (compact) 9.dp else 14.dp)) {
                        if (picking) {
                            Column(Modifier.fillMaxWidth().cardStyle(14f)) {
                                Vtp.services.forEachIndexed { i, s ->
                                    if (i > 0) HairLine()
                                    val on = s.first == service
                                    Row(Modifier.fillMaxWidth().height(46.dp).background(if (on) C.peachSoft else Color.Transparent)
                                        .tap {
                                            settings.updateVtpService(s.first)
                                            picking = false
                                        }.padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                                        T("${s.first} · ${s.second}", 14f, if (on) BV.BOLD else BV.SEMIBOLD, modifier = Modifier.weight(1f), maxLines = 1)
                                        if (on) Icon(IconName.CHECK, 14f, 2.8f, C.accent)
                                    }
                                }
                            }
                        }
                        Row(verticalAlignment = if (compact) Alignment.CenterVertically else Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                                if (!compact) FieldLabel("Dịch vụ")
                                Row(Modifier.height(if (compact) 32.dp else 38.dp).cardStyle(if (compact) 10f else 12f, C.field).tap { picking = !picking }
                                    .padding(horizontal = if (compact) 11.dp else 12.dp),
                                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                                    Box(Modifier.weight(1f, fill = false)) { T(serviceName, 14f, BV.BOLD, maxLines = 1) }
                                    Icon(if (picking) IconName.CHEVRON_UP else IconName.CHEVRON_DOWN, 14f, color = C.muted)
                                }
                            }
                            if (compact) {
                                Column(horizontalAlignment = Alignment.End) {
                                    T(money(total), 19f, BV.HEAVY, C.ink, track = -0.3f, maxLines = 1)
                                    T(listOf("${chosen.size} khách", if (api && feeTotal > 0) "cước ${money(feeTotal)}" else "")
                                        .filter { it.isNotEmpty() }.joinToString(" · "), 12f, BV.SEMIBOLD, C.muted, maxLines = 1)
                                }
                            } else {
                                Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                    T(if (api) "Tổng thu hộ · ${chosen.size} khách" else "Tổng thu hộ", 12f, BV.SEMIBOLD, C.muted, maxLines = 1)
                                    T(money(total), 22f, BV.HEAVY, C.ink, track = -0.4f, maxLines = 1)
                                    if (api && feeTotal > 0) T("Cước dự tính ${money(feeTotal)}", 12f, BV.SEMIBOLD, C.muted, maxLines = 1)
                                }
                            }
                        }
                        // Mọi khách đã chọn đều có nháp khớp: duyệt nháp được cả khi chưa kết nối phần 1.
                        val allPushed = picked.isNotEmpty() && picked.all { VtpDraftBody.status(it, service) is VtpDraftBody.Status.Pushed }
                        val approveOnly = !api && hub.anyLoggedIn && allPushed
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            // Đẩy nháp: đơn vào mục Đơn nháp trên viettelpost.vn, Viettel Post chưa nhận đơn.
                            // Phần 1 chưa "Đang chạy" hoặc chưa đăng nhập phần 2: ổ khoá, bấm vào thì mở phần 2 / báo cần đăng nhập.
                            val locked = !client.vtpRunning || !hub.anyLoggedIn
                            Row(Modifier.weight(1f).height(btnH.dp)
                                .alpha(if (chosen.isEmpty() || sending) 0.45f else if (locked) 0.6f else 1f)
                                .capsule(C.card, C.vtpBrand, 1.5f).tap(chosen.isNotEmpty() && !sending) { pushDrafts(picked) }
                                .padding(horizontal = 8.dp),
                                horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally), verticalAlignment = Alignment.CenterVertically) {
                                Icon(if (locked) IconName.LOCK else IconName.ARROW_RIGHT, 14f, 2.4f, C.vtpBrand)
                                T("Đẩy nháp VTP", if (compact) 15f else 14.5f, BV.BOLD, C.vtpBrand, shrink = true, minScale = 0.8f)
                            }
                            if (api || approveOnly) {
                                PrimaryButton(
                                    if (sending) (if (allPushed) "Đang duyệt…" else "Đang tạo…") else if (busy) "Đang tính cước…"
                                    else if (compact) "Lên vận đơn"
                                    else if (allPushed) "Duyệt ${chosen.size} nháp" else "Tạo ${chosen.size} vận đơn",
                                    Modifier.weight(if (compact) 1f else 1.3f), IconName.TRUCK, 15f, btnH,
                                    enabled = chosen.isNotEmpty() && !sending && !busy,
                                ) { create(picked) }
                            } else {
                                PrimaryButton(if (compact) "Xuất Excel" else "Xuất Excel · ${chosen.size}", Modifier.weight(if (compact) 1f else 1.3f),
                                    IconName.DOWNLOAD, 15f, btnH, enabled = chosen.isNotEmpty()) { export(picked) }
                            }
                        }
                        // Đã đăng nhập Viettel Post trên máy (đẩy nháp được) thì bỏ đường Excel trong tab cho đỡ chỗ; trừ khi chưa nối Phần 1.
                        if ((api && !(embedded && hub.anyLoggedIn)) || approveOnly) {
                            val can = chosen.isNotEmpty() && !sending
                            Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                                T("Hoặc xuất file Excel như cũ", 13f, BV.BOLD, if (can) C.accent else C.faint,
                                    Modifier.plainTap(can) { export(picked) })
                            }
                        }
                    }
                }
            }
        }
    }
}

/** Bảng giải thích hai nút dưới cùng của tab Chờ gửi (mở bằng nút "?" cạnh "Đã chọn"). */
@Composable
private fun ButtonHelp(api: Boolean, onClose: () -> Unit) {
    @Composable
    fun item(icon: IconName, color: Color, fill: Color?, title: String, text: String) {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Box(Modifier.size(28.dp).clip(CircleShape).background(fill ?: Color.Transparent)
                .border(1.5.dp, if (fill == null) color else Color.Transparent, CircleShape), contentAlignment = Alignment.Center) {
                Icon(icon, 13f, 2.4f, color)
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                T(title, 13f, BV.HEAVY)
                T(text, 12.5f, BV.MEDIUM, C.muted)
            }
        }
    }
    Column(Modifier.fillMaxWidth().cardStyle(16f).padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        T("Hai nút dưới cùng khác nhau thế nào?", 14f, BV.HEAVY)
        item(IconName.ARROW_RIGHT, C.vtpBrand, null, "Đẩy nháp VTP",
            "Đơn vào mục Đơn nháp trên viettelpost.vn, chưa gọi bưu tá. Sửa hoặc xoá nháp được.")
        if (api) {
            item(IconName.TRUCK, C.ink, C.orange, "Lên vận đơn",
                "Tạo vận đơn thật, Viettel Post cho bưu tá tới lấy. Khách đã đẩy nháp thì duyệt thẳng nháp, giữ nguyên mã; chưa có nháp thì tạo mới.")
        } else {
            item(IconName.DOWNLOAD, C.ink, C.orange, "Xuất Excel",
                "Tải file Excel để tự nhập lên Viettel Post. Kết nối phần 1 ở Tài khoản › ViettelPost để bấm Lên vận đơn ngay trong app.")
        }
        item(IconName.TRASH, C.red, null, "Vuốt thẻ sang trái",
            "Hiện nút Gom sau (để gửi sau) và Xoá đơn. Xoá đơn cũng có ở cuối Soát chi tiết.")
        Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.CenterEnd) {
            T("Đã hiểu", 13.5f, BV.HEAVY, C.accent, Modifier.plainTap(onClick = onClose).padding(start = 12.dp, top = 4.dp, bottom = 4.dp))
        }
    }
}

/** Một nút sau thẻ khi vuốt thẻ sang trái. */
class SwipeAction(val title: String, val icon: IconName, val color: Color, val run: () -> Unit)

/**
 * Thẻ vuốt sang trái lộ các nút phía sau (như Mail của iPhone). `openId` giữ thẻ đang mở để chỉ mở một thẻ.
 * Nút nằm ở nền của thẻ và cao bằng thẻ, kể cả thẻ đang mở rộng.
 */
@Composable
fun SwipeCard(
    id: String, openId: String?, onOpen: (String?) -> Unit, enabled: Boolean, actions: List<SwipeAction>,
    content: @Composable () -> Unit,
) {
    val density = LocalDensity.current
    val buttonW = 78.dp
    val fullPx = with(density) { (buttonW * actions.size).toPx() }
    val overPx = with(density) { 40.dp.toPx() }
    val open = enabled && openId == id
    var drag by remember { mutableFloatStateOf(0f) }
    var dragging by remember { mutableStateOf(false) }
    val rest = if (open) -fullPx else 0f
    val target = if (dragging) (rest + drag).coerceIn(-fullPx - overPx, 0f) else rest
    val offset by animateFloatAsState(target, if (dragging) snap() else spring(dampingRatio = 0.85f, stiffness = 600f), label = "swipe")
    Box(Modifier.fillMaxWidth().clip(rounded(16f))) {
        if (offset < -0.5f) {
            Row(Modifier.matchParentSize(), horizontalArrangement = Arrangement.End) {
                // Kéo quá đà: phần dư tô màu nút cuối cho khỏi hở.
                Row(Modifier.fillMaxHeight().width(with(density) { maxOf(fullPx, -offset).toDp() }).background(actions.last().color)) {
                    for (a in actions) {
                        Column(Modifier.width(buttonW).fillMaxHeight().background(a.color).plainTap {
                            onOpen(null)
                            a.run()
                        }, horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(5.dp, Alignment.CenterVertically)) {
                            Icon(a.icon, 21f, 2.2f, Color.White)
                            T(a.title, 12.5f, BV.BOLD, Color.White, maxLines = 1)
                        }
                    }
                }
            }
        }
        Box(Modifier.fillMaxWidth().offset { IntOffset(offset.roundToInt(), 0) }
            .pointerInput(enabled, open, fullPx) {
                if (!enabled) return@pointerInput
                detectHorizontalDragGestures(
                    onDragStart = {
                        drag = 0f
                        dragging = true
                    },
                    onDragEnd = {
                        val end = rest + drag
                        dragging = false
                        drag = 0f
                        if (end < -fullPx / 2) onOpen(id) else if (open) onOpen(null)
                    },
                    onDragCancel = {
                        dragging = false
                        drag = 0f
                    },
                ) { change, dx ->
                    change.consume()
                    drag += dx
                }
            }) {
            content()
            // Đang mở: chạm vào thẻ là đóng lại, không tick hay mở chi tiết.
            if (open) Box(Modifier.matchParentSize().plainTap { onOpen(null) })
        }
    }
}

/** Một nháp trong danh sách: tên, tiền thu hộ, địa chỉ, cước dự tính. */
@Composable
private fun DraftRow(
    g: Vtp.Group, on: Boolean, api: Boolean, q: VtpQuote?, quoting: Boolean,
    /** Cước đang dùng (giá theo tài khoản nếu có, không thì giá máy chủ). */
    feeValue: Int?,
    /** Nhãn nháp Viettel Post (Nháp VTP, Nháp cũ, Lỗi đẩy nháp, Chưa đẩy). */
    draftTag: Triple<String, Color, Color>?,
    /** Hiện "Soát chi tiết ›" (khi có phần 1 hoặc đã đăng nhập đẩy nháp). */
    detailLink: Boolean,
    /** Trong tab Chờ gửi: thẻ gọn, bấm mũi tên để mở rộng. */
    embedded: Boolean = false, expanded: Boolean = false, onExpand: () -> Unit = {},
    onToggle: () -> Unit, onDetail: () -> Unit,
) {
    val ui = LocalAppUI.current
    val s = g.summary
    val start = Clock.startOfDay(Clock.today())
    val olderDay = g.orders.firstOrNull { it.lastTs < start }?.let { dayMonth(it.lastTs) }
    val compact = embedded && !expanded
    Row(
        // Trong tab: chỉ chấm tròn mới chọn / bỏ chọn, để vuốt thẻ không tick nhầm.
        Modifier.fillMaxWidth().cardStyle(16f, if (g.isBad) C.badRow else C.card)
            .then(if (embedded) Modifier else Modifier.plainTap(onClick = onToggle))
            .padding(horizontal = 14.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(Modifier.padding(top = 1.dp).then(if (embedded) Modifier.plainTap(onClick = onToggle) else Modifier)) {
            TickCircle(on && !g.isBad, !g.isBad)
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(5.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                T(s.receiver.ifEmpty { g.customer.nickname }, 15f, BV.BOLD, modifier = Modifier.weight(1f), maxLines = 1)
                T(money(s.cod), 15f, BV.HEAVY, if (g.isBad) C.muted else C.ink, maxLines = 1)
            }
            val tags = buildList {
                if (g.isBad) add(Triple("cần sửa", C.red, C.redSoft))
                if (draftTag != null) add(draftTag)
                if (g.orders.size > 1) add(Triple("gộp ${g.orders.size} đơn", C.gomInk, C.gomTag))
                if (olderDay != null) add(Triple("duyệt $olderDay", C.muted, C.grayBadge))
                if (s.allPaid) add(Triple("bank đủ", C.green, C.greenSoft))
                if (s.address.ok && s.address.isOld) add(Triple("địa chỉ cũ", C.muted, C.grayBadge))
            }
            if (tags.isNotEmpty()) {
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    for ((text, color, fill) in tags) ShipTag(text, color, fill, 11f, 20f, 8f, BV.BOLD)
                }
            }
            val contact = listOf(s.phone, s.address.line).filter { it.isNotEmpty() }.joinToString(" · ")
            if (embedded) {
                Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    T(contact, 12.5f, BV.MEDIUM, C.muted, Modifier.weight(1f), maxLines = if (compact) 1 else 4, lineHeight = 17f)
                    // Mũi tên trơn như iPhone (không nền tròn), vùng bấm 30×20.
                    Box(Modifier.offset(x = 6.dp).size(30.dp, 20.dp).plainTap(onClick = onExpand), contentAlignment = Alignment.Center) {
                        Icon(if (expanded) IconName.CHEVRON_UP else IconName.CHEVRON_DOWN, 14f, color = C.muted)
                    }
                }
            } else if (contact.isNotEmpty()) T(contact, 12.5f, BV.MEDIUM, C.muted, lineHeight = 17f)
            if (compact && !g.isBad) {
                // Thẻ gọn: một dòng tóm tắt, cước và Soát chi tiết.
                if (q != null && !q.ok && !quoting) T(q.error, 12f, BV.SEMIBOLD, C.red, maxLines = 2)
                val okAddr = api && q?.ok == true && q.parsed.isNotEmpty() && q.addrOk != false
                val who = if (s.senderPays) "Shop trả ship" else "Khách trả ship"
                val cod = if (s.shipFee > 0) "COD +${money(s.shipFee)}" else ""
                T((if (okAddr) "✓ Địa chỉ đúng · " else "") + listOf(who, cod, weightText(s.weightG)).filter { it.isNotEmpty() }.joinToString(" · "),
                    12f, BV.SEMIBOLD, if (okAddr) C.green else C.muted, maxLines = 1, shrink = true, minScale = 0.85f)
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    val fee = if (!api && feeValue == null) "" else if (quoting) "Đang tính cước…"
                        else if (feeValue != null) "Cước dự tính ${money(feeValue)}" else "Cước chưa tính"
                    T(fee, 12.5f, BV.BOLD, C.ink, Modifier.weight(1f), shrink = true, minScale = 0.8f)
                    T("Soát chi tiết ›", 12.5f, BV.BOLD, C.accent, Modifier.plainTap(onClick = onDetail), maxLines = 1)
                }
            } else if (g.isBad) {
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    T(s.problems.joinToString(" · "), 12.5f, BV.SEMIBOLD, C.red, Modifier.weight(1f, fill = false), lineHeight = 17f)
                    T("Sửa", 12.5f, BV.BOLD, C.accent, Modifier.plainTap {
                        ui.dismissSheet()
                        ui.push(Route.AddressEdit(g.customer.id))
                    })
                }
            } else {
                // Ô "Viettel Post hiểu": phường/tỉnh họ đọc ra từ dòng địa chỉ, hỏi trước khi tạo đơn.
                if (api) {
                    if (quoting) {
                        T("Đang tính cước và kiểm địa chỉ với Viettel Post…", 12f, BV.MEDIUM, C.muted)
                    } else if (q != null) {
                        if (q.parsed.isNotEmpty() && q.addrOk != false) {
                            Box(Modifier.fillMaxWidth().clip(rounded(10f)).background(C.greenSoft).padding(horizontal = 10.dp, vertical = 7.dp)) {
                                T("✓ Viettel Post hiểu: ${q.parsed} · đúng", 12f, BV.SEMIBOLD, C.green, lineHeight = 16f)
                            }
                        }
                        if (!q.ok) T(q.error, 12f, BV.SEMIBOLD, C.red)
                    }
                }
                val who = if (s.senderPays) "Shop trả ship" else "Khách trả ship"
                val small = if (s.shipFee > 0) {
                    " (${if (s.allPaid) "thu tiền ship" else "thu hộ thấp hơn ship"}, COD +${money(s.shipFee)}${if (s.feeIsReal) "" else " tạm tính"})"
                } else ""
                T(listOf(who + small, weightText(s.weightG), s.address.shortArea).filter { it.isNotEmpty() }.joinToString(" · "),
                    12f, BV.MEDIUM, C.muted, lineHeight = 16f)
                if (api || detailLink || embedded) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        val fee = if (!api && feeValue == null) "" else if (quoting) "Đang tính cước…"
                            else if (feeValue != null) "Cước dự tính ${money(feeValue)}" else "Cước chưa tính"
                        T(fee, 12.5f, BV.BOLD, C.ink, Modifier.weight(1f), shrink = true, minScale = 0.8f)
                        T("Soát chi tiết ›", 12.5f, BV.BOLD, C.accent, Modifier.plainTap(onClick = onDetail), maxLines = 1)
                    }
                }
            }
            if (!g.isBad) {
                g.orders.firstNotNullOfOrNull { VtpTrack.lastError(it) }?.let {
                    T("Lần trước ViettelPost báo: $it", 12f, BV.SEMIBOLD, C.red, lineHeight = 16f)
                }
            }
            g.recentExported.firstOrNull()?.ship?.exportedAt?.let {
                T("Khách đã có vận đơn xuất ${dayMonth(it)}", 12f, BV.SEMIBOLD, C.gomInk)
            }
        }
    }
}

/** Soát một nháp trước khi tạo vận đơn. */
@Composable
private fun DraftDetail(
    g: Vtp.Group, q: VtpQuote?,
    /** Cước đang dùng: giá theo tài khoản (có ưu đãi) nếu đã hỏi được, không thì giá máy chủ. */
    feeValue: Int?,
    /** `feeValue` là giá theo tài khoản Viettel Post của shop. */
    accountPrice: Boolean,
    busy: Boolean, service: String, sending: Boolean,
    /** Có nút tạo / duyệt (phần 1 đã kết nối, hoặc nháp khớp và máy đã đăng nhập đẩy nháp). */
    canCreate: Boolean,
    /** Nút chính là duyệt nháp (giữ nguyên mã nháp) thay vì tạo vận đơn mới. */
    approve: Boolean,
    /** Mở từ tab Chờ gửi: nút "Quay lại" và có dòng Xoá đơn ở cuối. */
    inTab: Boolean,
    /** Đang là bảng Soát chi tiết (mở từ tab Chờ gửi): sửa địa chỉ xong thì bật lại bảng này. */
    asSheet: Boolean,
    deleting: Boolean,
    onBack: () -> Unit, onCreate: () -> Unit, onPush: () -> Unit, onDelete: () -> Unit,
    priceNote: @Composable () -> Unit,
    draftBox: @Composable () -> Unit,
) {
    val ui = LocalAppUI.current
    val s = g.summary
    val name = s.receiver.ifEmpty { g.customer.nickname }
    val codes = g.orders.mapNotNull { it.code }.filter { it.isNotEmpty() }.joinToString(" + ")
    val parsed = q?.parsed ?: ""
    val mismatch = q?.addrOk == false
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth().padding(start = Metrics.GUTTER.dp, end = Metrics.GUTTER.dp, bottom = 12.dp), verticalAlignment = Alignment.Top) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                T("Nháp · $name", 20f, BV.HEAVY, C.ink, track = -0.3f, shrink = true, minScale = 0.8f)
                if (codes.isNotEmpty()) T(codes, 12.5f, BV.MEDIUM, C.muted, maxLines = 2)
            }
            SheetClose()
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState())
                .padding(start = Metrics.GUTTER.dp, end = Metrics.GUTTER.dp, bottom = 12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            DetailBox("NGƯỜI NHẬN") {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    T(name, 16f, BV.BOLD, modifier = Modifier.weight(1f), maxLines = 1)
                    T("Sửa", 13f, BV.BOLD, C.accent, Modifier.plainTap {
                        // Sửa xong (Lưu hoặc quay lại) thì bật lại bảng soát của khách này.
                        if (asSheet) {
                            val id = g.id
                            ui.resumeAfterPop { ui.present(0.42f) { VtpExportSheet(id, asSheet = true) } }
                        }
                        ui.dismissSheet()
                        ui.push(Route.AddressEdit(g.customer.id))
                    })
                }
                T(s.phone.ifEmpty { "Chưa có số điện thoại" }, 13.5f, BV.SEMIBOLD, if (s.phone.isEmpty()) C.red else C.ink)
                KV("App ghi", s.address.line.ifEmpty { "Chưa có địa chỉ" })
                if (busy) {
                    KV("VTP hiểu", "Đang kiểm…")
                } else if (parsed.isNotEmpty()) {
                    KV("VTP hiểu", parsed)
                    T(if (mismatch) "Khác phường hoặc tỉnh. Sửa địa chỉ trước khi tạo." else "✓ Khớp phường và tỉnh",
                        12.5f, BV.BOLD, if (mismatch) C.red else C.green)
                } else if (!g.isBad) {
                    T("Chưa đối chiếu được địa chỉ với Viettel Post.", 12.5f, BV.SEMIBOLD, C.muted)
                }
                if (g.isBad) T(s.problems.joinToString(" · "), 12.5f, BV.SEMIBOLD, C.red)
            }
            DetailBox("HÀNG & TIỀN") {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    T("Tên hàng", 13f, BV.MEDIUM, C.muted, maxLines = 1)
                    T("${s.goodsName.ifEmpty { "Chưa có tên hàng" }} · ${maxOf(s.qty, 1)} món", 13f, BV.SEMIBOLD, if (s.goodsName.isEmpty()) C.red else C.ink, Modifier.weight(1f), maxLines = 1, align = TextAlign.End)
                    // Sửa cân nặng, kích thước, COD, tiền cọc, người trả cước của đúng các đơn trong nháp này.
                    val last = g.orders.lastOrNull()
                    if (last != null && !sending) {
                        T("Sửa", 13f, BV.BOLD, C.accent, Modifier.plainTap {
                            val ids = g.orders.map { it.id }.toSet()
                            ui.present(0.42f) { ShipReviewSheet(last.id, ids) }
                        })
                    }
                }
                KV("Giá trị hàng", money(s.goods))
                KV("Người trả cước", if (s.senderPays) "Shop (người gửi)" else "Người nhận")
                KV("Trọng lượng", weightText(s.weightG))
                s.size?.let { KV("Kích thước", "${it.first} × ${it.second} × ${it.third} cm") }
                val extras = VtpExtras.names(s.extras)
                if (extras.isNotEmpty()) KV("Dịch vụ thêm", extras)
                val special = VtpSpecial.names(s.special)
                if (special.isNotEmpty()) KV("Tính chất hàng", special)
                HairLine()
                if (s.shipFee > 0) KV(if (s.feeIsReal) "Tiền ship cộng vào thu hộ" else "Tiền ship cộng vào thu hộ (tạm tính)", money(s.shipFee))
                KV("Thu hộ (COD)", money(s.cod), strong = true)
            }
            draftBox()
            if (q != null || feeValue != null || busy || (canCreate && !approve)) DetailBox("CƯỚC DỰ TÍNH · $service") {
                if (busy && feeValue == null) {
                    T("Đang tính cước…", 13f, BV.MEDIUM, C.muted)
                } else if (feeValue != null) {
                    KV("Tổng cước", money(feeValue), strong = true)
                    T(if (accountPrice) "Giá theo tài khoản Viettel Post của bạn (đã gồm ưu đãi). Chưa tạo đơn; cước thật do Viettel Post chốt khi nhận hàng."
                      else "Chưa tạo đơn. Cước thật do Viettel Post chốt khi nhận hàng.", 12f, BV.MEDIUM, C.muted)
                } else {
                    T(q?.error?.takeIf { !q.ok } ?: "Cước chưa tính", 13f, BV.SEMIBOLD, if (q == null || q.ok) C.muted else C.red)
                }
                priceNote()
            }
            DetailBox("GHI CHÚ CHO BƯU TÁ") {
                T(s.note.ifEmpty { "Trống" }, 13.5f, BV.MEDIUM, if (s.note.isEmpty()) C.muted else C.ink)
            }
            if (inTab) {
                // Xoá cả đơn của khách (vào Thùng rác); có nháp VTP thì xoá nháp trước.
                Row(Modifier.fillMaxWidth().height(48.dp).cardStyle(14f).alpha(if (deleting || sending) 0.5f else 1f)
                    .tap(!deleting && !sending, onClick = onDelete),
                    horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), verticalAlignment = Alignment.CenterVertically) {
                    Icon(IconName.TRASH, 15f, 2.2f, C.red)
                    T(if (deleting) "Đang xoá…" else if (g.orders.size > 1) "Xoá ${g.orders.size} đơn của khách này" else "Xoá đơn này",
                        14f, BV.BOLD, C.red, maxLines = 1)
                }
            }
        }
        Column(Modifier.fillMaxWidth().background(C.card)) {
            HairLine()
            Row(Modifier.padding(start = Metrics.GUTTER.dp, end = Metrics.GUTTER.dp, top = 14.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlineButton(if (inTab) "Quay lại" else "Để nháp", Modifier.weight(1f), height = 52f, onClick = onBack)
                if (canCreate) {
                    PrimaryButton(
                        if (sending) (if (approve) "Đang duyệt nháp…" else "Đang tạo vận đơn…") else if (busy && !approve) "Đang tính cước…"
                        else if (approve) "Duyệt nháp lên đơn" else "Tạo vận đơn này",
                        Modifier.weight(2f), IconName.TRUCK, 15f, enabled = !g.isBad && !sending && (approve || !busy), onClick = onCreate)
                } else {
                    PrimaryButton("Đẩy nháp VTP", Modifier.weight(2f), IconName.ARROW_RIGHT, 15f, enabled = !g.isBad && !sending, onClick = onPush)
                }
            }
        }
    }
}

/** Ô "Nháp Viettel Post" trong chi tiết khách: mã nháp, giờ đẩy, tài khoản, và các nút đẩy / xoá / xem. */
@Composable
private fun DraftBox(
    g: Vtp.Group, service: String, hub: VtpDraftHub, deleting: Boolean,
    onView: (List<String>) -> Unit, onDelete: () -> Unit, onPush: () -> Unit, onClear: () -> Unit,
) {
    val st = VtpDraftBody.status(g, service)
    val codes = VtpDraftBody.codes(g)
    val ship = g.orders.mapNotNull { it.ship }.firstOrNull { !it.draftCode.isNullOrEmpty() }
    val otherAccount = ship?.draftAccount?.takeIf {
        st is VtpDraftBody.Status.Pushed && hub.loggedInClients.size > 1 && it.isNotEmpty() && !hub.current.owns(it)
    }
    val enabled = !g.isBad && !deleting
    DetailBox("NHÁP VIETTEL POST") {
        when (st) {
            VtpDraftBody.Status.NotPushed ->
                T("Chưa đẩy nháp. Bấm Đẩy nháp để đơn vào mục Đơn nháp trên viettelpost.vn (chưa gọi bưu tá).", 12.5f, BV.MEDIUM, C.muted)
            is VtpDraftBody.Status.Failed -> T("Lần đẩy trước lỗi: ${st.error}", 12.5f, BV.SEMIBOLD, C.red)
            is VtpDraftBody.Status.Gone -> T(st.message, 12.5f, BV.SEMIBOLD, C.gomInk)
            else -> {
                KV("Mã nháp", codes.joinToString(", "), strong = true)
                ship?.draftAt?.let { KV("Đẩy lúc", "${timeText(it)} ${dayMonth(it)}") }
                ship?.draftAccount?.takeIf { it.isNotEmpty() }?.let { KV("Tài khoản", it) }
                when {
                    st is VtpDraftBody.Status.Stale ->
                        T("Nháp trên Viettel Post là bản cũ: đơn đã sửa hoặc thêm đơn sau khi đẩy. Đẩy lại để thay.", 12.5f, BV.BOLD, C.gomInk)
                    otherAccount != null ->
                        T("Nháp đang nằm ở $otherAccount, khác tài khoản đang chọn (${hub.current.accountLabel}).", 12.5f, BV.BOLD, C.gomInk)
                    else -> T("✓ Khớp với đơn hiện tại", 12.5f, BV.BOLD, C.green)
                }
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            when (st) {
                is VtpDraftBody.Status.Pushed -> {
                    OutlineButton("Xem trên VTP", Modifier.weight(1f), enabled = enabled) { onView(codes) }
                    OutlineButton(if (deleting) "Đang xoá…" else "Xoá nháp", Modifier.weight(1f), color = C.red, enabled = enabled, onClick = onDelete)
                }
                is VtpDraftBody.Status.Stale -> {
                    OutlineButton("Đẩy lại nháp", Modifier.weight(1f), color = C.vtpBrand, enabled = enabled, onClick = onPush)
                    OutlineButton(if (deleting) "Đang xoá…" else "Xoá nháp", Modifier.weight(1f), color = C.red, enabled = enabled, onClick = onDelete)
                }
                else -> OutlineButton("Đẩy nháp VTP", Modifier.weight(1f), color = C.vtpBrand, enabled = enabled, onClick = onPush)
            }
        }
        if (otherAccount != null) OutlineButton("Chuyển sang TK đang dùng", color = C.vtpBrand, enabled = enabled, onClick = onPush)
        if (codes.isNotEmpty()) T("Bỏ nhãn nháp (đã tự xoá trên web)", 12.5f, BV.BOLD, C.muted, Modifier.plainTap(onClick = onClear))
    }
}

// MARK: - Lưu và chia sẻ file

/** Ghi file Excel ra máy rồi mở bảng chia sẻ của Android để gửi đi hoặc lưu chỗ khác. */
object ShareFile {
    private const val XLSX = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"

    fun write(context: Context, name: String, bytes: ByteArray): File {
        val dir = File(context.cacheDir, "exports").apply { mkdirs() }
        // Dọn file xuất cũ hơn một ngày.
        dir.listFiles()?.filter { System.currentTimeMillis() - it.lastModified() > 86_400_000L }?.forEach { it.delete() }
        return File(dir, name).apply { writeBytes(bytes) }
    }

    /** Lưu thêm một bản vào thư mục Tải xuống (Android 10 trở lên, không cần xin quyền). */
    fun saveToDownloads(context: Context, name: String, bytes: ByteArray): Boolean {
        if (Build.VERSION.SDK_INT < 29) return false
        return try {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, name)
                put(MediaStore.Downloads.MIME_TYPE, XLSX)
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
            }
            val uri = context.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: return false
            context.contentResolver.openOutputStream(uri)?.use { it.write(bytes) } ?: return false
            true
        } catch (e: Exception) {
            false
        }
    }

    fun present(context: Context, file: File) {
        try {
            val uri = FileProvider.getUriForFile(context, context.packageName + ".files", file)
            val send = Intent(Intent.ACTION_SEND).setType(XLSX).putExtra(Intent.EXTRA_STREAM, uri)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            send.clipData = ClipData.newRawUri(file.name, uri)
            context.startActivity(Intent.createChooser(send, "Gửi file Viettel Post")
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION))
        } catch (e: Exception) {
            Toast.makeText(context, "Không mở được bảng chia sẻ. File vẫn nằm trong thư mục Tải xuống.", Toast.LENGTH_LONG).show()
        }
    }
}

/** Lọc nhanh theo nháp: 1 chưa đẩy, 2 nháp VTP (kể cả nháp cũ), 3 cần sửa; còn lại là tất cả. */
private fun draftFilterMatches(g: Vtp.Group, f: Int, service: String): Boolean {
    val st = VtpDraftBody.status(g, service)
    return when (f) {
        1 -> (st is VtpDraftBody.Status.NotPushed || st is VtpDraftBody.Status.Gone) && !g.isBad
        2 -> st is VtpDraftBody.Status.Pushed || st is VtpDraftBody.Status.Stale
        3 -> st is VtpDraftBody.Status.Failed || g.isBad
        else -> true
    }
}
