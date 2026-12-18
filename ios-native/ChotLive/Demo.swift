#if DEBUG
import SwiftUI

/// Dữ liệu demo giống mẫu thiết kế, chỉ có trong bản Debug để chụp màn hình so với mẫu.
/// Chạy với tham số: -demoScreen <tên màn> (xem danh sách trong show(ui:)).
enum Demo {
    static var screen: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-demoScreen"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static var isActive: Bool { screen != nil }

    private static var cal: Calendar { Calendar.current }

    private static func date(_ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute)) ?? Date()
    }

    @MainActor
    static func prepare(store: Store, client: LiveClient) {
        guard let screen else { return }
        if screen == "login" || screen == "register" { return } // chưa đăng nhập, hiện màn đăng nhập thật
        Clock.fixed = date(10, 25, 20, 55)
        store.persistEnabled = false
        let tracking = screen.hasPrefix("vtpTrack")
        seed(store: store, fillToday: !["customers", "customerDetail"].contains(screen) && !tracking)
        if tracking { seedTracking(store: store) }
        client.liveState = screen == "liveNew" ? "idle" : "connected"
        client.liveUsername = "shophoahong.live"
        client.loggedIn = true
        func demoAccount(_ server: String, _ user: String) -> AuthStorage.SavedAccount {
            AuthStorage.SavedAccount(key: AuthStorage.accountKey(server: server, user: user), server: server, user: user)
        }
        let accA = demoAccount("https://shop.onrender.com", "Chủ shop")
        let accB = demoAccount("https://khohanglinh.onrender.com", "Nhân viên kho")
        client.setDemoAccounts([accA, accB], current: accA)
        let trialLeft: TimeInterval = (2 * 24 + 13) * 3600 + 4 * 60 + 9
        client.setDemoAccess(screen == "meExpired"
            ? AccountAccess(status: "expired", canFollowLive: false, endsAt: nil, code: "TRIAL_EXPIRED",
                            message: "Đã hết 3 ngày dùng thử. Vui lòng mua gói để tiếp tục theo dõi live.")
            : AccountAccess(status: "trial", canFollowLive: true, endsAt: Date().addingTimeInterval(trialLeft)))
    }

    @MainActor
    static func show(ui: AppUI) {
        guard let screen else { return }
        switch screen {
        case "live": ui.tab = .comments
        case "dateFilter":
            ui.tab = .comments
            ui.present(dim: 0.9) { DateFilterSheet(filter: DateFilter.make(.today)) { _ in } }
        case "customers": ui.tab = .customers
        case "orders": ui.tab = .orders
        case "me", "meExpired": ui.tab = .me
        case "salesMonth": ui.push(.salesMonth(Clock.now))
        case "orderActions":
            ui.tab = .orders
            ui.present { OrderActionSheet(orderId: "linh.nguyen98|o25") }
        case "orderDetail":
            ui.tab = .orders
            ui.push(.order("linh.nguyen98|o25"))
        case "customerDetail":
            ui.tab = .customers
            ui.push(.customer("linh.nguyen98"))
        // Các màn không có trong PDF, chụp để kiểm tra hiển thị.
        case "liveNew":
            ui.tab = .comments
            ui.present(dim: AppSheet.dim) { LiveNewSheet() }
        case "areaPicker":
            ui.tab = .customers
            ui.push(.customer("linh.nguyen98"))
            ui.push(.addressEdit("linh.nguyen98"))
            ui.present(dim: AppSheet.dim) { AreaPickerSheet(region: "Phường Bến Nghé, Quận 1, TP. Hồ Chí Minh") { _ in } }
        case "session":
            ui.tab = .comments
            ui.push(.session("s-toi"))
        case "orderEdit":
            ui.tab = .orders
            ui.push(.orderEdit("linh.nguyen98|o25"))
        case "orderCreate":
            ui.tab = .orders
            ui.push(.orderCreate)
        case "orderComments":
            ui.tab = .orders
            ui.push(.orderComments("linh.nguyen98|o25"))
        case "addressEdit":
            ui.tab = .customers
            ui.push(.addressEdit("linh.nguyen98"))
        case "addAccount":
            ui.tab = .me
            ui.present { AddAppAccountSheet(defaultServer: "") }
        case "printer":
            ui.tab = .me
            ui.push(.printer)
        case "keywords":
            ui.tab = .me
            ui.push(.keywords)
        case "notifications":
            ui.tab = .me
            ui.push(.notifications)
        case "help":
            ui.tab = .me
            ui.push(.help)
        case "appearance":
            ui.tab = .me
            ui.push(.appearance)
        case "ready":
            ui.tab = .orders
            ui.ordersFilter = 2
        case "vtpDraft":
            ui.tab = .me
            ui.push(.vtpDraft)
        // Hành trình vận đơn Viettel Post: thẻ Đang giao, chi tiết đơn (đầu trang, cuộn tới ô Viettel Post), bảng giải nghĩa.
        case "vtpTrack":
            ui.tab = .orders
            ui.ordersFilter = 4
        case "vtpTrackDetail", "vtpTrackBox":
            ui.tab = .orders
            ui.push(.order("minhthu.hn|vt1"))
        case "vtpTrackGlossary":
            ui.tab = .orders
            ui.push(.order("minhthu.hn|vt1"))
            ui.present(dim: AppSheet.dim) { VtpGlossarySheet() }
        default: break
        }
    }

    /// Cuộn chi tiết đơn tới ô Viettel Post khi chụp màn vtpTrackBox.
    static var scrollToVtpBox: Bool { screen == "vtpTrackBox" }

    private static func ms(_ day: Int, _ h: Int, _ m: Int) -> Double { date(10, day, h, m).timeIntervalSince1970 * 1000 }

    /// Hành trình mẫu của đơn Minh Thư (mới nhất trước, như máy chủ trả).
    static func events(_ code: String) -> [VtpEvent] {
        guard code == "158884054041" else { return [] }
        return [
            VtpEvent(at: ms(25, 18, 42), status: 500, statusName: "Giao bưu tá đi phát", location: "Bưu cục Ba Đình - Hà Nội",
                     employee: "Trần Văn Bình", phone: "0905123812"),
            VtpEvent(at: ms(25, 6, 15), status: 400, statusName: "Nhận bảng kê đến", location: "Bưu cục Ba Đình - Hà Nội"),
            VtpEvent(at: ms(24, 22, 30), status: 300, statusName: "Đóng bảng kê đi", location: "Trung tâm khai thác Hà Nội"),
            VtpEvent(at: ms(24, 20, 10), status: 300, statusName: "Đóng bảng kê đi", location: "Trung tâm khai thác Đà Nẵng"),
            VtpEvent(at: ms(24, 16, 5), status: 400, statusName: "Nhận bảng kê đến", location: "Trung tâm khai thác Đà Nẵng"),
            VtpEvent(at: ms(24, 11, 20), status: 300, statusName: "Đóng bảng kê đi", location: "Bưu cục Hải Châu - Đà Nẵng"),
            VtpEvent(at: ms(24, 9, 40), status: 200, statusName: "Nhận từ bưu tá - Bưu cục gốc", location: "Bưu cục Hải Châu - Đà Nẵng"),
            VtpEvent(at: ms(24, 8, 55), status: 104, statusName: "Giao bưu tá đi nhận", location: "Bưu cục Hải Châu - Đà Nẵng",
                     employee: "Lê Thị Hạnh", phone: "0912345678"),
        ]
    }

    /// Sáu đơn Đang giao ở các chặng khác nhau, có mã vận đơn Viettel Post.
    private static func seedTracking(store: Store) {
        func shipped(_ handle: String, _ name: String, _ group: String, _ price: Int, _ h: Int, code: String,
                     status: Int, statusName: String, at: Double, kind: String = "moving", location: String? = nil,
                     courier: String? = nil, phone: String? = nil, courierStatus: Int? = nil, note: String? = nil,
                     address: DeliveryAddress? = nil) -> Customer {
            var s = ShipInfo(state: "exported", pay: "cod")
            s.vtpCode = code; s.vtpFee = 32_000; s.vtpCod = price; s.vtpGoods = price
            s.vtpStatus = status; s.vtpStatusName = statusName; s.vtpStatusAt = at; s.vtpKind = kind
            s.vtpLocation = location; s.vtpCourier = courier; s.vtpCourierPhone = phone; s.vtpCourierStatus = courierStatus
            s.vtpNote = note; s.exportedAt = ms(24, 8, 20)
            var it = OrderItem(id: group + "-1", comment: "Mã \(price / 1000) chốt ạ", price: price, ts: date(10, 25, h, 10),
                               printed: true, delivered: false, shipping: true, sessionId: "s-toi", groupId: group,
                               code: "\(price / 1000)")
            it.ship = s
            return customer(handle, name, [it], address: address)
        }
        store.customers.insert(contentsOf: [
            shipped("minhthu.hn", "Minh Thư", "vt1", 450_000, 19, code: "158884054041", status: 500,
                    statusName: "Giao bưu tá đi phát", at: ms(25, 18, 42), location: "Bưu cục Ba Đình - Hà Nội",
                    courier: "Trần Văn Bình", phone: "0905123812", courierStatus: 500,
                    address: DeliveryAddress(receiver: "Minh Thư", phone: "0987 654 321", street: "12 Phan Đình Phùng",
                                             region: "Phường Ba Đình, TP. Hà Nội", note: "Gọi trước khi giao")),
            shipped("thuha.store", "Thu Hà", "vt2", 320_000, 18, code: "158884054107", status: 300,
                    statusName: "Đóng bảng kê đi", at: ms(25, 16, 5), location: "Trung tâm khai thác Đà Nẵng"),
            shipped("quynh.ng", "Quỳnh Nguyễn", "vt3", 280_000, 17, code: "158884054215", status: 104,
                    statusName: "Giao bưu tá đi nhận", at: ms(25, 15, 30), location: "Bưu cục Hải Châu - Đà Nẵng",
                    courier: "Lê Thị Hạnh", phone: "0912345678", courierStatus: 104),
            shipped("anhthu.dn", "Anh Thư", "vt4", 390_000, 16, code: "158884053988", status: 506,
                    statusName: "Khách vắng nhà", at: ms(25, 11, 20), kind: "attention", location: "Bưu cục Sơn Trà - Đà Nẵng",
                    courier: "Nguyễn Hữu Phước", phone: "0935777210", courierStatus: 500,
                    note: "Gọi 2 lần không nghe máy, hẹn giao lại ngày mai"),
            shipped("hoaivy.97", "Hoài Vy", "vt5", 210_000, 15, code: "158884053874", status: 400,
                    statusName: "Nhận bảng kê đến", at: ms(25, 9, 45), location: "Bưu cục Thủ Đức - TP. Hồ Chí Minh"),
            shipped("baongoc", "Bảo Ngọc", "vt6", 260_000, 14, code: "158884053702", status: 200,
                    statusName: "Nhận từ bưu tá - Bưu cục gốc", at: ms(25, 8, 50), location: "Bưu cục Hải Châu - Đà Nẵng"),
        ], at: 0)
    }

    private static func item(_ id: String, _ code: String, _ price: Int, _ ts: Date, group: String,
                             session: String? = nil, printed: Bool = false, delivered: Bool = false, shipping: Bool = false) -> OrderItem {
        OrderItem(id: id, comment: code, price: price, ts: ts, printed: printed, delivered: delivered,
                  shipping: shipping, sessionId: session, groupId: group)
    }

    /// Đơn gồm `count` sản phẩm có tổng đúng `total`.
    private static func order(_ prefix: String, count: Int, total: Int, ts: Date, delivered: Bool) -> [OrderItem] {
        let each = total / count
        return (0..<count).map { i in
            let price = i == 0 ? total - each * (count - 1) : each
            return item("\(prefix)-\(i)", "\(price / 1000)", price, ts, group: prefix, printed: delivered, delivered: delivered)
        }
    }

    private static func customer(_ handle: String, _ name: String, _ items: [OrderItem], address: DeliveryAddress? = nil) -> Customer {
        Customer(id: handle, uniqueId: handle, userId: "", nickname: name, items: items, address: address)
    }

    private static func seed(store: Store, fillToday: Bool) {
        let evening = LiveSession(id: "s-toi", tiktok: "shophoahong.live", start: date(10, 25, 19, 30), end: nil, commentCount: 214)
        let noon = LiveSession(id: "s-trua", tiktok: "shophoahong.live", start: date(10, 25, 12, 0), end: date(10, 25, 13, 40), commentCount: 96)
        let kho = LiveSession(id: "s-kho", tiktok: "khohanglinh", start: date(10, 23, 19, 0), end: date(10, 23, 20, 0))
        store.sessions = [evening, noon, kho]
        store.accounts = [
            TikTokAccount(id: "shophoahong.live", uniqueId: "shophoahong.live", displayName: "Shop Hoa Hồng"),
            TikTokAccount(id: "khohanglinh", uniqueId: "khohanglinh", displayName: "Kho Hàng Linh"),
        ]
        store.activeAccountId = "shophoahong.live"
        func comment(_ id: String, _ handle: String, _ name: String, _ text: String, _ h: Int, _ m: Int) -> LiveComment {
            LiveComment(id: id, uniqueId: handle, userId: "", nickname: name, text: text, ts: date(10, 25, h, m),
                        price: PriceParser.parse(text), sessionId: "s-toi")
        }
        // Mới nhất trước, như thứ tự lưu thật.
        store.comments = [
            comment("c6", "ngocanh_hue", "Ngọc Anh", "Xinh quá shop ơi", 20, 42),
            comment("c5", "linh.nguyen98", "Linh Nguyễn", "Chốt 120 với 180 nữa ạ", 20, 40),
            comment("c4", "thaovy.ht", "Thảo Vy", "Shop ship Huế mấy ngày vậy ạ", 20, 38),
            comment("c3", "linh.nguyen98", "Linh Nguyễn", "Mã 150 chốt nha shop ơi", 20, 36),
            comment("c2", "hoatran_shop", "Hoa Trần", "Mã 280 chốt ạ", 20, 15),
            comment("c1", "kimchi.shop", "Kim Chi", "Mã 130 giá sao shop ơi", 19, 58),
        ]

        func linhItem(_ id: String, _ code: String, _ price: Int, _ text: String, _ commentId: String) -> OrderItem {
            OrderItem(id: id, comment: text, price: price, ts: date(10, 25, 20, 42), sessionId: "s-toi", groupId: "o25",
                      code: code, commentId: commentId)
        }
        var linh: [OrderItem] = [
            linhItem("l1", "150", 150_000, "Mã 150 chốt nha shop ơi", "c3"),
            linhItem("l2", "120", 120_000, "Chốt 120 với 180 nữa ạ", "c5"),
            linhItem("l3", "180", 180_000, "Chốt 120 với 180 nữa ạ", "c5"),
        ]
        linh += order("l21", count: 4, total: 620_000, ts: date(10, 21, 19, 30), delivered: true)
        linh += order("l18", count: 2, total: 310_000, ts: date(10, 18, 20, 15), delivered: true)
        linh += order("l14", count: 5, total: 780_000, ts: date(10, 14, 21, 0), delivered: true)
        for i in 0..<8 {
            linh += order("lx\(i)", count: 1, total: i < 7 ? 160_000 : 170_000, ts: date(9, 20 - i, 20, 0), delivered: true)
        }

        var mai = [item("m1", "170", 170_000, date(10, 25, 13, 20), group: "m25", session: "s-trua", printed: true),
                   item("m2", "170b", 170_000, date(10, 25, 13, 20), group: "m25", session: "s-trua", printed: true)]
        for i in 0..<6 {
            mai += order("mx\(i)", count: 1, total: i < 5 ? 260_000 : 280_000, ts: date(9, 21 - i, 19, 0), delivered: true)
        }

        var customers: [Customer] = [
            customer("linh.nguyen98", "Linh Nguyễn", linh, address: DeliveryAddress(
                receiver: "Linh Nguyễn", phone: "0905 123 456", street: "25 Lê Lợi",
                region: "Phường Bến Nghé, Quận 1, TP. Hồ Chí Minh", note: "Giao giờ hành chính, gọi trước khi giao")),
            customer("hoatran_shop", "Hoa Trần", [item("h1", "280", 280_000, date(10, 25, 20, 15), group: "h25", session: "s-toi")]),
            customer("maipham.97", "Mai Phạm", mai),
            customer("thaovy.ht", "Thảo Vy", order("t", count: 1, total: 215_000, ts: date(10, 24, 21, 5), delivered: true)
                + (0..<3).flatMap { order("tx\($0)", count: 1, total: 215_000, ts: date(9, 10 + $0, 21, 0), delivered: true) }),
            customer("ngocanh_hue", "Ngọc Anh", order("n", count: 1, total: 240_000, ts: date(10, 24, 20, 30), delivered: true)
                + (0..<8).flatMap { order("nx\($0)", count: 1, total: 237_500, ts: date(9, 5 + $0, 20, 0), delivered: true) }),
            customer("bichngoc.mua", "Bích Ngọc", order("b", count: 1, total: 220_000, ts: date(10, 23, 20, 0), delivered: true)
                + (0..<2).flatMap { order("bx\($0)", count: 1, total: 210_000, ts: date(9, 15 + $0, 20, 0), delivered: true) }),
        ]

        // Ảnh kiểm tra giao diện với nhãn mua hàng và hai cảnh báo cùng bật.
        customers[0].chotDao = true
        customers[1].chotDao = true
        customers[1].bom = true
        if screen == "customers" {
            // Tên dài và món thiếu giá vẫn cần chừa chỗ cho tiền, số đơn và đủ ba nhãn.
            customers[2].nickname = "Nguyễn Thị Hoàng Mai Phạm"
            customers[2].items[0].price = 0
            customers[2].label = "big"
            customers[2].chotDao = true
            customers[2].bom = true
        }

        // Khách cũ để đủ 128 khách.
        for i in 0..<122 {
            customers.append(customer("khach\(i)", "Khách \(i + 1)",
                                      order("old\(i)", count: 1, total: 100_000, ts: date(8, 1 + i % 28, 10, 0), delivered: true)))
        }

        if fillToday {
            var kim: [OrderItem] = [
                item("k1", "190", 190_000, date(10, 25, 19, 58), group: "k25", session: "s-toi"),
                item("k2", "200", 200_000, date(10, 25, 19, 58), group: "k25", session: "s-toi"),
            ]
            // Màn chi tiết phiên trong mẫu ghi Kim Chi là khách cũ.
            if screen == "session" { kim += order("kx", count: 1, total: 100_000, ts: date(9, 1, 20, 0), delivered: true) }
            customers.append(customer("kimchi.shop", "Kim Chi", kim))
            // Đơn hôm nay để đủ 50 đơn, 37 khách, doanh thu 4.860.000; xếp sau 4 đơn trong mẫu.
            // Trạng thái: 12 đơn mới, 31 đã in, 7 đang giao. Phiên tối 31 đơn / 22 khách, phiên trưa 19 đơn / 15 khách.
            for o in 0..<7 { customers.append(customer("moi\(o)", "Khách mới \(o + 1)", [])) } // cùng Hoa Trần, Kim Chi = 9 khách mới
            let target = 4_860_000 - 450_000 - 280_000 - 340_000 - 390_000
            let fillOrders = 46
            for i in 0..<fillOrders {
                let price = i == 0 ? target - (fillOrders - 1) * (target / fillOrders) : target / fillOrders
                let isNew = i < 9
                let isShipping = i >= 39
                var it = item("f\(i)", "\(price / 1000)", price, date(10, 25, 9, i % 60), group: "f\(i)",
                              session: i < 28 ? "s-toi" : "s-trua", printed: !isNew, shipping: isShipping)
                it.delivered = false
                let owner = i < 28 ? i % 19 : 19 + (i - 28) % 14
                let ownerId = owner < 7 ? "moi\(owner)" : "khach\(owner)"
                if let idx = customers.firstIndex(where: { $0.id == ownerId }) {
                    customers[idx].items.append(it)
                }
            }
            // Doanh thu các ngày trong biểu đồ và trong tháng.
            let daily: [(Int, Int)] = [(19, 3_190_000), (20, 4_120_000), (21, 2_590_000), (22, 5_320_000), (23, 3_900_000), (24, 4_120_000)]
            var fillDays: [OrderItem] = []
            for (day, amount) in daily {
                let known = customers.flatMap(\.items).filter { cal.isDate($0.ts, inSameDayAs: date(10, day)) }.reduce(0) { $0 + $1.lineTotal }
                fillDays.append(item("d\(day)", "x", amount - known, date(10, day, 18, 0), group: "d\(day)", printed: true, delivered: true))
            }
            let chartTotal = daily.reduce(0) { $0 + $1.1 } + 4_860_000
            let inOctober = customers.flatMap(\.items).filter { cal.component(.month, from: $0.ts) == 10 && cal.component(.day, from: $0.ts) < 19 }.reduce(0) { $0 + $1.lineTotal }
            fillDays.append(item("d-oct", "x", 68_450_000 - chartTotal - inOctober, date(10, 5, 18, 0), group: "d-oct", printed: true, delivered: true))
            // Tháng trước cùng kỳ: +12%.
            let inSeptember = customers.flatMap(\.items).filter { cal.component(.month, from: $0.ts) == 9 && cal.component(.day, from: $0.ts) <= 25 }.reduce(0) { $0 + $1.lineTotal }
            fillDays.append(item("d-sep", "x", 61_116_000 - inSeptember, date(9, 3, 18, 0), group: "d-sep", printed: true, delivered: true))
            customers.append(customer("khach-tong", "Khách tổng", fillDays))
        }

        store.customers = customers
    }
}
#endif
