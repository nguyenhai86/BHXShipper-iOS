import SwiftUI
import UIKit

enum QuickSearchMode: String, CaseIterable, Identifiable {
    case all = "Tất cả"
    case customers = "Khách"
    case orders = "Đơn"

    var id: String { rawValue }
}

/// Tìm kiếm siêu nhanh toàn hệ thống (0ms, không dấu, tìm bằng 4 số cuối SĐT, icon-first)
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
            list = list.filter { !store.photos(for: $0).isEmpty }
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
        } else if quickFilter == "debt" {
            list = list.filter { $0.isCustomerOwing }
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
            let cust = store.customer(forOrder: o)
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
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.accentColor)
                    TextField("4 số cuối SĐT, tên, mã OV, số tiền...", text: $query)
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

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        quickChip("Khách nợ", icon: "exclamationmark.circle.fill", id: "debt", color: .red)
                        quickChip("Đỏ", icon: "exclamationmark.triangle.fill", id: "red", color: .red)
                        quickChip("Chú ý", icon: "exclamationmark.circle.fill", id: "amber", color: .orange)
                        quickChip("Nhà", icon: "house.fill", id: "house", color: .green)
                        quickChip("GPS", icon: "mappin.and.ellipse", id: "gps", color: .blue)
                        quickChip("Chờ nộp", icon: "banknote", id: "pending", color: .orange)
                        quickChip("Hôm nay", icon: "calendar", id: "today", color: .accentColor)
                        quickChip("CK", icon: "creditcard.fill", id: "ck", color: .blue)
                        quickChip("Tại ST", icon: "building.2.fill", id: "pickup", color: .teal)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                }

                List {
                    if mode == .all || mode == .customers {
                        Section("Khách (\(matchedCustomers.count))") {
                            if matchedCustomers.isEmpty {
                                Text("Không có kết quả")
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
                        Section("Đơn (\(matchedOrders.count))") {
                            if matchedOrders.isEmpty {
                                Text("Không có kết quả")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            } else {
                                ForEach(matchedOrders) { order in
                                    NavigationLink {
                                        OrderDetailView(orderId: order.id)
                                    } label: {
                                        OrderRowCard(order: order, linkedCustomer: store.customer(forOrder: order))
                                    }
                                    .listRowInsets(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
                                }
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
            .navigationTitle("Tìm nhanh")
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
                mode = initialMode
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    isSearchFocused = true
                }
            }
        }
    }

    private func quickChip(_ title: String, icon: String, id: String, color: Color) -> some View {
        let selected = (quickFilter == id)
        return Button {
            quickFilter = selected ? nil : id
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.caption2)
                Text(title)
                    .font(.caption.weight(.semibold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(selected ? color : Color(.secondarySystemBackground))
            .foregroundColor(selected ? .white : .primary)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func quickCustomerRow(_ cust: Customer) -> some View {
        let photoCount = store.photos(for: cust).count
        return HStack(spacing: 10) {
            Circle()
                .fill(cust.severity.color)
                .frame(width: 9, height: 9)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(cust.name.isEmpty ? "Khách \(cust.phoneLast4)" : cust.name)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                    if photoCount > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "house.fill")
                            Text("\(photoCount)")
                        }
                        .font(.caption2)
                        .foregroundColor(.green)
                    }
                }

                if !cust.normalizedPhone.isEmpty {
                    Text(cust.normalizedPhone)
                        .font(.caption.weight(.medium))
                        .foregroundColor(.secondary)
                }

                if !cust.aiWarningSummary.isEmpty || !cust.note.isEmpty {
                    Text(!cust.aiWarningSummary.isEmpty ? cust.aiWarningSummary : cust.note)
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(cust.severity == .neutral ? .secondary : cust.severity.color)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                if !cust.normalizedPhone.isEmpty {
                    CircleIconButton(systemName: "doc.on.doc", tint: .secondary, size: 30, accessibilityLabel: "Copy SĐT") {
                        UIPasteboard.general.string = cust.normalizedPhone
                        store.showToast("Đã copy \(cust.normalizedPhone)")
                    }
                    CircleIconButton(systemName: "phone.fill", tint: .green, size: 30, accessibilityLabel: "Gọi") {
                        ExternalAppsHelper.callPhone(cust.phone)
                    }
                    if cust.hasNoZalo {
                        CircleIconButton(systemName: "nosign", tint: .orange, size: 30, accessibilityLabel: "Không Zalo") {
                            store.showToast("Khách không dùng Zalo")
                        }
                    } else {
                        CircleIconButton(systemName: "message.fill", tint: .blue, size: 30, accessibilityLabel: "Zalo") {
                            ExternalAppsHelper.openZalo(phone: cust.phone, customLink: cust.effectiveZaloURL)
                            store.showToast("Đã copy & mở Zalo")
                        }
                    }
                }
                if cust.hasCoordinates || !cust.address.isEmpty {
                    CircleIconButton(systemName: "map.fill", tint: .orange, size: 30, accessibilityLabel: "Maps") {
                        ExternalAppsHelper.openGoogleMaps(latitude: cust.latitude, longitude: cust.longitude, address: cust.address)
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }
}
