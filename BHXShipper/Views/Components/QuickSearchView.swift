import SwiftUI

enum QuickSearchMode: String, CaseIterable, Identifiable {
    case all = "Tất cả"
    case customers = "Khách hàng"
    case orders = "Đơn hàng"

    var id: String { rawValue }
}

/// Màn hình Tìm kiếm nhanh toàn hệ thống & Tìm kiếm khách hàng siêu nhanh (0ms, không dấu, tìm bằng 4 số cuối SĐT, có ngay nút Gọi/Zalo/Maps)
struct QuickSearchView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    var initialMode: QuickSearchMode = .all

    @State private var query: String = ""
    @State private var mode: QuickSearchMode = .all
    @State private var quickFilter: String? = nil
    @FocusState private var isSearchFocused: Bool

    private var normQuery: String {
        query.vietnameseNormalized
    }

    private var matchedCustomers: [Customer] {
        var list = store.customers

        if quickFilter == "red" {
            list = list.filter { $0.severity == .red }
        } else if quickFilter == "amber" {
            list = list.filter { $0.severity == .amber }
        } else if quickFilter == "house" {
            list = list.filter { !$0.houseImageLocalPaths.isEmpty }
        } else if quickFilter == "gps" {
            list = list.filter { $0.hasCoordinates }
        }

        guard !normQuery.isEmpty else {
            return Array(list.prefix(quickFilter == nil ? 8 : 30))
        }

        let digitsOnly = query.filter { $0.isNumber }
        return list.filter { c in
            if !digitsOnly.isEmpty && c.normalizedPhone.contains(digitsOnly) {
                return true
            }
            let hay = [
                c.name,
                c.phone,
                c.zaloName,
                c.address,
                c.note,
                c.aiWarningSummary,
                c.tags.joined(separator: " ")
            ].joined(separator: " ").vietnameseNormalized
            return hay.contains(normQuery)
        }.sorted { a, b in
            // Ưu tiên khớp chính xác 4 số cuối hoặc đầu tên lên trên cùng
            let aLast4 = !digitsOnly.isEmpty && a.phoneLast4 == digitsOnly
            let bLast4 = !digitsOnly.isEmpty && b.phoneLast4 == digitsOnly
            if aLast4 != bLast4 { return aLast4 }
            return a.updatedAt > b.updatedAt
        }
    }

    private var matchedOrders: [Order] {
        var list = store.orders

        if quickFilter == "today" {
            list = list.filter { Calendar.current.isDateInToday($0.deliveryTime) }
        } else if quickFilter == "pending" {
            list = list.filter { $0.needsCashHandover }
        } else if quickFilter == "ck" {
            list = list.filter { $0.status == .paidOnline }
        } else if quickFilter == "pickup" {
            list = list.filter { $0.orderType == .storePickup }
        }

        guard !normQuery.isEmpty else {
            return Array(list.prefix(quickFilter == nil ? 8 : 30))
        }

        let digitsOnly = query.filter { $0.isNumber }
        return list.filter { o in
            if !digitsOnly.isEmpty {
                if o.customerPhoneHint.contains(digitsOnly) || o.customerPhoneLast4.contains(digitsOnly) || o.receiverPhone.contains(digitsOnly) {
                    return true
                }
                if String(o.collectAmount).contains(digitsOnly) || String(o.totalAmount).contains(digitsOnly) {
                    return true
                }
            }
            let cust = store.customer(forId: o.customerId)
            let hay = [
                o.invoiceCode,
                o.deliveryCode,
                o.summary,
                o.cashierName,
                o.customerNameHint,
                o.customerPhoneHint,
                o.customerPhoneLast4,
                o.receiverName,
                o.receiverPhone,
                o.deliveryAddress,
                o.note,
                cust?.name ?? "",
                cust?.phone ?? ""
            ].joined(separator: " ").vietnameseNormalized
            return hay.contains(normQuery)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Instant Search Bar (auto-focus ngay khi mở!)
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.accentColor)
                    TextField("Gõ 4 số cuối SĐT, tên khách, mã OV, số tiền...", text: $query)
                        .focused($isSearchFocused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color(.secondarySystemBackground))
                .cornerRadius(12)
                .padding(.horizontal, 16)
                .padding(.top, 8)

                Picker("Phạm vi", selection: $mode) {
                    ForEach(QuickSearchMode.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                // Quick 1-Tap Filter Shortcuts
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        quickChip("Cảnh báo Đỏ", id: "red", color: .red)
                        quickChip("Cần chú ý", id: "amber", color: .orange)
                        quickChip("Có ảnh nhà", id: "house", color: .green)
                        quickChip("Có GPS", id: "gps", color: .blue)
                        quickChip("Chờ nộp tiền", id: "pending", color: .orange)
                        quickChip("Đơn hôm nay", id: "today", color: .accentColor)
                        quickChip("Chuyển khoản", id: "ck", color: .blue)
                        quickChip("Tại siêu thị", id: "pickup", color: .teal)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                }

                List {
                    if mode == .all || mode == .customers {
                        Section("Khách hàng (\(matchedCustomers.count))") {
                            if matchedCustomers.isEmpty {
                                Text("Không tìm thấy khách hàng nào.")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            } else {
                                ForEach(matchedCustomers) { cust in
                                    NavigationLink {
                                        CustomerDetailView(customerId: cust.id)
                                    } label: {
                                        quickCustomerRow(cust)
                                    }
                                }
                            }
                        }
                    }

                    if mode == .all || mode == .orders {
                        Section("Đơn hàng (\(matchedOrders.count))") {
                            if matchedOrders.isEmpty {
                                Text("Không tìm thấy đơn hàng nào.")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            } else {
                                ForEach(matchedOrders) { order in
                                    NavigationLink {
                                        OrderDetailView(orderId: order.id)
                                    } label: {
                                        OrderRowCard(order: order, linkedCustomer: store.customer(forId: order.customerId))
                                    }
                                    .listRowInsets(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
                                }
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
            .navigationTitle("Tìm kiếm siêu nhanh")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
            .onAppear {
                mode = initialMode
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    isSearchFocused = true
                }
            }
        }
    }

    private func quickChip(_ title: String, id: String, color: Color) -> some View {
        let selected = (quickFilter == id)
        return Button {
            quickFilter = selected ? nil : id
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(selected ? color : Color(.secondarySystemBackground))
                .foregroundColor(selected ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func quickCustomerRow(_ cust: Customer) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle()
                    .fill(cust.severity.color)
                    .frame(width: 10, height: 10)
                Text(cust.name.isEmpty ? "Khách \(cust.phoneLast4)" : cust.name)
                    .font(.subheadline.weight(.bold))
                Spacer()
                if !cust.normalizedPhone.isEmpty {
                    Text(cust.normalizedPhone)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.blue)
                }
            }

            if !cust.aiWarningSummary.isEmpty || !cust.note.isEmpty {
                Text(!cust.aiWarningSummary.isEmpty ? cust.aiWarningSummary : cust.note)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(cust.severity == .neutral ? .secondary : cust.severity.color)
                    .lineLimit(1)
            }

            if !cust.address.isEmpty {
                Text(cust.address)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            // 1-Tap Instant Actions right on Search Result
            HStack(spacing: 8) {
                if !cust.normalizedPhone.isEmpty {
                    Button {
                        ExternalAppsHelper.callPhone(cust.phone)
                    } label: {
                        Label("Gọi", systemImage: "phone.fill")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color.green.opacity(0.16))
                            .foregroundColor(.green)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        ExternalAppsHelper.openZalo(phone: cust.phone, customLink: cust.effectiveZaloURL)
                        store.showToast("Đã copy \(cust.normalizedPhone) & mở Zalo")
                    } label: {
                        Label("Zalo", systemImage: "message.fill")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color.blue.opacity(0.16))
                            .foregroundColor(.blue)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                if cust.hasCoordinates || !cust.address.isEmpty {
                    Button {
                        ExternalAppsHelper.openGoogleMaps(latitude: cust.latitude, longitude: cust.longitude, address: cust.address)
                    } label: {
                        Label(cust.hasCoordinates ? "GPS Maps" : "Maps", systemImage: "map.fill")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color.orange.opacity(0.16))
                            .foregroundColor(.orange)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Spacer()
                if !cust.houseImageLocalPaths.isEmpty {
                    Label("\(cust.houseImageLocalPaths.count)", systemImage: "house.fill")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
