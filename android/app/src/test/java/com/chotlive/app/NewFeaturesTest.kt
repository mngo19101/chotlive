package com.chotlive.app

import com.chotlive.app.data.Store
import com.chotlive.app.model.Clock
import com.chotlive.app.model.Customer
import com.chotlive.app.model.DeliveryAddress
import com.chotlive.app.model.LiveComment
import com.chotlive.app.model.ShipState
import com.chotlive.app.model.TrashEntry
import com.chotlive.app.model.OrderItem
import com.chotlive.app.model.ShipInfo
import com.chotlive.app.model.Vtp
import com.chotlive.app.model.VtpDraftBody
import com.chotlive.app.net.VtpDraftHttp
import com.chotlive.app.net.VtpDraftHub
import com.chotlive.app.net.VtpDraftLookup
import com.chotlive.app.net.VtpDraftMemoryKeys
import com.chotlive.app.net.VtpDraftMemoryStore
import com.chotlive.app.net.VtpDraftWatcher
import com.chotlive.app.net.VtpJ
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.nio.file.Files
import java.time.LocalDate
import java.time.LocalDateTime

/**
 * Các phần mới chuyển từ bản iPhone: doanh thu theo tháng và tự phát hiện nháp bị xoá trên Viettel Post.
 * Giống SalesMonthTests và VtpDraftWatchTests bên iPhone. Không gọi Viettel Post thật; số và mã là giả.
 */
class NewFeaturesTest {
    // MARK: - Doanh thu theo tháng

    private fun at(y: Int, m: Int, d: Int, h: Int = 20): Long =
        LocalDateTime.of(y, m, d, h, 0).atZone(Clock.zone).toInstant().toEpochMilli()

    private fun item(id: String, price: Int, ts: Long, qty: Int = 1, group: String? = null) =
        OrderItem(id = id, comment = "chốt", price = price, ts = ts, qty = qty, groupId = group)

    private fun newStore() = Store(Files.createTempDirectory("chotlive-new").toFile(), "srv|a")

    @Test
    fun monthlyRevenuesAndSummary() {
        val store = newStore()
        store.replaceCustomersForTest(listOf(
            // Khách cũ: mua từ tháng 10, tháng 11 có 2 đơn (2 nhóm khác nhau).
            Customer(id = "ha", uniqueId = "ha", nickname = "Hà", items = listOf(
                item("h1", 100_000, at(2026, 10, 5), group = "g1"),
                item("h2", 200_000, at(2026, 11, 29), qty = 2, group = "g2"),
                item("h3", 50_000, at(2026, 11, 30), group = "g3"),
            )),
            // Khách mới tháng 11.
            Customer(id = "anh", uniqueId = "anh", nickname = "Anh", items = listOf(
                item("a1", 300_000, at(2026, 11, 29), group = "g4"),
                item("a2", 80_000, at(2026, 12, 2), group = "g5"),
            )),
        ))

        val months = store.monthlyRevenues(3, LocalDate.of(2026, 12, 4))
        assertEquals(listOf(100_000, 750_000, 80_000), months.map { it.second })
        assertEquals(listOf(LocalDate.of(2026, 10, 1), LocalDate.of(2026, 11, 1), LocalDate.of(2026, 12, 1)), months.map { it.first })
        assertEquals(LocalDate.of(2026, 10, 1), store.firstSaleMonth)

        val nov = store.salesSummary(LocalDate.of(2026, 11, 1), LocalDate.of(2026, 12, 1))
        assertEquals(750_000, nov.revenue)
        assertEquals(3, nov.orders)
        assertEquals(2, nov.customers)
        assertEquals(1, nov.newCustomers)
        assertEquals(2, nov.daysSold)
        assertEquals(listOf("ha", "anh"), nov.top.map { it.customer.id })
        assertEquals(listOf(450_000, 300_000), nov.top.map { it.total })

        val sep = store.salesSummary(LocalDate.of(2026, 9, 1), LocalDate.of(2026, 10, 1))
        assertEquals(0, sep.revenue)
        assertTrue(sep.top.isEmpty())

        // Biểu đồ 30 ngày của trang tháng: đủ số ngày, ngày không bán là 0.
        val days = store.dailyRevenues(30, LocalDate.of(2026, 11, 30))
        assertEquals(30, days.size)
        assertEquals(LocalDate.of(2026, 11, 1), days.first().first)
        assertEquals(700_000, days.first { it.first == LocalDate.of(2026, 11, 29) }.second)
        assertEquals(0, days.first { it.first == LocalDate.of(2026, 11, 15) }.second)
    }

    @Test
    fun mergingOrdersKeepsSalesPerSession() {
        val store = newStore()
        fun live(id: String, session: String, d: Int, h: Int) =
            item(id, 50_000, at(2026, 12, d, h), group = session).copy(sessionId = session)
        store.replaceCustomersForTest(listOf(
            Customer(id = "ha", uniqueId = "ha", nickname = "Hà", items = listOf(
                live("1", "a", 6, 9), live("2", "a", 6, 10),
                live("3", "b", 6, 20), live("4", "c", 7, 10),
            )),
        ))
        val start = LocalDate.of(2026, 12, 6)
        val end = start.plusDays(2)
        val before = store.salesSummary(start, end)
        val mergedId = requireNotNull(store.mergeOrders(store.allOrders()))
        assertEquals(1, store.allOrders().size)
        val summary = store.salesSummary(start, end)
        assertEquals(3, summary.orders)
        assertEquals(before.orders, summary.orders)
        assertEquals(200_000, summary.revenue)
        assertEquals(1, summary.customers)
        assertEquals(3, summary.top.single().orders)
        assertEquals(2, store.salesSummary(start, start.plusDays(1)).orders)
        val rows = store.salesDailyRows(start, start.plusDays(1), end)
        assertEquals(listOf(1, 2), rows.map { it.orders })
        val entries = store.salesOrders(start)
        assertEquals(listOf(50_000, 100_000), entries.map { it.dayAmount })
        assertEquals(listOf(1, 2), entries.map { it.dayItems })
        assertTrue(entries.all { it.order.id == mergedId })
    }

    @Test
    fun separateOrdersInOneSessionAndManualOrders() {
        val store = newStore()
        val start = LocalDate.of(2026, 12, 6)
        val ts = at(2026, 12, 6)
        store.replaceCustomersForTest(listOf(
            Customer(id = "ha", uniqueId = "ha", nickname = "Hà", items = listOf(
                item("1", 1, ts, group = "s").copy(sessionId = "s"),
                item("2", 1, ts, group = "s~2").copy(sessionId = "s"),
                item("3", 1, ts, group = "manual-1"), item("4", 1, ts, group = "manual-1"),
                item("5", 1, ts), item("6", 1, ts),
            )),
        ))
        assertEquals(2, store.sessionOrderCount("s"))
        assertEquals(4, store.salesSummary(start, start.plusDays(1)).orders)
        assertEquals(4, store.salesOrders(start).size)
    }

    @Test
    fun crossMonthDailyBreakdownAndDayOrders() {
        val store = newStore()
        // Một đơn mở của Hà kéo dài từ 29/11 sang 02/12 (cùng groupId "g-span"), và một đơn riêng của Anh ngày 05/12.
        store.replaceCustomersForTest(listOf(
            Customer(id = "ha", uniqueId = "ha", nickname = "Hà", items = listOf(
                item("h1", 200_000, at(2026, 11, 29, 19), qty = 2, group = "g-span"),
                item("h2", 150_000, at(2026, 12, 2, 21), group = "g-span"),
            )),
            Customer(id = "anh", uniqueId = "anh", nickname = "Anh", items = listOf(
                item("a1", 320_000, at(2026, 12, 5, 20), group = "g2"),
            )),
        ))

        val rows = store.salesDailyRows(LocalDate.of(2026, 11, 28), LocalDate.of(2026, 12, 6), LocalDate.of(2026, 12, 8))
        assertEquals(9, rows.size)
        assertEquals(LocalDate.of(2026, 12, 6), rows.first().day)
        assertEquals(LocalDate.of(2026, 11, 28), rows.last().day)

        val summary = store.salesSummary(LocalDate.of(2026, 11, 28), LocalDate.of(2026, 12, 7))
        assertEquals(870_000, summary.revenue)
        assertEquals(summary.revenue, rows.sumOf { it.revenue })
        assertEquals(summary.daysSold, rows.count { it.revenue > 0 })

        val dec2 = rows.first { it.day == LocalDate.of(2026, 12, 2) }
        assertEquals(150_000, dec2.revenue)
        assertEquals(1, dec2.orders)
        assertEquals(1, dec2.customers)

        val dec2Orders = store.salesOrders(LocalDate.of(2026, 12, 2))
        assertEquals(1, dec2Orders.size)
        assertEquals(150_000, dec2Orders.first().dayAmount)
        assertEquals(1, dec2Orders.first().dayItems)

        assertEquals(
            setOf(LocalDate.of(2026, 11, 29), LocalDate.of(2026, 12, 2), LocalDate.of(2026, 12, 5)),
            store.saleDays,
        )

        val clipped = store.monthlyRevenuesClipped(LocalDate.of(2026, 11, 29), LocalDate.of(2026, 12, 5))
        assertEquals(listOf(400_000, 470_000), clipped.map { it.second })
    }

    // MARK: - Nháp bị xoá trên Viettel Post

    private fun parse(text: String, status: Int = 200, sees: Boolean = true) =
        VtpDraftLookup.parse(status, VtpJ.parse(text), text, "158", sees)

    @Test
    fun parseReadsDraftApprovedAndCancelled() {
        assertEquals(VtpDraftLookup.Draft, parse("""[{"ORDER_NUMBER":"158","ORDER_STATUS":-100}]"""))
        assertEquals(VtpDraftLookup.Draft, parse("""[{"ORDER_NUMBER":"158","ORDER_STATUS":"-101"}]"""))
        assertEquals(VtpDraftLookup.Draft, parse("""{"error":false,"data":{"ORDER_NUMBER":"158","ORDER_STATUS":-100}}"""))
        assertEquals(VtpDraftLookup.Approved(104), parse("""[{"ORDER_NUMBER":"158","ORDER_STATUS":104}]"""))
        // -108 là đã duyệt, gửi tại bưu cục.
        assertEquals(VtpDraftLookup.Approved(-108), parse("""[{"ORDER_NUMBER":"158","ORDER_STATUS":-108}]"""))
        assertTrue(parse("""[{"ORDER_NUMBER":"158","ORDER_STATUS":107}]""") is VtpDraftLookup.Gone)
        assertTrue(parse("""{"error":true,"message":"Đơn hàng không tồn tại"}""", sees = false) is VtpDraftLookup.Gone)
        assertTrue(parse("{}", status = 404, sees = false) is VtpDraftLookup.Gone)
    }

    @Test
    fun parseKeepsLabelWhenUnsure() {
        // Rỗng: chỉ tin là "không còn" khi đường tra này đã từng thấy nháp của tài khoản.
        assertTrue(parse("[]", sees = false) is VtpDraftLookup.Unknown)
        assertTrue(parse("[]", sees = true) is VtpDraftLookup.Gone)
        assertTrue(parse("null", sees = true) is VtpDraftLookup.Gone)
        assertTrue(parse("""{"error":true,"message":"Hệ thống bận"}""", sees = true) is VtpDraftLookup.Unknown)
        assertTrue(parse("<html>bad gateway</html>", status = 502, sees = true) is VtpDraftLookup.Unknown)
        // Mã khác: không kết luận.
        assertTrue(parse("""[{"ORDER_NUMBER":"999","ORDER_STATUS":-100}]""", sees = true) is VtpDraftLookup.Unknown)
        assertTrue(parse("""[{"ORDER_NUMBER":"158"}]""", sees = true) is VtpDraftLookup.Unknown)
    }

    private fun jwt(): String {
        val payload = VtpJ.b64u("""{"exp":${System.currentTimeMillis() / 1000 + 3600},"sub":"shop"}""".toByteArray())
        return VtpJ.b64u("""{"alg":"none"}""".toByteArray()) + "." + payload + ".c2ln"
    }

    /** Viettel Post giả: tra chi tiết theo mã trong `details`; xoá nháp trả `deleteReply`. */
    private fun mock(details: Map<String, String>, deleteReply: String = """{"error":false}"""): VtpDraftTest.MockVtp {
        val m = VtpDraftTest.MockVtp()
        m.handler = { req ->
            when (req.path) {
                "/api/setting/getOrderDetailForWeb" -> {
                    val code = java.net.URI(req.url).query?.removePrefix("OrderNumber=") ?: ""
                    200 to (details[code] ?: "[]")
                }
                "/api/tmdt/UpdateOrder" -> 200 to deleteReply
                else -> 404 to "{}"
            }
        }
        return m
    }

    private fun hub(m: VtpDraftTest.MockVtp, calibrated: Boolean): VtpDraftHub {
        val s = VtpDraftMemoryStore()
        s.set("token", jwt())
        s.set("refresh", "rt")
        s.set("vtpDraft.login", "0900000001")
        s.set("vtpDraft.userName", "0900000001")
        if (calibrated) s.set("vtpDraft.lookupSeesDrafts", "1")
        return VtpDraftHub("app", s, s, VtpDraftMemoryKeys(), m.transport)
    }

    private fun customer(id: String, draft: String?, vtpCode: String? = null) = Customer(
        id = id, uniqueId = id, nickname = "Khách $id",
        items = listOf(OrderItem(id = "$id-1", comment = "Mã 150", price = 150_000, ts = 1_794_000_000_000, groupId = "g-$id",
            ship = ShipInfo(state = "ready", pay = "cod", draftCode = draft, draftAccount = "", draftHash = "h", vtpCode = vtpCode))),
        address = DeliveryAddress(receiver = "Chị $id", phone = "0911111111", street = "1 Lê Lợi", region = "Phường Thuận Hoá, TP. Huế"),
    )

    private fun store(vararg cs: Customer) = newStore().also { it.replaceCustomersForTest(cs.toList()) }

    private fun ship(s: Store, customer: String) = s.allOrders().first { it.customer.id == customer }.ship

    @Test
    fun lookupIsSignedGetAndLearnsThatDraftsAreVisible() = runBlocking {
        val m = mock(mapOf("157491796322" to """[{"ORDER_NUMBER":"157491796322","ORDER_STATUS":-100}]"""))
        val c = hub(m, calibrated = false).current
        assertFalse(c.lookupSeesDrafts)
        assertEquals(VtpDraftLookup.Draft, c.lookupDraft("157491796322"))
        // Đã thấy một nháp còn sống: từ giờ trả rỗng mới tin được.
        assertTrue(c.lookupSeesDrafts)
        val req = m.requests.last()
        assertEquals("GET", req.headers[VtpDraftHttp.METHOD])
        assertEquals("api.viettelpost.vn", java.net.URI(req.url).host)
        assertEquals("/api/setting/getOrderDetailForWeb", req.path)
        assertEquals("OrderNumber=157491796322", java.net.URI(req.url).query)
        assertNotNull(req.headers["token"])
        assertNotNull(req.headers["X-Token"])
    }

    @Test
    fun openDraftsSkipsOrdersThatAlreadyHaveAWaybill() {
        val s = store(customer("a", "111"), customer("b", null), customer("c", "333", vtpCode = "333"))
        val open = VtpDraftWatcher.openDrafts(s.allOrders())
        assertEquals(listOf("111"), open.map { it.code })
        assertEquals("Chị a", open.first().customer)
    }

    @Test
    fun deletedDraftGoesBackToNotPushedWithNotice() = runBlocking {
        val m = mock(mapOf("111" to """[{"ORDER_NUMBER":"111","ORDER_STATUS":-100}]""", "222" to "[]"))
        val h = hub(m, calibrated = true)
        val s = store(customer("a", "111"), customer("b", "222"))

        val gone = VtpDraftWatcher.check(s, h, force = true)

        assertEquals(listOf("222"), gone.map { it.code })
        // Nháp còn trên Viettel Post: giữ nhãn.
        assertEquals("111", ship(s, "a")?.draftCode)
        assertNull(ship(s, "b")?.draftCode)
        val g = Vtp.readyGroups(s.allOrders()).first { it.customer.id == "b" }
        val st = VtpDraftBody.status(g, "VSL9")
        if (st !is VtpDraftBody.Status.Gone) fail("đơn b phải hiện 'Nháp đã bị xoá', đang là $st") else {
            assertTrue(st.message.contains("222"))
            assertFalse(st.message.startsWith(VtpDraftBody.GONE_MARK))
        }
    }

    @Test
    fun uncalibratedEmptyAnswerKeepsTheLabel() = runBlocking {
        val h = hub(mock(mapOf("222" to "[]")), calibrated = false)
        val s = store(customer("b", "222"))
        assertTrue(VtpDraftWatcher.check(s, h, force = true).isEmpty())
        assertEquals("222", ship(s, "b")?.draftCode)
    }

    @Test
    fun checksAreSpacedOutUnlessForced() = runBlocking {
        val m = mock(mapOf("111" to """[{"ORDER_NUMBER":"111","ORDER_STATUS":-100}]"""))
        val h = hub(m, calibrated = true)
        val s = store(customer("a", "111"))
        // Mốc xa trong tương lai để không vướng các lần kiểm tra của test khác.
        val t0 = System.currentTimeMillis() + 400L * 86_400_000
        VtpDraftWatcher.check(s, h, now = t0)
        VtpDraftWatcher.check(s, h, now = t0 + 10_000)
        // Trong 60 giây không hỏi lại.
        assertEquals(1, m.requests.size)
        VtpDraftWatcher.check(s, h, now = t0 + 61_000)
        assertEquals(2, m.requests.size)
    }

    @Test
    fun deletingADraftAlreadyGoneOnViettelPostCountsAsDeleted() = runBlocking {
        val m = mock(mapOf("222" to """{"error":true,"message":"Không tìm thấy đơn hàng"}"""),
            deleteReply = """{"error":true,"message":"Đơn hàng đang ở trạng thái không cho phép"}""")
        val h = hub(m, calibrated = false)
        val s = store(customer("b", "222"))
        // Viettel Post không còn mã này: coi như đã xoá, gỡ được nhãn.
        assertTrue(h.deleteDrafts(Vtp.readyGroups(s.allOrders())[0]).isEmpty())
    }

    @Test
    fun deleteFailureOnALiveDraftIsStillReported() = runBlocking {
        val m = mock(mapOf("111" to """[{"ORDER_NUMBER":"111","ORDER_STATUS":-100}]"""),
            deleteReply = """{"error":true,"message":"Hệ thống bận"}""")
        val h = hub(m, calibrated = false)
        val s = store(customer("a", "111"))
        val left = h.deleteDrafts(Vtp.readyGroups(s.allOrders())[0])
        assertEquals(listOf("111"), left.map { it.first })
        assertEquals("Hệ thống bận", left.first().second)
    }

    // MARK: - Hồ sơ khách: gộp / tách đơn

    private fun live(id: String, text: String, price: Int, ts: Long, session: String? = "s1") =
        LiveComment(id = id, uniqueId = "khach1", userId = "", nickname = "Khách 1", text = text, ts = ts, price = price, sessionId = session)

    /** Gộp 2 ngày thành 1 đơn (giữ cài đặt đã duyệt, cọc không nhân đôi), rồi tách lại theo ngày. */
    @Test
    fun mergeTwoDaysThenSplitBack() {
        val store = newStore()
        val now = System.currentTimeMillis()
        // Hai phiên live hai ngày khác nhau.
        store.saveToCustomer(live("m1", "Chốt 75", 75_000, now - 86_400_000, session = "hom-qua"))
        store.saveToCustomer(live("m2", "Chốt 40", 40_000, now, session = "hom-nay"))
        val before = store.allOrders()
        assertEquals("Hai ngày là hai đơn", 2, before.size)
        val older = before.first { it.total == 75_000 }
        store.approve(listOf(older.id), ShipState.READY, ShipInfo(pay = "cod", deposit = 10_000))

        val mergedId = store.mergeOrders(store.allOrders())
        assertNotNull(mergedId)
        val merged = store.allOrders()
        assertEquals(1, merged.size)
        assertEquals(mergedId, merged[0].id)
        assertTrue(mergedId!!.contains("|" + Store.MERGE_PREFIX))
        assertEquals(115_000, merged[0].total)
        // Đơn gộp theo đơn đã duyệt: vào Chờ gửi.
        assertEquals(ShipState.READY, Vtp.state(merged[0]))
        // Cùng một cọc trên mọi món của đơn.
        assertEquals(listOf(10_000, 10_000), merged[0].items.mapNotNull { it.ship?.deposit })
        assertEquals(1, Vtp.readyGroups(store.allOrders()).first().orders.size)

        assertTrue(store.splitByDay(merged[0]))
        val back = store.allOrders().sortedBy { it.lastTs }
        assertEquals(listOf(75_000, 40_000), back.map { it.total })
        // Cọc giữ ở ngày mới nhất, không nhân đôi.
        assertEquals(listOf(0, 10_000), back.map { it.ship?.deposit ?: 0 })
        // Đơn một ngày không có gì để tách.
        assertFalse(store.splitByDay(back[0]))
    }

    // MARK: - Thùng rác

    @Test
    fun deletedOrderGoesToTrashAndRestores() {
        val dir = Files.createTempDirectory("chotlive-trash").toFile()
        val store = Store(dir, "srv|a")
        val now = System.currentTimeMillis()
        store.saveToCustomer(live("c1", "Mã 150 chốt", 150_000, now))
        store.saveToCustomer(live("c2", "Mã 90 chốt", 90_000, now))
        val order = store.allOrders()[0]
        assertEquals(2, order.items.size)

        store.deleteOrder(order)
        assertTrue(store.allOrders().isEmpty())
        assertEquals(1, store.trash.size)
        assertEquals(TrashEntry.KIND_ORDER, store.trash[0].kind)
        assertEquals(240_000, store.trash[0].total)
        assertTrue(store.syncState.deletedItems.containsAll(listOf("c1", "c2")))

        // Thùng rác còn nguyên sau khi mở lại app.
        store.save()
        store.awaitWrites()
        val reopened = Store(dir, "srv|a")
        assertEquals(store.trash.map { it.id }, reopened.trash.map { it.id })

        assertEquals(2, reopened.restoreFromTrash(reopened.trash[0].id))
        assertTrue(reopened.trash.isEmpty())
        assertEquals(listOf(order.id), reopened.allOrders().map { it.id })
        assertEquals(240_000, reopened.allOrders()[0].total)
        // Không còn trong danh sách xoá gửi server, khách được gửi lại.
        assertFalse(reopened.syncState.deletedItems.contains("c1"))
        assertTrue(reopened.syncState.dirtyCustomers.contains(order.customer.id))
    }

    @Test
    fun removedItemReturnsToItsOrderAndUndoClearsTrash() {
        val store = newStore()
        val now = System.currentTimeMillis()
        store.saveToCustomer(live("c1", "Mã 150 chốt", 150_000, now))
        store.saveToCustomer(live("c2", "Mã 90 chốt", 90_000, now))
        val cid = store.allOrders()[0].customer.id

        store.deleteItem(cid, "c2")
        assertEquals(TrashEntry.KIND_ITEM, store.trash.first().kind)
        assertEquals(listOf("c2"), store.trash.first().items.map { it.id })
        store.restoreFromTrash(store.trash[0].id)
        assertEquals(1, store.allOrders().size)
        assertEquals(setOf("c1", "c2"), store.allOrders()[0].items.map { it.id }.toSet())

        // Hoàn tác ngay trên màn live thì món không còn nằm trong Thùng rác.
        val removed = store.removePrintedItem(cid, "c1")
        assertEquals(1, store.trash.size)
        store.restore(removed!!)
        assertTrue(store.trash.isEmpty())
    }
}
