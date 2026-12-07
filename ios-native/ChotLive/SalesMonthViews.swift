import SwiftUI

/// Trang Doanh thu theo tháng (mở từ thẻ tháng hoặc cột tháng ở tab Doanh số):
/// lùi / tiến từng tháng, chọn nhanh tháng, cả năm hoặc chọn 1 ngày / khoảng ngày bất kỳ (kể cả vắt qua nhiều tháng),
/// xem biểu đồ, chi tiết từng ngày và khách mua nhiều nhất.
struct SalesMonthView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: AppUI
    /// Ngày đầu tháng đang xem. Ở chế độ cả năm thì lấy năm của tháng này.
    @State private var month: Date
    @State private var wholeYear = false
    /// Khoảng ngày người dùng tự chọn từ nút "Chọn ngày"; nil là đang xem theo tháng hoặc cả năm.
    @State private var customRange: DateFilter?
    /// Mở rộng toàn bộ bảng Chi tiết từng ngày khi khoảng chọn dài hơn 31 ngày.
    @State private var showAllDays = false
    /// Cột đang chạm; nil là cột cuối.
    @State private var pickedBar: Int?
    /// Tháng mở trang: luôn lùi được tới đây kể cả khi tháng đó chưa bán gì.
    private let openedAt: Date

    init(month: Date) {
        let m = monthStart(month)
        _month = State(initialValue: m)
        openedAt = m
    }

    private var cal: Calendar { Calendar.current }
    private var today: Date { Clock.now }
    private var todayStart: Date { cal.startOfDay(for: today) }
    private var thisMonth: Date { monthStart(today) }
    private var monthNo: Int { cal.component(.month, from: month) }
    private var year: Int { cal.component(.year, from: month) }
    private var thisYear: Int { cal.component(.year, from: today) }

    /// Tháng xa nhất lùi được: tháng đầu có bán (tối đa 24 tháng trước), hoặc tháng mở trang nếu xa hơn.
    private var earliest: Date {
        let floor = cal.date(byAdding: .month, value: -23, to: thisMonth) ?? thisMonth
        let first = max(min(store.firstSaleMonth ?? thisMonth, thisMonth), floor)
        return min(first, openedAt)
    }

    private var isCurrent: Bool { wholeYear ? year == thisYear : month == thisMonth }

    private var canStepBack: Bool {
        if let r = customRange {
            let floorDay = cal.date(byAdding: .year, value: -5, to: todayStart) ?? earliest
            return cal.startOfDay(for: r.startDay) > floorDay
        }
        return wholeYear ? year > cal.component(.year, from: earliest) : month > earliest
    }

    private var canStepForward: Bool {
        if let r = customRange { return r.canGoNext }
        return !isCurrent
    }

    /// [đầu, cuối) của tháng, năm hoặc khoảng ngày đang xem.
    private var period: (start: Date, end: Date) {
        if let r = customRange {
            let s = cal.startOfDay(for: r.startDay)
            let e = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: r.endDay)) ?? s
            return (s, e)
        }
        if wholeYear {
            let s = yearStart(year)
            return (s, cal.date(byAdding: .year, value: 1, to: s) ?? s)
        }
        return (month, cal.date(byAdding: .month, value: 1, to: month) ?? month)
    }

    private func yearStart(_ y: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: 1, day: 1)) ?? month
    }

    private var endOfToday: Date {
        cal.date(byAdding: .day, value: 1, to: todayStart) ?? today
    }

    // MARK: Khung trang

    var body: some View {
        let summary = store.salesSummary(from: period.start, to: period.end)
        let bars = chartData
        SubPage(title: "Doanh thu theo tháng") {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    stepper
                    chips
                    hero(summary)
                    stats(summary)
                    if customRange?.isSingleDay != true && !bars.isEmpty {
                        chartCard(bars)
                    }
                    if let r = customRange {
                        dailyCard(r)
                    }
                    if summary.top.isEmpty {
                        T(emptyText, 13, .medium, Theme.muted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 18)
                    } else {
                        topCard(summary)
                    }
                }
                .padding(.horizontal, Metrics.gutter)
                .padding(.bottom, 28)
            }
        }
    }

    private var emptyText: String {
        if let r = customRange {
            return r.isSingleDay ? "Ngày \(shortDate(r.startDay)) chưa có đơn nào."
                                 : "Khoảng \(customChipTitle(r)) chưa có đơn nào."
        }
        return wholeYear ? "Năm \(year) chưa có đơn nào." : "Tháng \(monthNo) chưa có đơn nào."
    }

    // MARK: Chọn tháng / khoảng ngày

    private var stepper: some View {
        HStack(spacing: 8) {
            stepButton(.chevronLeft, enabled: canStepBack) { shift(-1) }
            Spacer(minLength: 0)
            Button { openDatePicker() } label: {
                VStack(spacing: 2) {
                    T(stepperTitle, 17, .heavy, Theme.ink, track: -0.3)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    T(periodText, 11, .semibold, Theme.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
            stepButton(.chevronRight, enabled: canStepForward) { shift(1) }
        }
        .padding(.horizontal, 6)
        .frame(height: 56)
        .cardStyle(18)
    }

    private var stepperTitle: String {
        if let r = customRange {
            if r.isSingleDay {
                return "\(weekdayLabel(r.startDay)), \(fullDate(r.startDay))"
            }
            let y1 = cal.component(.year, from: r.startDay)
            let y2 = cal.component(.year, from: r.endDay)
            if y1 == y2 {
                return "\(padDate(r.startDay)) – \(padDate(r.endDay)) · \(String(y2))"
            }
            return "\(fullDate(r.startDay)) – \(fullDate(r.endDay))"
        }
        return wholeYear ? "Năm \(String(year))" : "Tháng \(monthNo) · \(String(year))"
    }

    private var periodText: String {
        if let r = customRange {
            return "\(r.spanDays) ngày đã chọn · chạm để đổi ngày"
        }
        let s = period.start
        let last = isCurrent ? today : (cal.date(byAdding: .day, value: -1, to: period.end) ?? s)
        return "\(shortDate(s)) – \(shortDate(last))" + (isCurrent ? " · đến hôm nay" : "")
    }

    private func padDate(_ d: Date) -> String {
        let c = cal.dateComponents([.day, .month], from: d)
        return String(format: "%02d/%02d", c.day ?? 0, c.month ?? 0)
    }

    private func customChipTitle(_ r: DateFilter) -> String {
        let y1 = cal.component(.year, from: r.startDay)
        let y2 = cal.component(.year, from: r.endDay)
        if r.isSingleDay {
            return y1 == thisYear ? shortDate(r.startDay) : fullDate(r.startDay)
        }
        if y1 == thisYear && y2 == thisYear {
            return "\(shortDate(r.startDay)) – \(shortDate(r.endDay))"
        }
        if y1 == y2 {
            return "\(shortDate(r.startDay)) – \(shortDate(r.endDay))/\(y2 % 100)"
        }
        return "\(shortDate(r.startDay))/\(y1 % 100) – \(shortDate(r.endDay))/\(y2 % 100)"
    }

    private func stepButton(_ icon: IconName, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Icon(name: icon, size: 18, weight: 2.6, color: enabled ? Theme.ink : Theme.faint)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.track))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private func shift(_ step: Int) {
        if let r = customRange {
            let span = r.spanDays
            let raw = r.shifted(step)
            let nextRange: DateFilter
            if step > 0 && cal.startOfDay(for: raw.endDay) > todayStart {
                let e = todayStart
                let s = cal.date(byAdding: .day, value: -(span - 1), to: e) ?? e
                nextRange = span == 1 ? DateFilter.single(e) : DateFilter(preset: .custom, startDay: s, endDay: e)
            } else {
                nextRange = raw
            }
            customRange = nextRange
            month = max(min(monthStart(nextRange.endDay), thisMonth), earliest)
            showAllDays = false
            pickedBar = nil
            return
        }
        let next = cal.date(byAdding: wholeYear ? .year : .month, value: step, to: month) ?? month
        month = min(max(next, earliest), thisMonth)
        pickedBar = nil
    }

    private func select(month m: Date) {
        month = m
        wholeYear = false
        customRange = nil
        showAllDays = false
        pickedBar = nil
    }

    private func openDatePicker() {
        let base: DateFilter
        if let r = customRange {
            base = r
        } else if month == thisMonth {
            base = DateFilter(preset: .custom, startDay: month, endDay: todayStart)
        } else {
            let endM = cal.date(byAdding: .month, value: 1, to: month) ?? month
            let last = cal.date(byAdding: .day, value: -1, to: endM) ?? month
            base = DateFilter(preset: .custom, startDay: month, endDay: last)
        }
        ui.present(dim: 0.9) {
            DateFilterSheet(filter: base, salesMode: true) { picked in
                customRange = picked
                showAllDays = false
                pickedBar = nil
                // Cập nhật tháng nền theo ngày cuối để chip "Cả năm" giữ đúng năm đang xem.
                month = max(min(monthStart(picked.endDay), thisMonth), earliest)
            }
        }
    }

    private var chipMonths: [Date] {
        var out: [Date] = []
        var m = earliest
        while m <= thisMonth {
            out.append(m)
            guard let n = cal.date(byAdding: .month, value: 1, to: m) else { break }
            m = n
        }
        return out
    }

    private func chipTitle(_ m: Date) -> String {
        let y = cal.component(.year, from: m)
        let n = cal.component(.month, from: m)
        return y == thisYear ? "T\(n)" : "T\(n)/\(y % 100)"
    }

    private var chips: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(chipMonths, id: \.self) { m in
                        Chip(title: chipTitle(m), selected: customRange == nil && !wholeYear && m == month) {
                            select(month: m)
                        }
                        .id(m)
                    }
                    Chip(title: "Cả năm \(String(year))", selected: customRange == nil && wholeYear) {
                        customRange = nil
                        showAllDays = false
                        wholeYear = true
                        pickedBar = nil
                    }
                    .id("year")
                    datePickerChip
                        .id("custom")
                }
            }
            .onAppear {
                if customRange != nil {
                    proxy.scrollTo("custom", anchor: .trailing)
                } else {
                    proxy.scrollTo(month, anchor: .center)
                }
            }
            .onChange(of: month) { m in
                if customRange == nil {
                    withAnimation { proxy.scrollTo(m, anchor: .center) }
                }
            }
            .onChange(of: customRange) { r in
                if r != nil {
                    withAnimation { proxy.scrollTo("custom", anchor: .trailing) }
                }
            }
        }
    }

    private var datePickerChip: some View {
        let active = customRange != nil
        let label = customRange.map { customChipTitle($0) } ?? "Chọn ngày"
        return Button { openDatePicker() } label: {
            HStack(spacing: 6) {
                Icon(name: .calendar, size: 13.5, weight: 2.3, color: active ? Theme.ink : Theme.accent)
                T(label, 13, active ? .heavy : .bold, active ? Theme.ink : Theme.accent)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(
                Capsule().fill(active ? Theme.orange : Theme.peachSoft)
                    .overlay(Capsule().strokeBorder(active ? Color.clear : Theme.orange, lineWidth: 1.3))
            )
            .onAccent(active)
        }
        .buttonStyle(.plain)
    }

    // MARK: Tổng tiền

    /// Kỳ để so: khoảng ngày tự chọn so với khoảng liền trước cùng độ dài; tháng đang chạy so với cùng số ngày tháng trước.
    private var comparison: (start: Date, end: Date, name: String) {
        if let r = customRange {
            let span = r.spanDays
            let s = cal.startOfDay(for: r.startDay)
            let prevStart = cal.date(byAdding: .day, value: -span, to: s) ?? s
            let prevLast = cal.date(byAdding: .day, value: -1, to: s) ?? s
            let name = span == 1 ? "ngày \(shortDate(prevStart))"
                                 : "\(span) ngày trước (\(shortDate(prevStart)) – \(shortDate(prevLast)))"
            return (prevStart, s, name)
        }
        if wholeYear {
            let s = yearStart(year - 1)
            if isCurrent {
                let e = cal.date(byAdding: .year, value: -1, to: endOfToday) ?? s
                return (s, e, "cùng kỳ \(String(year - 1))")
            }
            return (s, yearStart(year), "năm \(String(year - 1))")
        }
        let prev = cal.date(byAdding: .month, value: -1, to: month) ?? month
        let prevNo = cal.component(.month, from: prev)
        if isCurrent {
            let prevDays = cal.range(of: .day, in: .month, for: prev)?.count ?? 30
            let n = min(cal.component(.day, from: today), prevDays)
            let e = cal.date(byAdding: .day, value: n, to: prev) ?? prev
            return (prev, e, n <= 1 ? "1/\(prevNo)" : "1–\(n)/\(prevNo)")
        }
        return (prev, month, "tháng \(prevNo)")
    }

    private var heroTitle: String {
        if let r = customRange {
            if r.isSingleDay { return "Doanh thu ngày \(customChipTitle(r))" }
            return r.spanDays > 7 ? "Tổng doanh thu · \(customChipTitle(r)) (\(r.spanDays) ngày)"
                                  : "Tổng doanh thu · \(customChipTitle(r))"
        }
        return wholeYear ? "Tổng doanh thu năm \(String(year))" : "Tổng doanh thu tháng \(monthNo)"
    }

    private func hero(_ s: SalesSummary) -> some View {
        let cmp = comparison
        let before = store.salesSummary(from: cmp.start, to: cmp.end).revenue
        return VStack(alignment: .leading, spacing: 0) {
            T(heroTitle, 14, .semibold).lineLimit(1).minimumScaleFactor(0.8)
            T(money(s.revenue), 36, .heavy, Theme.ink, track: -1.2)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.top, 2)
            HStack(spacing: 8) {
                if before > 0 {
                    let delta = Int(((Double(s.revenue) - Double(before)) / Double(before) * 100).rounded())
                    HStack(spacing: 4) {
                        Icon(name: delta >= 0 ? .chevronUp : .chevronDown, size: 14, weight: 2.6,
                             color: delta >= 0 ? Theme.greenBright : Theme.live)
                        T("\(delta >= 0 ? "+" : "")\(delta)%", 13, .semibold, delta >= 0 ? Theme.greenBright : Theme.live)
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 23)
                    .background(Capsule().fill(Color(hex: 0x0D1015)))
                    T("so với \(cmp.name)", 13, .semibold).lineLimit(1).minimumScaleFactor(0.75)
                } else {
                    T(capitalizedFirst(cmp.name) + " chưa có doanh thu", 13, .semibold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(height: 23)
                }
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 22)
        .padding(.top, 18)
        .padding(.bottom, 19)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.orange))
        .onAccent()
    }

    private func capitalizedFirst(_ s: String) -> String {
        s.prefix(1).uppercased() + String(s.dropFirst())
    }

    private func stats(_ s: SalesSummary) -> some View {
        HStack(spacing: 8) {
            statTile("Đơn chốt", "\(s.orders)")
            statTile("Khách", "\(s.customers)", extra: s.newCustomers > 0 ? "\(s.newCustomers) mới" : nil)
            statTile("TB / ngày bán", s.daysSold > 0 ? compactMoney(s.revenue / s.daysSold) : "0")
        }
    }

    private func statTile(_ label: String, _ value: String, extra: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            T(label, 11, .semibold, Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                T(value, 18, .heavy, Theme.ink, track: -0.4).lineLimit(1).minimumScaleFactor(0.6)
                if let extra { T(extra, 11, .bold, Theme.accent).lineLimit(1).fixedSize() }
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle(16)
    }

    // MARK: Biểu đồ

    private var isMonthlyChart: Bool {
        if let r = customRange { return r.spanDays > 62 }
        return wholeYear
    }

    /// Tháng: từng ngày. Cả năm (hoặc khoảng > 62 ngày): từng tháng. Khoảng ≤ 62 ngày: từng ngày trong khoảng.
    private var chartData: [(Date, Int)] {
        if let r = customRange {
            let clampedEnd = min(cal.startOfDay(for: r.endDay), todayStart)
            let start = cal.startOfDay(for: r.startDay)
            guard clampedEnd >= start else { return [] }
            if r.spanDays > 62 {
                return store.monthlyRevenuesClipped(from: start, through: clampedEnd)
            }
            let span = (cal.dateComponents([.day], from: start, to: clampedEnd).day ?? 0) + 1
            return store.dailyRevenues(days: span, through: clampedEnd)
        }
        if wholeYear {
            if isCurrent { return store.monthlyRevenues(months: cal.component(.month, from: today), through: today) }
            let dec = cal.date(from: DateComponents(year: year, month: 12, day: 1)) ?? month
            return store.monthlyRevenues(months: 12, through: dec)
        }
        if isCurrent { return store.dailyRevenues(days: cal.component(.day, from: today), through: today) }
        let days = cal.range(of: .day, in: .month, for: month)?.count ?? 30
        let last = cal.date(byAdding: .day, value: days - 1, to: month) ?? month
        return store.dailyRevenues(days: days, through: last)
    }

    private func chartCard(_ data: [(Date, Int)]) -> some View {
        let monthly = isMonthlyChart
        let sold = data.filter { $0.1 > 0 }.count
        let best = data.indices.max { data[$0].1 < data[$1].1 }
        let title: String = {
            if let r = customRange { return "Biểu đồ \(customChipTitle(r))" }
            return wholeYear ? "Từng tháng trong năm" : "Từng ngày trong tháng"
        }()
        let subtitle: String = {
            if customRange != nil, !monthly { return "\(sold)/\(data.count) ngày có bán" }
            return monthly ? "\(sold) tháng có bán" : "\(sold) ngày có bán"
        }()
        let everyBar = monthly || data.count <= 8
        return VStack(spacing: 0) {
            HStack {
                T(title, 15, .bold).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                T(subtitle, 12, .semibold, Theme.muted).lineLimit(1).fixedSize()
            }
            BarChart(data: data, labelEveryBar: everyBar, monthly: monthly, shortDateAxis: customRange != nil && !monthly,
                     selected: $pickedBar,
                     onOpen: (wholeYear && customRange == nil) ? { (i: Int) in select(month: data[i].0) } : nil)
                .frame(height: 150)
                .padding(.top, 10)
            if let best, data[best].1 > 0 {
                Button { pickedBar = best } label: {
                    HStack(spacing: 8) {
                        T(monthly ? "Tháng bán cao nhất · Tháng \(cal.component(.month, from: data[best].0))"
                                  : "Ngày bán cao nhất · \(weekdayLabel(data[best].0)) \(shortDate(data[best].0))",
                          12, .semibold, Theme.accent)
                            .lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 6)
                        T(money(data[best].1), 12, .heavy, Theme.accent).lineLimit(1).fixedSize()
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 34)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.peachSoft))
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
            }
            if wholeYear && customRange == nil {
                T("Chạm cột để xem số, chạm lần nữa để mở tháng đó", 12, .medium, Theme.muted)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .padding(.top, 8)
            }
        }
        .padding(14)
        .cardStyle(24)
    }

    // MARK: Chi tiết từng ngày

    private func dailyCard(_ r: DateFilter) -> some View {
        let rows = store.salesDailyRows(from: r.startDay, through: r.endDay)
        let limit = 31
        let shown = showAllDays || rows.count <= limit ? rows : Array(rows.prefix(limit))
        let hiddenCount = rows.count - shown.count
        let heading = rows.count > 10 ? "Chi tiết từng ngày (\(rows.count) ngày)" : "Chi tiết từng ngày"
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                T(heading, 15, .bold).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                T("Chạm ngày để xem đơn", 12, .semibold, Theme.muted).lineLimit(1).fixedSize()
            }
            .padding(.bottom, 6)

            ForEach(Array(shown.enumerated()), id: \.element.day) { i, row in
                if i > 0 { HairLine() }
                dayRowView(row)
            }

            if hiddenCount > 0 {
                HairLine()
                Button { showAllDays = true } label: {
                    T("Xem thêm \(hiddenCount) ngày cũ hơn", 13, .bold, Theme.accent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 13)
        .padding(.bottom, 4)
        .cardStyle(24)
    }

    private func dayRowView(_ row: SalesDayRow) -> some View {
        let hasOrders = row.orders > 0 || row.revenue > 0
        let y = cal.component(.year, from: row.day)
        let dateLabel = y == thisYear ? "\(weekdayLabel(row.day)), \(padDate(row.day))"
                                      : "\(weekdayLabel(row.day)), \(padDate(row.day))/\(y % 100)"
        let meta = hasOrders ? "\(row.orders) đơn · \(row.customers) khách" : "Không có đơn"
        return Button {
            if row.orders > 0 { ui.push(.salesDay(row.day)) }
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(hasOrders ? Theme.orange : Theme.bar)
                    .frame(width: 7, height: 7)
                T(dateLabel, 13, hasOrders ? .bold : .semibold, hasOrders ? Theme.ink : Theme.faint)
                    .lineLimit(1)
                    .frame(width: y == thisYear ? 76 : 94, alignment: .leading)
                T(meta, 12, .semibold, hasOrders ? Theme.muted : Theme.faint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 6)
                T(money(row.revenue), 13.5, hasOrders ? .heavy : .semibold, hasOrders ? Theme.ink : Theme.faint)
                    .lineLimit(1)
                    .fixedSize()
                Icon(name: .chevronRight, size: 13, weight: 2.3, color: Theme.faint)
                    .opacity(row.orders > 0 ? 1 : 0)
            }
            .frame(height: 42)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(row.orders == 0)
    }

    // MARK: Khách mua nhiều nhất

    private func topCard(_ s: SalesSummary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                T("Khách mua nhiều nhất", 15, .bold)
                Spacer(minLength: 8)
                if let r = customRange {
                    T(customChipTitle(r), 12, .semibold, Theme.muted).lineLimit(1).fixedSize()
                }
            }
            .padding(.bottom, 4)
            ForEach(Array(s.top.prefix(5).enumerated()), id: \.offset) { i, row in
                if i > 0 { HairLine() }
                Button { ui.push(.customer(row.customer.id)) } label: {
                    HStack(spacing: 10) {
                        T("\(i + 1)", 12, .heavy, Theme.muted)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Theme.track))
                        T(row.customer.displayName, 14, .bold).lineLimit(1)
                        Spacer(minLength: 6)
                        T("\(row.orders) đơn", 11, .semibold, Theme.muted).lineLimit(1).fixedSize()
                        T(money(row.total), 14, .heavy).lineLimit(1).fixedSize()
                    }
                    .frame(height: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 2)
        .cardStyle(24)
    }
}

// MARK: - Đơn trong một ngày (mở từ bảng Chi tiết từng ngày)

struct SalesDayView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: AppUI
    let day: Date

    var body: some View {
        let entries = store.salesOrders(on: day)
        let total = entries.reduce(0) { $0 + $1.dayAmount }
        let custCount = Set(entries.map(\.order.customer.id)).count
        SubPage(title: "Đơn ngày \(weekdayLabel(day)), \(shortDate(day))") {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 0) {
                        T("\(longWeekday(day)), \(fullDate(day))", 13.5, .semibold)
                        T(money(total), 34, .heavy, Theme.ink, track: -1.1)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .padding(.top, 2)
                        T("\(entries.count) đơn có món chốt · \(custCount) khách", 12.5, .semibold)
                            .padding(.top, 6)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.orange))
                    .onAccent()

                    if entries.isEmpty {
                        T("Ngày này chưa có đơn nào.", 13, .medium, Theme.muted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(entries.enumerated()), id: \.element.order.id) { i, entry in
                                if i > 0 { HairLine() }
                                Button { ui.push(.order(entry.order.id)) } label: {
                                    HStack(spacing: 11) {
                                        Avatar(text: entry.order.customer.initials, size: 38, fontSize: 13,
                                               seed: entry.order.customer.id)
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 6) {
                                                T(entry.order.customer.displayName, 14, .bold).lineLimit(1)
                                                StatusBadge(status: entry.order.status)
                                            }
                                            T("\(entry.dayItems) món chốt lúc \(timeText(entry.latestOnDay))", 12, .medium, Theme.muted)
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 6)
                                        T(money(entry.dayAmount), 14, .heavy).lineLimit(1).fixedSize()
                                        Icon(name: .chevronRight, size: 14, weight: 2.3, color: Theme.faint)
                                    }
                                    .padding(.vertical, 11)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 14)
                        .cardStyle(22)
                    }
                }
                .padding(.horizontal, Metrics.gutter)
                .padding(.bottom, 28)
            }
        }
    }
}
