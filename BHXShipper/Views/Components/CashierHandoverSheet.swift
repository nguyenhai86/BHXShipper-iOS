import SwiftUI

/// Popup Giao tiền cho thu ngân (dùng chung cho nộp 1 đơn lẻ hoặc nộp gộp nhiều đơn)
/// Thời gian giao tiền tự động khóa theo đúng thời điểm bấm Xác nhận!
struct CashierHandoverSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let ordersToHandover: [Order]
    var onCompleted: (() -> Void)? = nil

    @State private var cashierName: String = ""

    private var totalCash: Int {
        ordersToHandover.reduce(0) { $0 + $1.collectAmount }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Tóm tắt bàn giao tiền") {
                    HStack {
                        Text("Số lượng đơn")
                        Spacer()
                        Text("\(ordersToHandover.count) đơn")
                            .fontWeight(.semibold)
                    }
                    HStack {
                        Text("Tổng tiền giao thu ngân")
                        Spacer()
                        Text(totalCash.vndFormatted)
                            .font(.title3.weight(.bold))
                            .foregroundColor(.orange)
                    }
                    HStack {
                        Text("Thời gian giao tiền")
                        Spacer()
                        Text("Tự động ghi lúc bấm Xác nhận")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Section("Tên thu ngân nhận tiền") {
                    TextField("Nhập tên thu ngân (VD: Chị Lan)", text: $cashierName)
                        .textInputAutocapitalization(.words)

                    if !store.settings.savedCashierNames.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Chọn nhanh thu ngân đã giao trước đó:")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(store.settings.savedCashierNames, id: \.self) { name in
                                        Button {
                                            cashierName = name
                                        } label: {
                                            Text(name)
                                                .font(.subheadline.weight(.medium))
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 7)
                                                .background(
                                                    cashierName.caseInsensitiveCompare(name) == .orderedSame
                                                    ? Color.accentColor
                                                    : Color(.secondarySystemBackground)
                                                )
                                                .foregroundColor(
                                                    cashierName.caseInsensitiveCompare(name) == .orderedSame
                                                    ? .white
                                                    : .primary
                                                )
                                                .clipShape(Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("Danh sách đơn bàn giao") {
                    ForEach(ordersToHandover) { order in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(order.invoiceCode.isEmpty ? (order.deliveryCode.isEmpty ? "Đơn không mã" : order.deliveryCode) : order.invoiceCode)
                                    .font(.subheadline.weight(.semibold))
                                if !order.customerNameHint.isEmpty {
                                    Text(order.customerNameHint)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                            Spacer()
                            Text(order.collectAmount.vndFormatted)
                                .font(.subheadline.weight(.bold))
                        }
                    }
                }
            }
            .navigationTitle("Giao tiền thu ngân")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xác nhận giao") {
                        store.handoverOrders(
                            orderIds: ordersToHandover.map { $0.id },
                            cashierName: cashierName
                        )
                        onCompleted?()
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .disabled(cashierName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
