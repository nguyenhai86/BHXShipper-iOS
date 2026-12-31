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
    @State private var selectedOrderIds: Set<String> = []

    private var selectedOrders: [Order] {
        ordersToHandover.filter { selectedOrderIds.contains($0.id) }
    }

    private var totalCash: Int {
        selectedOrders.reduce(0) { $0 + $1.collectAmount }
    }

    private var unpaidSelectedOrders: [Order] {
        selectedOrders.filter { !$0.customerPaid }
    }

    private var advancedOutOfPocketAmount: Int {
        unpaidSelectedOrders.reduce(0) { $0 + $1.collectAmount }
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
                                Text("\(selectedOrders.count)/\(ordersToHandover.count) đơn")
                                    .font(.caption.weight(.medium))
                                    .monospacedDigit()
                                    .foregroundColor(.secondary)
                                Text(totalCash.vndFormatted)
                                    .font(.title.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundColor(.orange)
                                if advancedOutOfPocketAmount > 0 {
                                    HStack(spacing: 4) {
                                        Image(systemName: "exclamationmark.circle.fill")
                                        Text("Bạn tự ứng trước: \(advancedOutOfPocketAmount.vndFormatted) (\(unpaidSelectedOrders.count) đơn)")
                                            .monospacedDigit()
                                    }
                                    .font(.caption2.weight(.semibold))
                                    .foregroundColor(.red)
                                    .padding(.top, 2)
                                }
                            }
                            Spacer()
                            Button {
                                showCollagePreview = true
                            } label: {
                                Label("Ghép ảnh", systemImage: "photo.stack")
                                    .font(.caption.weight(.bold))
                            }
                            .buttonStyle(.bordered)
                            .disabled(selectedOrders.isEmpty)
                        }

                        // Danh sách thu ngân đang làm việc + Đưa két (ẩn người đã nghỉ để tránh bấm nhầm)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(store.activeCashiers) { cashier in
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

                    // 2. Danh sách đơn (cho phép tick/bỏ tick trực tiếp + chip chọn nhanh)
                    Section {
                        if ordersToHandover.count > 1 {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 7) {
                                    quickSelectPill("Tất cả", active: selectedOrderIds.count == ordersToHandover.count) {
                                        selectedOrderIds = Set(ordersToHandover.map { $0.id })
                                    }
                                    let cashOnlyIds = Set(ordersToHandover.filter { $0.paymentMethod != .bankTransferShipper }.map { $0.id })
                                    if !cashOnlyIds.isEmpty && cashOnlyIds.count < ordersToHandover.count {
                                        quickSelectPill("Tiền mặt (\(cashOnlyIds.count))", active: selectedOrderIds == cashOnlyIds) {
                                            selectedOrderIds = cashOnlyIds
                                        }
                                    }
                                    let ckShipperIds = Set(ordersToHandover.filter { $0.paymentMethod == .bankTransferShipper }.map { $0.id })
                                    if !ckShipperIds.isEmpty && ckShipperIds.count < ordersToHandover.count {
                                        quickSelectPill("CK cá nhân (\(ckShipperIds.count))", active: selectedOrderIds == ckShipperIds) {
                                            selectedOrderIds = ckShipperIds
                                        }
                                    }
                                    let paidIds = Set(ordersToHandover.filter { $0.customerPaid }.map { $0.id })
                                    if !paidIds.isEmpty && paidIds.count < ordersToHandover.count {
                                        quickSelectPill("Khách đã trả (\(paidIds.count))", active: selectedOrderIds == paidIds) {
                                            selectedOrderIds = paidIds
                                        }
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }

                        ForEach(Array(ordersToHandover.enumerated()), id: \.element.id) { idx, order in
                            let isChosen = selectedOrderIds.contains(order.id)
                            let custName = store.customer(forOrder: order)?.name
                            let primaryTitle: String = {
                                if let n = custName, !n.isEmpty { return n }
                                if !order.customerNameHint.isEmpty { return order.customerNameHint }
                                return order.invoiceCode.isEmpty ? "Đơn #\(idx + 1)" : order.invoiceCode
                            }()
                            Button {
                                if isChosen {
                                    selectedOrderIds.remove(order.id)
                                } else {
                                    selectedOrderIds.insert(order.id)
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                                        .font(.body)
                                        .foregroundColor(isChosen ? .orange : .secondary)

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 5) {
                                            Text(primaryTitle)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundColor(.primary)
                                                .lineLimit(1)
                                            if !order.customerPaid {
                                                Text("Khách nợ")
                                                    .font(.system(size: 10, weight: .bold))
                                                    .padding(.horizontal, 5)
                                                    .padding(.vertical, 1.5)
                                                    .background(Color.red.opacity(0.14))
                                                    .foregroundColor(.red)
                                                    .clipShape(Capsule())
                                            }
                                        }
                                        if !order.invoiceCode.isEmpty && order.invoiceCode != primaryTitle {
                                            Text("•••\(order.invoiceCode.suffix(6))")
                                                .font(.caption2.monospacedDigit())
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
                                        .monospacedDigit()
                                        .foregroundColor(isChosen ? .primary : .secondary)
                                }
                                .opacity(isChosen ? 1.0 : 0.45)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    } header: {
                        Text("Đơn (\(selectedOrders.count)/\(ordersToHandover.count))")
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
                                .monospacedDigit()
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background((resolvedTargetLabel.isEmpty || selectedOrders.isEmpty) ? Color.gray : Color.orange)
                        .foregroundColor(.white)
                        .cornerRadius(14)
                    }
                    .disabled(resolvedTargetLabel.isEmpty || selectedOrders.isEmpty || isSubmitting)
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
                if selectedOrderIds.isEmpty {
                    selectedOrderIds = Set(ordersToHandover.map { $0.id })
                }
            }
            .sheet(isPresented: $showCollagePreview) {
                ReceiptCollageSheet(
                    orders: selectedOrders,
                    title: "NỘP GỘP \(Date().shortDateVN)",
                    cashierName: resolvedTargetLabel.isEmpty ? nil : resolvedTargetLabel,
                    allowScopeFilter: false
                )
            }
        }
    }

    private func quickSelectPill(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(active ? Color.orange : Color(.tertiarySystemFill))
                .foregroundColor(active ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func submitHandover() {
        let targetName = resolvedTargetLabel
        let targetOrders = selectedOrders
        guard !targetName.isEmpty, !targetOrders.isEmpty else { return }
        isSubmitting = true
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
