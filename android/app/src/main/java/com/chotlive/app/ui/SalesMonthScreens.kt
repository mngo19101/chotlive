package com.chotlive.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.dp
import com.chotlive.app.model.Clock
import com.chotlive.app.model.SalesSummary
import com.chotlive.app.model.compactMoney
import com.chotlive.app.model.money
import com.chotlive.app.model.monthStart
import com.chotlive.app.model.shortDate
import com.chotlive.app.model.weekdayLabel
import java.time.LocalDate
import kotlin.math.roundToInt

// MARK: - Doanh số › Doanh thu theo tháng

/**
 * Trang Doanh thu theo tháng (mở từ thẻ tháng hoặc cột tháng ở tab Doanh số):
 * lùi / tiến từng tháng, chọn nhanh tháng hoặc cả năm, xem từng ngày và khách mua nhiều nhất.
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
    val canGoBack = if (wholeYear) year > earliest.year else month > earliest

    // [đầu, cuối) của tháng hoặc năm đang xem.
    val start = if (wholeYear) LocalDate.of(year, 1, 1) else month
    val end = if (wholeYear) start.plusYears(1) else month.plusMonths(1)

    fun shift(step: Long) {
        val next = if (wholeYear) month.plusYears(step) else month.plusMonths(step)
        month = minOf(maxOf(next, earliest), thisMonth)
        pickedBar = null
    }
    fun select(m: LocalDate) {
        month = m
        wholeYear = false
        pickedBar = null
    }

    val summary = remember(customers, start, end) { store.salesSummary(start, end) }

    // Kỳ để so: tháng đang chạy so với cùng số ngày tháng trước; tháng đã hết so cả tháng trước.
    val cmpStart: LocalDate
    val cmpEnd: LocalDate
    val cmpName: String
    if (wholeYear) {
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

    // Tháng: từng ngày (tháng đang chạy thì tới hôm nay). Cả năm: từng tháng (năm nay thì tới tháng này).
    val bars = remember(customers, start, wholeYear, isCurrent, today) {
        if (wholeYear) {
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
    LaunchedEffect(month, chipMonths) {
        val i = chipMonths.indexOf(month)
        if (i >= 0) chipState.animateScrollToItem(maxOf(i - 2, 0))
    }

    SubPage("Doanh thu theo tháng") {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(start = Metrics.GUTTER.dp, end = Metrics.GUTTER.dp, bottom = 28.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            // Chọn tháng
            Row(Modifier.fillMaxWidth().height(56.dp).cardStyle(18f).padding(horizontal = 6.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                StepButton(IconName.CHEVRON_LEFT, canGoBack) { shift(-1) }
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    T(if (wholeYear) "Năm $year" else "Tháng $monthNo · $year", 17f, BV.HEAVY, C.ink, track = -0.3f, maxLines = 1)
                    val last = if (isCurrent) today else end.minusDays(1)
                    T("${shortDate(start)} – ${shortDate(last)}" + (if (isCurrent) " · đến hôm nay" else ""), 11f, BV.SEMIBOLD, C.muted, maxLines = 1)
                }
                StepButton(IconName.CHEVRON_RIGHT, !isCurrent) { shift(1) }
            }
            LazyRow(Modifier.bleed(), state = chipState, horizontalArrangement = Arrangement.spacedBy(8.dp),
                contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = Metrics.GUTTER.dp)) {
                items(chipMonths, key = { it.toString() }) { m ->
                    val title = if (m.year == thisYear) "T${m.monthValue}" else "T${m.monthValue}/${m.year % 100}"
                    Chip(title, !wholeYear && m == month) { select(m) }
                }
                item(key = "year") {
                    Chip("Cả năm $year", wholeYear) {
                        wholeYear = true
                        pickedBar = null
                    }
                }
            }
            // Tổng tiền
            OnAccent {
                Column(Modifier.fillMaxWidth().clip(rounded(24f)).background(C.orange)
                    .padding(start = 22.dp, end = 22.dp, top = 18.dp, bottom = 19.dp)) {
                    T(if (wholeYear) "Tổng doanh thu năm $year" else "Tổng doanh thu tháng $monthNo", 14f, BV.SEMIBOLD)
                    T(money(summary.revenue), 36f, BV.HEAVY, C.ink, Modifier.padding(top = 2.dp), track = -1.2f, shrink = true, minScale = 0.5f)
                    Row(Modifier.padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        if (before > 0) {
                            val delta = ((summary.revenue - before).toDouble() / before * 100).roundToInt()
                            val up = delta >= 0
                            Row(Modifier.height(23.dp).capsule(hex(0x0D1015)).padding(horizontal = 9.dp),
                                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                                Icon(if (up) IconName.CHEVRON_UP else IconName.CHEVRON_DOWN, 14f, 2.6f, if (up) C.greenBright else C.live)
                                T("${if (up) "+" else ""}$delta%", 13f, BV.SEMIBOLD, if (up) C.greenBright else C.live)
                            }
                            T("so với $cmpName", 13f, BV.SEMIBOLD, shrink = true, minScale = 0.8f)
                        } else {
                            T(cmpName.replaceFirstChar { it.uppercase() } + " chưa có doanh thu", 13f, BV.SEMIBOLD,
                                modifier = Modifier.height(23.dp), maxLines = 1)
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
            // Biểu đồ
            val sold = bars.count { it.second > 0 }
            val best = bars.indices.maxByOrNull { bars[it].second }
            Column(Modifier.fillMaxWidth().cardStyle(24f).padding(14.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.weight(1f)) {
                        T(if (wholeYear) "Từng tháng trong năm" else "Từng ngày trong tháng", 15f, BV.BOLD, shrink = true, minScale = 0.8f)
                    }
                    T(if (wholeYear) "$sold tháng có bán" else "$sold ngày có bán", 12f, BV.SEMIBOLD, C.muted, maxLines = 1)
                }
                BarChart(bars, labelEveryBar = wholeYear, Modifier.padding(top = 10.dp).fillMaxWidth().height(150.dp), monthly = wholeYear,
                    selected = pickedBar, onSelect = { pickedBar = it },
                    onOpen = if (wholeYear) { i -> select(bars[i].first) } else null)
                if (best != null && bars[best].second > 0) {
                    val d = bars[best].first
                    Row(Modifier.padding(top = 8.dp).fillMaxWidth().height(34.dp).clip(rounded(12f)).background(C.peachSoft)
                        .plainTap { pickedBar = best }.padding(horizontal = 11.dp),
                        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        Box(Modifier.weight(1f)) {
                            T(if (wholeYear) "Tháng bán cao nhất · Tháng ${d.monthValue}" else "Ngày bán cao nhất · ${weekdayLabel(d)} ${shortDate(d)}",
                                12f, BV.SEMIBOLD, C.accent, shrink = true, minScale = 0.8f)
                        }
                        T(money(bars[best].second), 12f, BV.HEAVY, C.accent, maxLines = 1)
                    }
                }
                if (wholeYear) {
                    T("Chạm cột để xem số, chạm lần nữa để mở tháng đó", 12f, BV.MEDIUM, C.muted,
                        Modifier.padding(top = 8.dp), shrink = true, minScale = 0.8f)
                }
            }
            if (summary.top.isEmpty()) {
                Box(Modifier.fillMaxWidth().padding(vertical = 18.dp), contentAlignment = Alignment.Center) {
                    T(if (wholeYear) "Năm $year chưa có đơn nào." else "Tháng $monthNo chưa có đơn nào.", 13f, BV.MEDIUM, C.muted)
                }
            } else {
                TopCustomers(summary) { ui.push(Route.Customer(it)) }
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
private fun TopCustomers(s: SalesSummary, open: (String) -> Unit) {
    Column(Modifier.fillMaxWidth().cardStyle(24f).padding(start = 14.dp, end = 14.dp, top = 12.dp, bottom = 2.dp)) {
        T("Khách mua nhiều nhất", 15f, BV.BOLD, modifier = Modifier.padding(bottom = 4.dp))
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
