import SwiftUI

struct CustomersListView: View {
    @EnvironmentObject private var store: AppStore

    @State private var searchText: String = ""
    @State private var selectedSeverity: CustomerSeverity? = nil
    @State private var selectedTag: String? = nil
    @State private var onlyWithHousePhoto: Bool = false
    @State private var onlyWithGPS: Bool = false
    @State private var showAddCustomer = false
    @State private var showQuickSearch = false

    private var filteredCustomers: [Customer] {
        let normQuery = searchText.vietnameseNormalized
        let digitsOnly = searchText.filter { $0.isNumber }

        return store.customers.filter { customer in
            if let sev = selectedSeverity, customer.severity != sev { return false }
            if let tag = selectedTag, !customer.tags.contains(tag) { return false }
            if onlyWithHousePhoto && customer.houseImageLocalPaths.isEmpty { return false }
            if onlyWithGPS && !customer.hasCoordinates { return false }

            if !normQuery.isEmpty {
                if !digitsOnly.isEmpty && customer.normalizedPhone.contains(digitsOnly) {
                    return true
                }
                let haystack = [
                    customer.name,
                    customer.phone,
                    customer.zaloName,
                    customer.address,
                    customer.note,
                    customer.aiWarningSummary,
                    customer.tags.joined(separator: " ")
                ].joined(separator: " ").vietnameseNormalized
                if !haystack.contains(normQuery) { return false }
            }
            return true
        }.sorted { a, b in
            if !digitsOnly.isEmpty {
                let aLast4 = a.phoneLast4 == digitsOnly
                let bLast4 = b.phoneLast4 == digitsOnly
                if aLast4 != bLast4 { return aLast4 }
            }
            return a.updatedAt > b.updatedAt
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Filter by AI Color Severity & Quick Attributes
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        filterChip("Tất cả (\(store.customers.count))", color: .accentColor, isSelected: selectedSeverity == nil && selectedTag == nil && !onlyWithHousePhoto && !onlyWithGPS) {
                            selectedSeverity = nil
                            selectedTag = nil
                            onlyWithHousePhoto = false
                            onlyWithGPS = false
                        }
                        ForEach([CustomerSeverity.red, .amber, .green], id: \.self) { sev in
                            filterChip(sev.shortName, color: sev.color, isSelected: selectedSeverity == sev) {
                                selectedSeverity = (selectedSeverity == sev) ? nil : sev
                            }
                        }
                        filterChip("Có ảnh nhà", color: .teal, isSelected: onlyWithHousePhoto) {
                            onlyWithHousePhoto.toggle()
                        }
                        filterChip("Có GPS", color: .blue, isSelected: onlyWithGPS) {
                            onlyWithGPS.toggle()
                        }
                        ForEach(["Hay bùng hàng", "Khó tính", "Yêu cầu bỏ bọc"], id: \.self) { tag in
                            filterChip(tag, color: .secondary, isSelected: selectedTag == tag) {
                                selectedTag = (selectedTag == tag) ? nil : tag
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }

                if filteredCustomers.isEmpty {
                    VStack(spacing: 10) {
                        Spacer()
                        Image(systemName: "person.2.slash")
                            .font(.system(size: 44))
                            .foregroundColor(.secondary)
                        Text("Chưa có khách hàng phù hợp")
                            .font(.headline)
                        Text("Khách hàng sẽ tự động tạo khi nhập ảnh màn hình App giao hàng, hoặc bấm + để thêm thủ công.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                        Spacer()
                    }
                } else {
                    List {
                        ForEach(filteredCustomers) { customer in
                            NavigationLink {
                                CustomerDetailView(customerId: customer.id)
                            } label: {
                                CustomerRowCard(
                                    customer: customer,
                                    orderCount: store.orders(for: customer).count,
                                    onZaloTap: {
                                        ExternalAppsHelper.openZalo(phone: customer.phone, customLink: customer.effectiveZaloURL)
                                        store.showToast("Đã copy \(customer.normalizedPhone) & mở Zalo")
                                    },
                                    onMapTap: {
                                        ExternalAppsHelper.openGoogleMaps(
                                            latitude: customer.latitude,
                                            longitude: customer.longitude,
                                            address: customer.address
                                        )
                                    }
                                )
                            }
                            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                            .listRowBackground(Color.clear)
                        }
                    }
                    .listStyle(.plain)
                    .background(Color(.systemGroupedBackground))
                }
            }
            .navigationTitle("Khách hàng")
            .searchable(text: $searchText, prompt: "Gõ 4 số cuối SĐT, tên, Zalo, địa chỉ...")
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button {
                        showQuickSearch = true
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    Button {
                        showAddCustomer = true
                    } label: {
                        Image(systemName: "person.badge.plus")
                    }
                }
            }
            .sheet(isPresented: $showAddCustomer) {
                CustomerFormView(existingCustomer: nil)
            }
            .sheet(isPresented: $showQuickSearch) {
                QuickSearchView(initialMode: .customers)
            }
        }
    }

    private func filterChip(_ title: String, color: Color, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(isSelected ? color : Color(.secondarySystemBackground))
                .foregroundColor(isSelected ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct CustomerRowCard: View {
    let customer: Customer
    let orderCount: Int
    let onZaloTap: () -> Void
    let onMapTap: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // Left Severity Color Bar + House Photo Thumbnail / Avatar
            ZStack(alignment: .bottomTrailing) {
                if let firstPhoto = customer.houseImageLocalPaths.first,
                   let img = ImageStorageService.shared.loadImage(relativePath: firstPhoto) {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 54, height: 54)
                        .clipped()
                        .cornerRadius(10)
                } else {
                    ZStack {
                        customer.severity.color.opacity(0.16)
                        Image(systemName: customer.severity.iconName)
                            .font(.title3)
                            .foregroundColor(customer.severity.color)
                    }
                    .frame(width: 54, height: 54)
                    .cornerRadius(10)
                }

                if customer.severity != .neutral {
                    Circle()
                        .fill(customer.severity.color)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().stroke(Color.white, lineWidth: 2))
                        .offset(x: 3, y: 3)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(customer.name.isEmpty ? "Khách chưa đặt tên" : customer.name)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                    Spacer()
                    Text("\(orderCount) đơn")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color(.tertiarySystemFill))
                        .clipShape(Capsule())
                }

                HStack(spacing: 8) {
                    if !customer.normalizedPhone.isEmpty {
                        Text(customer.normalizedPhone)
                            .font(.caption.weight(.medium))
                            .foregroundColor(.blue)
                    }
                    if !customer.zaloName.isEmpty {
                        Text("• Zalo: \(customer.zaloName)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }

                if !customer.address.isEmpty || customer.hasCoordinates {
                    HStack(spacing: 4) {
                        Image(systemName: customer.hasCoordinates ? "mappin.and.ellipse" : "location")
                            .font(.caption2)
                            .foregroundColor(customer.hasCoordinates ? .green : .secondary)
                        Text(!customer.address.isEmpty ? customer.address : (customer.coordinateDisplay ?? ""))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }

                if !customer.aiWarningSummary.isEmpty || !customer.note.isEmpty {
                    Text(!customer.aiWarningSummary.isEmpty ? customer.aiWarningSummary : customer.note)
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(customer.severity == .neutral ? .secondary : customer.severity.color)
                        .lineLimit(1)
                }

                HStack(spacing: 8) {
                    if !customer.tags.isEmpty {
                        ForEach(customer.tags.prefix(2), id: \.self) { tag in
                            Text(tag)
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(customer.severity.color.opacity(0.14))
                                .foregroundColor(customer.severity.color)
                                .clipShape(Capsule())
                        }
                    }
                    Spacer()
                    if !customer.normalizedPhone.isEmpty {
                        Button("Zalo", action: onZaloTap)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Color.blue.opacity(0.14))
                            .foregroundColor(.blue)
                            .clipShape(Capsule())
                            .buttonStyle(.plain)
                    }
                    if customer.hasCoordinates || !customer.address.isEmpty {
                        Button {
                            onMapTap()
                        } label: {
                            Image(systemName: "map.fill")
                                .font(.caption2)
                                .padding(5)
                                .background(Color.green.opacity(0.14))
                                .foregroundColor(.green)
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(10)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(12)
    }
}
