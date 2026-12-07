package com.chotlive.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.dp
import com.chotlive.app.model.Clock
import com.chotlive.app.model.DateFilter
import com.chotlive.app.model.SalesDayRow
import com.chotlive.app.model.SalesSummary
import com.chotlive.app.model.compactMoney
import com.chotlive.app.model.fullDate
import com.chotlive.app.model.longWeekday
import com.chotlive.app.model.money
import com.chotlive.app.model.monthStart
import com.chotlive.app.model.shortDate
import com.chotlive.app.model.timeText
import com.chotlive.app.model.weekdayLabel
import java.time.LocalDate
import kotlin.math.roundToInt

// MARK: - Doanh số › Doanh thu theo tháng

private fun padDate(d: LocalDate): String = "%02d/%02d".format(d.dayOfMonth, d.monthValue)

private fun customChipTitle(r: DateFilter, thisYear: Int): String {
    val y1 = r.startDay.year
    val y2 = r.endDay.year
    if (r.isSingleDay) return if (y1 == thisYear) shortDate(r.startDay) else fullDate(r.startDay)
    if (y1 == thisYear && y2 == thisYear) return "${shortDate(r.startDay)} – ${shortDate(r.endDay)}"
    if (y1 == y2) return "${shortDate(r.startDay)} – ${shortDate(r.endDay)}/${y2 % 100}"
    return "${shortDate(r.startDay)}/${y1 % 100} – ${shortDate(r.endDay)}/${y2 % 100}"
}

/**
 * Trang Doanh thu theo tháng (mở từ thẻ tháng hoặc cột tháng ở tab Doanh số):
 * lùi / tiến từng tháng, chọn nhanh tháng, cả năm hoặc chọn 1 ngày / khoảng ngày bất kỳ (kể cả vắt qua nhiều tháng),
 * xem biểu đồ, chi tiết từng ngày và khách mua nhiều nhất.
 */
@Composable
fun SalesMonthScreen(opened: LocalDate) {
    val app = LocalApp.current
    val store = app.store
    val ui = LocalAppUI.current
    // Tháng mở trang: luôn lùi được tới đây kể cả khi tháng đó chưa bán gì.
    val openedAt = remember(opened) { monthStart(opened) }
    var month by remember { mutableStateOf(openedAt) }
    var wholeYear by remember { mutableStateOf(false) }
    var customRange by remember { mutableStateOf<DateFilter?>(null) }
    var showAllDays by remember { mutableStateOf(false) }
    var pickedBar by remember { mutableStateOf<Int?>(null) }

    val customers = store.customers
    val today = Clock.today()
    val thisMonth = monthStart(today)
    val monthNo = month.monthValue
    val year = month.year
    val thisYear = today.year

    // Tháng xa nhất lùi được: tháng đầu có bán (tối đa 24 tháng trước), hoặc tháng mở trang nếu xa hơn.
    val earliest = remember(customers, thisMonth, openedAt) {
        val floor = thisMonth.minusMonths(23)
        val first = maxOf(minOf(store.firstSaleMonth ?: thisMonth, thisMonth), floor)
        minOf(first, openedAt)
    }
    val isCurrent = if (wholeYear) year == thisYear else month == thisMonth
    val rNow = customRange
    val canGoBack = when {
        rNow != null -> rNow.startDay > today.minusYears(5)
        wholeYear -> year > earliest.year
        else -> month > earliest
    }
    val canGoForward = if (rNow != null) rNow.canGoNext else !isCurrent

    // [đầu, cuối) của tháng, năm hoặc khoảng ngày đang xem.
    val start: LocalDate
    val end: LocalDate
    if (rNow != null) {
        start = rNow.startDay
        end = rNow.endDay.plusDays(1)
    } else if (wholeYear) {
        start = LocalDate.of(year, 1, 1)
        end = start.plusYears(1)
    } else {
        start = month
        end = month.plusMonths(1)
    }

    fun shift(step: Int) {
        val cur = customRange
        if (cur != null) {
            val span = cur.spanDays
            val raw = cur.shifted(step)
            val nextRange = if (step > 0 && raw.endDay > today) {
                val e = today
                val s = e.minusDays((span - 1).toLong())
                if (span == 1) DateFilter.single(e) else DateFilter(DateFilter.Preset.CUSTOM, s, e)
            } else raw
            customRange = nextRange
            month = maxOf(minOf(monthStart(nextRange.endDay), thisMonth), earliest)
            showAllDays = false
            pickedBar = null
            return
        }
        val next = if (wholeYear) month.plusYears(step.toLong()) else month.plusMonths(step.toLong())
        month = minOf(maxOf(next, earliest), thisMonth)
        pickedBar = null
    }

    fun select(m: LocalDate) {
        month = m
        wholeYear = false
        customRange = nilRange()
        showAllDays = false
        pickedBar = null
    }

    fun openDatePicker() {
        val base = when {
            rNow != null -> rNow
            month == thisMonth -> DateFilter(DateFilter.Preset.CUSTOM, month, today)
            else -> DateFilter(DateFilter.Preset.CUSTOM, month, month.plusMonths(1).minusDays(1))
        }
        ui.present(dim = 0.9f) {
            DateFilterSheet(base, salesMode = true) { picked ->
                customRange = picked
                showAllDays = false
                pickedBar = null
                month = maxOf(minOf(monthStart(picked.endDay), thisMonth), earliest)
            }
        }
    }

    val summary = remember(customers, start, end) { store.salesSummary(start, end) }

    // Kỳ để so: khoảng ngày tự chọn so với khoảng liền trước cùng độ dài; tháng đang chạy so với cùng số ngày tháng trước.
    val cmpStart: LocalDate
    val cmpEnd: LocalDate
    val cmpName: String
    if (rNow != null) {
        val span = rNow.spanDays
        cmpStart = rNow.startDay.minusDays(span.toLong())
        cmpEnd = rNow.startDay
        val prevLast = rNow.startDay.minusDays(1)
        cmpName = if (span == 1) "ngày ${shortDate(cmpStart)}"
        else "$span ngày trước (${shortDate(cmpStart)} – ${shortDate(prevLast)})"
    } else if (wholeYear) {
        cmpStart = LocalDate.of(year - 1, 1, 1)
        if (isCurrent) {
            cmpEnd = today.plusDays(1).minusYears(1)
            cmpName = "cùng kỳ ${year - 1}"
        } else {
            cmpEnd = LocalDate.of(year, 1, 1)
            cmpName = "năm ${year - 1}"
        }
    } else {
        val prev = month.minusMonths(1)
        cmpStart = prev
        if (isCurrent) {
            val n = minOf(today.dayOfMonth, prev.lengthOfMonth())
            cmpEnd = prev.plusDays(n.toLong())
            cmpName = if (n <= 1) "1/${prev.monthValue}" else "1–$n/${prev.monthValue}"
        } else {
            cmpEnd = month
            cmpName = "tháng ${prev.monthValue}"
        }
    }
    val before = remember(customers, cmpStart, cmpEnd) { store.salesSummary(cmpStart, cmpEnd).revenue }

    val isMonthlyChart = if (rNow != null) rNow.spanDays > 62 else wholeYear

    val bars = remember(customers, start, end, wholeYear, isCurrent, today, rNow) {
        if (rNow != null) {
            val clampedEnd = minOf(rNow.endDay, today)
            if (clampedEnd < rNow.startDay) emptyList()
            else if (rNow.spanDays > 62) store.monthlyRevenuesClipped(rNow.startDay, clampedEnd)
            else {
                val span = (clampedEnd.toEpochDay() - rNow.startDay.toEpochDay()).toInt() + 1
                store.dailyRevenues(span, clampedEnd)
            }
        } else if (wholeYear) {
            if (isCurrent) store.monthlyRevenues(today.monthValue, today)
            else store.monthlyRevenues(12, LocalDate.of(year, 12, 1))
        } else {
            if (isCurrent) store.dailyRevenues(today.dayOfMonth, today)
            else store.dailyRevenues(month.lengthOfMonth(), month.plusDays((month.lengthOfMonth() - 1).toLong()))
        }
    }

    val chipMonths = remember(earliest, thisMonth) {
        generateSequence(earliest) { it.plusMonths(1) }.takeWhile { it <= thisMonth }.toList()
    }
    val chipState = rememberLazyListState()
    LaunchedEffect(month, chipMonths, rNow) {
        if (rNow != null) {
            chipState.animateScrollToItem(chipMonths.size + 1)
        } else {
            val i = chipMonths.indexOf(month)
            if (i >= 0) chipState.animateScrollToItem(maxOf(i - 2, 0))
        }
    }

    val stepperTitle = when {
        rNow != null && rNow.isSingleDay -> "${weekdayLabel(rNow.startDay)}, ${fullDate(rNow.startDay)}"
        rNow != null && rNow.startDay.year == rNow.endDay.year ->
            "${padDate(rNow.startDay)} – ${padDate(rNow.endDay)} · ${rNow.endDay.year}"
        rNow != null -> "${fullDate(rNow.startDay)} – ${fullDate(rNow.endDay)}"
        wholeYear -> "Năm $year"
        else -> "Tháng $monthNo · $year"
    }
    val stepperSub = if (rNow != null) {
        "${rNow.spanDays} ngày đã chọn · chạm để đổi ngày"
    } else {
        val last = if (isCurrent) today else end.minusDays(1)
        "${shortDate(start)} – ${shortDate(last)}" + (if (isCurrent) " · đến hôm nay" else "")
    }
    val heroTitle = when {
        rNow != null && rNow.isSingleDay -> "Doanh thu ngày ${customChipTitle(rNow, thisYear)}"
        rNow != null && rNow.spanDays > 7 -> "Tổng doanh thu · ${customChipTitle(rNow, thisYear)} (${rNow.spanDays} ngày)"
        rNow != null -> "Tổng doanh thu · ${customChipTitle(rNow, thisYear)}"
        wholeYear -> "Tổng doanh thu năm $year"
        else -> "Tổng doanh thu tháng $monthNo"
    }

    SubPage("Doanh thu theo tháng") {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState())
                .padding(start = Metrics.GUTTER.dp, end = Metrics.GUTTER.dp, bottom = 28.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            // Chọn tháng / khoảng ngày
            Row(
                Modifier.fillMaxWidth().height(56.dp).cardStyle(18f).padding(horizontal = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                StepButton(IconName.CHEVRON_LEFT, canGoBack) { shift(-1) }
                Column(
                    Modifier.weight(1f).plainTap { openDatePicker() },
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(2.dp),
                ) {
                    T(stepperTitle, 17f, BV.HEAVY, C.ink, track = -0.3f, shrink = true, minScale = 0.75f)
                    T(stepperSub, 11f, BV.SEMIBOLD, C.muted, shrink = true, minScale = 0.8f)
                }
                StepButton(IconName.CHEVRON_RIGHT, canGoForward) { shift(1) }
            }

            // Hàng chip: T11 · T12 · Cả năm 2026 · Chọn ngày
            LazyRow(
                Modifier.bleed(),
                state = chipState,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                contentPadding = PaddingValues(horizontal = Metrics.GUTTER.dp),
            ) {
                items(chipMonths, key = { it.toString() }) { m ->
                    val title = if (m.year == thisYear) "T${m.monthValue}" else "T${m.monthValue}/${m.year % 100}"
                    Chip(title, rNow == null && !wholeYear && m == month) { select(m) }
                }
                item(key = "year") {
                    Chip("Cả năm $year", rNow == null && wholeYear) {
                        customRange = null
                        showAllDays = false
                        wholeYear = true
                        pickedBar = null
                    }
                }
                item(key = "custom") {
                    DatePickerChip(rNow?.let { customChipTitle(it, thisYear) }, active = rNow != null) {
                        openDatePicker()
                    }
                }
            }

            // Tổng tiền
            OnAccent {
                Column(
                    Modifier.fillMaxWidth().clip(rounded(24f)).background(C.orange)
                        .padding(start = 22.dp, end = 22.dp, top = 18.dp, bottom = 19.dp)
                ) {
                    T(heroTitle, 14f, BV.SEMIBOLD, shrink = true, minScale = 0.8f)
                    T(money(summary.revenue), 36f, BV.HEAVY, C.ink, Modifier.padding(top = 2.dp), track = -1.2f, shrink = true, minScale = 0.5f)
                    Row(
                        Modifier.padding(top = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        if (before > 0) {
                            val delta = ((summary.revenue - before).toDouble() / before * 100).roundToInt()
                            val up = delta >= 0
                            Row(
                                Modifier.height(23.dp).capsule(hex(0x0D1015)).padding(horizontal = 9.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(4.dp),
                            ) {
                                Icon(if (up) IconName.CHEVRON_UP else IconName.CHEVRON_DOWN, 14f, 2.6f, if (up) C.greenBright else C.live)
                                T("${if (up) "+" else ""}$delta%", 13f, BV.SEMIBOLD, if (up) C.greenBright else C.live)
                            }
                            T("so với $cmpName", 13f, BV.SEMIBOLD, shrink = true, minScale = 0.75f)
                        } else {
                            T(cmpName.replaceFirstChar { it.uppercase() } + " chưa có doanh thu", 13f, BV.SEMIBOLD,
                                modifier = Modifier.height(23.dp), shrink = true, minScale = 0.75f)
                        }
                    }
                }
            }

            // Số liệu
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                StatTile("Đơn chốt", "${summary.orders}")
                StatTile("Khách", "${summary.customers}", if (summary.newCustomers > 0) "${summary.newCustomers} mới" else null)
                StatTile("TB / ngày bán", if (summary.daysSold > 0) compactMoney(summary.revenue / summary.daysSold) else "0")
            }

            // Biểu đồ (ẩn khi chỉ xem lẻ 1 ngày)
            if (rNow?.isSingleDay != true && bars.isNotEmpty()) {
                val sold = bars.count { it.second > 0 }
                val best = bars.indices.maxByOrNull { bars[it].second }
                val chartTitle = when {
                    rNow != null -> "Biểu đồ ${customChipTitle(rNow, thisYear)}"
                    wholeYear -> "Từng tháng trong năm"
                    else -> "Từng ngày trong tháng"
                }
                val chartSub = when {
                    rNow != null && !isMonthlyChart -> "$sold/${bars.size} ngày có bán"
                    isMonthlyChart -> "$sold tháng có bán"
                    else -> "$sold ngày có bán"
                }
                val everyBar = isMonthlyChart || bars.size <= 8
                Column(Modifier.fillMaxWidth().cardStyle(24f).padding(14.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.weight(1f)) {
                            T(chartTitle, 15f, BV.BOLD, shrink = true, minScale = 0.8f)
                        }
                        T(chartSub, 12f, BV.SEMIBOLD, C.muted, maxLines = 1)
                    }
                    BarChart(
                        bars,
                        labelEveryBar = everyBar,
                        Modifier.padding(top = 10.dp).fillMaxWidth().height(150.dp),
                        monthly = isMonthlyChart,
                        shortDateAxis = rNow != null && !isMonthlyChart,
                        selected = pickedBar,
                        onSelect = { pickedBar = it },
                        onOpen = if (wholeYear && rNow == null) { i -> select(bars[i].first) } else null,
                    )
                    if (best != null && bars[best].second > 0) {
                        val d = bars[best].first
                        Row(
                            Modifier.padding(top = 8.dp).fillMaxWidth().height(34.dp).clip(rounded(12f))
                                .background(C.peachSoft).plainTap { pickedBar = best }.padding(horizontal = 11.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            Box(Modifier.weight(1f)) {
                                T(
                                    if (isMonthlyChart) "Tháng bán cao nhất · Tháng ${d.monthValue}"
                                    else "Ngày bán cao nhất · ${weekdayLabel(d)} ${shortDate(d)}",
                                    12f, BV.SEMIBOLD, C.accent, shrink = true, minScale = 0.8f,
                                )
                            }
                            T(money(bars[best].second), 12f, BV.HEAVY, C.accent, maxLines = 1)
                        }
                    }
                    if (wholeYear && rNow == null) {
                        T("Chạm cột để xem số, chạm lần nữa để mở tháng đó", 12f, BV.MEDIUM, C.muted,
                            Modifier.padding(top = 8.dp), shrink = true, minScale = 0.8f)
                    }
                }
            }

            // Bảng Chi tiết từng ngày khi đang chọn ngày / khoảng ngày
            if (rNow != null) {
                val dailyRows = remember(customers, rNow, today) {
                    store.salesDailyRows(rNow.startDay, rNow.endDay, today)
                }
                DailyBreakdownCard(dailyRows, thisYear, showAllDays, onShowAll = { showAllDays = true }) { day ->
                    ui.push(Route.SalesDay(day))
                }
            }

            val emptyText = when {
                rNow != null && rNow.isSingleDay -> "Ngày ${shortDate(rNow.startDay)} chưa có đơn nào."
                rNow != null -> "Khoảng ${customChipTitle(rNow, thisYear)} chưa có đơn nào."
                wholeYear -> "Năm $year chưa có đơn nào."
                else -> "Tháng $monthNo chưa có đơn nào."
            }
            if (summary.top.isEmpty()) {
                Box(Modifier.fillMaxWidth().padding(vertical = 18.dp), contentAlignment = Alignment.Center) {
                    T(emptyText, 13f, BV.MEDIUM, C.muted)
                }
            } else {
                TopCustomers(summary, rNow?.let { customChipTitle(it, thisYear) }) { ui.push(Route.Customer(it)) }
            }
        }
    }
}

private fun nilRange(): DateFilter? = null

@Composable
private fun DatePickerChip(customLabel: String?, active: Boolean, onClick: () -> Unit) {
    OnAccent(active) {
        Row(
            Modifier.height(36.dp)
                .clip(Capsule)
                .background(if (active) C.orange else C.peachSoft)
                .then(if (!active) Modifier.border(1.3.dp, C.orange, Capsule) else Modifier)
                .plainTap(onClick = onClick)
                .padding(horizontal = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Icon(IconName.CALENDAR, 13.5f, 2.3f, if (active) C.ink else C.accent)
            T(customLabel ?: "Chọn ngày", 13f, if (active) BV.HEAVY else BV.BOLD, if (active) C.ink else C.accent, maxLines = 1)
        }
    }
}

@Composable
private fun DailyBreakdownCard(
    rows: List<SalesDayRow>,
    thisYear: Int,
    showAll: Boolean,
    onShowAll: () -> Unit,
    onOpenDay: (LocalDate) -> Unit,
) {
    val limit = 31
    val shown = if (showAll || rows.size <= limit) rows else rows.take(limit)
    val hiddenCount = rows.size - shown.size
    val heading = if (rows.size > 10) "Chi tiết từng ngày (${rows.size} ngày)" else "Chi tiết từng ngày"
    Column(Modifier.fillMaxWidth().cardStyle(24f).padding(start = 14.dp, end = 14.dp, top = 13.dp, bottom = 4.dp)) {
        Row(Modifier.padding(bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f)) { T(heading, 15f, BV.BOLD, shrink = true, minScale = 0.8f) }
            T("Chạm ngày để xem đơn", 12f, BV.SEMIBOLD, C.muted, maxLines = 1)
        }
        shown.forEachIndexed { i, row ->
            if (i > 0) HairLine()
            val hasOrders = row.orders > 0 || row.revenue > 0
            val y = row.day.year
            val dateLabel = if (y == thisYear) "${weekdayLabel(row.day)}, ${padDate(row.day)}"
            else "${weekdayLabel(row.day)}, ${padDate(row.day)}/${y % 100}"
            val meta = if (hasOrders) "${row.orders} đơn · ${row.customers} khách" else "Không có đơn"
            Row(
                Modifier.fillMaxWidth().height(42.dp).plainTap(row.orders > 0) { onOpenDay(row.day) },
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Box(Modifier.size(7.dp).clip(CircleShape).background(if (hasOrders) C.orange else C.bar))
                Box(Modifier.width(if (y == thisYear) 76.dp else 94.dp)) {
                    T(dateLabel, 13f, if (hasOrders) BV.BOLD else BV.SEMIBOLD, if (hasOrders) C.ink else C.faint, maxLines = 1)
                }
                Box(Modifier.weight(1f)) {
                    T(meta, 12f, BV.SEMIBOLD, if (hasOrders) C.muted else C.faint, shrink = true, minScale = 0.8f)
                }
                T(money(row.revenue), 13.5f, if (hasOrders) BV.HEAVY else BV.SEMIBOLD, if (hasOrders) C.ink else C.faint, maxLines = 1)
                Box(Modifier.alpha(if (row.orders > 0) 1f else 0f)) {
                    Icon(IconName.CHEVRON_RIGHT, 13f, 2.3f, C.faint)
                }
            }
        }
        if (hiddenCount > 0) {
            HairLine()
            Box(
                Modifier.fillMaxWidth().height(42.dp).plainTap(onClick = onShowAll),
                contentAlignment = Alignment.Center,
            ) {
                T("Xem thêm $hiddenCount ngày cũ hơn", 13f, BV.BOLD, C.accent, maxLines = 1)
            }
        }
    }
}

@Composable
private fun StepButton(icon: IconName, enabled: Boolean, onClick: () -> Unit) {
    Box(Modifier.size(44.dp).clip(rounded(12f)).background(C.track).plainTap { if (enabled) onClick() },
        contentAlignment = Alignment.Center) {
        Icon(icon, 18f, 2.6f, if (enabled) C.ink else C.faint)
    }
}

@Composable
private fun RowScope.StatTile(label: String, value: String, extra: String? = null) {
    Column(Modifier.weight(1f).cardStyle(16f).padding(horizontal = 11.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
        T(label, 11f, BV.SEMIBOLD, C.muted, shrink = true, minScale = 0.8f)
        Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            Box(Modifier.weight(1f, fill = false)) { T(value, 18f, BV.HEAVY, C.ink, track = -0.4f, shrink = true, minScale = 0.6f) }
            if (extra != null) T(extra, 11f, BV.BOLD, C.accent, Modifier.padding(bottom = 2.dp), maxLines = 1)
        }
    }
}

@Composable
private fun TopCustomers(s: SalesSummary, scopeNote: String? = null, open: (String) -> Unit) {
    Column(Modifier.fillMaxWidth().cardStyle(24f).padding(start = 14.dp, end = 14.dp, top = 12.dp, bottom = 2.dp)) {
        Row(Modifier.padding(bottom = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f)) { T("Khách mua nhiều nhất", 15f, BV.BOLD) }
            if (scopeNote != null) T(scopeNote, 12f, BV.SEMIBOLD, C.muted, maxLines = 1)
        }
        s.top.take(5).forEachIndexed { i, row ->
            if (i > 0) HairLine()
            Row(Modifier.fillMaxWidth().height(48.dp).plainTap { open(row.customer.id) },
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Box(Modifier.size(28.dp).clip(CircleShape).background(C.track), contentAlignment = Alignment.Center) {
                    T("${i + 1}", 12f, BV.HEAVY, C.muted)
                }
                Box(Modifier.weight(1f)) { T(row.customer.displayName, 14f, BV.BOLD, maxLines = 1) }
                T("${row.orders} đơn", 11f, BV.SEMIBOLD, C.muted, maxLines = 1)
                T(money(row.total), 14f, BV.HEAVY, maxLines = 1)
            }
        }
    }
}

// MARK: - Đơn trong một ngày (mở từ bảng Chi tiết từng ngày)

@Composable
fun SalesDayScreen(day: LocalDate) {
    val store = LocalApp.current.store
    val ui = LocalAppUI.current
    val customers = store.customers
    val entries = remember(customers, day) { store.salesOrders(day) }
    val total = remember(entries) { entries.sumOf { it.dayAmount } }
    val custCount = remember(entries) { entries.map { it.order.customer.id }.toSet().size }

    SubPage("Đơn ngày ${weekdayLabel(day)}, ${shortDate(day)}") {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState())
                .padding(start = Metrics.GUTTER.dp, end = Metrics.GUTTER.dp, bottom = 28.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            OnAccent {
                Column(
                    Modifier.fillMaxWidth().clip(rounded(22f)).background(C.orange)
                        .padding(horizontal = 20.dp, vertical = 16.dp)
                ) {
                    T("${longWeekday(day)}, ${fullDate(day)}", 13.5f, BV.SEMIBOLD)
                    T(money(total), 34f, BV.HEAVY, C.ink, Modifier.padding(top = 2.dp), track = -1.1f, shrink = true, minScale = 0.5f)
                    T("${entries.size} đơn có món chốt · $custCount khách", 12.5f, BV.SEMIBOLD, modifier = Modifier.padding(top = 6.dp))
                }
            }

            if (entries.isEmpty()) {
                Box(Modifier.fillMaxWidth().padding(vertical = 24.dp), contentAlignment = Alignment.Center) {
                    T("Ngày này chưa có đơn nào.", 13f, BV.MEDIUM, C.muted)
                }
            } else {
                Column(Modifier.fillMaxWidth().cardStyle(22f).padding(horizontal = 14.dp)) {
                    entries.forEachIndexed { i, entry ->
                        if (i > 0) HairLine()
                        Row(
                            Modifier.fillMaxWidth().plainTap { ui.push(Route.Order(entry.order.id)) }.padding(vertical = 11.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(11.dp),
                        ) {
                            Avatar(entry.order.customer.initials, entry.order.customer.id, size = 38f, fontSize = 13f)
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                    Box(Modifier.weight(1f, fill = false)) {
                                        T(entry.order.customer.displayName, 14f, BV.BOLD, maxLines = 1)
                                    }
                                    StatusBadge(entry.order.status)
                                }
                                T("${entry.dayItems} món chốt lúc ${timeText(entry.latestOnDay)}", 12f, BV.MEDIUM, C.muted, maxLines = 1)
                            }
                            T(money(entry.dayAmount), 14f, BV.HEAVY, maxLines = 1)
                            Icon(IconName.CHEVRON_RIGHT, 14f, 2.3f, C.faint)
                        }
                    }
                }
            }
        }
    }
}
