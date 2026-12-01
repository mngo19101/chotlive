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
    @State private var days = 7
    /// Cột đang được chạm; nil nghĩa là cột hôm nay.
    @State private var pickedBar: Int?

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
        store.dailyRevenues(days: days, through: today)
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

    private var monthTile: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Icon(name: .calendar, size: 16, color: Theme.muted)
                T("Doanh thu tháng \(monthNumber)", 13, .medium, Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
            }
            T(money(revenueMonth), 24, .heavy, Theme.ink, track: -0.8)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.top, 13)
            monthDelta.padding(.top, 4)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 17)
        .padding(.top, 17)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .cardStyle(20)
    }

    @ViewBuilder
    private var monthDelta: some View {
        let prevMonth = cal.component(.month, from: previousMonthDate)
        if let delta = deltaMonth {
            T("\(delta >= 0 ? "+" : "")\(delta)% so với tháng \(prevMonth)", 12, .semibold, delta >= 0 ? Theme.green : Theme.red)
                .lineLimit(1).minimumScaleFactor(0.8)
        } else {
            T("Chưa có dữ liệu tháng \(prevMonth)", 12, .semibold, Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private var chartCard: some View {
        VStack(spacing: 0) {
            HStack {
                T("Doanh thu theo ngày", 15, .bold).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                HStack(spacing: 0) {
                    segment("7 ngày", value: 7)
                    segment("30 ngày", value: 30)
                }
                .padding(3)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Theme.track))
            }
            Spacer(minLength: 16)
            BarChart(data: series, labelEveryBar: days == 7, selected: $pickedBar).frame(height: 170)
            Spacer(minLength: 10)
            T("Chạm vào cột bất kỳ để xem doanh thu ngày đó", 12, .medium, Theme.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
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
                .padding(.horizontal, 13)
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
    @Binding var selected: Int?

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

                ForEach(Array(data.enumerated()), id: \.offset) { index, item in
                    let isToday = index == data.count - 1
                    let isSelected = index == (selected ?? data.count - 1)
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
                            .position(x: min(max(centerX, labelEveryBar ? 20 : 45), geo.size.width - (labelEveryBar ? 20 : 45)),
                                      y: baseline - height - 12)
                    }

                    if labelEveryBar || index % 5 == 4 || isToday {
                        T(labelEveryBar ? weekdayLabel(item.0) : shortDate(item.0), labelEveryBar ? 12 : 10,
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
                        .onTapGesture { selected = index }
                }
            }
        }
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
        HStack(spacing: 12) {
            Avatar(text: c.initials, seed: c.id)
            // Hai dòng tách riêng: dòng @tài khoản được chạy dài xuống dưới cột tiền như trong mẫu.
            VStack(spacing: 4) {
                HStack(spacing: 0) {
                    T(c.displayName, 15, .bold).lineLimit(1).minimumScaleFactor(0.85).offset(y: 1)
                    // Danh sách giữ cách cũ (không hiện "Khách cũ" tự tính), nhãn chọn tay thì luôn hiện.
                    let label: CustomerLabel? = c.manualLabel ?? (c.isBigSpender ? .big : c.isNewToday ? .new : nil)
                    if label != nil || c.isBom {
                        CustomerBadges(label: label, bom: c.isBom).padding(.leading, 7)
                    }
                    Spacer(minLength: 2)
                    T(money(c.total), 14, .heavy).lineLimit(1).fixedSize()
                }
                HStack(spacing: 6) {
                    T("@\(c.uniqueId) · \(relativeDay(c.lastTs))", 12, .medium, Theme.muted).lineLimit(1)
                    Spacer(minLength: 0)
                    T("\(store.orders(of: c).count) đơn", 12, .medium, Theme.muted).lineLimit(1).fixedSize()
                }
            }
        }
        .padding(.horizontal, 15)
        .frame(height: 69)
        .cardStyle(18)
        .contentShape(Rectangle())
    }
}

struct CustomerDetailView: View {
    let customerId: String
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: AppUI
    /// Các ngày đang mở trong lịch sử mua hàng (đầu ngày).
    @State private var openDays: Set<Date> = []
    /// Các ngày đang tick ô vuông để gộp đơn (đầu ngày).
    @State private var pickedDays: Set<Date> = []

    var body: some View {
        SubPage(title: "Hồ sơ khách hàng") {
            if let c = store.customers.first(where: { $0.id == customerId }) {
                let orders = store.orders(of: c)
                let groups = dayGroups(orders)
                ScrollView(showsIndicators: false) {
                    VStack(spacing: Metrics.gap) {
                        profileCard(c, orderCount: orders.count)
                        labelCard(c)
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
                        mergeBar(picked, days: groups.filter { pickedDays.contains($0.day) && !pendingIn($0).isEmpty }.count)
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

    /// Chọn nhãn tay (thắng nhãn tự tính) và đánh dấu Bom hàng.
    private func labelCard(_ c: Customer) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                T("Nhãn khách", 16, .bold)
                Spacer(minLength: 8)
                T(c.manualLabel == nil ? "Tự động theo lịch sử mua" : "Đang chọn tay", 12, .medium, Theme.muted).lineLimit(1)
            }
            HStack(spacing: 6) {
                labelChip("Tự động", on: c.manualLabel == nil) { store.setLabel(nil, customerId: c.id) }
                ForEach(CustomerLabel.allCases) { l in
                    labelChip(l.text, on: c.manualLabel == l) { store.setLabel(l, customerId: c.id) }
                }
            }
            HairLine()
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    T("Bom hàng", 15, .bold, c.isBom ? Theme.red : Theme.ink)
                    T("Hiện nhãn đỏ “Bom hàng” cạnh tên khi khách bình luận", 12, .medium, Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Toggle("", isOn: Binding(get: { c.isBom }, set: { store.setBom($0, customerId: c.id) }))
                    .labelsHidden()
                    .tint(CustomerBadges.bomFill)
            }
        }
        .padding(.horizontal, 17)
        .padding(.vertical, 16)
        .cardStyle(20)
    }

    private func labelChip(_ text: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            T(text, 13, .bold, on ? Theme.card : Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background(Capsule().fill(on ? Theme.ink : Theme.field))
                .overlay(Capsule().strokeBorder(on ? Color.clear : Theme.line, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func profileCard(_ c: Customer, orderCount: Int) -> some View {
        VStack(spacing: 13) {
            HStack(spacing: 13) {
                Avatar(text: c.initials, size: 56, fontSize: 19, seed: c.id)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) {
                        T(c.displayName, 18, .bold).lineLimit(1).minimumScaleFactor(0.8)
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

    /// Các đơn của khách trong một ngày. Mỗi đơn vẫn đứng riêng, không gộp.
    private struct DayGroup: Identifiable {
        let day: Date
        let orders: [Order]
        var id: Date { day }
        var total: Int { orders.reduce(0) { $0 + $1.total } }
    }

    private func dayGroups(_ orders: [Order]) -> [DayGroup] {
        let cal = Calendar.current
        return Dictionary(grouping: orders) { cal.startOfDay(for: $0.lastTs) }
            .map { day, list in DayGroup(day: day, orders: list.sorted { $0.lastTs > $1.lastTs }) }
            .sorted { $0.day > $1.day }
    }

    /// Đơn chưa gửi trong ngày: chỉ những đơn này gộp được (đơn đã gửi đi thì gói hàng và tiền thu hộ đã chốt).
    private func pendingIn(_ g: DayGroup) -> [Order] {
        g.orders.filter { Vtp.state($0).isPending }
    }

    private func pickedOrders(_ groups: [DayGroup]) -> [Order] {
        groups.filter { pickedDays.contains($0.day) }.flatMap { pendingIn($0) }
    }

    /// Thanh nổi khi tick ngày: tổng tiền, số đơn, số sản phẩm và nút Gộp đơn (từ 2 ngày) / Duyệt đơn (1 ngày).
    private func mergeBar(_ picked: [Order], days: Int) -> some View {
        let total = picked.reduce(0) { $0 + $1.total }
        let products = picked.reduce(0) { $0 + $1.productCount }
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
                // Mở bảng Duyệt đơn theo đơn mới nhất, tick sẵn đúng các đơn đã chọn: xác nhận là chung một vận đơn.
                guard let focus = picked.max(by: { $0.lastTs < $1.lastTs }) else { return }
                let ids = Set(picked.map(\.id))
                pickedDays = []
                ui.present(dim: 0.42) { ShipReviewSheet(orderId: focus.id, preselect: ids) }
            } label: {
                T(days >= 2 ? "Gộp đơn ›" : "Duyệt đơn ›", 15, .bold, .white)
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

    private func historyCard(_ orders: [Order], _ groups: [DayGroup]) -> some View {
        VStack(spacing: 0) {
            HStack {
                T("Lịch sử mua hàng", 15, .bold)
                Spacer()
                T("\(orders.count) đơn · \(groups.count) ngày", 12, .medium, Theme.muted)
            }
            .padding(.bottom, 5)
            ForEach(Array(groups.enumerated()), id: \.element.id) { index, g in
                if index > 0 { HairLine() }
                dayHeader(g)
                if openDays.contains(g.day) {
                    VStack(spacing: 8) {
                        ForEach(g.orders) { o in
                            Button { ui.push(.order(o.id)) } label: { orderBox(o) }.buttonStyle(.plain)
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

    /// Một dòng ngày: ô vuông để chọn gộp, phần còn lại ấn để mở / đóng các đơn của ngày đó.
    private func dayHeader(_ g: DayGroup) -> some View {
        let open = openDays.contains(g.day)
        let canPick = !pendingIn(g).isEmpty
        let picked = canPick && pickedDays.contains(g.day)
        let products = g.orders.reduce(0) { $0 + $1.productCount }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Button {
                    withAnimation(.easeOut(duration: 0.2)) {
                        if picked { pickedDays.remove(g.day) } else { pickedDays.insert(g.day) }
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
                        if open { openDays.remove(g.day) } else { openDays.insert(g.day) }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Icon(name: open ? .chevronDown : .chevronRight, size: 14, weight: 2.6, color: open ? Theme.accentDeep : Theme.muted)
                            .frame(width: 16)
                        T("\(weekdayLabel(g.day)) \(shortDate(g.day))", 15, .heavy, Theme.ink, track: -0.4).lineLimit(1)
                        if Clock.isToday(g.day) {
                            T("· hôm nay", 12, .medium, Theme.muted).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Badge(text: "\(g.orders.count) đơn · \(products) sp", color: Theme.accentDeep, fill: Theme.peachSoft)
                        T(money(g.total), 14, .heavy).lineLimit(1).fixedSize()
                    }
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            // Đang chọn gộp: nói rõ vì sao ngày này không tick được.
            if !canPick && !pickedDays.isEmpty {
                T("Đã gửi đi, không gộp được", 11.5, .bold, Theme.gomInk)
                    .padding(.leading, 32)
                    .padding(.top, -6)
                    .padding(.bottom, 8)
            }
        }
    }

    /// Một đơn riêng trong ngày: phiên, giờ, trạng thái và các món.
    private func orderBox(_ o: Order) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                T(sessionTitle(o), 14, .bold).lineLimit(1)
                T(timeText(o.lastTs), 12, .medium, Theme.muted).fixedSize()
                Spacer(minLength: 4)
                if VtpTrack.isReturned(o) {
                    Badge(text: "Hoàn về", color: Theme.red, fill: Theme.redSoft)
                } else {
                    StatusBadge(status: o.status)
                }
            }
            ForEach(o.items) { it in
                HStack(spacing: 6) {
                    T(it.productLabel, 13, .semibold).lineLimit(1)
                    T("× \(max(it.qty, 1))", 12, .medium, Theme.muted).fixedSize()
                    Spacer(minLength: 4)
                    T(money(it.lineTotal), 13, .semibold).lineLimit(1).fixedSize()
                }
            }
            if o.items.count > 1 {
                HStack {
                    T("Tổng", 13, .medium, Theme.muted)
                    Spacer()
                    T(money(o.total), 14, .heavy).lineLimit(1).fixedSize()
                }
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .cardStyle(14, fill: Theme.field)
        .padding(.leading, 24)
        .contentShape(Rectangle())
    }

    /// "Phiên tối" theo phiên live của đơn; đơn tạo tay không thuộc phiên nào.
    private func sessionTitle(_ o: Order) -> String {
        guard let sid = o.items.compactMap(\.sessionId).first,
              let s = store.sessions.first(where: { $0.id == sid }) else { return "Đơn tạo tay" }
        return s.title
    }
}
