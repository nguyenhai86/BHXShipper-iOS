import SwiftUI
import UIKit

struct CustomerDetailView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let customerId: String

    @State private var showEditSheet = false
    @State private var showDeleteConfirm = false
    @State private var showHouseCamera = false
    @State private var showHouseLibrary = false
    @State private var showBarcodePicker = false
    @State private var isReadingBarcode = false
    @State private var zoomImage: UIImage? = nil
    @State private var zoomTitle: String = "Hình nhà khách"
    @State private var cloudHouseImages: [String: UIImage] = [:]
    @State private var photoSaver = PhotoAlbumSaver()

    private var customer: Customer? {
        store.customers.first { $0.id == customerId }
    }

    var body: some View {
        Group {
            if let customer = customer {
                content(customer)
            } else {
                Text("Không tìm thấy khách hàng.")
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("Hồ sơ khách hàng")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func content(_ customer: Customer) -> some View {
        let customerOrders = store.orders(for: customer)
        let totalSpent = customerOrders.filter { $0.status != .cancelled }.reduce(0) { $0 + $1.totalAmount }
        let cancelledCount = customerOrders.filter { $0.status == .cancelled }.count

        return ScrollView {
            VStack(spacing: 16) {
                // 1. Header & Quick Actions (Call / Zalo / Maps)
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        ZStack {
                            customer.severity.color.opacity(0.16)
                            Image(systemName: customer.severity.iconName)
                                .font(.title2)
                                .foregroundColor(customer.severity.color)
                        }
                        .frame(width: 56, height: 56)
                        .clipShape(Circle())

                        VStack(alignment: .leading, spacing: 4) {
                            Text(customer.name.isEmpty ? "Khách chưa đặt tên" : customer.name)
                                .font(.title3.weight(.bold))
                            if !customer.normalizedPhone.isEmpty {
                                HStack(spacing: 6) {
                                    Text(customer.normalizedPhone)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(.blue)
                                        .textSelection(.enabled)
                                    Button {
                                        UIPasteboard.general.string = customer.normalizedPhone
                                        store.showToast("Đã copy SĐT \(customer.normalizedPhone)")
                                    } label: {
                                        Image(systemName: "doc.on.doc")
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 4)
                                            .background(Color.accentColor.opacity(0.14))
                                            .foregroundColor(.accentColor)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            if !customer.zaloName.isEmpty {
                                Text("Zalo: \(customer.zaloName)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            CustomerSeverityBadge(severity: customer.severity)
                            SyncStatusBadge(status: customer.syncStatus)
                        }
                    }

                    HStack(spacing: 10) {
                        Button {
                            ExternalAppsHelper.callPhone(customer.phone)
                        } label: {
                            Label("Gọi điện", systemImage: "phone.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        .disabled(customer.normalizedPhone.isEmpty)

                        Button {
                            ExternalAppsHelper.openZalo(phone: customer.phone, customLink: customer.effectiveZaloURL)
                            store.showToast("Đã copy \(customer.normalizedPhone) & mở Zalo")
                        } label: {
                            Label("Tìm Zalo", systemImage: "message.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.blue)
                        .disabled(customer.effectiveZaloURL.isEmpty)

                        Button {
                            ExternalAppsHelper.openGoogleMaps(
                                latitude: customer.latitude,
                                longitude: customer.longitude,
                                address: customer.address
                            )
                        } label: {
                            Label("Maps", systemImage: "map.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .disabled(!customer.hasCoordinates && customer.address.isEmpty)
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(14)

                // 2. AI Severity Warning & Notes Card
                if customer.hasWarning {
                    CustomerWarningBanner(customer: customer)
                }

                // 3. Address & GPS Card
                VStack(alignment: .leading, spacing: 8) {
                    Text("Địa chỉ & Tọa độ Google Maps")
                        .font(.headline)
                    if !customer.address.isEmpty {
                        Label(customer.address, systemImage: "house.fill")
                            .font(.subheadline)
                    } else {
                        Text("Chưa có địa chỉ cụ thể")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    if let coord = customer.coordinateDisplay {
                        HStack {
                            Label("Tọa độ GPS: \(coord)", systemImage: "mappin.and.ellipse")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.green)
                            Spacer()
                            Button("Copy") {
                                UIPasteboard.general.string = coord
                                store.showToast("Đã copy tọa độ GPS")
                            }
                            .font(.caption.weight(.bold))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(14)

                // 3.5. Thẻ Mã Tích Điểm (Đọc từ ảnh Barcode & Tái tạo lại sắc nét cho máy quét siêu thị)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("Mã tích điểm (Barcode)", systemImage: "barcode")
                            .font(.headline)
                        Spacer()
                        Button {
                            showBarcodePicker = true
                        } label: {
                            if isReadingBarcode {
                                ProgressView()
                            } else {
                                Label(customer.loyaltyBarcode.isEmpty ? "Đọc từ ảnh" : "Đổi ảnh", systemImage: "barcode.viewfinder")
                                    .font(.caption.weight(.semibold))
                            }
                        }
                        .disabled(isReadingBarcode)
                    }

                    if customer.loyaltyBarcode.isEmpty {
                        Text("Chọn ảnh chụp màn hình chứa mã vạch tích điểm khách gửi — app sẽ tự đọc mã và tạo lại Barcode sắc nét để quét tại quầy.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else if let barcodeImg = BarcodeService.shared.generateBarcodeImage(
                        code: customer.loyaltyBarcode,
                        format: customer.loyaltyBarcodeFormat
                    ) {
                        Button {
                            zoomTitle = "Mã tích điểm — \(customer.name)"
                            zoomImage = barcodeImg
                        } label: {
                            Image(uiImage: barcodeImg)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxHeight: 170)
                                .frame(maxWidth: .infinity)
                                .padding(8)
                                .background(Color.white)
                                .cornerRadius(12)
                        }
                        .buttonStyle(.plain)

                        HStack(spacing: 10) {
                            Button {
                                UIPasteboard.general.string = customer.loyaltyBarcode
                                store.showToast("Đã copy mã tích điểm: \(customer.loyaltyBarcode)")
                            } label: {
                                Label("Copy mã", systemImage: "doc.on.doc")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)

                            Button {
                                zoomTitle = "Mã tích điểm — \(customer.name)"
                                zoomImage = barcodeImg
                            } label: {
                                Label("Phóng to / Tải về", systemImage: "arrow.up.left.and.arrow.down.right")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(14)

                // 4. House Photos Gallery (Hình nhà khách — hỗ trợ tải xuống cả ảnh máy & ảnh Cloud)
                let allHouseImages = resolvedHouseImages(for: customer)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("Hình ảnh nhà khách (\(max(customer.houseImageLocalPaths.count, customer.houseImageCloudUrls.count)))", systemImage: "house.and.flag.fill")
                            .font(.headline)
                        Spacer()
                        if !allHouseImages.isEmpty {
                            Button {
                                downloadAllHousePhotos(allHouseImages)
                            } label: {
                                Image(systemName: "arrow.down.circle")
                                    .font(.title3)
                            }
                            .buttonStyle(.plain)
                        }
                        Menu {
                            Button {
                                showHouseCamera = true
                            } label: {
                                Label("Chụp ảnh nhà ngay", systemImage: "camera")
                            }
                            Button {
                                showHouseLibrary = true
                            } label: {
                                Label("Chọn từ Thư viện", systemImage: "photo.on.rectangle")
                            }
                        } label: {
                            Label("Thêm ảnh", systemImage: "plus.circle.fill")
                                .font(.subheadline.weight(.semibold))
                        }
                    }

                    if customer.houseImageLocalPaths.isEmpty && customer.houseImageCloudUrls.isEmpty {
                        Text("Chưa có ảnh nhà khách. Chụp mặt tiền nhà hoặc đầu hẻm để các lần giao sau tìm nhà cực nhanh!")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(Array(allHouseImages.enumerated()), id: \.offset) { idx, img in
                                    ZStack(alignment: .bottomTrailing) {
                                        Button {
                                            zoomTitle = "Nhà \(customer.name) (\(idx + 1))"
                                            zoomImage = img
                                        } label: {
                                            Image(uiImage: img)
                                                .resizable()
                                                .aspectRatio(contentMode: .fill)
                                                .frame(width: 120, height: 120)
                                                .clipped()
                                                .cornerRadius(12)
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            saveSingleHousePhoto(img)
                                        } label: {
                                            Image(systemName: "arrow.down.circle.fill")
                                                .font(.title3)
                                                .foregroundColor(.white)
                                                .background(Color.black.opacity(0.45).clipShape(Circle()))
                                                .padding(6)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        .onAppear {
                            prefetchCloudHouseImages(for: customer)
                        }
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(14)

                // 5. Full Order History of this Customer
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Lịch sử đơn hàng (\(customerOrders.count))")
                            .font(.headline)
                        Spacer()
                        Text("Tổng: \(totalSpent.vndFormatted)")
                            .font(.caption.weight(.bold))
                            .foregroundColor(.accentColor)
                    }

                    if cancelledCount > 0 {
                        Text("Khách này có \(cancelledCount) đơn bị hủy / hoàn đơn.")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.red)
                    }

                    if customerOrders.isEmpty {
                        Text("Chưa có đơn hàng nào liên kết với khách này.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(.secondarySystemGroupedBackground))
                            .cornerRadius(12)
                    } else {
                        VStack(spacing: 10) {
                            ForEach(customerOrders) { order in
                                NavigationLink {
                                    OrderDetailView(orderId: order.id)
                                } label: {
                                    OrderRowCard(order: order, linkedCustomer: customer)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // Delete Customer
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Label("Xóa hồ sơ khách hàng", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.bordered)
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("Sửa") { showEditSheet = true }
            }
        }
        .sheet(isPresented: $showEditSheet) {
            CustomerFormView(existingCustomer: customer)
        }
        .sheet(isPresented: $showHouseCamera) {
            ImagePicker(sourceType: .camera) { img in
                addHousePhoto(img, to: customer)
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showHouseLibrary) {
            ImagePicker(sourceType: .photoLibrary) { img in
                addHousePhoto(img, to: customer)
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showBarcodePicker) {
            ImagePicker(sourceType: .photoLibrary) { img in
                scanAndSaveLoyaltyBarcode(img, for: customer)
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: Binding(
            get: { zoomImage != nil },
            set: { if !$0 { zoomImage = nil } }
        )) {
            if let img = zoomImage {
                ZoomableImageView(image: img, title: zoomTitle)
            }
        }
        .confirmationDialog("Xóa khách hàng này? (Các đơn hàng cũ vẫn được giữ lại)", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Xóa khách hàng", role: .destructive) {
                store.deleteCustomer(customer)
                dismiss()
            }
            Button("Hủy", role: .cancel) {}
        }
    }

    private func addHousePhoto(_ image: UIImage, to customer: Customer) {
        if let saved = ImageStorageService.shared.saveImage(image, folder: .housePhotos, maxDimension: 1600, quality: 0.78) {
            var updated = customer
            updated.houseImageLocalPaths.append(saved)
            store.saveCustomer(updated)
            store.showToast("Đã lưu ảnh nhà khách trên máy!")
        }
    }

    private func scanAndSaveLoyaltyBarcode(_ image: UIImage, for customer: Customer) {
        isReadingBarcode = true
        Task {
            defer { isReadingBarcode = false }
            if let detected = await BarcodeService.shared.detectBarcode(in: image) {
                var updated = customer
                updated.loyaltyBarcode = detected.code
                updated.loyaltyBarcodeFormat = detected.format
                store.saveCustomer(updated)
                store.showToast("Đã đọc & tạo lại Barcode: \(detected.code)")
            } else if let aiFallback = await GeminiService.shared.extractLoyaltyBarcodeFallback(image, settings: store.settings) {
                var updated = customer
                updated.loyaltyBarcode = aiFallback
                updated.loyaltyBarcodeFormat = .code128
                store.saveCustomer(updated)
                store.showToast("AI đã đọc & tạo lại Barcode: \(aiFallback)")
            } else {
                store.showToast("Không đọc được mã vạch trong ảnh vừa chọn!")
            }
        }
    }

    private func resolvedHouseImages(for customer: Customer) -> [UIImage] {
        var result: [UIImage] = []
        let totalCount = max(customer.houseImageLocalPaths.count, customer.houseImageCloudUrls.count)
        for i in 0..<totalCount {
            if i < customer.houseImageLocalPaths.count,
               let localImg = ImageStorageService.shared.loadImage(relativePath: customer.houseImageLocalPaths[i]) {
                result.append(localImg)
            } else if i < customer.houseImageCloudUrls.count,
                      let cloudImg = cloudHouseImages[customer.houseImageCloudUrls[i]] {
                result.append(cloudImg)
            }
        }
        return result
    }

    private func prefetchCloudHouseImages(for customer: Customer) {
        for (idx, urlStr) in customer.houseImageCloudUrls.enumerated() {
            let hasLocal = idx < customer.houseImageLocalPaths.count
                && ImageStorageService.shared.loadImage(relativePath: customer.houseImageLocalPaths[idx]) != nil
            if hasLocal || cloudHouseImages[urlStr] != nil { continue }
            guard let url = URL(string: urlStr) else { continue }
            Task {
                if let (data, _) = try? await URLSession.shared.data(from: url),
                   let img = UIImage(data: data) {
                    cloudHouseImages[urlStr] = img
                }
            }
        }
    }

    private func saveSingleHousePhoto(_ image: UIImage) {
        photoSaver.save(image) { error in
            DispatchQueue.main.async {
                if let err = error {
                    store.showToast("Lỗi tải ảnh: \(err.localizedDescription)")
                } else {
                    store.showToast("Đã tải ảnh nhà khách về Ảnh iPhone!")
                }
            }
        }
    }

    private func downloadAllHousePhotos(_ images: [UIImage]) {
        guard !images.isEmpty else { return }
        for img in images {
            UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
        }
        store.showToast("Đã tải \(images.count) ảnh nhà khách về Ảnh iPhone!")
    }
}
