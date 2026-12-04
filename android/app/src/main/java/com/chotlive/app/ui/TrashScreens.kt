package com.chotlive.app.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.chotlive.app.data.Store
import com.chotlive.app.model.TrashEntry
import com.chotlive.app.model.money
import com.chotlive.app.model.relativeDay

// MARK: - Tôi › Thùng rác

/** Đơn và món đã xoá trên máy này. Khôi phục là trả món về đúng khách, đúng đơn cũ và gửi lại lên server. */
@Composable
fun TrashScreen() {
    val app = LocalApp.current
    val store = app.store
    val ui = LocalAppUI.current
    val trash = store.trash
    SubPage("Thùng rác", if (trash.isEmpty()) null else "${trash.size} lần xoá", trailing = {
        if (trash.isNotEmpty()) {
            Box(Modifier.height(32.dp).capsule(C.redSoft).tap {
                ui.confirm = ConfirmItem("Dọn sạch Thùng rác?",
                    "Xoá hẳn ${trash.size} lần xoá trong Thùng rác. Không khôi phục được nữa.", "Dọn sạch") { store.emptyTrash() }
            }.padding(horizontal = 12.dp), contentAlignment = Alignment.Center) {
                T("Dọn sạch", 13f, BV.BOLD, C.red)
            }
        }
    }) {
        LazyColumn(Modifier.fillMaxWidth().padding(horizontal = Metrics.GUTTER.dp), verticalArrangement = Arrangement.spacedBy(11.dp)) {
            item {
                T("Đơn và món đã xoá được giữ ở đây ${Store.TRASH_DAYS} ngày rồi tự mất. " +
                    "Thùng rác chỉ có trên máy này. Nháp hay vận đơn đã xoá trên Viettel Post thì không khôi phục được.",
                    13f, BV.MEDIUM, C.muted)
            }
            if (trash.isEmpty()) {
                item {
                    Column(Modifier.fillMaxWidth().padding(top = 40.dp), horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Icon(IconName.TRASH, 26f, 2f, C.muted)
                        T("Thùng rác trống", 15f, BV.BOLD, C.muted)
                    }
                }
            }
            items(trash, key = { it.id }) { e -> TrashRow(e, store, ui) }
            item { Gap(16f) }
        }
    }
}

@Composable
private fun TrashRow(e: TrashEntry, store: Store, ui: AppUI) {
    val name = e.customer.displayName
    val what = if (e.kind == TrashEntry.KIND_ORDER) (if (e.orderCount > 1) "Xoá ${e.orderCount} đơn" else "Xoá cả đơn") else "Bỏ món"
    val labels = e.items.map { if (it.qty > 1) "${it.productLabel} ×${it.qty}" else it.productLabel }
    Column(Modifier.fillMaxWidth().cardStyle(20f).padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Avatar(e.customer.initials, e.customer.id, 40f, 14f)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    T(name, 15f, BV.BOLD, modifier = Modifier.weight(1f), maxLines = 1)
                    T(money(e.total), 15f, BV.HEAVY, maxLines = 1)
                }
                T("$what · ${e.productCount} món · ${relativeDay(e.deletedAt)}", 12.5f, BV.SEMIBOLD, C.muted, maxLines = 1)
                T(labels.joinToString(", "), 13f, BV.MEDIUM, C.ink, maxLines = 2)
            }
        }
        Row(Modifier.padding(start = 52.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OnAccent {
                Box(Modifier.height(34.dp).capsule(C.orange).tap {
                    val n = store.restoreFromTrash(e.id)
                    ui.notify(if (n > 0) "Đã trả $n món về đơn của $name." else "Các món này đã có lại trong đơn của $name.")
                }.padding(horizontal = 16.dp), contentAlignment = Alignment.Center) {
                    T("Khôi phục", 13.5f, BV.BOLD, maxLines = 1)
                }
            }
            Box(Modifier.height(34.dp).capsule(C.field, C.line).tap {
                ui.confirm = ConfirmItem("Xoá hẳn khỏi Thùng rác?",
                    "$name · ${e.productCount} món · ${money(e.total)}. Xoá hẳn thì không khôi phục được nữa.", "Xoá hẳn") {
                    store.deleteFromTrash(e.id)
                }
            }.padding(horizontal = 14.dp), contentAlignment = Alignment.Center) {
                T("Xoá hẳn", 13.5f, BV.BOLD, C.red, maxLines = 1)
            }
            Box(Modifier.weight(1f), contentAlignment = Alignment.CenterEnd) {
                T("còn ${store.trashDaysLeft(e)} ngày", 12f, BV.SEMIBOLD, C.muted, maxLines = 1)
            }
        }
    }
}
