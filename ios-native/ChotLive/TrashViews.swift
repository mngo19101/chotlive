import SwiftUI

// MARK: - Tôi › Thùng rác

/// Đơn và món đã xoá trên máy này. Khôi phục là trả món về đúng khách, đúng đơn cũ và gửi lại lên server.
struct TrashView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: AppUI

    var body: some View {
        SubPage(title: "Thùng rác", subtitle: subtitle, trailing: {
            if !store.trash.isEmpty {
                Button { confirmEmpty() } label: {
                    T("Dọn sạch", 13, .bold, Theme.red)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(Capsule().fill(Theme.redSoft))
                }
                .buttonStyle(.plain)
            }
        }) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: Metrics.gap) {
                    T("Đơn và món đã xoá được giữ ở đây \(Store.trashDays) ngày rồi tự mất. "
                      + "Thùng rác chỉ có trên máy này. Nháp hay vận đơn đã xoá trên Viettel Post thì không khôi phục được.",
                      13, .medium, Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    if store.trash.isEmpty {
                        VStack(spacing: 10) {
                            Icon(name: .trash, size: 26, weight: 2, color: Theme.muted)
                            T("Thùng rác trống", 15, .bold, Theme.muted)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                    }
                    LazyVStack(spacing: 11) {
                        ForEach(store.trash) { e in row(e) }
                    }
                }
                .padding(.horizontal, Metrics.gutter)
                .padding(.bottom, 16)
            }
        }
    }

    private var subtitle: String? {
        store.trash.isEmpty ? nil : "\(store.trash.count) lần xoá"
    }

    private func row(_ e: TrashEntry) -> some View {
        let name = e.customer.displayName
        let what = e.kind == .order
            ? (e.orderCount > 1 ? "Xoá \(e.orderCount) đơn" : "Xoá cả đơn")
            : "Bỏ món"
        let labels = e.items.map { $0.qty > 1 ? "\($0.productLabel) ×\($0.qty)" : $0.productLabel }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Avatar(text: e.customer.initials, size: 40, fontSize: 14, seed: e.customer.id)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        T(name, 15, .bold).lineLimit(1)
                        Spacer(minLength: 4)
                        T(money(e.total), 15, .heavy).lineLimit(1).fixedSize()
                    }
                    T("\(what) · \(e.productCount) món · \(relativeDay(e.deletedAt))", 12.5, .semibold, Theme.muted)
                        .lineLimit(1)
                    T(labels.joined(separator: ", "), 13, .medium, Theme.ink).lineLimit(2)
                }
            }
            HStack(spacing: 8) {
                Button { restore(e) } label: {
                    T("Khôi phục", 13.5, .bold)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 16)
                        .frame(height: 34)
                        .background(Capsule().fill(Theme.orange))
                        .onAccent()
                }
                .buttonStyle(.plain)
                Button { confirmDelete(e) } label: {
                    T("Xoá hẳn", 13.5, .bold, Theme.red)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 14)
                        .frame(height: 34)
                        .background(Capsule().fill(Theme.field))
                        .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                Spacer(minLength: 4)
                T("còn \(store.trashDaysLeft(e)) ngày", 12, .semibold, Theme.muted).lineLimit(1).fixedSize()
            }
            .padding(.leading, 52)
        }
        .padding(14)
        .cardStyle(20)
    }

    private func restore(_ e: TrashEntry) {
        let name = e.customer.displayName
        let n = store.restoreFromTrash(e.id)
        ui.notify(n > 0 ? "Đã trả \(n) món về đơn của \(name)." : "Các món này đã có lại trong đơn của \(name).")
    }

    private func confirmDelete(_ e: TrashEntry) {
        ui.confirm = ConfirmItem(title: "Xoá hẳn khỏi Thùng rác?",
                                 message: "\(e.customer.displayName) · \(e.productCount) món · \(money(e.total)). Xoá hẳn thì không khôi phục được nữa.",
                                 action: "Xoá hẳn") { [store] in store.deleteFromTrash(e.id) }
    }

    private func confirmEmpty() {
        ui.confirm = ConfirmItem(title: "Dọn sạch Thùng rác?",
                                 message: "Xoá hẳn \(store.trash.count) lần xoá trong Thùng rác. Không khôi phục được nữa.",
                                 action: "Dọn sạch") { [store] in store.emptyTrash() }
    }
}
