package com.chotlive.app

import com.chotlive.app.data.AppJson
import com.chotlive.app.model.AddressBook
import com.chotlive.app.model.Customer
import com.chotlive.app.model.DeliveryAddress
import com.chotlive.app.model.Order
import com.chotlive.app.model.OrderItem
import com.chotlive.app.model.ShipInfo
import com.chotlive.app.model.Vtp
import com.chotlive.app.model.VtpExtras
import com.chotlive.app.model.VtpQuote
import com.chotlive.app.model.VtpTrack
import com.chotlive.app.net.VtpJ
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test
import java.io.File

/** Dịch vụ cộng thêm và ghi chú vận đơn chọn ở bảng Duyệt đơn. Giống VtpExtrasTests bên iPhone. */
class VtpExtrasTest {
    @Before
    fun loadAddressBook() {
        AddressBook.source = { File("src/main/assets/AddressData.json").readText() }
    }

    private val address = DeliveryAddress(receiver = "Lan", phone = "0912345678", street = "12 Trần Thái Tông",
        region = "Phường Cầu Giấy, TP.Hà Nội")

    @Test
    fun cleanKeepsOnlyKnownCodesInListOrder() {
        assertEquals(listOf("GBH", "SMS"), VtpExtras.clean("sms, GBH,xyz,GBH"))
        assertEquals(listOf("GDK", "ZNS"), VtpExtras.clean(listOf("ZNS", "GDK")))
        assertEquals(emptyList<String>(), VtpExtras.clean(null as String?))
        assertNull(VtpExtras.joined(emptyList()))
        assertEquals("GBH,SMS", VtpExtras.joined(listOf("SMS", "GBH")))
        assertEquals("Khai giá · Đồng kiểm · SMS", VtpExtras.names(listOf("GDK", "GBH", "SMS")))
        assertEquals("Zalo", VtpExtras.names(listOf("ZNS")))
        assertEquals("đúng 11 dịch vụ trang viettelpost.vn cho chọn", 11, VtpExtras.all.size)
    }

    @Test
    fun composeAndSplitNote() {
        val t = VtpExtras.defaultTemplates
        val note = VtpExtras.compose(listOf("Cho khách xem hàng", "Gọi điện cho khách trước khi giao"), t, "  Giao sau   17h ")
        assertEquals("mẫu theo thứ tự danh sách, rồi nội dung khác",
            "Gọi điện cho khách trước khi giao; Cho khách xem hàng; Giao sau 17h", note)
        val (picks, other) = VtpExtras.split(note, t)
        assertEquals(listOf("Gọi điện cho khách trước khi giao", "Cho khách xem hàng"), picks)
        assertEquals("Giao sau 17h", other)
        assertEquals("", VtpExtras.compose(emptyList(), t, "   "))
        val free = VtpExtras.split("gọi điện cho khách trước khi giao;hàng dễ vỡ", t)
        assertEquals("không phân biệt hoa thường", listOf("Gọi điện cho khách trước khi giao"), free.first)
        assertEquals("hàng dễ vỡ", free.second)
        // Mẫu không còn trong danh sách vẫn giữ (sau các mẫu đang có).
        assertEquals("Cho khách xem hàng; Mẫu cũ", VtpExtras.compose(listOf("Mẫu cũ", "Cho khách xem hàng"), t, ""))
    }

    @Test
    fun joinAndRememberNote() {
        assertEquals("phần trùng giữ lần đầu", "Gọi trước; cho xem hàng", VtpExtras.joinNote(listOf("Gọi trước", " cho xem hàng ;Gọi trước", "", "Cho xem hàng")))
        // Ghi chú riêng của khách không thành mặc định cho khách khác.
        assertEquals("Cho khách xem hàng", VtpExtras.rememberedNote("Gọi trước khi giao; Cho khách xem hàng", " gọi trước  khi giao"))
        assertEquals("A; B", VtpExtras.rememberedNote("A;B", ""))
        // Viettel Post đếm byte: "ă" 2 byte, "ặ" 3 byte.
        assertEquals(5, VtpExtras.bytes("ăặ"))
    }

    @Test
    fun parseTemplatesFromViettelPost() {
        val json = VtpJ.parse("""{"status":200,"error":false,"data":[
            {"id":"1","note":"Giao hàng một phần, nhận lại sản phẩm từ khách","selected":false,"deleted":false},
            {"id":"2","note":"Gọi điện cho khách trước khi giao","selected":true,"deleted":false},
            {"id":"3","note":"Đã xoá","selected":false,"deleted":true},
            {"id":"4","note":"  ","selected":false,"deleted":false}]}""")
        val r = VtpExtras.parseTemplates(json)
        assertEquals(listOf("Giao hàng một phần, nhận lại sản phẩm từ khách", "Gọi điện cho khách trước khi giao"), r?.first)
        assertEquals(listOf("Gọi điện cho khách trước khi giao"), r?.second)
        assertNull(VtpExtras.parseTemplates(VtpJ.parse("""{"error":true,"message":"Hết phiên"}""")))
        assertNull(VtpExtras.parseTemplates(null))
    }

    @Test
    fun summaryUsesChosenNoteAndExtras() {
        val addr = address.copy(note = "Gọi trước khi giao")
        val plain = Vtp.summarize(listOf(Vtp.Line(100_000, 1, ShipInfo(state = "ready"))), addr, "Lan")
        assertEquals("Gọi trước khi giao", plain.note)
        assertEquals(emptyList<String>(), plain.extras)
        val lines = listOf(
            Vtp.Line(100_000, 1, ShipInfo(state = "ready", extras = "GBP", orderNote = "Cũ")),
            Vtp.Line(50_000, 1, ShipInfo(state = "ready", extras = "SMS,GBH", orderNote = "Cho khách xem hàng")),
        )
        val s = Vtp.summarize(lines, addr, "Lan")
        assertEquals("đơn mới nhất thắng", "Cho khách xem hàng", s.note)
        assertEquals(listOf("GBH", "SMS"), s.extras)
    }

    @Test
    fun shipInfoRoundTripsNewFields() {
        val ship = ShipInfo(state = "ready", extras = "GBH,GDK", orderNote = "Cho khách xem hàng")
        val back = AppJson.decodeFromString(ShipInfo.serializer(), AppJson.encodeToString(ShipInfo.serializer(), ship))
        assertEquals("GBH,GDK", back.extras)
        assertEquals("Cho khách xem hàng", back.orderNote)
        val old = AppJson.decodeFromString(ShipInfo.serializer(), """{"state":"ready"}""")
        assertNull("dữ liệu cũ không có trường mới vẫn đọc được", old.extras)
        assertNull(old.orderNote)
        assertNull(old.goodsName)
    }

    private fun group(extras: String?): Vtp.Group {
        val it = OrderItem(id = "x-1", comment = "chốt", price = 100_000, ts = 1_000, qty = 1, groupId = "x",
            ship = ShipInfo(state = "ready", pay = "cod", extras = extras))
        val c = Customer(id = "lan", uniqueId = "lan", userId = "", nickname = "Lan", address = address)
        return Vtp.readyGroups(listOf(Order("x", c, listOf(it))))[0]
    }

    @Test
    fun excelPayloadAndQuoteCarryExtras() {
        val g = group("GDK,GBH")
        val rows = Vtp.rows(listOf(g))
        val col = Vtp.headers.indexOf("Dịch vụ cộng thêm ")
        assertEquals(Vtp.Cell.Text("GBH,GDK"), rows.last()[col])
        assertNull("không chọn thì để trống", Vtp.rows(listOf(group(null))).last()[col])
        assertEquals(JsonPrimitive("GBH,GDK"), VtpTrack.payload(g)["extras"])
        assertEquals(JsonPrimitive(""), VtpTrack.payload(group(null))["extras"])
        // Đổi dịch vụ cộng thêm thì phải hỏi cước lại.
        assertNotEquals(VtpQuote.signature(group(null), "VSL9"), VtpQuote.signature(g, "VSL9"))
    }
}
