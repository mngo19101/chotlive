package com.chotlive.app.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.chotlive.app.BuildConfig
import com.chotlive.app.model.Clock
import com.chotlive.app.model.Customer
import com.chotlive.app.model.Order
import com.chotlive.app.model.compactMoney
import com.chotlive.app.model.fullDate
import com.chotlive.app.model.longWeekday
import com.chotlive.app.model.money
import com.chotlive.app.model.monthStart
import com.chotlive.app.model.relativeDay
import com.chotlive.app.model.shortDate
import com.chotlive.app.model.timeText
import com.chotlive.app.model.weekdayLabel
import com.chotlive.app.net.LiveClient
import kotlinx.coroutines.launch
import java.time.LocalDate
import kotlin.math.roundToInt

/** Địa chỉ server gắn sẵn lúc build. null: bản thử nghiệm, màn đăng nhập cho nhập tay. */
val builtInServer: String? get() = LiveClient.normalize(BuildConfig.SERVER_URL).ifEmpty { null }

/** Phải khớp MIN_PASSWORD_LENGTH trong server.js. */
const val MIN_PASSWORD_LENGTH = 6

// MARK: - Đăng nhập

@Composable
fun LoginScreen() {
    val app = LocalApp.current
    val client = app.client
    var register by remember { mutableStateOf(false) }
    var server by remember { mutableStateOf(builtInServer ?: app.auth.server ?: "") }
    var user by remember { mutableStateOf("") }
    var pass by remember { mutableStateOf("") }
    var confirm by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()

    val canSubmit = !busy && server.isNotEmpty() && user.isNotEmpty() && pass.isNotEmpty() && (!register || confirm.isNotEmpty())
    val buttonTitle = if (busy) (if (register) "Đang tạo tài khoản..." else "Đang đăng nhập...")
    else (if (register) "Tạo tài khoản" else "Đăng nhập")

    fun submit() {
        if (register) {
            if (pass.length < MIN_PASSWORD_LENGTH) {
                error = "Mật khẩu phải có ít nhất $MIN_PASSWORD_LENGTH ký tự."
                return
            }
            if (pass != confirm) {
                error = "Mật khẩu nhập lại không khớp."
                return
            }
        }
        busy = true
        error = null
        scope.launch {
            try {
                if (register) client.register(server, user, pass, confirm) else client.login(server, user, pass)
            } catch (e: Exception) {
                error = e.message
            }
            busy = false
        }
    }

    BoxWithConstraints(Modifier.fillMaxSize().background(C.bg)) {
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState())
                .heightIn(min = maxHeight).padding(horizontal = Metrics.GUTTER.dp, vertical = 24.dp),
            verticalArrangement = Arrangement.spacedBy(Metrics.GAP.dp, Alignment.CenterVertically),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.padding(bottom = 6.dp)) {
                OnAccent {
                    Box(Modifier.size(68.dp).clip(rounded(20f)).background(C.orange), contentAlignment = Alignment.Center) {
                        T("CL", 26f, BV.HEAVY, C.ink, track = -0.5f)
                    }
                }
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    T("ChốtLive", 28f, BV.HEAVY, C.ink, track = -0.5f)
                    T(if (register) "Tạo tài khoản để bắt đầu chốt đơn" else "Chốt đơn TikTok Live, in tem tức thì",
                        14f, BV.MEDIUM, C.muted, align = TextAlign.Center)
                }
            }
            Row(Modifier.fillMaxWidth().capsule(C.card, C.line).padding(4.dp), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                for ((title, isReg) in listOf("Đăng nhập" to false, "Đăng ký" to true)) {
                    val selected = register == isReg
                    OnAccent(selected) {
                        Box(
                            Modifier.weight(1f).height(40.dp).capsule(if (selected) C.orange else C.card)
                                .plainTap { register = isReg; error = null; confirm = "" },
                            contentAlignment = Alignment.Center,
                        ) { T(title, 14f, BV.BOLD, if (selected) C.ink else C.muted) }
                    }
                }
            }
            Column(Modifier.fillMaxWidth().cardStyle(24f).padding(16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                // Bản phát hành đã gắn sẵn địa chỉ server nên người dùng không phải biết tới.
                if (builtInServer == null) {
                    LabeledField("Địa chỉ máy chủ", "https://ten-mien-cua-ban.vn", server, { server = it },
                        keyboard = KeyboardType.Uri, capitalize = false)
                }
                LabeledField("Tên tài khoản", "Tên tài khoản", user, { user = it }, capitalize = false)
                LabeledField("Mật khẩu", "Mật khẩu", pass, { pass = it }, password = true)
                if (register) LabeledField("Nhập lại mật khẩu", "Nhập lại mật khẩu", confirm, { confirm = it }, password = true)
            }
            error?.let { T(it, 13f, BV.MEDIUM, C.red, align = TextAlign.Center) }
            PrimaryButton(buttonTitle, enabled = canSubmit) { submit() }
            T(if (register) "Mật khẩu từ $MIN_PASSWORD_LENGTH ký tự trở lên."
            else "Quên mật khẩu? Liên hệ quản trị viên ChốtLive để được đặt lại.", 12f, BV.MEDIUM, C.muted, align = TextAlign.Center)
        }
    }
}

// MARK: - Doanh số

/** Số tháng gần nhất hiện ở chế độ "Tháng" của biểu đồ. */
private const val MONTHS_SHOWN = 6

@Composable
fun DashboardScreen() {
    val app = LocalApp.current
    val store = app.store
    val client = app.client
    val ui = LocalAppUI.current
    // 7 hoặc 30 ngày; 0 là xem theo tháng (MONTHS_SHOWN tháng gần nhất).
    var days by remember { mutableIntStateOf(7) }
    // Cột đang được chạm; null là cột cuối (hôm nay / tháng này).
    var pickedBar by remember { mutableStateOf<Int?>(null) }
    val today = Clock.today()

    val customers = store.customers
    val revenueToday = remember(customers, today) { store.revenue(today) }
    val prevDay = remember(customers, today) { store.revenue(today.minusDays(1)) }
    val deltaYesterday = if (prevDay > 0) ((revenueToday - prevDay).toDouble() / prevDay * 100).roundToInt() else null
    val previousMonth = today.minusMonths(1)
    val revenueMonth = remember(customers, today) { store.revenue(today, 31) }
    // So với cùng số ngày của tháng trước, để giữa tháng không bị so lệch.
    val prevMonth = remember(customers, today) { store.revenue(previousMonth, today.dayOfMonth) }
    val deltaMonth = if (prevMonth > 0) ((revenueMonth - prevMonth).toDouble() / prevMonth * 100).roundToInt() else null
    val wholePrevMonth = remember(customers, today) { store.revenue(previousMonth, 31) }
    val newToday = customers.count { it.isNewToday }
    val todayCount = remember(customers, today) { store.customersToday().size }
    val series = remember(customers, today, days) {
        if (days == 0) store.monthlyRevenues(MONTHS_SHOWN, today) else store.dailyRevenues(days, today)
    }
    fun openMonth(m: LocalDate) = ui.push(Route.SalesMonth(monthStart(m)))

    BoxWithConstraints(Modifier.fillMaxSize().background(C.bg)) {
        val chartHeight = maxOf(300.dp, maxHeight - 372.5.dp)
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = Metrics.GUTTER.dp, vertical = 2.dp),
            verticalArrangement = Arrangement.spacedBy(Metrics.GAP.dp),
        ) {
            PageHeader("${longWeekday(today)}, ${fullDate(today)}", "Doanh số") {
                if (client.liveState == "connected") {
                    Row(Modifier.height(36.dp).capsule(C.card, C.line).padding(horizontal = 13.dp),
                        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Box(Modifier.size(8.dp).clip(CircleShape).background(C.live))
                        T("Đang live", 13f, BV.BOLD, maxLines = 1)
                    }
                }
            }
            // Thẻ doanh thu hôm nay
            OnAccent {
                Column(Modifier.fillMaxWidth().clip(rounded(24f)).background(C.orange)
                    .padding(start = 22.dp, end = 22.dp, top = 20.dp, bottom = 21.dp)) {
                    T("Doanh thu hôm nay", 14f, BV.SEMIBOLD)
                    T(money(revenueToday), 40f, BV.HEAVY, C.ink, Modifier.padding(top = 2.dp), track = -1.5f, shrink = true)
                    Row(Modifier.padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        if (deltaYesterday != null) {
                            val up = deltaYesterday >= 0
                            Row(Modifier.height(23.dp).capsule(hex(0x0D1015)).padding(horizontal = 9.dp),
                                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                                Icon(if (up) IconName.CHEVRON_UP else IconName.CHEVRON_DOWN, 14f, 2.6f, if (up) C.greenBright else C.live)
                                T("${if (up) "+" else ""}$deltaYesterday%", 13f, BV.SEMIBOLD, if (up) C.greenBright else C.live)
                            }
                            T("so với hôm qua", 13f, BV.SEMIBOLD)
                        } else {
                            T("Chưa có dữ liệu hôm qua", 13f, BV.SEMIBOLD, modifier = Modifier.height(23.dp))
                        }
                    }
                }
            }
            Row(Modifier.fillMaxWidth().height(131.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Column(Modifier.weight(0.417f).fillMaxHeight().cardStyle(20f).padding(start = 17.dp, end = 17.dp, top = 17.dp, bottom = 12.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(9.dp)) {
                        Icon(IconName.USERS, 14f, color = C.muted, modifier = Modifier.padding(top = 2.dp))
                        // Hai dòng cố định như bản iPhone; màn hẹp thì co chữ chứ không bẻ thành ba dòng.
                        Column {
                            T("Khách hôm", 13f, BV.MEDIUM, C.muted, shrink = true, lineHeight = 16f, minScale = 0.8f)
                            T("nay", 13f, BV.MEDIUM, C.muted, maxLines = 1, lineHeight = 16f)
                        }
                    }
                    T("$todayCount", 30f, BV.HEAVY, C.ink, Modifier.padding(top = 8.dp), track = -1f)
                    T("$newToday khách mới", 12f, BV.SEMIBOLD, C.accent, Modifier.padding(top = 4.dp), maxLines = 1)
                }
                // Chạm thẻ là mở trang Doanh thu theo tháng (xem được các tháng trước).
                Column(Modifier.weight(0.583f).fillMaxHeight().cardStyle(20f).plainTap { openMonth(today) }
                    .padding(start = 17.dp, end = 12.dp, top = 15.dp, bottom = 12.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(9.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(IconName.CALENDAR, 16f, color = C.muted)
                        Box(Modifier.weight(1f)) { T("Doanh thu tháng ${today.monthValue}", 13f, BV.MEDIUM, C.muted, shrink = true, minScale = 0.8f) }
                        Box(Modifier.size(22.dp).clip(CircleShape).background(C.peachSoft), contentAlignment = Alignment.Center) {
                            Icon(IconName.CHEVRON_RIGHT, 12f, 2.8f, C.accent)
                        }
                    }
                    T(money(revenueMonth), 24f, BV.HEAVY, C.ink, Modifier.padding(top = 10.dp), track = -0.8f, shrink = true, minScale = 0.6f)
                    // Ghi rõ khoảng ngày đang so ("1–4/11"), để đầu tháng không bán mà cuối tháng có bán thì không ghi "chưa có dữ liệu".
                    val pm = previousMonth.monthValue
                    val end = minOf(today.dayOfMonth, previousMonth.lengthOfMonth())
                    val span = if (end <= 1) "1/$pm" else "1–$end/$pm"
                    if (deltaMonth != null) {
                        T("${if (deltaMonth >= 0) "+" else ""}$deltaMonth% so với $span", 12f, BV.SEMIBOLD,
                            if (deltaMonth >= 0) C.green else C.red, Modifier.padding(top = 4.dp), shrink = true, minScale = 0.8f)
                    } else {
                        T(if (wholePrevMonth > 0) "Cả tháng $pm: ${compactMoney(wholePrevMonth)}" else "Tháng $pm chưa có doanh thu",
                            12f, BV.SEMIBOLD, C.muted, Modifier.padding(top = 4.dp), shrink = true, minScale = 0.8f)
                    }
                }
            }
            // Biểu đồ
            Column(Modifier.fillMaxWidth().height(chartHeight).cardStyle(24f).padding(start = 16.dp, end = 16.dp, top = 16.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.weight(1f)) { T("Doanh thu", 15f, BV.BOLD, shrink = true, minScale = 0.8f) }
                    Row(Modifier.clip(rounded(13f)).background(C.track).padding(3.dp)) {
                        for ((title, value) in listOf("7 ngày" to 7, "30 ngày" to 30, "Tháng" to 0)) {
                            val sel = days == value
                            OnAccent(sel) {
                                Box(Modifier.height(28.dp).clip(rounded(10f)).background(if (sel) C.orange else C.track)
                                    .plainTap { days = value; pickedBar = null }.padding(horizontal = 11.dp), contentAlignment = Alignment.Center) {
                                    T(title, 12f, if (sel) BV.BOLD else BV.SEMIBOLD, if (sel) C.ink else C.muted, maxLines = 1)
                                }
                            }
                        }
                    }
                }
                Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                    BarChart(series, labelEveryBar = days != 30, Modifier.fillMaxWidth().height(170.dp), monthly = days == 0,
                        selected = pickedBar, onSelect = { pickedBar = it },
                        onOpen = if (days == 0) { i -> openMonth(series[i].first) } else null)
                }
                if (days == 0 && series.isNotEmpty()) {
                    val picked = series[minOf(pickedBar ?: series.lastIndex, series.lastIndex)].first
                    Row(Modifier.fillMaxWidth().height(28.dp).plainTap { openMonth(picked) },
                        horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
                        T("Xem chi tiết tháng ${picked.monthValue}", 12f, BV.BOLD, C.accent, maxLines = 1)
                        Gap(4f)
                        Icon(IconName.CHEVRON_RIGHT, 12f, 2.8f, C.accent)
                    }
                } else {
                    Box(Modifier.fillMaxWidth().height(28.dp), contentAlignment = Alignment.Center) {
                        T("Chạm vào cột bất kỳ để xem doanh thu ngày đó", 12f, BV.MEDIUM, C.muted, shrink = true, minScale = 0.8f)
                    }
                }
                Gap(12f)
            }
            Gap(2f)
        }
    }
}

/**
 * Biểu đồ cột: 2 vạch đứt, trục đáy, cột đang chọn (mặc định cột cuối) màu cam kèm số tiền.
 * `monthly`: mỗi cột là một tháng (ngày đầu tháng), nhãn "T11". `onOpen`: chạm lại cột đang chọn thì gọi hàm này.
 */
@Composable
fun BarChart(
    data: List<Pair<LocalDate, Int>>,
    labelEveryBar: Boolean,
    modifier: Modifier,
    monthly: Boolean = false,
    shortDateAxis: Boolean = false,
    selected: Int? = null,
    onSelect: (Int) -> Unit = {},
    onOpen: ((Int) -> Unit)? = null,
) {
    val line = C.line
    val bar = C.bar
    val deep = C.orangeDeep
    val sel = (selected ?: data.lastIndex).coerceAtMost(data.lastIndex)
    BoxWithConstraints(modifier) {
        val w = maxWidth
        val h = maxHeight
        val labelArea = 23.dp
        val top = 25.dp
        val plot = h - labelArea - top
        val maxValue = maxOf(data.maxOfOrNull { it.second } ?: 0, 1)
        val inset = if (data.size > 10) 0.dp else 1.dp
        val column = (w - inset * 2) / maxOf(data.size, 1)
        val barWidth = if (data.size > 10) maxOf(column - 3.dp, 2.dp) else minOf(29.dp, column - 8.dp)
        // Nửa bề rộng nhãn số tiền, để nhãn ở cột sát mép không bị cắt.
        val valueEdge = if (!labelEveryBar) 45.dp else if (monthly || shortDateAxis) 28.dp else 20.dp
        Canvas(Modifier.fillMaxSize().pointerInput(data, sel, onOpen) {
            detectTapGestures { pos ->
                if (data.isEmpty()) return@detectTapGestures
                val i = ((pos.x - inset.toPx()) / column.toPx()).toInt().coerceIn(0, data.lastIndex)
                if (onOpen != null && i == sel) onOpen(i) else onSelect(i)
            }
        }) {
            val dash = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 4.dp.toPx()))
            val topPx = top.toPx()
            val plotPx = plot.toPx()
            for (y in listOf(topPx, topPx + plotPx / 2)) {
                drawLine(line, Offset(0f, y), Offset(size.width, y), 1.dp.toPx(), pathEffect = dash)
            }
            drawLine(line, Offset(0f, topPx + plotPx), Offset(size.width, topPx + plotPx), 1.dp.toPx())
            data.forEachIndexed { i, (_, v) ->
                val bh = maxOf(v.toFloat() / maxValue * plotPx * 0.95f, 3.dp.toPx())
                val cx = inset.toPx() + column.toPx() * (i + 0.5f)
                val bw = barWidth.toPx()
                val r = (if (data.size > 10) 3.dp else 7.dp).toPx()
                drawRoundRect(if (i == sel) deep else bar, Offset(cx - bw / 2, topPx + plotPx - bh), Size(bw, bh), CornerRadius(r, r))
            }
        }
        data.forEachIndexed { i, (day, v) ->
            val isLast = i == data.lastIndex
            val isSel = i == sel
            val cx = inset + column * (i + 0.5f)
            val bh = maxOf(plot * (v.toFloat() / maxValue * 0.95f), 3.dp)
            if (isSel && (v > 0 || !isLast)) {
                // Ở chế độ 30 ngày không đủ chỗ cho nhãn ngày, nên ghi kèm ngày vào số tiền.
                val text = if (v > 0) compactMoney(v) else "0"
                val x = minOf(maxOf(cx, valueEdge), w - valueEdge)
                Box(Modifier.offset(x = x - 60.dp, y = top + plot - bh - 20.dp).width(120.dp), contentAlignment = Alignment.Center) {
                    T(if (labelEveryBar) text else "${shortDate(day)} · $text", 12f, BV.BOLD, C.accent, maxLines = 1)
                }
            }
            if (labelEveryBar || i % 5 == 4 || isLast) {
                val label = when {
                    monthly -> "T${day.monthValue}"
                    shortDateAxis -> shortDate(day)
                    labelEveryBar -> weekdayLabel(day)
                    else -> shortDate(day)
                }
                Box(Modifier.offset(x = cx - 30.dp, y = top + plot + 6.dp).width(60.dp), contentAlignment = Alignment.Center) {
                    T(label, if (labelEveryBar && data.size <= 8) 12f else 10f,
                        if (isSel) BV.BOLD else BV.MEDIUM, if (isSel) C.ink else C.muted, maxLines = 1)
                }
            }
        }
    }
}

// MARK: - Khách hàng

@Composable
fun CustomersScreen() {
    val app = LocalApp.current
    val store = app.store
    val ui = LocalAppUI.current
    var search by remember { mutableStateOf("") }
    var filter by remember { mutableIntStateOf(0) } // 0 tất cả, 1 mới hôm nay, 2 mua nhiều

    val customers = store.customers
    val list = remember(customers, filter, search) {
        var l = customers.sortedByDescending { it.lastTs }
        when (filter) {
            1 -> l = l.filter { it.isNewToday }
            2 -> l = l.filter { it.isBigSpender }.sortedByDescending { it.total }
        }
        val q = search.trim().lowercase()
        if (q.isNotEmpty()) l = l.filter { it.matchesName(q) }
        l
    }

    LazyColumn(
        Modifier.fillMaxSize().background(C.bg),
        contentPadding = PaddingValues(start = Metrics.GUTTER.dp, end = Metrics.GUTTER.dp, top = 2.dp, bottom = 16.dp),
        verticalArrangement = Arrangement.spacedBy(8.5.dp),
    ) {
        item {
            Column(verticalArrangement = Arrangement.spacedBy(Metrics.GAP.dp), modifier = Modifier.padding(bottom = 6.dp)) {
                PageHeader("${customers.size} khách · ${customers.count { it.isNewToday }} khách mới hôm nay", "Khách hàng")
                SearchField(search, { search = it }, Modifier.fillMaxWidth())
                Row(Modifier.bleed().horizontalScroll(rememberScrollState()).padding(horizontal = Metrics.GUTTER.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Chip("Tất cả", filter == 0) { filter = 0 }
                    Chip("Mới hôm nay", filter == 1) { filter = 1 }
                    Chip("Mua nhiều", filter == 2) { filter = 2 }
                }
                if (list.isEmpty()) EmptyNote("Chưa có khách. Bấm nút in trên một bình luận để lưu khách.")
            }
        }
        items(list, key = { it.id }) { c -> CustomerRow(c, store.orders(c).size) { ui.push(Route.Customer(c.id)) } }
    }
}
