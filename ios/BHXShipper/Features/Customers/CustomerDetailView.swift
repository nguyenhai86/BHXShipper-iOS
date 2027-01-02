import SwiftUI
import UIKit

struct CustomerDetailView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let customerId: String

    @State private var showEditSheet = false
    @State private var showDeleteConfirm = false
    @State private var showAddPromiseSheet = false
    @State private var editingPromise: CustomerPromise? = nil
    @State private var showAddInterestSheet = false
    @State private var editingInterest: CustomerInterest? = nil
    @State private var showHouseCamera = false
    @State private var showHouseLibrary = false
    @State private var isCapturingGPS = false
    @State private var showGPSOverwriteAlert = false
    @State private var showBarcodePicker = false
    @State private var isReadingBarcode = false
    @State private var zoomImage: UIImage? = nil
    @State private var zoomTitle: String = "Ảnh"
    @State private var cloudHouseImages: [String: UIImage] = [:]
    @State private var isLoadingCloudPhotos = false
    @State private var photoSaver = PhotoAlbumSaver()
    @State private var zaloContext: ZaloTemplateContext? = nil

    private var customer: Customer? {
        store.customer(forId: customerId)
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
        .task(id: customerId) {
            guard let cust = customer else { return }
            isLoadingCloudPhotos = true
            await store.fetchCustomerPhotosOnDemand(for: cust)
            isLoadingCloudPhotos = false
            prefetchCloudHouseImages(store.photos(for: cust))
        }
    }

    private func content(_ customer: Customer) -> some View {
        let customerOrders = store.orders(for: customer)
        let customerPhotos = store.photos(for: customer)
        let customerPromises = store.promises(for: customer)
        let openCustomerPromises = customerPromises.filter { $0.isOpen }
        let customerInterests = store.interests(for: customer)
        let totalSpent = customerOrders.filter { $0.status != .cancelled }.reduce(0) { $0 + $1.totalAmount }
        let cancelledCount = customerOrders.filter { $0.status == .cancelled }.count

        return ScrollView {
            VStack(spacing: 12) {
                // 1. Header tối giản: Tên + SĐT 1 dòng (không xuống dòng) + 4 nút Icon
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        ZStack {
                            customer.severity.color.opacity(0.14)
                            Image(systemName: customer.severity.iconName)
                                .font(.title3)
                                .foregroundColor(customer.severity.color)
                        }
                        .frame(width: 46, height: 46)
                        .clipShape(Circle())

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(customer.name.isEmpty ? "Khách \(customer.phoneLast4)" : customer.name)
                                    .font(.headline.weight(.bold))
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                if customer.severity != .neutral {
                                    CustomerSeverityBadge(severity: customer.severity)
                                } else if cancelledCount >= 2 {
                                    HStack(spacing: 3) {
                                        Image(systemName: "xmark.octagon.fill")
                                        Text("Hủy \(cancelledCount)")
                                    }
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.red.opacity(0.14))
                                    .foregroundColor(.red)
                                    .clipShape(Capsule())
                                }
                            }

                            if !customer.normalizedPhone.isEmpty {
                                HStack(spacing: 8) {
                                    Text(customer.normalizedPhone)
                                        .font(.subheadline.weight(.semibold).monospacedDigit())
                                        .foregroundColor(.blue)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .textSelection(.enabled)

                                    Button {
                                        store.toggleCustomerNoZalo(customer)
                                    } label: {
                                        HStack(spacing: 3) {
                                            Image(systemName: customer.hasNoZalo ? "nosign" : "message.badge")
                                            if customer.hasNoZalo {
                                                Text("Ko Zalo")
                                            }
                                        }
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(customer.hasNoZalo ? Color.orange.opacity(0.18) : Color(.tertiarySystemFill))
                                        .foregroundColor(customer.hasNoZalo ? .orange : .secondary)
                                        .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(customer.hasNoZalo ? "Không dùng Zalo" : "Đánh dấu không Zalo")

                                    Spacer(minLength: 0)
                                }
                            }

                            if !customer.zaloName.isEmpty {
                                Text(customer.zaloName)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }

                    // 4 nút tròn/viên thuốc chỉ dùng Icon (Gọi / Zalo / Maps / Copy)
                    HStack(spacing: 10) {
                        actionPill(icon: "phone.fill", tint: .green, disabled: customer.normalizedPhone.isEmpty) {
                            ExternalAppsHelper.callPhone(customer.phone)
                        }
                        actionPill(icon: customer.hasNoZalo ? "nosign" : "message.fill", tint: customer.hasNoZalo ? .gray : .blue, disabled: customer.effectiveZaloURL.isEmpty) {
                            if customer.hasNoZalo {
                                store.showToast("Khách không dùng Zalo")
                            } else {
                                zaloContext = ZaloTemplateContext(
                                    phone: customer.phone,
                                    customZaloLink: customer.effectiveZaloURL,
                                    customerName: customer.name,
                                    address: customer.address
                                )
                            }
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
                .cornerRadius(16)

                // 2. Cảnh báo (chỉ hiện khi có)
                if customer.hasWarning {
                    CustomerWarningBanner(customer: customer)
                }

                // 3. Gom Địa chỉ + GPS 1 chạm + Tích điểm + Ảnh nhà liên tiếp vào 1 thẻ tối giản duy nhất
                VStack(alignment: .leading, spacing: 12) {
                    // Luôn hiện hàng Địa chỉ & GPS để lấy tọa độ 1 chạm không cần bấm Sửa!
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.subheadline)
                            .foregroundColor(customer.hasCoordinates ? .orange : .secondary)
                            .frame(width: 20)

                        VStack(alignment: .leading, spacing: 3) {
                            if !customer.address.isEmpty {
                                Text(customer.address)
                                    .font(.subheadline)
                                    .fixedSize(horizontal: false, vertical: true)
                            } else {
                                Text(customer.hasCoordinates ? "Đã có tọa độ GPS" : "Chưa có địa chỉ / GPS")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }
                            if let coord = customer.coordinateDisplay {
                                Text(coord)
                                    .font(.caption2.monospaced())
                                    .foregroundColor(.secondary)
                            }
                        }

                        Spacer(minLength: 4)

                        if let coord = customer.coordinateDisplay {
                            CircleIconButton(systemName: "doc.on.doc", tint: .secondary, size: 28, accessibilityLabel: "Copy GPS") {
                                UIPasteboard.general.string = coord
                                store.showToast("Đã copy GPS")
                            }
                        }

                        Button {
                            if customer.hasCoordinates {
                                showGPSOverwriteAlert = true
                            } else {
                                captureGPSNow(for: customer)
                            }
                        } label: {
                            HStack(spacing: 4) {
                                if isCapturingGPS {
                                    ProgressView().scaleEffect(0.7)
                                } else {
                                    Image(systemName: customer.hasCoordinates ? "location.fill" : "location.circle.fill")
                                }
                                Text(customer.hasCoordinates ? "GPS" : "Lấy GPS")
                            }
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(customer.hasCoordinates ? Color.green.opacity(0.14) : Color.blue.opacity(0.15))
                            .foregroundColor(customer.hasCoordinates ? .green : .blue)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(isCapturingGPS)
                    }
                    Divider()

                    // Mã tích điểm (1 dòng gọn khi trống)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Image(systemName: "barcode")
                                .font(.subheadline)
                                .foregroundColor(.primary)
                                .frame(width: 20)
                            Text(customer.loyaltyBarcode.isEmpty ? "Tích điểm" : customer.loyaltyBarcode)
                                .font(.subheadline.weight(customer.loyaltyBarcode.isEmpty ? .medium : .semibold))
                                .foregroundColor(customer.loyaltyBarcode.isEmpty ? .secondary : .primary)
                                .lineLimit(1)
                            Spacer()
                            if !customer.loyaltyBarcode.isEmpty {
                                CircleIconButton(systemName: "doc.on.doc", tint: .secondary, size: 28, accessibilityLabel: "Copy mã") {
                                    UIPasteboard.general.string = customer.loyaltyBarcode
                                    store.showToast("Đã copy \(customer.loyaltyBarcode)")
                                }
                            }
                            Button {
                                showBarcodePicker = true
                            } label: {
                                if isReadingBarcode {
                                    ProgressView()
                                } else {
                                    Image(systemName: "barcode.viewfinder")
                                        .font(.system(size: 16, weight: .semibold))
                                        .frame(width: 32, height: 32)
                                        .background(Color.accentColor.opacity(0.14))
                                        .foregroundColor(.accentColor)
                                        .clipShape(Circle())
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(isReadingBarcode)
                            .accessibilityLabel("Đọc mã vạch")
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
                                    .frame(maxHeight: 135)
                                    .frame(maxWidth: .infinity)
                                    .padding(8)
                                    .background(Color.white)
                                    .cornerRadius(10)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Divider()

                    // Ảnh nhà (từ bảng `customer_photos`, CHỈ tải từ Cloud khi người dùng bấm mở khách hàng này!)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Image(systemName: "house.fill")
                                .font(.subheadline)
                                .foregroundColor(.teal)
                                .frame(width: 20)
                            Text("Ảnh nhà")
                                .font(.subheadline.weight(.medium))
                                .foregroundColor(customerPhotos.isEmpty ? .secondary : .primary)
                            if isLoadingCloudPhotos {
                                ProgressView()
                                    .scaleEffect(0.7)
                            } else if !customerPhotos.isEmpty {
                                Text("\(customerPhotos.count)")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.teal.opacity(0.15))
                                    .foregroundColor(.teal)
                                    .clipShape(Capsule())
                            }
                            Spacer()
                            if !customerPhotos.isEmpty {
                                let loadedAll = customerPhotos.compactMap { resolvedImage(for: $0) }
                                if !loadedAll.isEmpty {
                                    CircleIconButton(systemName: "arrow.down.to.line", tint: .secondary, size: 28, accessibilityLabel: "Lưu tất cả") {
                                        downloadAllHousePhotos(loadedAll)
                                    }
                                }
                            }
                            CircleIconButton(systemName: "photo.on.rectangle", tint: .secondary, size: 30, accessibilityLabel: "Chọn ảnh từ Thư viện") {
                                showHouseLibrary = true
                            }
                            Button {
                                showHouseCamera = true
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "camera.fill")
                                    Text(customerPhotos.isEmpty ? "Chụp" : "+")
                                }
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(customerPhotos.isEmpty ? Color.accentColor.opacity(0.16) : Color.teal.opacity(0.14))
                                .foregroundColor(customerPhotos.isEmpty ? .accentColor : .teal)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Chụp ảnh nhà liên tiếp")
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
                                                        .frame(width: 98, height: 98)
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
                                                        .font(.caption)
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
                                            .frame(width: 98, height: 98)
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

                    Divider()

                    // Hẹn có hàng / Nợ hàng (1 dòng gọn khi trống — FK8 & FK9)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Image(systemName: "megaphone.fill")
                                .font(.subheadline)
                                .foregroundColor(.indigo)
                                .frame(width: 20)
                            Text("Hẹn / Nợ hàng")
                                .font(.subheadline.weight(.medium))
                                .foregroundColor(openCustomerPromises.isEmpty ? .secondary : .primary)
                            if !openCustomerPromises.isEmpty {
                                Text("\(openCustomerPromises.count)")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.indigo.opacity(0.15))
                                    .foregroundColor(.indigo)
                                    .clipShape(Capsule())
                            }
                            Spacer()
                            Button {
                                showAddPromiseSheet = true
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 15, weight: .bold))
                                    .frame(width: 32, height: 32)
                                    .background(Color.indigo.opacity(0.14))
                                    .foregroundColor(.indigo)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Thêm hẹn / nợ hàng")
                        }

                        if !customerPromises.isEmpty {
                            VStack(spacing: 6) {
                                ForEach(customerPromises.prefix(5)) { p in
                                    let linkedOrder = store.order(forPromise: p)
                                    HStack(spacing: 8) {
                                        Image(systemName: p.isCompleted ? "checkmark.circle.fill" : p.kind.iconName)
                                            .font(.caption)
                                            .foregroundColor(p.isCompleted ? .green : p.kind.color)
                                        VStack(alignment: .leading, spacing: 3) {
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(p.itemName)
                                                    .font(.caption.weight(.bold))
                                                    .strikethrough(p.isCompleted, color: .secondary)
                                                    .foregroundColor(p.isCompleted ? .secondary : .primary)
                                                    .lineLimit(1)
                                                if !p.note.isEmpty {
                                                    Text(p.note)
                                                        .font(.caption2)
                                                        .foregroundColor(.secondary)
                                                        .lineLimit(1)
                                                }
                                            }
                                            .contentShape(Rectangle())
                                            .onTapGesture {
                                                editingPromise = p
                                            }

                                            if let ord = linkedOrder {
                                                let codeLabel: String = {
                                                    if !ord.invoiceCode.isEmpty { return ord.invoiceCode }
                                                    if !ord.deliveryCode.isEmpty { return ord.deliveryCode }
                                                    return String(ord.id.prefix(8))
                                                }()
                                                NavigationLink {
                                                    OrderDetailView(orderId: ord.id)
                                                } label: {
                                                    HStack(spacing: 3) {
                                                        Image(systemName: "doc.text.fill")
                                                            .font(.system(size: 10))
                                                        Text("Xem đơn \(codeLabel)")
                                                            .font(.caption2.weight(.bold).monospaced())
                                                            .lineLimit(1)
                                                        Image(systemName: "chevron.right")
                                                            .font(.system(size: 8, weight: .bold))
                                                    }
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 2.5)
                                                    .background(BHXTheme.emerald.opacity(0.14))
                                                    .foregroundColor(BHXTheme.emerald)
                                                    .clipShape(Capsule())
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                        Spacer()
                                        CircleIconButton(
                                            systemName: p.isCompleted ? "arrow.uturn.backward" : "checkmark",
                                            tint: p.isCompleted ? .orange : .green,
                                            size: 26,
                                            accessibilityLabel: p.isCompleted ? "Mở lại" : "Đã xong"
                                        ) {
                                            store.togglePromiseCompleted(p)
                                        }
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 6)
                                    .background(Color(.tertiarySystemGroupedBackground))
                                    .cornerRadius(9)
                                }
                            }
                        }
                    }

                    Divider()

                    // Món hay mua / Chào hàng (1 dòng gọn khi trống — FK11 & FK12)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Image(systemName: "tag.fill")
                                .font(.subheadline)
                                .foregroundColor(.teal)
                                .frame(width: 20)
                            Text("Món hay mua")
                                .font(.subheadline.weight(.medium))
                                .foregroundColor(customerInterests.isEmpty ? .secondary : .primary)
                            if !customerInterests.isEmpty {
                                Text("\(customerInterests.count)")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.teal.opacity(0.15))
                                    .foregroundColor(.teal)
                                    .clipShape(Capsule())
                            }
                            Spacer()
                            Button {
                                showAddInterestSheet = true
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 15, weight: .bold))
                                    .frame(width: 32, height: 32)
                                    .background(Color.teal.opacity(0.14))
                                    .foregroundColor(.teal)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Thêm món hay mua")
                        }

                        if !customerInterests.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(customerInterests) { item in
                                        Button {
                                            editingInterest = item
                                        } label: {
                                            HStack(spacing: 4) {
                                                if item.isHighPriority {
                                                    Image(systemName: "star.fill")
                                                        .font(.caption2)
                                                        .foregroundColor(.orange)
                                                }
                                                Text(item.productName)
                                                    .font(.caption.weight(.semibold))
                                                if !item.note.isEmpty {
                                                    Text("· \(item.note)")
                                                        .font(.caption2)
                                                        .foregroundColor(.secondary)
                                                        .lineLimit(1)
                                                }
                                            }
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(Color.teal.opacity(0.12))
                                            .foregroundColor(.primary)
                                            .clipShape(Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(16)

                // 4. Lịch sử đơn (siêu gọn)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.text")
                            .font(.caption)
                            .foregroundColor(.secondary)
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
                    .padding(.horizontal, 4)

                    if customerOrders.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "tray")
                            Text("Trống")
                        }
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color(.secondarySystemGroupedBackground))
                        .cornerRadius(14)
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
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 98)
        }
        .bhxAuroraScreen()
        .sheet(item: $zaloContext) { ctx in
            ZaloQuickTemplateSheet(context: ctx)
        }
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
        .sheet(isPresented: $showAddPromiseSheet) {
            PromiseFormSheet(prefillCustomer: customer)
        }
        .sheet(item: $editingPromise) { promise in
            PromiseFormSheet(existingPromise: promise)
        }
        .sheet(isPresented: $showAddInterestSheet) {
            CustomerInterestFormSheet(preselectedCustomer: customer)
        }
        .sheet(item: $editingInterest) { interest in
            CustomerInterestFormSheet(existingInterest: interest, preselectedCustomer: customer)
        }
        .fullScreenCover(isPresented: $showHouseCamera) {
            MultiCaptureCameraView(
                maxPhotos: 10,
                hintText: "Chạm lấy nét • Chụp liên tiếp đầu hẻm, cổng, mặt tiền nhà"
            ) { images in
                _ = store.addCustomerPhotos(images, for: customer)
            }
        }
        .sheet(isPresented: $showHouseLibrary) {
            MultiImagePicker(selectionLimit: 10) { images in
                _ = store.addCustomerPhotos(images, for: customer)
            }
            .ignoresSafeArea()
        }
        .alert("Khách đã có GPS", isPresented: $showGPSOverwriteAlert) {
            Button("Cập nhật vị trí mới") {
                captureGPSNow(for: customer)
            }
            Button("Giữ GPS cũ", role: .cancel) {}
        } message: {
            Text("Cập nhật lại tọa độ nhà khách bằng vị trí hiện tại của bạn?")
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

    private func captureGPSNow(for customer: Customer) {
        isCapturingGPS = true
        Task {
            defer { isCapturingGPS = false }
            do {
                let coord = try await LocationService.shared.requestCurrentLocation()
                store.updateCustomerGPS(customer, latitude: coord.latitude, longitude: coord.longitude)
            } catch {
                store.showToast(error.localizedDescription)
            }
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
                if let (data, _) = try? await CellularHTTPClient.shared.data(from: url),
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
