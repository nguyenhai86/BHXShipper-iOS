import SwiftUI
import UIKit

struct CustomersListView: View {
    @EnvironmentObject private var store: AppStore

    @State private var searchText: String = ""
    @State private var selectedSeverity: CustomerSeverity? = nil
    @State private var selectedTag: String? = nil
    @State private var onlyWithHousePhoto: Bool = false
    @State private var onlyWithGPS: Bool = false
    @State private var showAddCustomer = false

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
                                    onCopyPhoneTap: {
                                        UIPasteboard.general.string = customer.normalizedPhone
                                        store.showToast("Đã copy SĐT \(customer.normalizedPhone)")
                                    },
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
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Gõ 4 số cuối SĐT, tên, Zalo, địa chỉ...")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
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
    let onCopyPhoneTap: () -> Void
    let onZaloTap: () -> Void
    let onMapTap: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack(alignment: .bottomTrailing) {
                if let firstPhoto = customer.houseImageLocalPaths.first,
                   let img = ImageStorageService.shared.loadImage(relativePath: firstPhoto) {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 46, height: 46)
                        .clipped()
                        .cornerRadius(10)
                } else {
                    ZStack {
                        customer.severity.color.opacity(0.14)
                        Image(systemName: customer.severity.iconName)
                            .font(.subheadline)
                            .foregroundColor(customer.severity.color)
                    }
                    .frame(width: 46, height: 46)
                    .cornerRadius(10)
                }

                if customer.severity != .neutral {
                    Circle()
                        .fill(customer.severity.color)
                        .frame(width: 11, height: 11)
                        .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                        .offset(x: 2, y: 2)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(customer.name.isEmpty ? "Khách \(customer.phoneLast4)" : customer.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if orderCount > 0 {
                        Text("\(orderCount) đơn")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }

                if !customer.normalizedPhone.isEmpty {
                    Text(customer.normalizedPhone)
                        .font(.caption.weight(.medium))
                        .foregroundColor(.blue)
                }

                let subLine = !customer.aiWarningSummary.isEmpty
                    ? customer.aiWarningSummary
                    : (!customer.note.isEmpty ? customer.note : customer.address)
                if !subLine.isEmpty {
                    Text(subLine)
                        .font(.caption2)
                        .foregroundColor(customer.severity == .neutral ? .secondary : customer.severity.color)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                if !customer.normalizedPhone.isEmpty {
                    Button(action: onCopyPhoneTap) {
                        Image(systemName: "doc.on.doc")
                            .font(.caption2)
                            .padding(6)
                            .background(Color.accentColor.opacity(0.12))
                            .foregroundColor(.accentColor)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Button(action: onZaloTap) {
                        Text("Zalo")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.blue.opacity(0.12))
                            .foregroundColor(.blue)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                if customer.hasCoordinates || !customer.address.isEmpty {
                    Button(action: onMapTap) {
                        Image(systemName: "map.fill")
                            .font(.caption)
                            .padding(6)
                            .background(Color.green.opacity(0.12))
                            .foregroundColor(.green)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(12)
    }
}
