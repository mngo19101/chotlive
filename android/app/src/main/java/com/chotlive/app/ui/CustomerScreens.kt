package com.chotlive.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import com.chotlive.app.data.Store
import com.chotlive.app.model.Clock
import com.chotlive.app.model.Customer
import com.chotlive.app.model.CustomerLabel
import com.chotlive.app.model.Order
import com.chotlive.app.model.OrderItem
import com.chotlive.app.model.OrderStatus
import com.chotlive.app.model.ShipState
import com.chotlive.app.model.Vtp
import com.chotlive.app.model.VtpTrack
import com.chotlive.app.model.money
import com.chotlive.app.model.relativeDay
import com.chotlive.app.model.shortDate
import com.chotlive.app.model.timeText
import com.chotlive.app.model.weekdayLabel
import java.time.LocalDate

// MARK: - Nhãn khách

private val BOM_FILL = Color(0xFFE5383B)

@Composable
fun ChotDaoBadge() {
    Badge("Chốt dạo", Color(0xFF402000), Color(0xFFFFAB40), hPad = 6f)
}

/** Nhãn khách (Mới / Khách cũ / Mua nhiều) và nhãn đỏ "Bom hàng" đứng cạnh. `live`: màu "Mua nhiều" đậm hơn như hàng bình luận. */
@Composable
fun CustomerBadges(label: CustomerLabel?, bom: Boolean, fontSize: Float = 11f, height: Float = 19f, hPad: Float = 8f, live: Boolean = false) {
    Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
        when (label) {
            CustomerLabel.BIG -> Badge(label.text, if (live) C.accentDeep else C.accent, if (live) C.peachCode else C.peachSoft, fontSize, height, hPad)
            CustomerLabel.NEW -> Badge(label.text, C.green, C.greenSoft, fontSize, height, hPad)
            CustomerLabel.OLD -> Badge(label.text, C.oldInk, C.oldSoft, fontSize, height, hPad)
            null -> {}
        }
        if (bom) Badge("Bom hàng", Color.White, BOM_FILL, fontSize, height, hPad)
    }
}

/** Ô vuông tick để chọn gộp đơn. */
@Composable
fun PickBox(on: Boolean, enabled: Boolean = true) {
    val shape = rounded(6f)
    Box(Modifier.size(22.dp).clip(shape).background(if (on) C.accent else if (enabled) Color.Transparent else C.field)
        .border(2.dp, if (on) C.accent else if (enabled) C.placeholder else C.line, shape), contentAlignment = Alignment.Center) {
        if (on) Icon(IconName.CHECK, 13f, 3.4f, Color.White)
    }
}

/** Nhãn phân loại và hai cảnh báo bật tắt độc lập. */
@Composable
fun CustomerLabelSheet(customerId: String) {
    val app = LocalApp.current
    val store = app.store
    val ui = LocalAppUI.current
    val c = store.customers.firstOrNull { it.id == customerId } ?: return
    Column(Modifier.fillMaxWidth().padding(start = Metrics.GUTTER.dp, end = Metrics.GUTTER.dp, bottom = 8.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            T("Nhãn khách", 20f, BV.HEAVY, C.ink, Modifier.weight(1f), track = -0.3f)
            SheetClose()
        }
        Column(Modifier.fillMaxWidth().cardStyle(16f)) {
            LabelOption(c.autoLabel?.let { "Tự động · ${it.text}" } ?: "Tự động", c.manualLabel == null) {
                store.setLabel(null, c.id)
            }
            for (l in CustomerLabel.entries) {
                HairLine(Modifier.padding(start = 50.dp))
                LabelOption(l.text, c.manualLabel == l) { store.setLabel(l, c.id) }
            }
        }
        T("HIỆN CẢNH BÁO CẠNH TÊN KHI KHÁCH BÌNH LUẬN", 11.5f, BV.BOLD, C.muted, Modifier.padding(start = 4.dp), track = 0.4f)
        Column(Modifier.fillMaxWidth().cardStyle(16f).padding(horizontal = 14.dp)) {
            Row(Modifier.fillMaxWidth().height(52.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.weight(1f)) { ChotDaoBadge() }
                Toggle(c.isChotDao) { store.setChotDao(it, c.id) }
            }
            HairLine()
            Row(Modifier.fillMaxWidth().height(52.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.weight(1f)) { CustomerBadges(null, true) }
                Toggle(c.isBom) { store.setBom(it, c.id) }
            }
        }
        PrimaryButton("Xong", fontSize = 15f) { ui.dismissSheet() }
    }
}

@Composable
private fun LabelOption(text: String, on: Boolean, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().height(50.dp).plainTap(onClick = onClick).padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        TickCircle(on)
        T(text, 15f, BV.SEMIBOLD, modifier = Modifier.weight(1f), maxLines = 1)
    }
}

// MARK: - Danh sách khách

@Composable
fun CustomerRow(c: Customer, orderCount: Int, onClick: () -> Unit) {
    val unpriced = c.items.count { it.price <= 0 }
    val label = c.manualLabel ?: if (c.isBigSpender) CustomerLabel.BIG else if (c.isNewToday) CustomerLabel.NEW else null
    Row(
        Modifier.fillMaxWidth().heightIn(min = 69.dp).cardStyle(18f).tap(onClick = onClick)
            .padding(horizontal = 15.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Avatar(c.initials, c.id)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(5.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                T(c.displayName, 15f, BV.BOLD, modifier = Modifier.weight(1f), shrink = true, minScale = 0.85f)
                T(money(c.total), 15f, BV.HEAVY, maxLines = 1)
            }
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Box(Modifier.weight(1f)) {
                    // Khách có món chưa có giá: nhắc đỏ thay cho @tài khoản · ngày mua.
                    if (unpriced > 0) {
                        Row(Modifier.capsule(C.redSoft).padding(horizontal = 7.dp, vertical = 1.dp),
                            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                            Icon(IconName.TAG, 12f, 2.3f, C.red)
                            T("$unpriced món chưa có giá", 11.5f, BV.BOLD, C.red, maxLines = 1)
                        }
                    } else {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            if (c.uniqueId.isNotEmpty()) {
                                T("@${c.uniqueId}", 12f, BV.MEDIUM, C.muted, Modifier.weight(1f, fill = false), maxLines = 1)
                                T(" · ", 12f, BV.MEDIUM, C.muted, maxLines = 1)
                            }
                            val last = c.lastTs
                            val whenText = if (Clock.isToday(last)) "${timeText(last)} hôm nay" else relativeDay(last)
                            T(whenText, 12f, BV.MEDIUM, C.muted, maxLines = 1)
                        }
                    }
                }
                T("$orderCount đơn", 12f, BV.MEDIUM, C.muted, maxLines = 1)
            }
            if (label != null || c.isChotDao || c.isBom) CustomerListBadges(c, label)
        }
    }
}

/** Riêng danh sách dùng nền nhạt, giữ cảnh báo đậm trên màn hình live. */
@Composable
private fun CustomerListBadges(c: Customer, label: CustomerLabel?) {
    BoxWithConstraints {
        val compact = maxWidth < 224.dp && label != null && c.isChotDao && c.isBom
        val size = if (compact) 10f else 11f
        val pad = if (compact) 4f else 8f
        Row(horizontalArrangement = Arrangement.spacedBy(5.dp)) {
            if (label != null) CustomerBadges(label, bom = false, fontSize = size, height = 20f, hPad = pad)
            if (c.isChotDao) {
                Badge("Chốt dạo", if (C.dark) Color(0xFFFFBC70) else Color(0xFF994800),
                    if (C.dark) Color(0xFF402711) else Color(0xFFFFE9C7), size, 20f, pad)
            }
            if (c.isBom) Badge("Bom hàng", C.red, C.redSoft, size, 20f, pad)
        }
    }
}

// MARK: - Hồ sơ khách

/**
 * Một dòng của Lịch sử mua hàng: các đơn của khách trong một ngày (mỗi đơn đứng riêng),
 * hoặc một đơn đã gộp từ nhiều ngày (dòng "T2 30/11 + T3 1/12").
 */
private class DayGroup(val id: String, val days: List<LocalDate>, val orders: List<Order>) {
    val day: LocalDate get() = days[0]
    val merged: Boolean get() = days.size > 1
    val total: Int get() = orders.sumOf { it.total }
    val lastTs: Long get() = orders.maxOfOrNull { it.lastTs } ?: 0
}

private fun dayGroups(orders: List<Order>): List<DayGroup> {
    val rows = mutableListOf<DayGroup>()
    val plain = mutableListOf<Order>()
    for (o in orders) {
        val days = o.items.map { Clock.day(it.ts) }.toSet()
        if (o.key.startsWith(Store.MERGE_PREFIX) && days.size > 1) rows.add(DayGroup(o.id, days.sortedDescending(), listOf(o)))
        else plain.add(o)
    }
    rows += plain.groupBy { Clock.day(it.lastTs) }.map { (day, list) ->
        DayGroup("day-$day", listOf(day), list.sortedByDescending { it.lastTs })
    }
    return rows.sortedWith(compareByDescending<DayGroup> { it.day }.thenByDescending { it.lastTs })
}

/** "T2 30/11 + T3 1/12"; từ 3 ngày: "30/11 → 2/12 · 3 ngày". */
private fun rowTitle(g: DayGroup): String {
    val asc = g.days.reversed()
    if (asc.size <= 2) return asc.joinToString(" + ") { "${weekdayLabel(it)} ${shortDate(it)}" }
    return "${shortDate(asc.first())} → ${shortDate(g.day)} · ${asc.size} ngày"
}

/** Các món mua trong một ngày. */
private class DaySlice(val day: LocalDate, val items: List<OrderItem>) {
    val products: Int get() = items.sumOf { maxOf(it.qty, 1) }
    val total: Int get() = items.sumOf { it.lineTotal }
}

/** Món của các đơn chia theo ngày mua, ngày cũ trước. */
private fun itemsByDay(orders: List<Order>): List<DaySlice> =
    orders.flatMap { it.items }.groupBy { Clock.day(it.ts) }
        .map { (d, list) -> DaySlice(d, list.sortedBy { it.ts }) }
        .sortedBy { it.day }

@Composable
fun CustomerDetailScreen(customerId: String) {
    val app = LocalApp.current
    val store = app.store
    val ui = LocalAppUI.current
    /** Các dòng đang mở trong lịch sử mua hàng. */
    var openDays by remember { mutableStateOf(setOf<String>()) }
    /** Các dòng đang tick ô vuông để gộp đơn. */
    var pickedDays by remember { mutableStateOf(setOf<String>()) }
    SubPage("Hồ sơ khách hàng") {
        val c = store.customers.firstOrNull { it.id == customerId }
        if (c == null) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { T("Khách không còn tồn tại", 14f, BV.MEDIUM, C.muted) }
            return@SubPage
        }
        val orders = remember(c) { store.orders(c) }
        val groups = remember(orders) { dayGroups(orders) }
        fun pendingIn(g: DayGroup) = g.orders.filter { Store.canRegroup(it) }
        val picked = groups.filter { pickedDays.contains(it.id) }.flatMap { pendingIn(it) }

        fun confirmMerge(list: List<Order>) {
            val byDay = itemsByDay(list)
            val products = list.sumOf { it.productCount }
            val total = list.sumOf { it.total }
            val lines = byDay.map { "${weekdayLabel(it.day)} ${shortDate(it.day)} · ${it.products} sp · ${money(it.total)}" } +
                "Tổng $products sản phẩm · ${money(total)}"
            var message = lines.joinToString("\n") + "\n\nGửi chung 1 vận đơn, tiền thu hộ cộng lại."
            val states = list.map { Vtp.state(it) }.toSet()
            if (states.contains(ShipState.READY) && states.size > 1) message += " Đơn gộp vào Chờ gửi theo cài đặt đã duyệt."
            if (list.any { !it.ship?.draftCode.isNullOrEmpty() }) message += "\nNháp Viettel Post của khách sẽ cần đẩy lại theo đơn mới."
            val missing = list.sumOf { it.unpricedCount }
            if (missing > 0) message += "\nCòn $missing món chưa có giá, tổng tiền chưa đủ."
            val title = if (byDay.size >= 2) "Gộp ${byDay.size} ngày thành 1 đơn?" else "Gộp ${list.size} đơn thành 1 đơn?"
            ui.confirm = ConfirmItem(title, message, "Gộp", destructive = false) {
                val merged = store.mergeOrders(list)
                if (merged == null) {
                    ui.notify("Chưa gộp được: có đơn vừa được gửi đi hoặc đã đổi. Mở lại hồ sơ khách rồi thử lại.")
                    return@ConfirmItem
                }
                pickedDays = emptySet()
                openDays = openDays + merged
                ui.notify("Đã gộp thành 1 đơn · $products sản phẩm · ${money(total)}.")
            }
        }

        fun confirmSplit(o: Order) {
            val byDay = itemsByDay(listOf(o))
            val lines = byDay.map { "${weekdayLabel(it.day)} ${shortDate(it.day)} · ${it.products} sp · ${money(it.total)}" }
            ui.confirm = ConfirmItem("Tách lại theo ngày?", "Đơn ${money(o.total)} chia lại thành ${byDay.size} đơn:\n" + lines.joinToString("\n"),
                "Tách", destructive = false) {
                ui.notify(if (store.splitByDay(o)) "Đã tách lại thành ${byDay.size} đơn theo ngày." else "Chưa tách được: đơn đã gửi đi hoặc đã có vận đơn.")
            }
        }

        Box(Modifier.fillMaxSize()) {
            Column(
                Modifier.fillMaxSize().verticalScroll(rememberScrollState())
                    .padding(start = Metrics.GUTTER.dp, end = Metrics.GUTTER.dp, bottom = if (picked.isEmpty()) 16.dp else 96.dp),
                verticalArrangement = Arrangement.spacedBy(Metrics.GAP.dp),
            ) {
                // Hồ sơ
                Column(Modifier.fillMaxWidth().cardStyle(20f).padding(start = 17.dp, end = 17.dp, top = 18.dp, bottom = 17.dp),
                    verticalArrangement = Arrangement.spacedBy(13.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(13.dp)) {
                        Avatar(c.initials, c.id, 56f, 19f)
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                Box(Modifier.weight(1f, fill = false)) { T(c.displayName, 18f, BV.BOLD, shrink = true, minScale = 0.8f) }
                                // Bấm nhãn cạnh tên để chọn phân loại và cảnh báo.
                                Row(Modifier.plainTap { ui.present(0.42f) { CustomerLabelSheet(c.id) } }.padding(vertical = 6.dp),
                                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                                    if (c.isChotDao) ChotDaoBadge()
                                    else if (c.shownLabel == null && !c.isBom) Badge("Gắn nhãn", C.muted, C.field)
                                    else CustomerBadges(c.shownLabel, c.isBom)
                                    Icon(IconName.CHEVRON_DOWN, 11f, 2.6f, C.muted)
                                }
                            }
                            if (c.isChotDao && (c.shownLabel != null || c.isBom)) CustomerBadges(c.shownLabel, c.isBom)
                            T("@" + c.uniqueId, 13f, BV.MEDIUM, C.muted, maxLines = 1)
                        }
                    }
                    HairLine()
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        SummaryCell(money(c.total), "Tổng chi tiêu", Modifier.weight(1f))
                        VLine(36f)
                        SummaryCell("${orders.size}", "Số đơn", Modifier.weight(1f))
                        VLine(36f)
                        SummaryCell(shortDate(c.lastTs), "Mua gần nhất", Modifier.weight(1f))
                    }
                }
                // Địa chỉ
                val a = c.address ?: com.chotlive.app.model.DeliveryAddress()
                Column(Modifier.fillMaxWidth().cardStyle(20f).padding(start = 17.dp, end = 17.dp, top = 15.dp, bottom = 7.dp)) {
                    Row(Modifier.padding(bottom = 7.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(9.dp)) {
                        Icon(IconName.PIN, 17f, color = C.accent)
                        T("Địa chỉ nhận hàng", 15f, BV.BOLD, modifier = Modifier.weight(1f), maxLines = 1)
                        Row(Modifier.height(35.dp).capsule(C.field).tap { ui.push(Route.AddressEdit(c.id)) }.padding(horizontal = 15.dp),
                            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            Icon(IconName.PENCIL, 13f, 2.3f)
                            T("Sửa", 13f, BV.BOLD)
                        }
                    }
                    AddressLine("Người nhận", a.receiver.ifEmpty { c.nickname })
                    HairLine()
                    AddressLine("Số điện thoại", a.phone)
                    HairLine()
                    AddressLine("Địa chỉ", a.street)
                    HairLine()
                    AddressLine("Phường / Quận\n/ Tỉnh", a.region)
                    HairLine()
                    AddressLine("Ghi chú giao", a.note)
                }
                // Lịch sử: gom theo ngày, ấn vào ngày để mở các đơn riêng của ngày đó; tick ô vuông để gộp.
                val dayCount = groups.flatMap { it.days }.toSet().size
                Column(Modifier.fillMaxWidth().cardStyle(20f).padding(start = 17.dp, end = 17.dp, top = 15.dp, bottom = 8.dp)) {
                    Row(Modifier.padding(bottom = 5.dp)) {
                        T("Lịch sử mua hàng", 15f, BV.BOLD, modifier = Modifier.weight(1f))
                        T("${orders.size} đơn · $dayCount ngày", 12f, BV.MEDIUM, C.muted)
                    }
                    val unpricedOrders = orders.count { it.unpricedCount > 0 }
                    if (unpricedOrders > 0) {
                        Row(Modifier.padding(top = 4.dp, bottom = 6.dp).fillMaxWidth().clip(rounded(12f)).background(C.redSoft)
                            .padding(horizontal = 10.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            Icon(IconName.TAG, 14f, 2.3f, C.red)
                            T("$unpricedOrders đơn có món chưa có giá", 12.5f, BV.BOLD, C.red, maxLines = 1)
                        }
                    }
                    groups.forEachIndexed { i, g ->
                        if (i > 0) HairLine()
                        val open = openDays.contains(g.id)
                        val canPick = pendingIn(g).isNotEmpty()
                        DayRow(g, open, canPick, canPick && pickedDays.contains(g.id), pickedDays.isNotEmpty(),
                            onPick = { pickedDays = if (pickedDays.contains(g.id)) pickedDays - g.id else pickedDays + g.id },
                            onOpen = { openDays = if (open) openDays - g.id else openDays + g.id })
                        if (open) {
                            Column(Modifier.padding(bottom = 10.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                g.orders.forEach { o -> HistoryOrderBox(o, store) }
                                val only = g.orders.firstOrNull()
                                if (g.merged && only != null && Store.canRegroup(only)) {
                                    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.CenterEnd) {
                                        Box(Modifier.height(32.dp).capsule(Color.Transparent, C.accent.copy(alpha = 0.4f), 1.5f)
                                            .tap { confirmSplit(only) }.padding(horizontal = 12.dp), contentAlignment = Alignment.Center) {
                                            T("Tách lại theo ngày", 12.5f, BV.BOLD, C.accentDeep)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            // Thanh nổi khi tick ngày: tổng tiền, số đơn, số sản phẩm và nút Gộp (từ 2 đơn) / Duyệt đơn (1 đơn).
            if (picked.isNotEmpty()) {
                val total = picked.sumOf { it.total }
                val products = picked.sumOf { it.productCount }
                val days = itemsByDay(picked).size
                Row(Modifier.align(Alignment.BottomCenter).padding(start = (Metrics.GUTTER - 4).dp, end = (Metrics.GUTTER - 4).dp, bottom = 8.dp)
                    .fillMaxWidth().clip(rounded(22f)).background(Color(0xFF14181F)).padding(start = 16.dp, end = 10.dp, top = 10.dp, bottom = 10.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(1.dp)) {
                        T(money(total), 19f, BV.HEAVY, Color.White, track = -0.3f, shrink = true, minScale = 0.8f)
                        T("$days ngày · ${picked.size} đơn · $products sản phẩm", 12.5f, BV.MEDIUM, Color(0xFFC9CED8), shrink = true, minScale = 0.8f)
                    }
                    Box(Modifier.height(44.dp).plainTap { pickedDays = emptySet() }.padding(horizontal = 4.dp), contentAlignment = Alignment.Center) {
                        T("Bỏ chọn", 12.5f, BV.BOLD, Color(0xFFC9CED8))
                    }
                    Box(Modifier.height(44.dp).capsule(C.accent).tap {
                        if (picked.size >= 2) confirmMerge(picked)
                        else picked.firstOrNull()?.let { only ->
                            // Một đơn thì không có gì để gộp: mở bảng Duyệt đơn của đơn đó.
                            pickedDays = emptySet()
                            ui.present(0.42f) { ShipReviewSheet(only.id, preselect = setOf(only.id)) }
                        }
                    }.padding(horizontal = 18.dp), contentAlignment = Alignment.Center) {
                        T(if (picked.size >= 2) "Gộp ›" else "Duyệt đơn ›", 15f, BV.BOLD, Color.White)
                    }
                }
            }
        }
    }
}

@Composable
private fun SummaryCell(value: String, label: String, modifier: Modifier) {
    Column(modifier, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        T(value, 16f, BV.HEAVY, C.ink, track = -0.3f, shrink = true)
        T(label, 11f, BV.MEDIUM, C.muted, maxLines = 1)
    }
}

@Composable
private fun AddressLine(label: String, value: String) {
    Row(Modifier.fillMaxWidth().padding(vertical = 10.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        T(label, 13f, BV.MEDIUM, C.muted, Modifier.width(100.dp))
        T(value.ifEmpty { "Chưa có" }, 14f, BV.SEMIBOLD, if (value.isEmpty()) C.faint else C.ink, Modifier.weight(1f))
    }
}

/** Một dòng: ô vuông để chọn gộp, phần còn lại ấn để mở / đóng các đơn của dòng đó. */
@Composable
private fun DayRow(g: DayGroup, open: Boolean, canPick: Boolean, picked: Boolean, picking: Boolean, onPick: () -> Unit, onOpen: () -> Unit) {
    val products = g.orders.sumOf { it.productCount }
    val today = g.days.any { it == Clock.today() }
    val unpriced = g.orders.any { it.unpricedCount > 0 }
    val red = C.red
    Column(Modifier.drawBehind {
        // Vạch đỏ sát mép thẻ để lướt là thấy ngày nào có đơn chưa có giá.
        if (unpriced) drawRoundRect(red, Offset(-17.dp.toPx(), 8.dp.toPx()), Size(4.dp.toPx(), size.height - 16.dp.toPx()), CornerRadius(2.dp.toPx()))
    }) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.plainTap(enabled = canPick, onClick = onPick).padding(end = 10.dp, top = 8.dp, bottom = 8.dp)) {
                PickBox(picked, canPick)
            }
            Row(Modifier.weight(1f).plainTap(onClick = onOpen).padding(vertical = 11.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(Modifier.width(16.dp), contentAlignment = Alignment.Center) {
                    Icon(if (open) IconName.CHEVRON_DOWN else IconName.CHEVRON_RIGHT, 14f, 2.6f, if (open) C.accentDeep else C.muted)
                }
                Box(Modifier.weight(1f, fill = false)) {
                    T(rowTitle(g), 15f, BV.HEAVY, C.ink, track = -0.4f, shrink = g.merged, maxLines = 1, minScale = 0.7f)
                }
                if (today && !g.merged) T("· hôm nay", 12f, BV.MEDIUM, C.muted, maxLines = 1)
                Box(Modifier.weight(0.01f))
                Badge(if (g.merged) "$products sp" else "${g.orders.size} đơn · $products sp", C.accentDeep, C.peachSoft)
                T(money(g.total), 14f, BV.HEAVY, if (unpriced) C.red else C.ink, maxLines = 1)
            }
        }
        if (g.merged) {
            Row(Modifier.padding(start = 32.dp, bottom = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Badge("Đã gộp", C.green, C.greenSoft)
                if (today) T("· hôm nay", 11.5f, BV.MEDIUM, C.muted, maxLines = 1)
            }
        }
        // Có đơn chưa có giá: tiền của dòng chưa đủ.
        if (unpriced) {
            Row(Modifier.padding(start = 32.dp, bottom = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                Icon(IconName.TAG, 12f, 2.3f, C.red)
                T("Đơn chưa có giá · tổng chưa đủ", 11.5f, BV.BOLD, C.red, maxLines = 1)
            }
        }
        // Đang chọn gộp: nói rõ vì sao dòng này không tick được.
        if (!canPick && picking) T("Đã gửi đi, không gộp được", 11.5f, BV.BOLD, C.gomInk, Modifier.padding(start = 32.dp, bottom = 8.dp))
    }
}

/**
 * Một đơn: ấn vào mở chi tiết đơn. Đơn có món chưa có giá: viền đỏ, dưới có Xoá món / Nhập giá.
 * Đơn có món từ nhiều ngày (đã gộp) thì chia mục theo ngày mua.
 */
@Composable
private fun HistoryOrderBox(o: Order, store: Store) {
    val ui = LocalAppUI.current
    val unpriced = o.unpricedCount
    val byDay = itemsByDay(listOf(o))
    val title = o.items.firstNotNullOfOrNull { it.sessionId }?.let { sid -> store.sessions.firstOrNull { it.id == sid }?.title } ?: "Đơn tạo tay"
    val shape = rounded(14f)
    Column(Modifier.padding(start = 24.dp).fillMaxWidth().clip(shape).background(C.field, shape)
        .border(if (unpriced > 0) 2.dp else 1.dp, if (unpriced > 0) C.red else C.line, shape)
        .padding(horizontal = 12.dp, vertical = 10.dp)) {
        Column(Modifier.fillMaxWidth().plainTap { ui.push(Route.Order(o.id)) }, verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Box(Modifier.weight(1f, fill = false)) { T(title, 14f, BV.BOLD, maxLines = 1) }
                if (byDay.size <= 1) T(timeText(o.lastTs), 12f, BV.MEDIUM, C.muted, maxLines = 1)
                Box(Modifier.weight(1f))
                if (VtpTrack.isReturned(o)) Badge("Hoàn về", C.red, C.redSoft) else StatusBadge(o.status)
            }
            if (byDay.size > 1) {
                byDay.forEachIndexed { i, d ->
                    if (i > 0) HairLine(Modifier.padding(top = 2.dp))
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        Box(Modifier.capsule(C.card, C.accent.copy(alpha = 0.3f)).padding(horizontal = 8.dp, vertical = 2.dp)) {
                            T("${weekdayLabel(d.day)} ${shortDate(d.day)}", 12.5f, BV.HEAVY, C.accentDeep, maxLines = 1)
                        }
                        T(timeText(d.items.firstOrNull()?.ts ?: 0), 12f, BV.MEDIUM, C.muted, maxLines = 1)
                        Box(Modifier.weight(1f))
                        T("${d.products} sp · ${money(d.total)}", 12.5f, BV.BOLD, C.muted, maxLines = 1)
                    }
                    d.items.forEach { ItemLine(it) }
                }
            } else {
                o.items.forEach { ItemLine(it) }
            }
            if (o.items.size > 1) {
                Row(Modifier.padding(top = 2.dp), verticalAlignment = Alignment.CenterVertically) {
                    T(if (byDay.size > 1) "Tổng ${o.productCount} sản phẩm" else "Tổng", 13f, BV.MEDIUM, C.muted, Modifier.weight(1f))
                    T(money(o.total), 14f, BV.HEAVY, maxLines = 1)
                }
            }
        }
        if (unpriced > 0) NoPriceBar(o, unpriced, store)
    }
}

/** Món chưa có giá chữ đỏ. */
@Composable
private fun ItemLine(it: OrderItem) {
    val missing = it.price <= 0
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Box(Modifier.weight(1f, fill = false)) { T(it.productLabel, 13f, BV.SEMIBOLD, if (missing) C.red else C.ink, maxLines = 1) }
        T("× ${maxOf(it.qty, 1)}", 12f, BV.MEDIUM, if (missing) C.red.copy(alpha = 0.8f) else C.muted, maxLines = 1)
        Box(Modifier.weight(1f))
        T(money(it.lineTotal), 13f, BV.SEMIBOLD, if (missing) C.red else C.ink, maxLines = 1)
    }
}

/** "Chưa có giá   Xoá món  Nhập giá" dưới đơn báo đỏ, giống dòng món chưa có giá ở chi tiết đơn. */
@Composable
fun NoPriceBar(o: Order, count: Int, store: Store) {
    val ui = LocalAppUI.current
    Column(Modifier.padding(top = 8.dp)) {
        HairLine()
        Row(Modifier.padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Icon(IconName.TAG, 13f, 2.3f, C.red)
            T(if (count > 1) "$count món chưa có giá" else "Chưa có giá", 12f, BV.BOLD, C.red, Modifier.weight(1f), shrink = true, minScale = 0.85f)
            // Nhiều món thiếu giá thì xoá từng món trong Sửa đơn, ở đây chỉ xoá khi có một món.
            val only = if (count == 1) o.items.firstOrNull { it.price <= 0 } else null
            if (only != null) {
                Box(Modifier.height(28.dp).capsule(C.card, C.line).tap { confirmRemoveItem(only, o, store, ui) }.padding(horizontal = 12.dp),
                    contentAlignment = Alignment.Center) {
                    T("Xoá món", 12.5f, BV.BOLD, C.muted)
                }
            }
            Box(Modifier.height(28.dp).capsule(C.redSoft).tap { ui.push(Route.OrderEdit(o.id)) }.padding(horizontal = 12.dp),
                contentAlignment = Alignment.Center) {
                T("Nhập giá", 12.5f, BV.BOLD, C.red)
            }
        }
    }
}

/** Bỏ món chưa có giá khỏi đơn (vào Thùng rác), như nút "Xoá món" ở chi tiết đơn. */
fun confirmRemoveItem(it: OrderItem, o: Order, store: Store, ui: AppUI) {
    val code = VtpTrack.code(o)
    if (code != null && o.status != OrderStatus.DELIVERED) {
        ui.notify("Đơn đang có vận đơn ${VtpTrack.pretty(code)}, tiền thu hộ đã gửi Viettel Post. Huỷ vận đơn trước rồi mới bỏ món.")
        return
    }
    val last = o.items.size <= 1
    ui.confirm = ConfirmItem("Bỏ món “${it.productLabel}” khỏi đơn?",
        (if (last) "Đây là món duy nhất của đơn nên đơn cũng bị xoá." else "Chỉ bỏ món này. ${o.items.size - 1} món còn lại của đơn giữ nguyên.") +
            " Lỡ tay thì khôi phục ở Tài khoản › Thùng rác.", "Bỏ món") {
        store.deleteItem(o.customer.id, it.id)
    }
}

