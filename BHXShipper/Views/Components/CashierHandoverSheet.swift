import SwiftUI
import UIKit

/// Popup Giao tiền thu ngân / Đưa két V4.0:
/// - Chọn từ bảng `cashiers` thực tế (FK1 & FK7) hoặc nhập tên mới
/// - Tự tạo đợt `HandoverBatch` (FK6) kèm ảnh ghép tổng hợp lưu trong bảng `handover_batches`
struct CashierHandoverSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let ordersToHandover: [Order]
    var onCompleted: (() -> Void)? = nil

    @State private var selectedCashierId: String? = nil
    @State private var customCashierName: String = ""
    @State private var note: String = ""
    @State private var showCollagePreview: Bool = false
    @State private var isSubmitting: Bool = false

    private var totalCash: Int {
        ordersToHandover.reduce(0) { $0 + $1.collectAmount }
    }

    private var resolvedTargetLabel: String {
        let typed = customCashierName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty { return typed }
        if let cid = selectedCashierId, let c = store.cashier(forId: cid) {
            return c.name
        }
        return ""
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Form {
                    // 1. Tổng tiền & Chọn thu ngân / Đưa két
                    Section {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(ordersToHandover.count) đơn")
                                    .font(.caption.weight(.medium))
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

                        // Danh sách thu ngân từ bảng `cashiers`
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(store.cashiers) { cashier in
                                    let isSelected = (selectedCashierId == cashier.id) && customCashierName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    Button {
                                        selectedCashierId = cashier.id
                                        customCashierName = ""
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: cashier.isSafeDeposit ? "lock.shield.fill" : "person.crop.circle.fill")
                                                .font(.caption)
                                            Text(cashier.name)
                                                .font(.subheadline.weight(.semibold))
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(isSelected ? (cashier.isSafeDeposit ? Color.orange : Color.accentColor) : Color(.secondarySystemBackground))
                                        .foregroundColor(isSelected ? .white : .primary)
                                        .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }

                        HStack(spacing: 8) {
                            Image(systemName: "person.badge.plus")
                                .foregroundColor(.secondary)
                            TextField("Hoặc nhập thu ngân mới...", text: $customCashierName)
                                .textInputAutocapitalization(.words)
                                .onChange(of: customCashierName) { val in
                                    if !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        selectedCashierId = nil
                                    }
                                }
                        }

                        HStack(spacing: 8) {
                            Image(systemName: "note.text")
                                .foregroundColor(.secondary)
                            TextField("Ghi chú đợt nộp (tùy chọn)", text: $note)
                        }
                    }

                    // 2. Danh sách đơn (Tên khách hàng ưu tiên trên Mã OV)
                    Section("Đơn (\(ordersToHandover.count))") {
                        ForEach(Array(ordersToHandover.enumerated()), id: \.element.id) { idx, order in
                            let custName = store.customer(forOrder: order)?.name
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
                                    Image(systemName: "arrow.left.arrow.right.circle.fill")
                                        .font(.caption)
                                        .foregroundColor(.purple)
                                }

                                Spacer()

                                Text(order.collectAmount.vndFormatted)
                                    .font(.subheadline.weight(.bold))
                            }
                        }
                    }
                }

                // Nút Xác nhận tạo đợt nộp tiền (HandoverBatch)
                VStack {
                    Button {
                        submitHandover()
                    } label: {
                        HStack(spacing: 8) {
                            if isSubmitting {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "checkmark.seal.fill")
                            }
                            Text(resolvedTargetLabel.isEmpty ? "Chọn thu ngân / Đưa két" : "\(totalCash.vndFormatted) → \(resolvedTargetLabel)")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(resolvedTargetLabel.isEmpty ? Color.gray : Color.orange)
                        .foregroundColor(.white)
                        .cornerRadius(14)
                    }
                    .disabled(resolvedTargetLabel.isEmpty || isSubmitting)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color(.systemBackground).shadow(color: .black.opacity(0.08), radius: 5, y: -2))
            }
            .navigationTitle("Nộp tiền")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                }
            }
            .onAppear {
                if selectedCashierId == nil {
                    selectedCashierId = store.defaultSafeDepositCashier.id
                }
            }
            .sheet(isPresented: $showCollagePreview) {
                ReceiptCollageSheet(
                    orders: ordersToHandover,
                    title: "NỘP GỘP \(Date().shortDateVN)",
                    cashierName: resolvedTargetLabel.isEmpty ? nil : resolvedTargetLabel,
                    allowScopeFilter: false
                )
            }
        }
    }

    private func submitHandover() {
        let targetName = resolvedTargetLabel
        guard !targetName.isEmpty else { return }
        isSubmitting = true

        let targetOrders = ordersToHandover
        let targetCashier: Cashier = {
            let typed = customCashierName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !typed.isEmpty {
                return store.findOrCreateCashier(named: typed)
            }
            if let cid = selectedCashierId, let c = store.cashier(forId: cid) {
                return c
            }
            return store.findOrCreateCashier(named: targetName)
        }()
        let batchNote = note

        Task {
            // Chỉ tạo ảnh ghép tổng hợp khi nộp >= 2 đơn (nộp lẻ 1 đơn đã có sẵn ảnh hóa đơn gốc -> không tạo ảnh trùng tốn dung lượng!)
            let collage: UIImage?
            if targetOrders.count > 1 {
                collage = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                    return ReceiptCollageService.shared.generateCollage(
                        orders: targetOrders,
                        title: targetCashier.name,
                        subtitle: nil,
                        cashierName: targetCashier.name,
                        prefetchedCloudImages: [:]
                    )
                }.value
            } else {
                collage = nil
            }

            store.handoverOrders(
                orderIds: targetOrders.map { $0.id },
                cashier: targetCashier,
                collageImage: collage,
                note: batchNote
            )
            isSubmitting = false
            onCompleted?()
            dismiss()
        }
    }
}
