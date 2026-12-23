import SwiftUI

/// Màn hình ListView tìm & gán Khách hàng vào Hóa đơn (tìm theo SĐT hoặc Tên không dấu, hiển thị rõ cả Tên + SĐT)
struct OrderCustomerPickerSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let order: Order
    let selectedCustomerId: String?
    let onSelect: (Customer) -> Void
    var onUnassign: (() -> Void)? = nil

    @State private var searchText: String = ""
    @State private var showCreateCustomerSheet = false

    private var suggestedList: [Customer] {
        store.suggestedCustomers(for: order)
    }

    private var filteredCustomers: [Customer] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let normQ = trimmed.vietnameseNormalized
        let digitsQ = trimmed.filter { $0.isNumber }

        let allSorted = store.customers.sorted {
            $0.name.localizedCompare($1.name) == .orderedAscending
        }
        guard !trimmed.isEmpty else { return allSorted }

        return allSorted.filter { c in
            let matchName = !normQ.isEmpty && (
                c.name.vietnameseNormalized.contains(normQ) ||
                c.zaloName.vietnameseNormalized.contains(normQ)
            )
            let matchPhone = !digitsQ.isEmpty && c.normalizedPhone.contains(digitsQ)
            let matchRawPhone = !normQ.isEmpty && c.normalizedPhone.contains(normQ)
            return matchName || matchPhone || matchRawPhone
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if let unassign = onUnassign, selectedCustomerId != nil {
                    Section {
                        Button(role: .destructive) {
                            unassign()
                            dismiss()
                        } label: {
                            Label("Gỡ khách hàng khỏi đơn này", systemImage: "person.badge.minus")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                }

                if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let suggested = suggestedList
                    if !suggested.isEmpty {
                        Section("Gợi ý từ hóa đơn") {
                            ForEach(suggested) { cust in
                                customerRow(cust, isSuggested: true)
                            }
                        }
                    }

                    let suggestedIds = Set(suggested.map { $0.id })
                    let others = filteredCustomers.filter { !suggestedIds.contains($0.id) }
                    Section("Danh bạ khách hàng (\(store.customers.count))") {
                        if others.isEmpty && suggested.isEmpty {
                            emptyRow
                        } else {
                            ForEach(others) { cust in
                                customerRow(cust, isSuggested: false)
                            }
                        }
                    }
                } else {
                    Section("Kết quả (\(filteredCustomers.count))") {
                        if filteredCustomers.isEmpty {
                            emptyRow
                        } else {
                            ForEach(filteredCustomers) { cust in
                                customerRow(cust, isSuggested: false)
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Chọn khách hàng")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Tìm tên hoặc SĐT (VD: Diễm, 5759)..."
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showCreateCustomerSheet = true
                    } label: {
                        Image(systemName: "person.badge.plus")
                    }
                    .accessibilityLabel("Tạo khách hàng mới")
                }
            }
            .sheet(isPresented: $showCreateCustomerSheet) {
                let prefill = Customer(
                    name: order.customerNameHint,
                    phone: order.customerPhoneHint,
                    address: order.deliveryAddress
                )
                CustomerFormView(existingCustomer: nil, prefillCustomer: prefill) { savedCustomer in
                    onSelect(savedCustomer)
                    dismiss()
                }
            }
        }
    }

    private var emptyRow: some View {
        VStack(spacing: 8) {
            Text(searchText.isEmpty ? "Chưa có khách hàng nào" : "Không tìm thấy \"\(searchText)\"")
                .font(.subheadline)
                .foregroundColor(.secondary)
            Button {
                showCreateCustomerSheet = true
            } label: {
                Label("Tạo khách hàng mới", systemImage: "person.badge.plus")
                    .font(.caption.weight(.bold))
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }

    private func customerRow(_ cust: Customer, isSuggested: Bool) -> some View {
        let isSelected = cust.id == selectedCustomerId
        let displayName = cust.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Khách \(cust.phoneLast4)"
            : cust.name
        let phone = cust.normalizedPhone

        return Button {
            onSelect(cust)
            dismiss()
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    (isSuggested ? Color.orange : Color.accentColor).opacity(0.14)
                    Image(systemName: isSuggested ? "sparkles" : "person.fill")
                        .font(.caption.weight(.bold))
                        .foregroundColor(isSuggested ? .orange : .accentColor)
                }
                .frame(width: 34, height: 34)
                .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(displayName)
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                        if cust.severity != .neutral {
                            Image(systemName: cust.severity.iconName)
                                .font(.caption2)
                                .foregroundColor(cust.severity.color)
                        }
                    }

                    Text(phone.isEmpty ? "Chưa có SĐT" : phone)
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundColor(phone.isEmpty ? .secondary : .blue)
                        .lineLimit(1)

                    if !cust.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(cust.address)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundColor(.green)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
