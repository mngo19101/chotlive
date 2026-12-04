package com.chotlive.app.ui

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import com.chotlive.app.model.Order
import com.chotlive.app.model.VtpCourier
import com.chotlive.app.model.VtpEvent
import com.chotlive.app.model.VtpJourney
import com.chotlive.app.model.VtpPlain
import com.chotlive.app.model.dayMonth
import com.chotlive.app.model.timeText
import com.chotlive.app.net.vtpEvents

// MARK: - Màu theo trạng thái

@Composable
fun VtpPlain.Tone.ink(): Color = when (this) {
    VtpPlain.Tone.GOOD -> C.green
    VtpPlain.Tone.BAD -> C.red
    VtpPlain.Tone.WAITING -> C.muted
    VtpPlain.Tone.MOVING -> C.accent
}

@Composable
fun VtpPlain.Tone.fill(): Color = when (this) {
    VtpPlain.Tone.GOOD -> C.greenSoft
    VtpPlain.Tone.BAD -> C.redSoft
    VtpPlain.Tone.WAITING -> C.grayBadge
    VtpPlain.Tone.MOVING -> C.peachSoft
}

// MARK: - Gọi bưu tá

object CourierActions {
    fun call(context: Context, phone: String, ui: AppUI) {
        val digits = phone.filter { it.isDigit() || it == '+' }
        try {
            context.startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:$digits")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (e: Exception) {
            ui.notify("Máy này không gọi điện được.")
        }
    }

    fun zalo(context: Context, phone: String, ui: AppUI) {
        var digits = phone.filter { it.isDigit() }
        if (digits.startsWith("84")) digits = "0" + digits.drop(2)
        try {
            context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://zalo.me/$digits")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (e: Exception) {
            ui.notify("Không mở được Zalo.")
        }
    }

    fun copy(context: Context, phone: String, ui: AppUI) {
        VtpActions.setClipboard(context, "Số bưu tá", phone)
        ui.notify("Đã sao chép số $phone.")
    }
}

/** Nút xanh "Gọi bưu tá" trên thẻ đơn. */
@Composable
fun CallCourierButton(phone: String, modifier: Modifier = Modifier, title: String = "Gọi bưu tá") {
    val app = LocalApp.current
    val ui = LocalAppUI.current
    Row(modifier.height(44.dp).capsule(C.green).tap { CourierActions.call(app, phone, ui) }.padding(horizontal = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally), verticalAlignment = Alignment.CenterVertically) {
        Icon(IconName.PHONE, 15f, 2.3f, Color.White)
        T(title, 14f, BV.BOLD, Color.White, shrink = true, minScale = 0.8f)
    }
}

// MARK: - Thanh 4 chặng

/** Thanh mảnh 4 khúc trên thẻ đơn: khúc đã qua xanh lá, khúc hiện tại theo màu trạng thái. */
@Composable
fun VtpProgressBar(p: VtpPlain, modifier: Modifier = Modifier) {
    Row(modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        for (i in 1..4) {
            val color = when {
                p.step <= 0 -> if (i == 1) p.tone.ink() else C.track
                p.step == 4 || i < p.step -> C.green
                i == p.step -> if (p.tone == VtpPlain.Tone.WAITING) C.bar else p.tone.ink()
                else -> C.track
            }
            Box(Modifier.weight(1f).height(5.dp).capsule(color))
        }
    }
}

/** 4 chấm có tên chặng, trong chi tiết đơn. */
@Composable
fun VtpStepDots(p: VtpPlain) {
    fun done(i: Int) = p.step == 4 || i < p.step
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
        for (i in 1..4) {
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(5.dp)) {
                Row(Modifier.fillMaxWidth().height(22.dp), verticalAlignment = Alignment.CenterVertically) {
                    // Đường nối sang chấm bên trái / bên phải.
                    Box(Modifier.weight(1f).height(3.dp).background(if (i == 1) Color.Transparent else if (i - 1 < p.step || p.step == 4) C.green else C.track))
                    val fill = if (done(i)) C.green else if (i == p.step) (if (p.tone == VtpPlain.Tone.WAITING) C.faint else p.tone.ink()) else C.track
                    Box(Modifier.size(22.dp).clip(CircleShape).background(fill), contentAlignment = Alignment.Center) {
                        if (done(i)) Icon(IconName.CHECK, 11f, 3.2f, Color.White)
                        else if (i == p.step) Box(Modifier.size(8.dp).clip(CircleShape).background(Color.White))
                    }
                    Box(Modifier.weight(1f).height(3.dp).background(if (i == 4) Color.Transparent else if (i < p.step || p.step == 4) C.green else C.track))
                }
                T(VtpJourney.stepNames[i - 1], 11f, if (i == p.step) BV.BOLD else BV.SEMIBOLD, if (i <= p.step) C.ink else C.muted,
                    shrink = true, minScale = 0.8f)
            }
        }
    }
}

// MARK: - Chi tiết đơn: trạng thái, bưu tá, hành trình

@Composable
fun VtpJourneySection(order: Order, code: String) {
    val app = LocalApp.current
    val ui = LocalAppUI.current
    val p = VtpJourney.plain(order)
    var events by remember(code) { mutableStateOf(listOf<VtpEvent>()) }
    var loadError by remember(code) { mutableStateOf<String?>(null) }
    var loaded by remember(code) { mutableStateOf(false) }
    var showAll by remember(code) { mutableStateOf(false) }

    LaunchedEffect(code, order.ship?.vtpStatusAt) {
        val (err, list) = app.client.vtpEvents(code)
        if (err == null || events.isEmpty()) {
            events = list
            loadError = err
        }
        loaded = true
    }

    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                T(p.title, 17f, BV.HEAVY, if (p.tone == VtpPlain.Tone.WAITING) C.ink else p.tone.ink(), Modifier.weight(1f), track = -0.2f)
                Box(Modifier.size(32.dp).plainTap { ui.present(0.42f) { VtpGlossarySheet() } }, contentAlignment = Alignment.Center) {
                    Icon(IconName.HELP, 17f, 2.2f, C.muted)
                }
            }
            T(p.detail, 13f, BV.MEDIUM, C.muted)
            val loc = order.ship?.vtpLocation
            if (!loc.isNullOrEmpty() && p.step != 4) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                    Icon(IconName.PIN, 13f, 2.3f, C.muted)
                    T("Đang ở: $loc", 12.5f, BV.SEMIBOLD, C.ink, maxLines = 2)
                }
            }
        }
        if (p.step > 0) VtpStepDots(p)
        VtpJourney.courier(order)?.let { CourierCard(it) }

        // Hành trình
        Column {
            Row(Modifier.fillMaxWidth().padding(bottom = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                T("HÀNH TRÌNH", 11.5f, BV.HEAVY, C.muted, Modifier.weight(1f), track = 0.5f)
                if (events.isNotEmpty()) T("mới nhất ở trên", 11.5f, BV.MEDIUM, C.faint)
            }
            val err = loadError
            when {
                !loaded -> T("Đang tải hành trình…", 12.5f, BV.MEDIUM, C.muted)
                err != null && events.isEmpty() -> T(err, 12.5f, BV.MEDIUM, C.muted)
                events.isEmpty() -> T("Chưa có chặng nào được ghi. Các chặng mới sẽ hiện ở đây khi Viettel Post báo về.", 12.5f, BV.MEDIUM, C.muted)
                else -> {
                    val list = if (showAll) events else events.take(5)
                    list.forEachIndexed { idx, e -> EventRow(e, idx == 0, idx == list.size - 1) }
                    if (events.size > 5) {
                        T(if (showAll) "Thu gọn" else "Xem cả ${events.size} chặng", 13f, BV.BOLD, C.accent,
                            Modifier.padding(top = 8.dp).plainTap { showAll = !showAll })
                    }
                }
            }
        }
    }
}

@Composable
private fun CourierCard(c: VtpCourier) {
    val app = LocalApp.current
    val ui = LocalAppUI.current
    Column(Modifier.fillMaxWidth().clip(rounded(16f)).background(C.field).padding(12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(11.dp)) {
            Box(Modifier.size(40.dp).clip(CircleShape).background(C.peachSoft), contentAlignment = Alignment.Center) {
                Icon(IconName.TRUCK, 18f, 2.2f, C.accent)
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                T(c.role.uppercase(), 10.5f, BV.HEAVY, C.muted, track = 0.4f)
                T(c.name, 15f, BV.BOLD, maxLines = 1)
                T(VtpJourney.phoneText(c.phone), 12.5f, BV.SEMIBOLD, C.muted)
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            CallCourierButton(c.phone, Modifier.weight(1f), "Gọi")
            OutlineButton("Zalo", Modifier.weight(1f), height = 44f) { CourierActions.zalo(app, c.phone, ui) }
            OutlineButton("Sao chép số", Modifier.weight(1f), height = 44f) { CourierActions.copy(app, c.phone, ui) }
        }
    }
}

@Composable
private fun EventRow(e: VtpEvent, first: Boolean, last: Boolean) {
    val app = LocalApp.current
    val ui = LocalAppUI.current
    val p = VtpJourney.plain(e.status, e.statusName)
    val place = listOf(e.location, e.note).filter { it.isNotEmpty() }.joinToString(" · ")
    Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Column(Modifier.width(42.dp), horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(1.dp)) {
            T(timeText(e.at), 12f, BV.HEAVY, maxLines = 1)
            T(dayMonth(e.at), 10.5f, BV.MEDIUM, C.faint, maxLines = 1)
        }
        Column(Modifier.width(12.dp).fillMaxHeight(), horizontalAlignment = Alignment.CenterHorizontally) {
            Box(Modifier.padding(top = 2.dp).size(11.dp).clip(CircleShape).background(if (first) p.tone.ink() else C.bar)
                .border(2.dp, C.card, CircleShape))
            if (!last) Box(Modifier.padding(top = 3.dp).width(2.dp).weight(1f).background(C.line))
        }
        Column(Modifier.weight(1f).padding(bottom = if (last) 0.dp else 12.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            T(p.title, 13.5f, if (first) BV.HEAVY else BV.BOLD, if (first) C.ink else C.ink.copy(alpha = 0.85f))
            if (place.isNotEmpty()) T(place, 12.5f, BV.MEDIUM, C.muted)
            if (e.statusName.isNotEmpty() && e.statusName != p.title) T("Viettel Post ghi: ${e.statusName}", 11f, BV.MEDIUM, C.faint, maxLines = 2)
            if (e.phone.isNotEmpty()) {
                Row(Modifier.padding(top = 1.dp).plainTap { CourierActions.call(app, e.phone, ui) },
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    Icon(IconName.PHONE, 11f, 2.4f, C.green)
                    T("Gọi ${e.employee.ifEmpty { "bưu tá" }} · ${VtpJourney.phoneText(e.phone)}", 12f, BV.BOLD, C.green, maxLines = 1)
                }
            }
        }
    }
}

// MARK: - Bảng giải nghĩa trạng thái

@Composable
fun VtpGlossarySheet() {
    val ui = LocalAppUI.current
    Column(Modifier.fillMaxWidth().padding(start = Metrics.GUTTER.dp, end = Metrics.GUTTER.dp, bottom = 8.dp)) {
        T("Viettel Post ghi vậy là sao?", 19f, BV.HEAVY, C.ink, Modifier.padding(top = 6.dp), track = -0.3f)
        T("Chữ gốc của Viettel Post (xám) và cách app ghi lại cho dễ hiểu.", 12.5f, BV.MEDIUM, C.muted, Modifier.padding(top = 4.dp, bottom = 10.dp))
        Column(Modifier.heightIn(max = 460.dp).verticalScroll(rememberScrollState())) {
            VtpJourney.glossary.forEachIndexed { idx, (code, vtp) ->
                val p = VtpJourney.plain(code, vtp)
                val hl = code == 300
                Row(Modifier.fillMaxWidth().clip(rounded(12f)).background(if (hl) C.peachSoft else Color.Transparent)
                    .padding(vertical = 9.dp, horizontal = if (hl) 10.dp else 0.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    T("$code", 11f, BV.HEAVY, C.faint, Modifier.width(30.dp).padding(top = 2.dp))
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        T(vtp, 12f, BV.MEDIUM, C.faint)
                        T(p.title, 14f, BV.BOLD, if (p.tone == VtpPlain.Tone.WAITING) C.ink else p.tone.ink())
                        if (code == 300 || code == 400) {
                            T(if (code == 300) "“Bảng kê” là danh sách các kiện xếp chung một bao, một chuyến xe. Đóng bảng kê đi = hàng đã vào bao và xe đã chở đi bưu cục tiếp theo."
                              else "Có thể lặp lại 300 → 400 nhiều lần khi hàng đi qua nhiều kho.", 12f, BV.MEDIUM, C.muted)
                        }
                    }
                }
                if (idx < VtpJourney.glossary.size - 1) HairLine()
            }
        }
        Box(Modifier.padding(top = 12.dp).fillMaxWidth().height(52.dp).capsule(C.field).tap { ui.dismissSheet() }, contentAlignment = Alignment.Center) {
            T("Đóng", 15f, BV.BOLD)
        }
    }
}
