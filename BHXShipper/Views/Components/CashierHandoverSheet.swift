import SwiftUI

/// Popup Giao tiền thu ngân / Đưa két siêu gọn (2 chạm):
/// - Hiện ngay Tổng tiền lớn + Chọn 1 chạm ("Đưa két" / Thu ngân quen) + Ghép ảnh (1, 2, 3...)
/// - Tự động khóa Thời gian giao tiền = thời điểm bấm Xác nhận
struct CashierHandoverSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let ordersToHandover: [Order]
    var onCompleted: (() -> Void)? = nil

    @State private var cashierName: String = ""
    @State private var showCollagePreview: Bool = false

    private var totalCash: Int {
        ordersToHandover.reduce(0) { $0 + $1.collectAmount }
    }

    private var quickCashierOptions: [String] {
        var list = ["Đưa két"]
        for name in store.settings.savedCashierNames where name.caseInsensitiveCompare("Đưa két") != .orderedSame {
            list.append(name)
        }
        return list
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Form {
                    // 1. Prominent Amount + Quick 1-Tap Cashier / Safe Selector
                    Section {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Tổng tiền giao (\(ordersToHandover.count) đơn)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Text(totalCash.vndFormatted)
                                    .font(.title.weight(.bold))
                                    .foregroundColor(.orange)
                            }
                            Spacer()
                            Button {
                                showCollagePreview = true
                            } label: {
                                Label("Ghép ảnh", systemImage: "photo.stack")
                                    .font(.caption.weight(.bold))
                            }
                            .buttonStyle(.bordered)
                        }

                        TextField("Tên thu ngân / Đưa két", text: $cashierName)
                            .textInputAutocapitalization(.words)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(quickCashierOptions, id: \.self) { name in
                                    let selected = cashierName.caseInsensitiveCompare(name) == .orderedSame
                                    Button {
                                        cashierName = name
                                    } label: {
                                        Text(name)
                                            .font(.subheadline.weight(.medium))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 7)
                                            .background(selected ? Color.accentColor : Color(.secondarySystemBackground))
                                            .foregroundColor(selected ? .white : .primary)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    // 2. Compact numbered list (Ưu tiên Tên khách hàng trước Mã đơn)
                    Section("Đơn (\(ordersToHandover.count))") {
                        ForEach(Array(ordersToHandover.enumerated()), id: \.element.id) { idx, order in
                            let custName = store.customer(forId: order.customerId)?.name
                            let primaryTitle: String = {
                                if let n = custName, !n.isEmpty { return n }
                                if !order.customerNameHint.isEmpty { return order.customerNameHint }
                                return order.invoiceCode.isEmpty ? "Đơn #\(idx + 1)" : order.invoiceCode
                            }()
                            HStack(spacing: 8) {
                                Text("\(idx + 1)")
                                    .font(.caption2.weight(.bold))
                                    .frame(width: 22, height: 22)
                                    .background(Color.orange.opacity(0.16))
                                    .foregroundColor(.orange)
                                    .clipShape(Circle())

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(primaryTitle)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    if !order.invoiceCode.isEmpty && order.invoiceCode != primaryTitle {
                                        Text(order.invoiceCode)
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                    }
                                }

                                if order.paymentMethod == .bankTransferShipper {
                                    Text("CK")
                                        .font(.caption2.weight(.bold))
                                        .foregroundColor(.purple)
                                }

                                Spacer()

                                Text(order.collectAmount.vndFormatted)
                                    .font(.subheadline.weight(.bold))
                            }
                        }
                    }
                }

                // Sticky Confirm Button
                VStack {
                    Button {
                        store.handoverOrders(
                            orderIds: ordersToHandover.map { $0.id },
                            cashierName: cashierName
                        )
                        onCompleted?()
                        dismiss()
                    } label: {
                        let target = cashierName.trimmingCharacters(in: .whitespacesAndNewlines)
                        Text(target.isEmpty ? "Chọn hoặc nhập tên thu ngân" : "Xác nhận \(totalCash.vndFormatted) → \(target)")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(target.isEmpty ? Color.gray : Color.orange)
                            .foregroundColor(.white)
                            .cornerRadius(14)
                    }
                    .disabled(cashierName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color(.systemBackground).shadow(color: .black.opacity(0.08), radius: 5, y: -2))
            }
            .navigationTitle("Giao tiền / Đưa két")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
            }
            .sheet(isPresented: $showCollagePreview) {
                ReceiptCollageSheet(
                    orders: ordersToHandover,
                    title: "NỘP GỘP \(Date().shortDateVN)",
                    cashierName: cashierName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : cashierName,
                    allowScopeFilter: false
                )
            }
        }
    }
}
