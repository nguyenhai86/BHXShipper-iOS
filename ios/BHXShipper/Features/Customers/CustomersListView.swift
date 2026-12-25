import SwiftUI
import UIKit

struct CustomersListView: View {
    @EnvironmentObject private var store: AppStore

    @State private var searchText: String = ""
    @State private var selectedSeverity: CustomerSeverity? = nil
    @State private var onlyWithHousePhoto: Bool = false
    @State private var onlyWithGPS: Bool = false
    @State private var onlyWithBarcode: Bool = false
    @State private var onlyMissingInfo: Bool = false
    @State private var showAddCustomer = false
    @State private var showSyncContactsConfirm = false
    @State private var isSyncingContacts = false
    @State private var quickBarcodePreview: (image: UIImage, title: String)? = nil
    @State private var quickCameraCustomer: Customer? = nil
    @State private var quickGPSOverwriteCustomer: Customer? = nil
    @State private var zaloContext: ZaloTemplateContext? = nil

    private var filteredCustomers: [Customer] {
        let normQuery = searchText.vietnameseNormalized
        let digitsOnly = searchText.filter { $0.isNumber }

        return store.customers.filter { customer in
            if let sev = selectedSeverity, customer.severity != sev { return false }
            if onlyWithHousePhoto && store.photos(for: customer).isEmpty { return false }
            if onlyWithGPS && !customer.hasCoordinates { return false }
            if onlyWithBarcode && customer.loyaltyBarcode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
            if onlyMissingInfo && !store.isCustomerMissingLocationOrPhoto(customer) { return false }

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
                // 5 compact icon-first filter chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        filterChip("Tất cả (\(store.customers.count))", icon: nil, color: .accentColor, isSelected: selectedSeverity == nil && !onlyWithHousePhoto && !onlyWithGPS && !onlyWithBarcode && !onlyMissingInfo) {
                            selectedSeverity = nil
                            onlyWithHousePhoto = false
                            onlyWithGPS = false
                            onlyWithBarcode = false
                            onlyMissingInfo = false
                        }
                        let missingCount = store.customers.filter { store.isCustomerMissingLocationOrPhoto($0) }.count
                        if missingCount > 0 {
                            filterChip("Thiếu GPS/Ảnh (\(missingCount))", icon: "location.slash", color: .orange, isSelected: onlyMissingInfo) {
                                onlyMissingInfo.toggle()
                                if onlyMissingInfo {
                                    onlyWithHousePhoto = false
                                    onlyWithGPS = false
                                }
                            }
                        }
                        let barcodeCount = store.customers.filter { !$0.loyaltyBarcode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
                        filterChip(barcodeCount > 0 ? "Tích điểm (\(barcodeCount))" : "Tích điểm", icon: "barcode", color: .purple, isSelected: onlyWithBarcode) {
                            onlyWithBarcode.toggle()
                        }
                        ForEach([CustomerSeverity.red, .amber], id: \.self) { sev in
                            filterChip(sev.shortName, icon: sev.iconName, color: sev.color, isSelected: selectedSeverity == sev) {
                                selectedSeverity = (selectedSeverity == sev) ? nil : sev
                            }
                        }
                        filterChip("Nhà", icon: "house.fill", color: .teal, isSelected: onlyWithHousePhoto) {
                            onlyWithHousePhoto.toggle()
                        }
                        filterChip("GPS", icon: "mappin", color: .blue, isSelected: onlyWithGPS) {
                            onlyWithGPS.toggle()
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }

                if filteredCustomers.isEmpty {
                    VStack(spacing: 8) {
                        Spacer()
                        Image(systemName: "person.2.slash")
                            .font(.system(size: 36))
                            .foregroundColor(.secondary)
                        Text("Chưa có khách hàng")
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(.secondary)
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
                                    firstPhotoPath: store.photos(for: customer).first?.localPath,
                                    orderCount: store.orders(for: customer).count,
                                    onCopyPhoneTap: {
                                        UIPasteboard.general.string = customer.normalizedPhone
                                        store.showToast("Đã copy \(customer.normalizedPhone)")
                                    },
                                    onZaloTap: {
                                        zaloContext = ZaloTemplateContext(
                                            phone: customer.phone,
                                            customZaloLink: customer.effectiveZaloURL,
                                            customerName: customer.name,
                                            address: customer.address
                                        )
                                    },
                                    onNoZaloTap: {
                                        store.showToast("Khách không dùng Zalo")
                                    },
                                    onMapTap: {
                                        ExternalAppsHelper.openGoogleMaps(
                                            latitude: customer.latitude,
                                            longitude: customer.longitude,
                                            address: customer.address
                                        )
                                    },
                                    onBarcodeTap: {
                                        if let img = BarcodeService.shared.generateBarcodeImage(
                                            code: customer.loyaltyBarcode,
                                            format: customer.loyaltyBarcodeFormat
                                        ) {
                                            quickBarcodePreview = (img, "\(customer.name) • \(customer.loyaltyBarcode)")
                                        }
                                    }
                                )
                            }
                            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                Button {
                                    if customer.hasCoordinates {
                                        quickGPSOverwriteCustomer = customer
                                    } else {
                                        captureCustomerGPS(customer)
                                    }
                                } label: {
                                    Label("Lấy GPS", systemImage: "location.fill")
                                }
                                .tint(.blue)

                                Button {
                                    quickCameraCustomer = customer
                                } label: {
                                    Label("Ảnh nhà", systemImage: "camera.fill")
                                }
                                .tint(.teal)
                            }
                            .listRowInsets(EdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12))
                            .listRowBackground(Color.clear)
                        }

                        Color.clear
                            .frame(height: 92)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .bhxAuroraScreen()
            .navigationTitle("Khách hàng")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Tên, SĐT...")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        showSyncContactsConfirm = true
                    } label: {
                        if isSyncingContacts {
                            ProgressView()
                        } else {
                            Image(systemName: "person.crop.circle.badge.checkmark")
                        }
                    }
                    .disabled(isSyncingContacts || store.customers.isEmpty)
                    .accessibilityLabel("Đồng bộ sang Danh bạ iPhone")
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showAddCustomer = true
                    } label: {
                        Image(systemName: "person.badge.plus")
                    }
                }
            }
            .confirmationDialog(
                "Đồng bộ \(store.customers.count) khách vào nhóm \"Bách Hóa Xanh\" trên Danh bạ iPhone?",
                isPresented: $showSyncContactsConfirm,
                titleVisibility: .visible
            ) {
                Button("Đồng bộ ngay") {
                    isSyncingContacts = true
                    Task {
                        await store.syncAllCustomersToPhoneContacts()
                        isSyncingContacts = false
                    }
                }
                Button("Hủy", role: .cancel) {}
            }
            .sheet(isPresented: $showAddCustomer) {
                CustomerFormView(existingCustomer: nil)
            }
            .sheet(item: $zaloContext) { ctx in
                ZaloQuickTemplateSheet(context: ctx)
            }
            .sheet(isPresented: Binding(
                get: { quickBarcodePreview != nil },
                set: { if !$0 { quickBarcodePreview = nil } }
            )) {
                if let item = quickBarcodePreview {
                    ZoomableImageView(image: item.image, title: item.title)
                }
            }
            .fullScreenCover(item: $quickCameraCustomer) { cust in
                MultiCaptureCameraView(
                    maxPhotos: 10,
                    hintText: "Chạm lấy nét • Chụp liên tiếp đầu hẻm, cổng, mặt tiền nhà"
                ) { images in
                    _ = store.addCustomerPhotos(images, for: cust)
                }
            }
            .alert(
                "Khách đã có GPS",
                isPresented: Binding(
                    get: { quickGPSOverwriteCustomer != nil },
                    set: { if !$0 { quickGPSOverwriteCustomer = nil } }
                )
            ) {
                Button("Cập nhật vị trí mới") {
                    if let target = quickGPSOverwriteCustomer {
                        quickGPSOverwriteCustomer = nil
                        captureCustomerGPS(target)
                    }
                }
                Button("Giữ GPS cũ", role: .cancel) {
                    quickGPSOverwriteCustomer = nil
                }
            } message: {
                Text("Cập nhật lại tọa độ nhà khách bằng vị trí hiện tại của bạn?")
            }
        }
    }

    private func captureCustomerGPS(_ customer: Customer) {
        Task {
            do {
                let coord = try await LocationService.shared.requestCurrentLocation()
                store.updateCustomerGPS(customer, latitude: coord.latitude, longitude: coord.longitude)
            } catch {
                store.showToast(error.localizedDescription)
            }
        }
    }

    private func filterChip(_ title: String, icon: String?, color: Color, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.caption2)
                }
                Text(title)
                    .font(.caption.weight(.semibold))
            }
            .padding(.horizontal, 10)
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
    let firstPhotoPath: String?
    let orderCount: Int
    let onCopyPhoneTap: () -> Void
    let onZaloTap: () -> Void
    let onNoZaloTap: () -> Void
    let onMapTap: () -> Void
    let onBarcodeTap: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack(alignment: .bottomTrailing) {
                if let img = ImageStorageService.shared.loadThumbnail(relativePath: firstPhotoPath, maxPixelSize: 180) {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 44, height: 44)
                        .clipped()
                        .cornerRadius(10)
                } else {
                    ZStack {
                        customer.severity.color.opacity(0.14)
                        Image(systemName: customer.severity.iconName)
                            .font(.subheadline)
                            .foregroundColor(customer.severity.color)
                    }
                    .frame(width: 44, height: 44)
                    .cornerRadius(10)
                }

                if customer.severity != .neutral {
                    Circle()
                        .fill(customer.severity.color)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                        .offset(x: 2, y: 2)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(customer.name.isEmpty ? "Khách \(customer.phoneLast4)" : customer.name)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                    if orderCount > 0 {
                        Text("\(orderCount)")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color(.tertiarySystemFill))
                            .foregroundColor(.secondary)
                            .clipShape(Capsule())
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
                if !customer.loyaltyBarcode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    CircleIconButton(systemName: "barcode", tint: .purple, size: 30, accessibilityLabel: "Mã tích điểm", action: onBarcodeTap)
                }
                if !customer.normalizedPhone.isEmpty {
                    CircleIconButton(systemName: "doc.on.doc", tint: .secondary, size: 30, accessibilityLabel: "Copy SĐT", action: onCopyPhoneTap)
                    if customer.hasNoZalo {
                        CircleIconButton(systemName: "nosign", tint: .orange, size: 30, accessibilityLabel: "Không Zalo", action: onNoZaloTap)
                    } else {
                        CircleIconButton(systemName: "message.fill", tint: .blue, size: 30, accessibilityLabel: "Zalo", action: onZaloTap)
                    }
                }
                if customer.hasCoordinates || !customer.address.isEmpty {
                    CircleIconButton(systemName: "map.fill", tint: .green, size: 30, accessibilityLabel: "Maps", action: onMapTap)
                }
            }
        }
        .padding(.leading, customer.severity == .neutral ? 10 : 14)
        .padding(.trailing, 10)
        .padding(.vertical, 9)
        .bhxModernCard(
            cornerRadius: 15,
            accentStrip: customer.severity == .neutral ? nil : customer.severity.color
        )
    }
}
