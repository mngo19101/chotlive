import SwiftUI

// MARK: - Root

struct RootView: View {
    @EnvironmentObject var client: LiveClient
    @EnvironmentObject var store: Store
    @EnvironmentObject var appearance: Appearance

    var body: some View {
        Group {
            if client.loggedIn {
                MainShell()
            } else {
                LoginView()
            }
        }
        .alert("Thông báo", isPresented: Binding(get: { store.storageWarning != nil },
                                                 set: { if !$0 { store.storageWarning = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.storageWarning ?? "")
        }
        .tint(Theme.orangeDeep)
        .onAppear { appearance.applyToWindows() }
        #if DEBUG
        .onAppear { Demo.prepare(store: store, client: client) }
        #endif
    }
}

struct MainShell: View {
    @EnvironmentObject var client: LiveClient
    @EnvironmentObject var store: Store
    @EnvironmentObject var appearance: Appearance
    @StateObject private var ui = AppUI()

    var body: some View {
        ZStack {
            NavigationStack(path: $ui.path) {
                TabsContainer()
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(for: Route.self) { route in
                        destination(route)
                            .navigationBarBackButtonHidden(true)
                    }
            }
            SheetLayer(ui: ui)
        }
        // Đổi màu chủ đạo thì dựng lại các màn để mọi chỗ lấy màu mới; trang đang mở (ui.path) vẫn giữ.
        .id(appearance.accent)
        .environmentObject(ui)
        .alert("Thông báo", isPresented: Binding(get: { ui.alert != nil }, set: { if !$0 { ui.alert = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(ui.alert ?? "")
        }
        .alert("Không thể theo dõi live", isPresented: Binding(get: { client.accessNotice != nil },
                                                               set: { if !$0 { client.accessNotice = nil } })) {
            Button("Đã hiểu", role: .cancel) {}
        } message: {
            Text(client.accessNotice ?? "")
        }
        .alert(ui.confirm?.title ?? "", isPresented: Binding(get: { ui.confirm != nil }, set: { if !$0 { ui.confirm = nil } }),
               presenting: ui.confirm) { item in
            Button(item.cancel, role: .cancel) {}
            Button(item.action, role: item.destructive ? ButtonRole.destructive : nil) { item.run() }
        } message: { item in
            Text(item.message)
        }
        .onReceive(NotificationCenter.default.publisher(for: .openSupportChat)) { _ in
            ui.tab = .me
            ui.path = NavigationPath()
            ui.push(.help)
        }
        .onReceive(client.$liveState.dropFirst()) { state in
            // Server mới tự ghi phiên; chỉ server bản cũ mới cần máy tự ghi.
            guard !isDemo, !client.serverSupportsSync else { return }
            store.syncLive(state: state, username: client.liveUsername)
        }
        .onAppear {
            if !isDemo && !client.serverSupportsSync && client.liveState == "connected" {
                store.syncLive(state: "connected", username: client.liveUsername)
            }
            #if DEBUG
            Demo.show(ui: ui)
            #endif
        }
    }

    private var isDemo: Bool {
        #if DEBUG
        return Demo.isActive
        #else
        return false
        #endif
    }

    @ViewBuilder
    private func destination(_ route: Route) -> some View {
        switch route {
        case .session(let id): SessionDetailView(sessionId: id)
        case .order(let id): OrderDetailView(orderId: id)
        case .orderEdit(let id): OrderEditView(orderId: id)
        case .orderCreate: OrderCreateView()
        case .orderComments(let id): OrderCommentsView(orderId: id)
        case .customer(let id): CustomerDetailView(customerId: id)
        case .addressEdit(let id): AddressEditView(customerId: id)
        case .printer: PrinterView()
        case .keywords: KeywordsView()
        case .notifications: NotificationsView()
        case .help: SupportChatView()
        case .appearance: AppearanceView()
        case .vtp: VtpConnectView()
        case .vtpDraft: VtpConnectView(focusDraft: true)
        case .trash: TrashView()
        case .salesMonth(let month): SalesMonthView(month: month)
        case .salesDay(let day): SalesDayView(day: day)
        }
    }
}

struct TabsContainer: View {
    @EnvironmentObject var ui: AppUI
    @State private var mounted: Set<AppTab> = [.sales]

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                tab(.sales) { DashboardView() }
                tab(.comments) { LiveView() }
                tab(.customers) { CustomersView() }
                tab(.orders) { OrdersView() }
                tab(.me) { SettingsView() }
            }
            TabBar(selection: $ui.tab)
        }
        .background(Theme.bg.ignoresSafeArea())
        .ignoresSafeArea(.container, edges: .bottom)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .onAppear { mounted.insert(ui.tab) }
        .onChange(of: ui.tab) { mounted.insert($0) }
    }

    @ViewBuilder
    private func tab<V: View>(_ t: AppTab, @ViewBuilder _ content: () -> V) -> some View {
        if mounted.contains(t) || ui.tab == t {
            content()
                .opacity(ui.tab == t ? 1 : 0)
                .allowsHitTesting(ui.tab == t)
        }
    }
}

/// Thanh tab theo mẫu, nhãn một dòng.
/// Khoảng trống giữa các nhãn bằng nhau và bằng lề hai bên (chia theo bề rộng chữ, không chia cột đều).
/// Nhãn "Tài khoản" (thay "Tôi") dài ngang các nhãn khác nên biểu tượng cũng gần cách đều.
struct TabBar: View {
    @Binding var selection: AppTab

    var body: some View {
        EvenGapLayout {
            ForEach(AppTab.allCases, id: \.self) { t in
                let active = selection == t
                Button { selection = t } label: {
                    // Máy có thanh vuốt home: chữ cách thanh vuốt ~14pt, đáy biểu tượng ~34pt.
                    VStack(spacing: 4.6) {
                        // Bề rộng tab theo chữ, không theo biểu tượng.
                        Icon(name: t.icon, size: 21.85, color: active ? Theme.accent : Theme.muted)
                            .frame(width: 0)
                        T(t.title, 11.4, .semibold, active ? Theme.accent : Theme.muted)
                            .multilineTextAlignment(.center)
                            .lineSpacing(0.5)
                            .fixedSize()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 4.5)
        .frame(height: 64.5)
        // Chừa 17pt (máy có thanh vuốt home 34pt) để nhãn cách thanh vuốt ~14pt.
        .padding(.bottom, max(Metrics.safeBottom - 17, 0))
        .background(
            Theme.tabBar
                .overlay(Rectangle().fill(Theme.line).frame(height: 1), alignment: .top)
                .ignoresSafeArea(.container, edges: .bottom)
        )
    }
}

/// Xếp các tab sao cho khe giữa các nhãn bằng nhau và bằng lề hai bên.
/// Mỗi tab được giao cả nửa khe hai bên, nên bấm vào khe vẫn trúng tab gần nhất (không có chỗ chết).
struct EvenGapLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.map { $0.sizeThatFits(.unspecified) }
        let width = proposal.width ?? ideal.reduce(0) { $0 + $1.width }
        let height = proposal.height ?? (ideal.map(\.height).max() ?? 0)
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widths = subviews.map { $0.sizeThatFits(.unspecified).width }
        let gap = max((bounds.width - widths.reduce(0, +)) / CGFloat(subviews.count + 1), 0)
        var x = bounds.minX + gap
        for (view, w) in zip(subviews, widths) {
            let slot = ProposedViewSize(width: w + gap, height: bounds.height)
            view.place(at: CGPoint(x: x + w / 2, y: bounds.midY), anchor: .center, proposal: slot)
            x += w + gap
        }
    }
}

// MARK: - Đăng nhập

struct LoginView: View {
    private enum Mode { case login, register }

    @EnvironmentObject var client: LiveClient
    @State private var mode = Mode.login
    @State private var server = AppConfig.builtInServer ?? UserDefaults.standard.string(forKey: AuthStorage.serverKey) ?? ""
    @State private var user = ""
    @State private var pass = ""
    @State private var confirm = ""
    @State private var busy = false
    @State private var error: String?
    @State private var showConnectionTest = false

    private var isRegister: Bool { mode == .register }

    private var canSubmit: Bool {
        !busy && !server.isEmpty && !user.isEmpty && !pass.isEmpty && (!isRegister || !confirm.isEmpty)
    }

    private var buttonTitle: String {
        if busy { return isRegister ? "Đang tạo tài khoản..." : "Đang đăng nhập..." }
        return isRegister ? "Tạo tài khoản" : "Đăng nhập"
    }

    var body: some View {
        GeometryReader { geo in
            ScrollView(showsIndicators: false) {
                VStack(spacing: Metrics.gap) {
                    header.padding(.bottom, 6)
                    modeSwitch
                    fields
                    if let error {
                        T(error, 13, .medium, Theme.red)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    PrimaryButton(title: buttonTitle, enabled: canSubmit, action: submit)
                    T(isRegister ? "Mật khẩu từ \(AppConfig.minPasswordLength) ký tự trở lên."
                                 : "Quên mật khẩu? Liên hệ quản trị viên ChốtLive để được đặt lại.",
                      12, .medium, Theme.muted)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Button { showConnectionTest = true } label: {
                        T("Kiểm tra kết nối", 13, .bold, Theme.orange)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(server.isEmpty)
                }
                .padding(.horizontal, Metrics.gutter)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Theme.bg.ignoresSafeArea())
        .sheet(isPresented: $showConnectionTest) { ConnectionTestView(server: server) }
        #if DEBUG
        .onAppear { if Demo.screen == "register" { mode = .register } }
        #endif
    }

    private var header: some View {
        VStack(spacing: 12) {
            T("CL", 26, .heavy, Theme.ink, track: -0.5)
                .frame(width: 68, height: 68)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.orange))
                .onAccent()
            VStack(spacing: 3) {
                T("ChốtLive", 28, .heavy, Theme.ink, track: -0.5)
                T(isRegister ? "Tạo tài khoản để bắt đầu chốt đơn" : "Chốt đơn TikTok Live, in tem tức thì", 14, .medium, Theme.muted)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var modeSwitch: some View {
        HStack(spacing: 4) {
            modeButton("Đăng nhập", .login)
            modeButton("Đăng ký", .register)
        }
        .padding(4)
        .background(Capsule().fill(Theme.card).overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1)))
    }

    private func modeButton(_ title: String, _ target: Mode) -> some View {
        let selected = mode == target
        return Button {
            mode = target
            error = nil
            confirm = ""
        } label: {
            T(title, 14, .bold, selected ? Theme.ink : Theme.muted)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(Capsule().fill(selected ? Theme.orange : Color.clear))
                .onAccent(selected)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Bản phát hành đã gắn sẵn địa chỉ server nên người dùng không phải biết tới.
            if AppConfig.builtInServer == nil {
                LabeledField(label: "Địa chỉ máy chủ", placeholder: "https://ten-mien-cua-ban.vn",
                             text: $server, keyboard: .URL, capitalize: false)
            }
            LabeledField(label: "Tên tài khoản", placeholder: "Tên tài khoản", text: $user, capitalize: false,
                         contentType: .username)
            PasswordField(label: "Mật khẩu", text: $pass, contentType: isRegister ? .newPassword : .password)
            if isRegister {
                PasswordField(label: "Nhập lại mật khẩu", text: $confirm, contentType: .newPassword)
            }
        }
        .padding(16)
        .cardStyle(24)
    }

    private func submit() {
        if isRegister {
            if pass.count < AppConfig.minPasswordLength {
                error = "Mật khẩu phải có ít nhất \(AppConfig.minPasswordLength) ký tự."
                return
            }
            if pass != confirm {
                error = "Mật khẩu nhập lại không khớp."
                return
            }
        }
        busy = true
        error = nil
        Task {
            do {
                if isRegister {
                    try await client.register(server: server, user: user, password: pass, confirmPassword: confirm)
                } else {
                    try await client.login(server: server, user: user, password: pass)
                }
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }
}

// MARK: - Doanh số

struct DashboardView: View {
    @EnvironmentObject var client: LiveClient
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: AppUI
    /// 7 hoặc 30 ngày; 0 là xem theo tháng (`monthsShown` tháng gần nhất).
    @State private var days = 7
    /// Cột đang được chạm; nil nghĩa là cột hôm nay (tháng này).
    @State private var pickedBar: Int?

    private static let monthsShown = 6

    private var cal: Calendar { Calendar.current }
    private var today: Date { Clock.now }
    private var revenueToday: Int { store.revenue(on: today) }

    private var deltaYesterday: Int? {
        guard let y = cal.date(byAdding: .day, value: -1, to: today) else { return nil }
        let prev = store.revenue(on: y)
        guard prev > 0 else { return nil }
        return Int(((Double(revenueToday) - Double(prev)) / Double(prev) * 100).rounded())
    }

    private var monthNumber: Int { cal.component(.month, from: today) }
    private var previousMonthDate: Date { cal.date(byAdding: .month, value: -1, to: today) ?? today }
    private var revenueMonth: Int { store.revenue(monthOf: today, throughDay: 31) }

    /// So với cùng số ngày của tháng trước, để giữa tháng không bị so lệch.
    private var deltaMonth: Int? {
        let prev = store.revenue(monthOf: previousMonthDate, throughDay: cal.component(.day, from: today))
        guard prev > 0 else { return nil }
        return Int(((Double(revenueMonth) - Double(prev)) / Double(prev) * 100).rounded())
    }

    private var newCustomersToday: Int { store.customers.filter(\.isNewToday).count }

    private var series: [(Date, Int)] {
        days == 0 ? store.monthlyRevenues(months: Self.monthsShown, through: today)
                  : store.dailyRevenues(days: days, through: today)
    }

    private func openMonth(_ month: Date) {
        ui.push(.salesMonth(monthStart(month)))
    }

    var body: some View {
        GeometryReader { geo in
            ScrollView(showsIndicators: false) {
                VStack(spacing: Metrics.gap) {
                    PageHeader(subtitle: "\(longWeekday(today)), \(fullDate(today))", title: "Doanh số") {
                        if client.liveState == "connected" { livePill }
                    }
                    hero
                    HStack(spacing: 12) {
                        customersTile
                            .frame(width: (Metrics.screenWidth - 2 * Metrics.gutter - 12) * 0.417)
                        monthTile
                    }
                    .frame(height: 131)
                    // Thẻ biểu đồ kéo dài vừa khít tới thanh tab như trong mẫu.
                    chartCard.frame(height: max(300, geo.size.height - 372.5))
                }
                .padding(.horizontal, Metrics.gutter)
                .padding(.top, 2)
                .padding(.bottom, 2)
            }
        }
        .background(Theme.bg)
    }

    private var livePill: some View {
        HStack(spacing: 8) {
            Circle().fill(Theme.live).frame(width: 8, height: 8)
            T("Đang live", 13, .bold).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, 13)
        .frame(height: 36)
        .background(Capsule().fill(Theme.card).overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1)))
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 0) {
            T("Doanh thu hôm nay", 14, .semibold)
            T(money(revenueToday), 40, .heavy, Theme.ink, track: -1.5)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.top, 2)
            HStack(spacing: 8) {
                if let delta = deltaYesterday {
                    HStack(spacing: 4) {
                        Icon(name: delta >= 0 ? .chevronUp : .chevronDown, size: 14, weight: 2.6,
                             color: delta >= 0 ? Theme.greenBright : Theme.live)
                        T("\(delta >= 0 ? "+" : "")\(delta)%", 13, .semibold, delta >= 0 ? Theme.greenBright : Theme.live)
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 23)
                    .background(Capsule().fill(Color(hex: 0x0D1015)))
                    T("so với hôm qua", 13, .semibold)
                } else {
                    T("Chưa có dữ liệu hôm qua", 13, .semibold).frame(height: 23)
                }
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 22)
        .padding(.top, 20)
        .padding(.bottom, 21)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.orange))
        .onAccent()
    }

    private var customersTile: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Icon(name: .users, size: 14, color: Theme.muted)
                T("Khách hôm\nnay", 13, .medium, Theme.muted).lineSpacing(0).fixedSize()
            }
            T("\(store.customersToday().count)", 30, .heavy, Theme.ink, track: -1).padding(.top, 8)
            T("\(newCustomersToday) khách mới", 12, .semibold, Theme.accent).padding(.top, 4)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 17)
        .padding(.top, 17)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .cardStyle(20)
    }

    /// Chạm thẻ là mở trang Doanh thu theo tháng (xem được các tháng trước).
    private var monthTile: some View {
        Button { openMonth(today) } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 9) {
                    Icon(name: .calendar, size: 16, color: Theme.muted)
                    T("Doanh thu tháng \(monthNumber)", 13, .medium, Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    Icon(name: .chevronRight, size: 12, weight: 2.8, color: Theme.accent)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Theme.peachSoft))
                }
                T(money(revenueMonth), 24, .heavy, Theme.ink, track: -0.8)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.top, 10)
                monthDelta.padding(.top, 4)
                Spacer(minLength: 0)
            }
            .padding(.leading, 17)
            .padding(.trailing, 12)
            .padding(.top, 15)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .cardStyle(20)
        }
        .buttonStyle(.plain)
    }

    /// Ghi rõ khoảng ngày đang so ("1–4/11"): trước đây chỉ ghi "tháng 11" nên khi đầu tháng 11 không bán
    /// lại hiện "Chưa có dữ liệu tháng 11" dù cuối tháng 11 có bán.
    @ViewBuilder
    private var monthDelta: some View {
        let prevMonth = cal.component(.month, from: previousMonthDate)
        let prevDays = cal.range(of: .day, in: .month, for: previousMonthDate)?.count ?? 30
        let end = min(cal.component(.day, from: today), prevDays)
        let span = end <= 1 ? "1/\(prevMonth)" : "1–\(end)/\(prevMonth)"
        if let delta = deltaMonth {
            T("\(delta >= 0 ? "+" : "")\(delta)% so với \(span)", 12, .semibold, delta >= 0 ? Theme.green : Theme.red)
                .lineLimit(1).minimumScaleFactor(0.8)
        } else {
            let wholePrev = store.revenue(monthOf: previousMonthDate, throughDay: 31)
            T(wholePrev > 0 ? "Cả tháng \(prevMonth): \(compactMoney(wholePrev))" : "Tháng \(prevMonth) chưa có doanh thu",
              12, .semibold, Theme.muted)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private var chartCard: some View {
        VStack(spacing: 0) {
            HStack {
                T("Doanh thu", 15, .bold).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                HStack(spacing: 0) {
                    segment("7 ngày", value: 7)
                    segment("30 ngày", value: 30)
                    segment("Tháng", value: 0)
                }
                .padding(3)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Theme.track))
            }
            Spacer(minLength: 16)
            let data = series
            BarChart(data: data, labelEveryBar: days != 30, monthly: days == 0, selected: $pickedBar,
                     onOpen: days == 0 ? { (i: Int) in openMonth(data[i].0) } : nil)
                .frame(height: 170)
            Spacer(minLength: 10)
            if days == 0, !data.isEmpty {
                let picked = data[min(pickedBar ?? data.count - 1, data.count - 1)].0
                Button { openMonth(picked) } label: {
                    HStack(spacing: 4) {
                        T("Xem chi tiết tháng \(cal.component(.month, from: picked))", 12, .bold, Theme.accent)
                        Icon(name: .chevronRight, size: 12, weight: 2.8, color: Theme.accent)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                T("Chạm vào cột bất kỳ để xem doanh thu ngày đó", 12, .medium, Theme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
            }
            Spacer(minLength: 12)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .frame(maxHeight: .infinity)
        .cardStyle(24)
    }

    private func segment(_ title: String, value: Int) -> some View {
        Button { days = value; pickedBar = nil } label: {
            T(title, 12, days == value ? .bold : .semibold, days == value ? Theme.ink : Theme.muted)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 11)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(days == value ? Theme.orange : Color.clear))
                .onAccent(days == value)
        }
        .buttonStyle(.plain)
    }
}

/// Biểu đồ cột: 2 vạch đứt, trục đáy, cột hôm nay màu cam kèm số tiền.
struct BarChart: View {
    let data: [(Date, Int)]
    let labelEveryBar: Bool
    /// Mỗi cột là một tháng (ngày đầu tháng): nhãn "T11" thay cho thứ trong tuần.
    var monthly = false
    /// Hiện nhãn dạng "1/12" kể cả khi `labelEveryBar == true` (dùng cho khoảng ngày tự chọn 2–8 ngày).
    var shortDateAxis = false
    @Binding var selected: Int?
    /// Chạm lại cột đang chọn thì gọi hàm này (mở trang của tháng đó).
    var onOpen: ((Int) -> Void)? = nil

    private let labelArea: CGFloat = 23
    private let plotTopInset: CGFloat = 25

    var body: some View {
        GeometryReader { geo in
            let plot = geo.size.height - labelArea - plotTopInset
            let baseline = plotTopInset + plot
            let maxValue = max(data.map(\.1).max() ?? 0, 1)
            let barInset: CGFloat = data.count > 10 ? 0 : 1
            let column = (geo.size.width - 2 * barInset) / CGFloat(max(data.count, 1))
            let barWidth = data.count > 10 ? max(column - 3, 2) : min(29, column - 8)

            ZStack(alignment: .topLeading) {
                gridLine(y: plotTopInset, width: geo.size.width)
                gridLine(y: plotTopInset + plot / 2, width: geo.size.width)
                Rectangle().fill(Theme.line).frame(height: 1).offset(y: baseline)

                let clampedSel = min(selected ?? data.count - 1, max(data.count - 1, 0))
                ForEach(Array(data.enumerated()), id: \.offset) { index, item in
                    let isToday = index == data.count - 1
                    let isSelected = index == clampedSel
                    let height = max(CGFloat(item.1) / CGFloat(maxValue) * plot * 0.95, 3)
                    let centerX = barInset + column * (CGFloat(index) + 0.5)

                    RoundedRectangle(cornerRadius: data.count > 10 ? 3 : 7, style: .continuous)
                        .fill(isSelected ? Theme.orangeDeep : Theme.bar)
                        .frame(width: barWidth, height: height)
                        .position(x: centerX, y: baseline - height / 2)

                    if isSelected && (item.1 > 0 || !isToday) {
                        // Ở chế độ 30 ngày không đủ chỗ cho nhãn ngày, nên ghi kèm ngày vào số tiền.
                        let text = item.1 > 0 ? compactMoney(item.1) : "0"
                        T(labelEveryBar ? text : "\(shortDate(item.0)) · \(text)", 12, .bold, Theme.accent)
                            .lineLimit(1)
                            .fixedSize()
                            .position(x: min(max(centerX, valueEdge), geo.size.width - valueEdge),
                                      y: baseline - height - 12)
                    }

                    if labelEveryBar || index % 5 == 4 || isToday {
                        T(axisLabel(item.0), labelEveryBar && data.count <= 8 ? 12 : 10,
                          isSelected ? .bold : .medium, isSelected ? Theme.ink : Theme.muted)
                            .lineLimit(1)
                            .fixedSize()
                            .position(x: centerX, y: baseline + 16)
                    }

                    // Vùng chạm cả cột (kể cả cột rỗng hay quá thấp).
                    Color.clear
                        .frame(width: column, height: geo.size.height)
                        .contentShape(Rectangle())
                        .position(x: centerX, y: geo.size.height / 2)
                        .onTapGesture {
                            if let onOpen, index == (selected ?? data.count - 1) {
                                onOpen(index)
                            } else {
                                selected = index
                            }
                        }
                }
            }
        }
    }

    /// Nửa bề rộng nhãn số tiền, để nhãn ở cột sát mép không bị cắt.
    private var valueEdge: CGFloat { !labelEveryBar ? 45 : (monthly || shortDateAxis) ? 28 : 20 }

    private func axisLabel(_ d: Date) -> String {
        if monthly { return "T\(Calendar.current.component(.month, from: d))" }
        if shortDateAxis { return shortDate(d) }
        return labelEveryBar ? weekdayLabel(d) : shortDate(d)
    }

    private func gridLine(y: CGFloat, width: CGFloat) -> some View {
        Path { p in
            p.move(to: CGPoint(x: 0, y: y))
            p.addLine(to: CGPoint(x: width, y: y))
        }
        .stroke(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
    }
}

// MARK: - Khách hàng

struct CustomersView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: AppUI
    @State private var search = ""
    @State private var filter = 0 // 0 tất cả, 1 mới hôm nay, 2 mua nhiều

    private var list: [Customer] {
        var l = store.customers.sorted { $0.lastTs > $1.lastTs }
        switch filter {
        case 1: l = l.filter(\.isNewToday)
        case 2: l = l.filter(\.isBigSpender).sorted { $0.total > $1.total }
        default: break
        }
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty { l = l.filter { $0.matchesName(q) } }
        return l
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: Metrics.gap) {
                PageHeader(subtitle: "\(store.customers.count) khách · \(store.customers.filter(\.isNewToday).count) khách mới hôm nay",
                           title: "Khách hàng") { EmptyView() }
                SearchField(text: $search)
                // 3 chip vừa một hàng: không cần cuộn ngang (lề âm làm trang kéo ngang được).
                HStack(spacing: 8) {
                    Chip(title: "Tất cả", selected: filter == 0) { filter = 0 }
                    Chip(title: "Mới hôm nay", selected: filter == 1) { filter = 1 }
                    Chip(title: "Mua nhiều", selected: filter == 2) { filter = 2 }
                    Spacer(minLength: 0)
                }

                if list.isEmpty {
                    T("Chưa có khách. Bấm nút in trên một bình luận để lưu khách.", 13, .medium, Theme.muted)
                        .multilineTextAlignment(.center)
                        .padding(.top, 30)
                }
                LazyVStack(spacing: 8.5) {
                    ForEach(list) { c in
                        Button { ui.push(.customer(c.id)) } label: { row(c) }.buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, Metrics.gutter)
            .padding(.top, 2)
            .padding(.bottom, 16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.bg)
    }

    private func row(_ c: Customer) -> some View {
        let unpriced = c.items.filter { $0.price <= 0 }.count
        let label: CustomerLabel? = c.manualLabel ?? (c.isBigSpender ? .big : c.isNewToday ? .new : nil)
        let hasBadges = label != nil || c.isChotDao || c.isBom
        return HStack(spacing: 12) {
            Avatar(text: c.initials, seed: c.id)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    T(c.displayName, 15, .bold).lineLimit(1).minimumScaleFactor(0.85)
                    Spacer(minLength: 0)
                    T(money(c.total), 15, .heavy).lineLimit(1).fixedSize()
                }
                HStack(spacing: 6) {
                    // Khách có món chưa có giá: nhắc đỏ thay cho @tài khoản · ngày mua.
                    if unpriced > 0 {
                        HStack(spacing: 4) {
                            Icon(name: .tag, size: 12, weight: 2.3, color: Theme.red)
                            T("\(unpriced) món chưa có giá", 11.5, .bold, Theme.red).lineLimit(1)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Theme.redSoft))
                    } else {
                        HStack(spacing: 0) {
                            if !c.uniqueId.isEmpty {
                                T("@\(c.uniqueId)", 12, .medium, Theme.muted).lineLimit(1)
                                T(" · ", 12, .medium, Theme.muted).fixedSize()
                            }
                            let last = c.lastTs
                            let whenText = Clock.isToday(last) ? "\(timeText(last)) hôm nay" : relativeDay(last)
                            T(whenText, 12, .medium, Theme.muted).lineLimit(1).fixedSize()
                        }
                    }
                    Spacer(minLength: 0)
                    T("\(store.orders(of: c).count) đơn", 12, .medium, Theme.muted).lineLimit(1).fixedSize()
                }
                if hasBadges {
                    ViewThatFits(in: .horizontal) {
                        listBadges(c, label: label, size: 11, pad: 8)
                        listBadges(c, label: label, size: 10, pad: 4)
                    }
                }
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
        .frame(minHeight: 69)
        .cardStyle(18)
        // Viền đỏ dày như thẻ bình luận chưa có giá trên live.
        .overlay {
            if unpriced > 0 {
                RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.red, lineWidth: 2)
            }
        }
        .contentShape(Rectangle())
    }

    // Riêng danh sách dùng nền nhạt, giữ cảnh báo đậm trên màn hình live.
    private func listBadges(_ c: Customer, label: CustomerLabel?, size: CGFloat, pad: CGFloat) -> some View {
        HStack(spacing: 5) {
            if let label {
                CustomerBadges(label: label, bom: false, fontSize: size, height: 20, hPad: pad)
            }
            if c.isChotDao {
                Badge(text: "Chốt dạo", color: .dynamic(0x994800, 0xFFBC70), fill: .dynamic(0xFFE9C7, 0x402711),
                      fontSize: size, height: 20, hPad: pad)
            }
            if c.isBom {
                Badge(text: "Bom hàng", color: Theme.red, fill: Theme.redSoft, fontSize: size, height: 20, hPad: pad)
            }
        }
        .fixedSize()
    }
}

struct CustomerDetailView: View {
    let customerId: String
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: AppUI
    /// Các dòng đang mở trong lịch sử mua hàng (id của `DayGroup`).
    @State private var openDays: Set<String> = []
    /// Các dòng đang tick ô vuông để gộp đơn (id của `DayGroup`).
    @State private var pickedDays: Set<String> = []

    var body: some View {
        SubPage(title: "Hồ sơ khách hàng") {
            if let c = store.customers.first(where: { $0.id == customerId }) {
                let orders = store.orders(of: c)
                let groups = dayGroups(orders)
                ScrollView(showsIndicators: false) {
                    VStack(spacing: Metrics.gap) {
                        profileCard(c, orderCount: orders.count)
                        addressCard(c)
                        historyCard(orders, groups)
                    }
                    .padding(.horizontal, Metrics.gutter)
                    .padding(.bottom, 16)
                }
                // Thanh Gộp đơn nổi ở dưới; danh sách tự chừa chỗ để dòng cuối không bị che.
                .safeAreaInset(edge: .bottom) {
                    let picked = pickedOrders(groups)
                    if !picked.isEmpty {
                        mergeBar(picked)
                            .padding(.horizontal, Metrics.gutter - 4)
                            .padding(.bottom, 8)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            } else {
                Spacer()
                T("Khách không còn tồn tại", 14, .medium, Theme.muted)
                Spacer()
            }
        }
    }

    /// Nhãn phân loại và hai cảnh báo bật tắt độc lập.
    private func labelMenu(_ c: Customer) -> some View {
        Menu {
            Section("Nhãn khách") {
                menuRow(c.autoLabel.map { "Tự động · \($0.text)" } ?? "Tự động", on: c.manualLabel == nil) {
                    store.setLabel(nil, customerId: c.id)
                }
                ForEach(CustomerLabel.allCases) { l in
                    menuRow(l.text, on: c.manualLabel == l) { store.setLabel(l, customerId: c.id) }
                }
            }
            Section("Hiện cảnh báo cạnh tên khi khách bình luận") {
                menuRow("Chốt dạo", on: c.isChotDao) { store.setChotDao(!c.isChotDao, customerId: c.id) }
                menuRow("Bom hàng", on: c.isBom) { store.setBom(!c.isBom, customerId: c.id) }
            }
        } label: {
            HStack(spacing: 4) {
                if c.isChotDao {
                    ChotDaoBadge()
                } else if c.shownLabel == nil && !c.isBom {
                    Badge(text: "Gắn nhãn", color: Theme.muted, fill: Theme.field)
                } else {
                    CustomerBadges(label: c.shownLabel, bom: c.isBom)
                }
                Icon(name: .chevronDown, size: 11, weight: 2.6, color: Theme.muted)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func menuRow(_ text: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if on { Label(text, systemImage: "checkmark") } else { Text(text) }
        }
    }

    private func profileCard(_ c: Customer, orderCount: Int) -> some View {
        VStack(spacing: 13) {
            HStack(spacing: 13) {
                Avatar(text: c.initials, size: 56, fontSize: 19, seed: c.id)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) {
                        T(c.displayName, 18, .bold).lineLimit(1).minimumScaleFactor(0.8)
                        labelMenu(c).fixedSize()
                    }
                    .padding(.vertical, -8)
                    if c.isChotDao && (c.shownLabel != nil || c.isBom) {
                        CustomerBadges(label: c.shownLabel, bom: c.isBom)
                    }
                    T("@" + c.uniqueId, 13, .medium, Theme.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            HairLine()
            HStack(spacing: 0) {
                summary(money(c.total), "Tổng chi tiêu")
                Rectangle().fill(Theme.line).frame(width: 1, height: 36)
                summary("\(orderCount)", "Số đơn")
                Rectangle().fill(Theme.line).frame(width: 1, height: 36)
                summary(shortDate(c.lastTs), "Mua gần nhất")
            }
        }
        .padding(.horizontal, 17)
        .padding(.top, 18)
        .padding(.bottom, 17)
        .cardStyle(20)
    }

    private func summary(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            T(value, 16, .heavy, Theme.ink, track: -0.3).lineLimit(1).minimumScaleFactor(0.7)
            T(label, 11, .medium, Theme.muted).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    private func addressCard(_ c: Customer) -> some View {
        let a = c.address ?? DeliveryAddress()
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Icon(name: .pin, size: 17, color: Theme.accent)
                T("Địa chỉ nhận hàng", 15, .bold).lineLimit(1)
                Spacer(minLength: 4)
                Button { ui.push(.addressEdit(c.id)) } label: {
                    HStack(spacing: 6) {
                        Icon(name: .pencil, size: 13, weight: 2.3)
                        T("Sửa", 13, .bold)
                    }
                    .padding(.horizontal, 15)
                    .frame(height: 35)
                    .background(Capsule().fill(Theme.field))
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 7)
            addressRow("Người nhận", a.receiver.isEmpty ? c.nickname : a.receiver)
            HairLine()
            addressRow("Số điện thoại", a.phone)
            HairLine()
            addressRow("Địa chỉ", a.street)
            HairLine()
            addressRow("Phường / Quận\n/ Tỉnh", a.region)
            HairLine()
            addressRow("Ghi chú giao", a.note)
        }
        .padding(.horizontal, 17)
        .padding(.top, 15)
        .padding(.bottom, 7)
        .cardStyle(20)
    }

    private func addressRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            T(label, 13, .medium, Theme.muted).frame(width: 100, alignment: .leading)
            T(value.isEmpty ? "Chưa có" : value, 14, .semibold, value.isEmpty ? Theme.faint : Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 10)
    }

    /// Một dòng của Lịch sử mua hàng: các đơn của khách trong một ngày (mỗi đơn đứng riêng),
    /// hoặc một đơn đã gộp từ nhiều ngày (dòng "T2 30/11 + T3 1/12").
    private struct DayGroup: Identifiable {
        let id: String
        /// Các ngày của dòng, mới nhất trước. Dòng ngày thường chỉ có một ngày.
        let days: [Date]
        let orders: [Order]
        var day: Date { days[0] }
        var merged: Bool { days.count > 1 }
        var total: Int { orders.reduce(0) { $0 + $1.total } }
        var lastTs: Date { orders.map(\.lastTs).max() ?? day }
    }

    private func dayGroups(_ orders: [Order]) -> [DayGroup] {
        let cal = Calendar.current
        var rows: [DayGroup] = []
        var plain: [Order] = []
        for o in orders {
            let days = Set(o.items.map { cal.startOfDay(for: $0.ts) })
            if o.key.hasPrefix(Store.mergePrefix) && days.count > 1 {
                rows.append(DayGroup(id: o.id, days: days.sorted(by: >), orders: [o]))
            } else {
                plain.append(o)
            }
        }
        rows += Dictionary(grouping: plain) { cal.startOfDay(for: $0.lastTs) }
            .map { day, list in
                DayGroup(id: "day-\(Int(day.timeIntervalSince1970))", days: [day], orders: list.sorted { $0.lastTs > $1.lastTs })
            }
        return rows.sorted { ($0.day, $0.lastTs) > ($1.day, $1.lastTs) }
    }

    /// "T2 30/11 + T3 1/12"; từ 3 ngày: "30/11 → 2/12 · 3 ngày".
    private func rowTitle(_ g: DayGroup) -> String {
        let asc = g.days.reversed()
        if asc.count <= 2 {
            return asc.map { "\(weekdayLabel($0)) \(shortDate($0))" }.joined(separator: " + ")
        }
        return "\(shortDate(asc.first ?? g.day)) → \(shortDate(g.day)) · \(asc.count) ngày"
    }

    private func rowTitleText(_ g: DayGroup) -> some View {
        T(rowTitle(g), 15, .heavy, Theme.ink, track: -0.4)
            .lineLimit(1)
            .minimumScaleFactor(g.merged ? 0.7 : 1)
            .fixedSize(horizontal: !g.merged, vertical: false)
    }

    /// Đơn chưa gửi trong dòng: chỉ những đơn này gộp được (đơn đã gửi đi thì gói hàng và tiền thu hộ đã chốt).
    private func pendingIn(_ g: DayGroup) -> [Order] {
        g.orders.filter(Store.canRegroup)
    }

    private func pickedOrders(_ groups: [DayGroup]) -> [Order] {
        groups.filter { pickedDays.contains($0.id) }.flatMap { pendingIn($0) }
    }

    /// Các món mua trong một ngày.
    private struct DaySlice: Identifiable {
        let day: Date
        let items: [OrderItem]
        var id: Date { day }
        var products: Int { items.reduce(0) { $0 + max($1.qty, 1) } }
        var total: Int { items.reduce(0) { $0 + $1.lineTotal } }
    }

    /// Món của các đơn chia theo ngày mua, ngày cũ trước.
    private func itemsByDay(_ orders: [Order]) -> [DaySlice] {
        let cal = Calendar.current
        return Dictionary(grouping: orders.flatMap(\.items)) { cal.startOfDay(for: $0.ts) }
            .map { DaySlice(day: $0.key, items: $0.value.sorted { $0.ts < $1.ts }) }
            .sorted { $0.day < $1.day }
    }

    /// Thanh nổi khi tick ngày: tổng tiền, số đơn, số sản phẩm và nút Gộp (từ 2 đơn) / Duyệt đơn (1 đơn).
    private func mergeBar(_ picked: [Order]) -> some View {
        let total = picked.reduce(0) { $0 + $1.total }
        let products = picked.reduce(0) { $0 + $1.productCount }
        let days = itemsByDay(picked).count
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                T(money(total), 19, .heavy, .white, track: -0.3).lineLimit(1).minimumScaleFactor(0.8)
                T("\(days) ngày · \(picked.count) đơn · \(products) sản phẩm", 12.5, .medium, Color(hex: 0xC9CED8))
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            Button {
                withAnimation(.easeOut(duration: 0.2)) { pickedDays = [] }
            } label: {
                T("Bỏ chọn", 12.5, .bold, Color(hex: 0xC9CED8)).padding(.horizontal, 4).frame(height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button {
                if picked.count >= 2 {
                    confirmMerge(picked)
                } else if let only = picked.first {
                    // Một đơn thì không có gì để gộp: mở bảng Duyệt đơn của đơn đó.
                    pickedDays = []
                    ui.present(dim: 0.42) { ShipReviewSheet(orderId: only.id, preselect: [only.id]) }
                }
            } label: {
                T(picked.count >= 2 ? "Gộp ›" : "Duyệt đơn ›", 15, .bold, .white)
                    .padding(.horizontal, 18)
                    .frame(height: 44)
                    .background(Capsule().fill(Theme.accent))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(hex: 0x14181F)))
        .shadow(color: Color.black.opacity(0.25), radius: 14, x: 0, y: 8)
    }

    /// Hỏi lại một lần rồi gộp thật thành 1 đơn: từng ngày bao nhiêu sản phẩm, bao nhiêu tiền, tổng chung.
    private func confirmMerge(_ picked: [Order]) {
        let byDay = itemsByDay(picked)
        let products = picked.reduce(0) { $0 + $1.productCount }
        let total = picked.reduce(0) { $0 + $1.total }
        var lines = byDay.map { "\(weekdayLabel($0.day)) \(shortDate($0.day)) · \($0.products) sp · \(money($0.total))" }
        lines.append("Tổng \(products) sản phẩm · \(money(total))")
        var message = lines.joined(separator: "\n") + "\n\nGửi chung 1 vận đơn, tiền thu hộ cộng lại."
        let states = Set(picked.map { Vtp.state($0) })
        if states.contains(.ready) && states.count > 1 {
            message += " Đơn gộp vào Chờ gửi theo cài đặt đã duyệt."
        }
        if picked.contains(where: { ($0.ship?.draftCode ?? "").isEmpty == false }) {
            message += "\nNháp Viettel Post của khách sẽ cần đẩy lại theo đơn mới."
        }
        let missing = picked.reduce(0) { $0 + $1.unpricedCount }
        if missing > 0 {
            message += "\nCòn \(missing) món chưa có giá, tổng tiền chưa đủ."
        }
        let title = byDay.count >= 2 ? "Gộp \(byDay.count) ngày thành 1 đơn?" : "Gộp \(picked.count) đơn thành 1 đơn?"
        let store = self.store, ui = self.ui
        ui.confirm = ConfirmItem(title: title, message: message, action: "Gộp", destructive: false) {
            guard let merged = store.mergeOrders(picked) else {
                ui.notify("Chưa gộp được: có đơn vừa được gửi đi hoặc đã đổi. Mở lại hồ sơ khách rồi thử lại.")
                return
            }
            withAnimation(.easeOut(duration: 0.2)) {
                pickedDays = []
                openDays.insert(merged)
            }
            ui.notify("Đã gộp thành 1 đơn · \(products) sản phẩm · \(money(total)).")
        }
    }

    /// Tách đơn đã gộp về từng ngày như trước khi gộp.
    private func confirmSplit(_ o: Order) {
        let byDay = itemsByDay([o])
        let lines = byDay.map { "\(weekdayLabel($0.day)) \(shortDate($0.day)) · \($0.products) sp · \(money($0.total))" }
        let store = self.store, ui = self.ui
        ui.confirm = ConfirmItem(title: "Tách lại theo ngày?",
                                 message: "Đơn \(money(o.total)) chia lại thành \(byDay.count) đơn:\n" + lines.joined(separator: "\n"),
                                 action: "Tách", destructive: false) {
            if store.splitByDay(o) {
                ui.notify("Đã tách lại thành \(byDay.count) đơn theo ngày.")
            } else {
                ui.notify("Chưa tách được: đơn đã gửi đi hoặc đã có vận đơn.")
            }
        }
    }

    private func historyCard(_ orders: [Order], _ groups: [DayGroup]) -> some View {
        let dayCount = Set(groups.flatMap(\.days)).count
        return VStack(spacing: 0) {
            HStack {
                T("Lịch sử mua hàng", 15, .bold)
                Spacer()
                T("\(orders.count) đơn · \(dayCount) ngày", 12, .medium, Theme.muted)
            }
            .padding(.bottom, 5)
            let unpricedOrders = orders.filter { $0.unpricedCount > 0 }.count
            if unpricedOrders > 0 {
                HStack(spacing: 6) {
                    Icon(name: .tag, size: 14, weight: 2.3, color: Theme.red)
                    T("\(unpricedOrders) đơn có món chưa có giá", 12.5, .bold, Theme.red).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.redSoft))
                .padding(.top, 4)
                .padding(.bottom, 6)
            }
            ForEach(Array(groups.enumerated()), id: \.element.id) { index, g in
                if index > 0 { HairLine() }
                dayHeader(g)
                if openDays.contains(g.id) {
                    VStack(spacing: 8) {
                        ForEach(g.orders) { o in orderBox(o) }
                        if g.merged, let o = g.orders.first, Store.canRegroup(o) {
                            HStack {
                                Spacer()
                                Button { confirmSplit(o) } label: {
                                    T("Tách lại theo ngày", 12.5, .bold, Theme.accentDeep)
                                        .padding(.horizontal, 12)
                                        .frame(height: 32)
                                        .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.4), lineWidth: 1.5))
                                        .contentShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.bottom, 10)
                }
            }
        }
        .padding(.horizontal, 17)
        .padding(.top, 15)
        .padding(.bottom, 8)
        .cardStyle(20)
    }

    /// Một dòng: ô vuông để chọn gộp, phần còn lại ấn để mở / đóng các đơn của dòng đó.
    private func dayHeader(_ g: DayGroup) -> some View {
        let open = openDays.contains(g.id)
        let canPick = !pendingIn(g).isEmpty
        let picked = canPick && pickedDays.contains(g.id)
        let products = g.orders.reduce(0) { $0 + $1.productCount }
        let today = g.days.contains { Clock.isToday($0) }
        let unpriced = g.orders.contains { $0.unpricedCount > 0 }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Button {
                    withAnimation(.easeOut(duration: 0.2)) {
                        if picked { pickedDays.remove(g.id) } else { pickedDays.insert(g.id) }
                    }
                } label: {
                    PickBox(on: picked, enabled: canPick)
                        .padding(.trailing, 10)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canPick)
                Button {
                    withAnimation(.easeOut(duration: 0.2)) {
                        if open { openDays.remove(g.id) } else { openDays.insert(g.id) }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Icon(name: open ? .chevronDown : .chevronRight, size: 14, weight: 2.6, color: open ? Theme.accentDeep : Theme.muted)
                            .frame(width: 16)
                        // Ngày luôn đọc đủ; chật thì bỏ "· hôm nay" thay vì cắt thành "T3 1… · hôm…".
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) {
                                rowTitleText(g)
                                if today && !g.merged {
                                    T("· hôm nay", 12, .medium, Theme.muted).lineLimit(1).fixedSize()
                                }
                            }
                            rowTitleText(g)
                        }
                        .layoutPriority(1)
                        Spacer(minLength: 4)
                        // Dòng đã gộp luôn là 1 đơn: chỉ ghi số sản phẩm để ngày gộp đủ chỗ.
                        Badge(text: g.merged ? "\(products) sp" : "\(g.orders.count) đơn · \(products) sp",
                              color: Theme.accentDeep, fill: Theme.peachSoft)
                            .fixedSize()
                        T(money(g.total), 14, .heavy, unpriced ? Theme.red : Theme.ink).lineLimit(1).fixedSize()
                    }
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if g.merged {
                HStack(spacing: 6) {
                    Badge(text: "Đã gộp", color: Theme.green, fill: Theme.greenSoft)
                    if today { T("· hôm nay", 11.5, .medium, Theme.muted).lineLimit(1) }
                }
                .padding(.leading, 32)
                .padding(.top, -6)
                .padding(.bottom, 8)
            }
            // Có đơn chưa có giá: tiền của dòng chưa đủ.
            if unpriced {
                HStack(spacing: 5) {
                    Icon(name: .tag, size: 12, weight: 2.3, color: Theme.red)
                    T("Đơn chưa có giá · tổng chưa đủ", 11.5, .bold, Theme.red).lineLimit(1)
                }
                .padding(.leading, 32)
                .padding(.top, -6)
                .padding(.bottom, 8)
            }
            // Đang chọn gộp: nói rõ vì sao dòng này không tick được.
            if !canPick && !pickedDays.isEmpty {
                T("Đã gửi đi, không gộp được", 11.5, .bold, Theme.gomInk)
                    .padding(.leading, 32)
                    .padding(.top, -6)
                    .padding(.bottom, 8)
            }
        }
        // Vạch đỏ sát mép thẻ để lướt là thấy ngày nào có đơn chưa có giá.
        .overlay(alignment: .leading) {
            if unpriced {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(Theme.red)
                    .frame(width: 4)
                    .padding(.vertical, 8)
                    .offset(x: -17)
            }
        }
    }

    /// Một đơn: ấn vào mở chi tiết đơn. Đơn có món chưa có giá: viền đỏ, dưới có Xoá món / Nhập giá
    /// (nút nằm ngoài vùng ấn mở đơn để ấn riêng được).
    private func orderBox(_ o: Order) -> some View {
        let unpriced = o.unpricedCount
        return VStack(alignment: .leading, spacing: 0) {
            Button { ui.push(.order(o.id)) } label: { orderContent(o).contentShape(Rectangle()) }
                .buttonStyle(.plain)
            if unpriced > 0 { noPriceBar(o, count: unpriced) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .cardStyle(14, fill: Theme.field)
        .overlay {
            if unpriced > 0 {
                RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.red, lineWidth: 2)
            }
        }
        .padding(.leading, 24)
    }

    /// "Chưa có giá   Xoá món  Nhập giá" dưới đơn báo đỏ, giống dòng món chưa có giá ở chi tiết đơn.
    private func noPriceBar(_ o: Order, count: Int) -> some View {
        HStack(spacing: 6) {
            Icon(name: .tag, size: 13, weight: 2.3, color: Theme.red)
            T(count > 1 ? "\(count) món chưa có giá" : "Chưa có giá", 12, .bold, Theme.red)
                .lineLimit(1).minimumScaleFactor(0.85)
            Spacer(minLength: 6)
            // Nhiều món thiếu giá thì xoá từng món trong Sửa hàng & tiền, ở đây chỉ xoá khi có một món.
            if count == 1, let it = o.items.first(where: { $0.price <= 0 }) {
                Button { removeItem(it, of: o) } label: {
                    T("Xoá món", 12.5, .bold, Theme.muted)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(Capsule().fill(Theme.card))
                        .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            Button { ui.push(.orderEdit(o.id)) } label: {
                T("Nhập giá", 12.5, .bold, Theme.red)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(Capsule().fill(Theme.redSoft))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 8)
        .overlay(alignment: .top) {
            DashLine().stroke(Theme.red.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [4, 3])).frame(height: 1)
        }
        .padding(.top, 8)
    }

    /// Bỏ món chưa có giá khỏi đơn (vào Thùng rác), như nút "Xoá món" ở chi tiết đơn.
    private func removeItem(_ it: OrderItem, of o: Order) {
        if let code = VtpTrack.code(o), o.status != .delivered {
            ui.notify("Đơn đang có vận đơn \(VtpTrack.pretty(code)), tiền thu hộ đã gửi Viettel Post. Huỷ vận đơn trước rồi mới bỏ món.")
            return
        }
        let last = o.items.count <= 1
        let store = self.store
        ui.confirm = ConfirmItem(title: "Bỏ món “\(it.productLabel)” khỏi đơn?",
                                 message: (last ? "Đây là món duy nhất của đơn nên đơn cũng bị xoá."
                                    : "Chỉ bỏ món này. \(o.items.count - 1) món còn lại của đơn giữ nguyên.")
                                    + " Lỡ tay thì khôi phục ở Tôi › Thùng rác.",
                                 action: "Bỏ món") {
            store.deleteItem(customerId: o.customer.id, itemId: it.id)
        }
    }

    /// Phiên, giờ, trạng thái và các món. Đơn có món từ nhiều ngày (đã gộp) thì chia mục theo ngày mua.
    private func orderContent(_ o: Order) -> some View {
        let byDay = itemsByDay([o])
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                T(sessionTitle(o), 14, .bold).lineLimit(1)
                if byDay.count <= 1 {
                    T(timeText(o.lastTs), 12, .medium, Theme.muted).fixedSize()
                }
                Spacer(minLength: 4)
                if VtpTrack.isReturned(o) {
                    Badge(text: "Hoàn về", color: Theme.red, fill: Theme.redSoft)
                } else {
                    StatusBadge(status: o.status)
                }
            }
            if byDay.count > 1 {
                ForEach(byDay) { d in
                    if d.day != byDay.first?.day {
                        Rectangle().fill(Theme.line).frame(height: 1).padding(.top, 2)
                    }
                    HStack(spacing: 6) {
                        T("\(weekdayLabel(d.day)) \(shortDate(d.day))", 12.5, .heavy, Theme.accentDeep)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Theme.card))
                            .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.3), lineWidth: 1))
                        T(timeText(d.items.first?.ts ?? d.day), 12, .medium, Theme.muted).fixedSize()
                        Spacer(minLength: 4)
                        T("\(d.products) sp · \(money(d.total))", 12.5, .bold, Theme.muted).lineLimit(1).fixedSize()
                    }
                    ForEach(d.items) { it in itemLine(it) }
                }
            } else {
                ForEach(o.items) { it in itemLine(it) }
            }
            if o.items.count > 1 {
                HStack {
                    T(byDay.count > 1 ? "Tổng \(o.productCount) sản phẩm" : "Tổng", 13, .medium, Theme.muted)
                    Spacer()
                    T(money(o.total), 14, .heavy).lineLimit(1).fixedSize()
                }
                .padding(.top, 2)
            }
        }
    }

    /// Món chưa có giá chữ đỏ.
    private func itemLine(_ it: OrderItem) -> some View {
        let missing = it.price <= 0
        return HStack(spacing: 6) {
            T(it.productLabel, 13, .semibold, missing ? Theme.red : Theme.ink).lineLimit(1)
            T("× \(max(it.qty, 1))", 12, .medium, missing ? Theme.red.opacity(0.8) : Theme.muted).fixedSize()
            Spacer(minLength: 4)
            T(money(it.lineTotal), 13, .semibold, missing ? Theme.red : Theme.ink).lineLimit(1).fixedSize()
        }
    }

    /// "Phiên tối" theo phiên live của đơn; đơn tạo tay không thuộc phiên nào.
    private func sessionTitle(_ o: Order) -> String {
        guard let sid = o.items.compactMap(\.sessionId).first,
              let s = store.sessions.first(where: { $0.id == sid }) else { return "Đơn tạo tay" }
        return s.title
    }
}
