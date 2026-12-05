package com.chotlive.app

import com.chotlive.app.data.Store
import com.chotlive.app.model.LiveComment
import com.chotlive.app.model.OrderStatus
import com.chotlive.app.model.ShipInfo
import com.chotlive.app.model.ShipState
import com.chotlive.app.model.Vtp
import com.chotlive.app.print.VtpLabelRender
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.file.Files

/** Duyệt thẳng Đang giao khi chưa kết nối Viettel Post, và tìm khung tem để in. Giống VtpFlowTests bên iPhone. */
class VtpFlowTest {
    private fun newStore() = Store(Files.createTempDirectory("chotlive-flow").toFile(), "srv|a")

    private fun comment() = LiveComment(id = "c1", uniqueId = "khach1", userId = "", nickname = "Khách 1", text = "Chốt 150",
        ts = System.currentTimeMillis(), price = 150_000)

    @Test
    fun approveAndShipSkipsReadyAndCanBeUndone() {
        val store = newStore()
        assertEquals(1, store.saveToCustomer(comment()).size)
        val o = store.allOrders().first()
        assertEquals(ShipState.ASK, Vtp.state(o))

        store.approveAndShip(listOf(o.id), ShipInfo(pay = "cod", deposit = 20_000))
        val shipped = store.order(o.id)!!
        assertEquals(OrderStatus.SHIPPING, shipped.status)
        assertEquals(ShipState.EXPORTED, Vtp.state(shipped))
        assertTrue(Vtp.isSelfShipped(shipped))
        assertNotNull(shipped.ship?.exportedAt)
        assertEquals("giữ thông tin vừa duyệt (cọc)", 20_000, shipped.ship?.deposit)
        assertTrue("không qua Chờ gửi", Vtp.readyGroups(store.allOrders()).isEmpty())

        store.undoExport(shipped)
        val back = store.order(o.id)!!
        assertEquals(ShipState.READY, Vtp.state(back))
        assertNotEquals(OrderStatus.SHIPPING, back.status)
        assertFalse(Vtp.isSelfShipped(back))
        assertEquals(1, Vtp.readyGroups(store.allOrders()).size)
    }

    @Test
    fun excelExportIsNotSelfShipped() {
        val store = newStore()
        store.saveToCustomer(comment())
        val o = store.allOrders().first()
        store.approve(listOf(o.id), ShipState.READY, ShipInfo(pay = "cod"))
        store.markExported(listOf(store.order(o.id)!!))
        val exported = store.order(o.id)!!
        assertEquals(ShipState.EXPORTED, Vtp.state(exported))
        assertFalse(Vtp.isSelfShipped(exported))
    }

    @Test
    fun pdfIsRecognisedAndWebPagesAreNot() {
        assertTrue(VtpLabelRender.isPDF("%PDF-1.4\n%âãÏÓ".toByteArray()))
        // Có vài byte rác trước đầu PDF vẫn nhận.
        assertTrue(VtpLabelRender.isPDF("\uFEFF\n%PDF-1.7".toByteArray()))
        assertFalse(VtpLabelRender.isPDF("<!DOCTYPE html><html><body>Link đã hết hạn</body></html>".toByteArray()))
        assertFalse(VtpLabelRender.isPDF(ByteArray(0)))
        assertFalse(VtpLabelRender.isPDF("%PD".toByteArray()))
    }

    @Test
    fun inkBoundsFindTheLabelAndSkipBlankPages() {
        val w = 40
        val h = 30
        val white = 0xFFFFFFFF.toInt()
        val px = IntArray(w * h) { white }
        assertNull("trang trắng", VtpLabelRender.inkBounds(px, w, h))
        // Khối đen x 10..19, y 5..24.
        for (y in 5..24) for (x in 10..19) px[y * w + x] = 0xFF000000.toInt()
        // Xám nhạt (trên ngưỡng 200) không tính là mực.
        px[0] = 0xFFDDDDDD.toInt()
        // Chấm đen trong suốt coi như giấy trắng.
        px[w * h - 1] = 0x00000000
        assertArrayEquals(intArrayOf(10, 19, 5, 24), VtpLabelRender.inkBounds(px, w, h))
        // Xám đậm vẫn là mực.
        px[2 * w + 35] = 0xFF777777.toInt()
        assertArrayEquals(intArrayOf(10, 35, 2, 24), VtpLabelRender.inkBounds(px, w, h))
    }
}
