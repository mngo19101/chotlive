import SwiftUI

/// Trang Doanh thu theo tháng (mở từ thẻ tháng hoặc cột tháng ở tab Doanh số):
/// lùi / tiến từng tháng, chọn nhanh tháng hoặc cả năm, xem từng ngày và khách mua nhiều nhất.
struct SalesMonthView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: AppUI
    /// Ngày đầu tháng đang xem. Ở chế độ cả năm thì lấy năm của tháng này.
    @State private var month: Date
    @State private var wholeYear = false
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
    private var canGoBack: Bool { wholeYear ? year > cal.component(.year, from: earliest) : month > earliest }

    /// [đầu, cuối) của tháng hoặc năm đang xem.
    private var period: (start: Date, end: Date) {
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
        cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: today)) ?? today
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
                    chartCard(bars)
                    if summary.top.isEmpty {
                        T(wholeYear ? "Năm \(year) chưa có đơn nào." : "Tháng \(monthNo) chưa có đơn nào.", 13, .medium, Theme.muted)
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

    // MARK: Chọn tháng

    private var stepper: some View {
        HStack(spacing: 8) {
            stepButton(.chevronLeft, enabled: canGoBack) { shift(-1) }
            Spacer(minLength: 0)
            VStack(spacing: 2) {
                T(wholeYear ? "Năm \(year)" : "Tháng \(monthNo) · \(year)", 17, .heavy, Theme.ink, track: -0.3)
                    .lineLimit(1)
                T(periodText, 11, .semibold, Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 0)
            stepButton(.chevronRight, enabled: !isCurrent) { shift(1) }
        }
        .padding(.horizontal, 6)
        .frame(height: 56)
        .cardStyle(18)
    }

    private var periodText: String {
        let s = period.start
        let last = isCurrent ? today : (cal.date(byAdding: .day, value: -1, to: period.end) ?? s)
        return "\(shortDate(s)) – \(shortDate(last))" + (isCurrent ? " · đến hôm nay" : "")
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
        let next = cal.date(byAdding: wholeYear ? .year : .month, value: step, to: month) ?? month
        month = min(max(next, earliest), thisMonth)
        pickedBar = nil
    }

    private func select(month m: Date) {
        month = m
        wholeYear = false
        pickedBar = nil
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
                        Chip(title: chipTitle(m), selected: !wholeYear && m == month) { select(month: m) }
                            .id(m)
                    }
                    Chip(title: "Cả năm \(year)", selected: wholeYear) {
                        wholeYear = true
                        pickedBar = nil
                    }
                    .id("year")
                }
            }
            .onAppear { proxy.scrollTo(month, anchor: .center) }
            .onChange(of: month) { m in
                withAnimation { proxy.scrollTo(m, anchor: .center) }
            }
        }
    }

    // MARK: Tổng tiền

    /// Kỳ để so: tháng đang chạy so với cùng số ngày tháng trước; tháng đã hết so cả tháng trước.
    private var comparison: (start: Date, end: Date, name: String) {
        if wholeYear {
            let s = yearStart(year - 1)
            if isCurrent {
                let e = cal.date(byAdding: .year, value: -1, to: endOfToday) ?? s
                return (s, e, "cùng kỳ \(year - 1)")
            }
            return (s, yearStart(year), "năm \(year - 1)")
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

    private func hero(_ s: SalesSummary) -> some View {
        let cmp = comparison
        let before = store.salesSummary(from: cmp.start, to: cmp.end).revenue
        return VStack(alignment: .leading, spacing: 0) {
            T(wholeYear ? "Tổng doanh thu năm \(year)" : "Tổng doanh thu tháng \(monthNo)", 14, .semibold)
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
                    T("so với \(cmp.name)", 13, .semibold).lineLimit(1).minimumScaleFactor(0.8)
                } else {
                    T(capitalizedFirst(cmp.name) + " chưa có doanh thu", 13, .semibold)
                        .lineLimit(1)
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

    /// Tháng: từng ngày (tháng đang chạy thì tới hôm nay). Cả năm: từng tháng (năm nay thì tới tháng này).
    private var chartData: [(Date, Int)] {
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
        let sold = data.filter { $0.1 > 0 }.count
        let best = data.indices.max { data[$0].1 < data[$1].1 }
        return VStack(spacing: 0) {
            HStack {
                T(wholeYear ? "Từng tháng trong năm" : "Từng ngày trong tháng", 15, .bold).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                T(wholeYear ? "\(sold) tháng có bán" : "\(sold) ngày có bán", 12, .semibold, Theme.muted).lineLimit(1).fixedSize()
            }
            BarChart(data: data, labelEveryBar: wholeYear, monthly: wholeYear, selected: $pickedBar,
                     onOpen: wholeYear ? { (i: Int) in select(month: data[i].0) } : nil)
                .frame(height: 150)
                .padding(.top, 10)
            if let best, data[best].1 > 0 {
                Button { pickedBar = best } label: {
                    HStack(spacing: 8) {
                        T(wholeYear ? "Tháng bán cao nhất · Tháng \(cal.component(.month, from: data[best].0))"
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
            if wholeYear {
                T("Chạm cột để xem số, chạm lần nữa để mở tháng đó", 12, .medium, Theme.muted)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .padding(.top, 8)
            }
        }
        .padding(14)
        .cardStyle(24)
    }

    // MARK: Khách mua nhiều nhất

    private func topCard(_ s: SalesSummary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            T("Khách mua nhiều nhất", 15, .bold).padding(.bottom, 4)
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
