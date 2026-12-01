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
    @State private var zoomTitle: String = "Ảnh"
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
                Text("Không tìm thấy khách hàng")
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("Khách hàng")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func content(_ customer: Customer) -> some View {
        let customerOrders = store.orders(for: customer)
        let customerPhotos = store.photos(for: customer)
        let totalSpent = customerOrders.filter { $0.status != .cancelled }.reduce(0) { $0 + $1.totalAmount }
        let cancelledCount = customerOrders.filter { $0.status == .cancelled }.count

        return ScrollView {
            VStack(spacing: 12) {
                // 1. Minimalist Header + 4-Icon Action Bar
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        ZStack {
                            customer.severity.color.opacity(0.16)
                            Image(systemName: customer.severity.iconName)
                                .font(.title3)
                                .foregroundColor(customer.severity.color)
                        }
                        .frame(width: 48, height: 48)
                        .clipShape(Circle())

                        VStack(alignment: .leading, spacing: 3) {
                            Text(customer.name.isEmpty ? "Khách \(customer.phoneLast4)" : customer.name)
                                .font(.headline.weight(.bold))
                            if !customer.normalizedPhone.isEmpty {
                                HStack(spacing: 6) {
                                    Text(customer.normalizedPhone)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(.blue)
                                        .textSelection(.enabled)
                                    Button {
                                        store.toggleCustomerNoZalo(customer)
                                    } label: {
                                        HStack(spacing: 3) {
                                            Image(systemName: customer.hasNoZalo ? "nosign" : "message.badge")
                                            Text(customer.hasNoZalo ? "Ko Zalo" : "Zalo")
                                        }
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(customer.hasNoZalo ? Color.orange.opacity(0.18) : Color(.tertiarySystemFill))
                                        .foregroundColor(customer.hasNoZalo ? .orange : .secondary)
                                        .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            if !customer.zaloName.isEmpty {
                                Text(customer.zaloName)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                        CustomerSeverityBadge(severity: customer.severity)
                    }

                    // 1-Row 4-Icon Bar (Gọi / Zalo / Maps / Copy)
                    HStack(spacing: 10) {
                        actionPill(icon: "phone.fill", tint: .green, disabled: customer.normalizedPhone.isEmpty) {
                            ExternalAppsHelper.callPhone(customer.phone)
                        }
                        actionPill(icon: customer.hasNoZalo ? "nosign" : "message.fill", tint: customer.hasNoZalo ? .gray : .blue, disabled: customer.effectiveZaloURL.isEmpty) {
                            ExternalAppsHelper.openZalo(phone: customer.phone, customLink: customer.effectiveZaloURL)
                            store.showToast("Đã copy & mở Zalo")
                        }
                        actionPill(icon: "map.fill", tint: .orange, disabled: !customer.hasCoordinates && customer.address.isEmpty) {
                            ExternalAppsHelper.openGoogleMaps(latitude: customer.latitude, longitude: customer.longitude, address: customer.address)
                        }
                        actionPill(icon: "doc.on.doc", tint: .accentColor, disabled: customer.normalizedPhone.isEmpty) {
                            UIPasteboard.general.string = customer.normalizedPhone
                            store.showToast("Đã copy \(customer.normalizedPhone)")
                        }
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(14)

                // 2. Cảnh báo (chỉ hiện khi có)
                if customer.hasWarning {
                    CustomerWarningBanner(customer: customer)
                }

                // 3. Địa chỉ & GPS (ẩn khi trống)
                if !customer.address.isEmpty || customer.hasCoordinates {
                    VStack(alignment: .leading, spacing: 6) {
                        if !customer.address.isEmpty {
                            Label(customer.address, systemImage: "mappin.and.ellipse")
                                .font(.subheadline)
                        }
                        if let coord = customer.coordinateDisplay {
                            HStack {
                                Text(coord)
                                    .font(.caption2.monospaced())
                                    .foregroundColor(.secondary)
                                Spacer()
                                CircleIconButton(systemName: "doc.on.doc", tint: .accentColor, size: 26, accessibilityLabel: "Copy GPS") {
                                    UIPasteboard.general.string = coord
                                    store.showToast("Đã copy GPS")
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color(.secondarySystemGroupedBackground))
                    .cornerRadius(12)
                }

                // 4. Mã tích điểm (1 dòng gọn khi trống)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Mã tích điểm", systemImage: "barcode")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Button {
                            showBarcodePicker = true
                        } label: {
                            if isReadingBarcode {
                                ProgressView()
                            } else {
                                Image(systemName: "barcode.viewfinder")
                                    .font(.subheadline.weight(.semibold))
                            }
                        }
                        .disabled(isReadingBarcode)
                    }

                    if !customer.loyaltyBarcode.isEmpty,
                       let barcodeImg = BarcodeService.shared.generateBarcodeImage(
                        code: customer.loyaltyBarcode,
                        format: customer.loyaltyBarcodeFormat
                       ) {
                        Button {
                            zoomTitle = customer.name
                            zoomImage = barcodeImg
                        } label: {
                            Image(uiImage: barcodeImg)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxHeight: 145)
                                .frame(maxWidth: .infinity)
                                .padding(8)
                                .background(Color.white)
                                .cornerRadius(10)
                        }
                        .buttonStyle(.plain)

                        HStack(spacing: 10) {
                            Button {
                                UIPasteboard.general.string = customer.loyaltyBarcode
                                store.showToast("Đã copy \(customer.loyaltyBarcode)")
                            } label: {
                                Label(customer.loyaltyBarcode, systemImage: "doc.on.doc")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)

                            CircleIconButton(systemName: "arrow.up.left.and.arrow.down.right", tint: .accentColor, size: 34, accessibilityLabel: "Phóng to") {
                                zoomTitle = customer.name
                                zoomImage = barcodeImg
                            }
                        }
                    }
                }
                .padding(12)
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(12)

                // 5. Ảnh nhà (từ bảng `customer_photos` — FK2 & FK3)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Ảnh nhà (\(customerPhotos.count))", systemImage: "house.fill")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        if !customerPhotos.isEmpty {
                            let loadedAll = customerPhotos.compactMap { resolvedImage(for: $0) }
                            if !loadedAll.isEmpty {
                                CircleIconButton(systemName: "arrow.down.to.line", tint: .accentColor, size: 28, accessibilityLabel: "Lưu tất cả") {
                                    downloadAllHousePhotos(loadedAll)
                                }
                            }
                        }
                        Menu {
                            Button { showHouseCamera = true } label: {
                                Label("Chụp", systemImage: "camera")
                            }
                            Button { showHouseLibrary = true } label: {
                                Label("Thư viện", systemImage: "photo.on.rectangle")
                            }
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.title3)
                        }
                    }

                    if !customerPhotos.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Array(customerPhotos.enumerated()), id: \.element.id) { idx, photo in
                                    if let img = resolvedImage(for: photo) {
                                        ZStack(alignment: .bottomTrailing) {
                                            Button {
                                                zoomTitle = "\(customer.name) (\(idx + 1))"
                                                zoomImage = img
                                            } label: {
                                                Image(uiImage: img)
                                                    .resizable()
                                                    .aspectRatio(contentMode: .fill)
                                                    .frame(width: 108, height: 108)
                                                    .clipped()
                                                    .cornerRadius(10)
                                            }
                                            .buttonStyle(.plain)
                                            .contextMenu {
                                                Button {
                                                    saveSingleHousePhoto(img)
                                                } label: {
                                                    Label("Lưu về Ảnh", systemImage: "arrow.down.to.line")
                                                }
                                                Button(role: .destructive) {
                                                    store.deleteCustomerPhoto(photo)
                                                    store.showToast("Đã xóa ảnh")
                                                } label: {
                                                    Label("Xóa ảnh", systemImage: "trash")
                                                }
                                            }

                                            Button {
                                                saveSingleHousePhoto(img)
                                            } label: {
                                                Image(systemName: "arrow.down.circle.fill")
                                                    .font(.subheadline)
                                                    .foregroundColor(.white)
                                                    .background(Color.black.opacity(0.45).clipShape(Circle()))
                                                    .padding(4)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    } else {
                                        ZStack {
                                            Color(.tertiarySystemFill)
                                            ProgressView()
                                        }
                                        .frame(width: 108, height: 108)
                                        .cornerRadius(10)
                                    }
                                }
                            }
                        }
                        .onAppear {
                            prefetchCloudHouseImages(customerPhotos)
                        }
                    }
                }
                .padding(12)
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(12)

                // 6. Lịch sử đơn
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Đơn (\(customerOrders.count))")
                            .font(.caption.weight(.bold))
                            .foregroundColor(.secondary)
                        Spacer()
                        if cancelledCount > 0 {
                            Text("\(cancelledCount) hủy")
                                .font(.caption2.weight(.bold))
                                .foregroundColor(.red)
                        }
                        if totalSpent > 0 {
                            Text(totalSpent.vndFormatted)
                                .font(.caption.weight(.bold))
                                .foregroundColor(.accentColor)
                        }
                    }

                    if customerOrders.isEmpty {
                        Text("Chưa có đơn")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(14)
                            .background(Color(.secondarySystemGroupedBackground))
                            .cornerRadius(12)
                    } else {
                        VStack(spacing: 8) {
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
            }
            .padding(14)
        }
        .background(Color(.systemGroupedBackground))
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button { showEditSheet = true } label: {
                        Label("Sửa", systemImage: "pencil")
                    }
                    Button(role: .destructive) { showDeleteConfirm = true } label: {
                        Label("Xóa khách", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showEditSheet) {
            CustomerFormView(existingCustomer: customer)
        }
        .sheet(isPresented: $showHouseCamera) {
            ImagePicker(sourceType: .camera) { img in
                if store.addCustomerPhoto(image: img, for: customer) != nil {
                    store.showToast("Đã lưu ảnh nhà")
                }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showHouseLibrary) {
            ImagePicker(sourceType: .photoLibrary) { img in
                if store.addCustomerPhoto(image: img, for: customer) != nil {
                    store.showToast("Đã lưu ảnh nhà")
                }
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
        .confirmationDialog("Xóa khách hàng?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Xóa", role: .destructive) {
                store.deleteCustomer(customer)
                dismiss()
            }
            Button("Hủy", role: .cancel) {}
        }
    }

    private func actionPill(icon: String, tint: Color, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(disabled ? Color(.tertiarySystemFill) : tint.opacity(0.15))
                .foregroundColor(disabled ? .secondary : tint)
                .cornerRadius(11)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    private func resolvedImage(for photo: CustomerPhoto) -> UIImage? {
        if let local = ImageStorageService.shared.loadImage(relativePath: photo.localPath) {
            return local
        }
        if let url = photo.cloudUrl, let cached = cloudHouseImages[url] {
            return cached
        }
        return nil
    }

    private func prefetchCloudHouseImages(_ photos: [CustomerPhoto]) {
        for photo in photos {
            if ImageStorageService.shared.loadImage(relativePath: photo.localPath) != nil { continue }
            guard let urlStr = photo.cloudUrl, !urlStr.isEmpty, cloudHouseImages[urlStr] == nil,
                  let url = URL(string: urlStr) else { continue }
            Task {
                if let (data, _) = try? await URLSession.shared.data(from: url),
                   let img = UIImage(data: data) {
                    cloudHouseImages[urlStr] = img
                }
            }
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
                store.showToast("Đã đọc Barcode: \(detected.code)")
            } else if let aiFallback = await GeminiService.shared.extractLoyaltyBarcodeFallback(image, settings: store.settings) {
                var updated = customer
                updated.loyaltyBarcode = aiFallback
                updated.loyaltyBarcodeFormat = .code128
                store.saveCustomer(updated)
                store.showToast("AI đọc Barcode: \(aiFallback)")
            } else {
                store.showToast("Không đọc được mã vạch")
            }
        }
    }

    private func saveSingleHousePhoto(_ image: UIImage) {
        photoSaver.save(image) { error in
            DispatchQueue.main.async {
                store.showToast(error == nil ? "Đã lưu ảnh" : "Lỗi lưu ảnh")
            }
        }
    }

    private func downloadAllHousePhotos(_ images: [UIImage]) {
        guard !images.isEmpty else { return }
        for img in images {
            UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
        }
        store.showToast("Đã lưu \(images.count) ảnh")
    }
}
