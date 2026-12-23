import SwiftUI
import UIKit

/// Form Thêm / Sửa khách hàng V4.0:
/// - Ràng buộc 1 SĐT = 1 Khách hàng duy nhất
/// - AI Local trên iPhone (0 token) + nút hỏi Gemini tùy chọn
/// - Ảnh nhà lưu vào bảng con `customer_photos` (FK2 `customer_id` + FK3 `customer_phone`)
struct CustomerFormView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let existingCustomer: Customer?
    var prefillCustomer: Customer? = nil
    var onSaved: ((Customer) -> Void)? = nil

    @State private var customer: Customer = Customer()
    @State private var pendingNewPhotos: [UIImage] = []
    @State private var photoIdsToDelete: Set<String> = []

    @State private var isAnalyzingNoteAI = false
    @State private var didAnalyzeCurrentNoteWithAI = false
    @State private var isLocatingGPS = false
    @State private var isParsingMapLink = false
    @State private var userManuallyPickedSeverity = false
    @State private var statusMessage: String? = nil

    @State private var showHouseCamera = false
    @State private var showHouseLibrary = false
    @State private var showBarcodeImagePicker = false
    @State private var isReadingBarcode = false
    @State private var barcodeStatusMessage: String? = nil

    private let quickTags: [String] = [
        "Hay bùng hàng",
        "Khó tính",
        "Yêu cầu bỏ bọc",
        "Gọi trước",
        "Khách quen",
        "Dễ tính"
    ]

    private var duplicatePhoneOwner: Customer? {
        store.findDuplicatePhoneCustomer(phone: customer.phone, excludingId: customer.id)
    }

    private var savedPhotosForCustomer: [CustomerPhoto] {
        store.photos(for: customer).filter { !photoIdsToDelete.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            Form {
                // 1. Tên & SĐT
                Section("Khách hàng") {
                    TextField("Tên khách hàng", text: $customer.name)
                        .textInputAutocapitalization(.words)
                    TextField("Số điện thoại", text: $customer.phone)
                        .keyboardType(.phonePad)

                    if let owner = duplicatePhoneOwner {
                        VStack(alignment: .leading, spacing: 5) {
                            Label("SĐT thuộc \"\(owner.name)\"", systemImage: "exclamationmark.triangle.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.red)
                            Button("Mở \"\(owner.name)\" để sửa") {
                                customer = owner
                                photoIdsToDelete.removeAll()
                                didAnalyzeCurrentNoteWithAI = false
                            }
                            .font(.caption.weight(.bold))
                        }
                    }

                    Toggle("Không dùng Zalo", isOn: $customer.hasNoZalo)
                }

                // 2. Lưu ý & Màu AI Local
                Section("Lưu ý") {
                    TextField("Ghi chú...", text: $customer.note, axis: .vertical)
                        .lineLimit(2...5)
                        .onChange(of: customer.note) { newVal in
                            didAnalyzeCurrentNoteWithAI = false
                            let trimmed = newVal.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !userManuallyPickedSeverity {
                                let localAI = LocalCustomerNoteAI.shared.analyze(trimmed)
                                customer.severity = localAI.severity
                                customer.aiWarningSummary = localAI.shortWarning
                                customer.tags = localAI.suggestedTags
                            }
                        }

                    if !customer.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        HStack(spacing: 8) {
                            Label(
                                customer.aiWarningSummary.isEmpty ? customer.severity.shortName : customer.aiWarningSummary,
                                systemImage: "cpu"
                            )
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(customer.severity.color)
                            .lineLimit(1)

                            Spacer()

                            if store.settings.isGeminiConfigured {
                                Button {
                                    analyzeNoteWithAI()
                                } label: {
                                    HStack(spacing: 4) {
                                        if isAnalyzingNoteAI {
                                            ProgressView().scaleEffect(0.7)
                                        } else {
                                            Image(systemName: "sparkles")
                                        }
                                        Text("Gemini")
                                            .font(.caption2.weight(.semibold))
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.accentColor.opacity(0.12))
                                    .foregroundColor(.accentColor)
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .disabled(isAnalyzingNoteAI)
                            }
                        }
                    }

                    HStack(spacing: 7) {
                        ForEach(CustomerSeverity.allCases) { sev in
                            let selected = (customer.severity == sev)
                            Button {
                                userManuallyPickedSeverity = true
                                customer.severity = sev
                            } label: {
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(sev.color)
                                        .frame(width: 9, height: 9)
                                    Text(sev.shortName)
                                        .font(.caption2.weight(selected ? .bold : .medium))
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 7)
                                .frame(maxWidth: .infinity)
                                .background(selected ? sev.color.opacity(0.18) : Color(.tertiarySystemGroupedBackground))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(selected ? sev.color : Color.clear, lineWidth: 1.5)
                                )
                                .cornerRadius(8)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(quickTags, id: \.self) { tag in
                                let isSelected = customer.tags.contains(tag)
                                Button {
                                    if isSelected {
                                        customer.tags.removeAll { $0 == tag }
                                    } else {
                                        customer.tags.append(tag)
                                    }
                                } label: {
                                    Text(tag)
                                        .font(.caption.weight(.medium))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(isSelected ? customer.severity.color : Color(.secondarySystemBackground))
                                        .foregroundColor(isSelected ? .white : .primary)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                // 3. Địa chỉ & GPS
                Section("Địa chỉ") {
                    TextField("Địa chỉ", text: $customer.address, axis: .vertical)
                        .lineLimit(1...3)

                    if let coord = customer.coordinateDisplay {
                        HStack {
                            Label(coord, systemImage: "mappin.and.ellipse")
                                .font(.caption2.monospaced())
                                .foregroundColor(.green)
                            Spacer()
                            Button {
                                customer.latitude = nil
                                customer.longitude = nil
                                customer.mapUrl = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.red)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack(spacing: 10) {
                        Button {
                            grabCurrentGPS()
                        } label: {
                            HStack(spacing: 5) {
                                if isLocatingGPS { ProgressView() } else { Image(systemName: "location.fill") }
                                Text("GPS")
                            }
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                        }
                        .buttonStyle(.bordered)
                        .disabled(isLocatingGPS)

                        Button {
                            pasteAndExtractMapsFromClipboard()
                        } label: {
                            HStack(spacing: 5) {
                                if isParsingMapLink { ProgressView() } else { Image(systemName: "doc.on.clipboard") }
                                Text("Dán Maps")
                            }
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                        }
                        .buttonStyle(.bordered)
                        .disabled(isParsingMapLink)
                    }

                    if let msg = statusMessage {
                        Text(msg)
                            .font(.caption)
                            .foregroundColor(msg.contains("Lỗi") || msg.contains("Không") ? .red : .green)
                    }
                }

                // 4. Ảnh nhà (`customer_photos` child table)
                let totalPhotoCount = savedPhotosForCustomer.count + pendingNewPhotos.count
                Section("Ảnh nhà (\(totalPhotoCount))") {
                    HStack(spacing: 10) {
                        Button { showHouseCamera = true } label: {
                            Label("Chụp", systemImage: "camera.fill")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)

                        Button { showHouseLibrary = true } label: {
                            Label("Thư viện", systemImage: "photo")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }

                    if totalPhotoCount > 0 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(savedPhotosForCustomer) { photo in
                                    ZStack(alignment: .topTrailing) {
                                        if let img = ImageStorageService.shared.loadImage(relativePath: photo.localPath) {
                                            Image(uiImage: img)
                                                .resizable()
                                                .aspectRatio(contentMode: .fill)
                                                .frame(width: 78, height: 78)
                                                .clipped()
                                                .cornerRadius(10)
                                        } else {
                                            ZStack {
                                                Color(.tertiarySystemFill)
                                                Image(systemName: "photo")
                                                    .foregroundColor(.secondary)
                                            }
                                            .frame(width: 78, height: 78)
                                            .cornerRadius(10)
                                        }
                                        Button {
                                            photoIdsToDelete.insert(photo.id)
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .foregroundColor(.red)
                                                .background(Color.white.clipShape(Circle()))
                                        }
                                        .offset(x: 4, y: -4)
                                    }
                                    .padding(.top, 4)
                                }

                                ForEach(Array(pendingNewPhotos.enumerated()), id: \.offset) { idx, img in
                                    ZStack(alignment: .topTrailing) {
                                        Image(uiImage: img)
                                            .resizable()
                                            .aspectRatio(contentMode: .fill)
                                            .frame(width: 78, height: 78)
                                            .clipped()
                                            .cornerRadius(10)
                                        Button {
                                            pendingNewPhotos.remove(at: idx)
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .foregroundColor(.red)
                                                .background(Color.white.clipShape(Circle()))
                                        }
                                        .offset(x: 4, y: -4)
                                    }
                                    .padding(.top, 4)
                                }
                            }
                        }
                    }
                }

                // 5. Mã tích điểm
                Section("Mã tích điểm") {
                    Button {
                        showBarcodeImagePicker = true
                    } label: {
                        HStack(spacing: 8) {
                            if isReadingBarcode { ProgressView() } else { Image(systemName: "barcode.viewfinder") }
                            Text("Đọc ảnh Barcode")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    .disabled(isReadingBarcode)

                    HStack {
                        TextField("Mã tích điểm", text: $customer.loyaltyBarcode)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                        if !customer.loyaltyBarcode.isEmpty {
                            Button {
                                customer.loyaltyBarcode = ""
                                barcodeStatusMessage = nil
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if !customer.loyaltyBarcode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Picker("Loại mã", selection: $customer.loyaltyBarcodeFormat) {
                            ForEach(LoyaltyBarcodeFormat.allCases) { fmt in
                                Text(fmt.displayName).tag(fmt)
                            }
                        }
                        .pickerStyle(.segmented)

                        if let generated = BarcodeService.shared.generateBarcodeImage(
                            code: customer.loyaltyBarcode,
                            format: customer.loyaltyBarcodeFormat
                        ) {
                            Image(uiImage: generated)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxHeight: 140)
                                .frame(maxWidth: .infinity)
                                .padding(8)
                                .background(Color.white)
                                .cornerRadius(10)
                        }
                    }

                    if let msg = barcodeStatusMessage {
                        Text(msg)
                            .font(.caption)
                            .foregroundColor(msg.contains("Không") ? .red : .green)
                    }
                }

                // 6. Tên Zalo
                Section("Zalo") {
                    TextField("Tên Zalo (tùy chọn)", text: $customer.zaloName)
                }
            }
            .navigationTitle(existingCustomer == nil ? "Thêm khách" : "Sửa khách")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        saveCustomerAndPhotos()
                    }
                    .fontWeight(.bold)
                    .disabled(
                        (customer.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && customer.normalizedPhone.isEmpty)
                        || duplicatePhoneOwner != nil
                    )
                }
            }
            .onAppear {
                if let existing = existingCustomer {
                    customer = existing
                } else if let prefill = prefillCustomer {
                    customer = prefill
                }
            }
            .sheet(isPresented: $showHouseCamera) {
                ImagePicker(sourceType: .camera) { img in pendingNewPhotos.append(img) }
                    .ignoresSafeArea()
            }
            .sheet(isPresented: $showHouseLibrary) {
                ImagePicker(sourceType: .photoLibrary) { img in pendingNewPhotos.append(img) }
                    .ignoresSafeArea()
            }
            .sheet(isPresented: $showBarcodeImagePicker) {
                ImagePicker(sourceType: .photoLibrary) { img in readBarcodeFromScreenshot(img) }
                    .ignoresSafeArea()
            }
        }
    }

    private func readBarcodeFromScreenshot(_ image: UIImage) {
        isReadingBarcode = true
        barcodeStatusMessage = nil
        Task {
            defer { isReadingBarcode = false }
            if let detected = await BarcodeService.shared.detectBarcode(in: image) {
                customer.loyaltyBarcode = detected.code
                customer.loyaltyBarcodeFormat = detected.format
                barcodeStatusMessage = "Đã đọc: \(detected.code)"
            } else if let aiFallback = await GeminiService.shared.extractLoyaltyBarcodeFallback(image, settings: store.settings) {
                customer.loyaltyBarcode = aiFallback
                customer.loyaltyBarcodeFormat = .code128
                barcodeStatusMessage = "AI đọc: \(aiFallback)"
            } else {
                barcodeStatusMessage = "Không tìm thấy mã vạch"
            }
        }
    }

    private func grabCurrentGPS() {
        isLocatingGPS = true
        statusMessage = nil
        Task {
            defer { isLocatingGPS = false }
            do {
                let coord = try await LocationService.shared.requestCurrentLocation()
                customer.latitude = coord.latitude
                customer.longitude = coord.longitude
                statusMessage = String(format: "%.5f, %.5f", coord.latitude, coord.longitude)
            } catch {
                statusMessage = "Lỗi GPS: \(error.localizedDescription)"
            }
        }
    }

    private func pasteAndExtractMapsFromClipboard() {
        guard let raw = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            statusMessage = "Clipboard trống"
            return
        }
        isParsingMapLink = true
        statusMessage = nil
        Task {
            defer { isParsingMapLink = false }
            if let coord = await LocationService.extractCoordinates(from: raw) {
                customer.latitude = coord.lat
                customer.longitude = coord.lng
                customer.mapUrl = raw
                statusMessage = String(format: "%.5f, %.5f", coord.lat, coord.lng)
            } else {
                statusMessage = "Không tìm thấy tọa độ"
            }
        }
    }

    private func analyzeNoteWithAI() {
        let trimmed = customer.note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isAnalyzingNoteAI = true
        Task {
            defer { isAnalyzingNoteAI = false }
            let result = await GeminiService.shared.classifyCustomerNoteAI(trimmed, settings: store.settings)
            userManuallyPickedSeverity = false
            customer.severity = result.severity
            customer.aiWarningSummary = result.shortWarning
            if !result.suggestedTags.isEmpty {
                customer.tags = Array(result.suggestedTags.prefix(3))
            }
            didAnalyzeCurrentNoteWithAI = true
        }
    }

    private func saveCustomerAndPhotos() {
        let trimmedNote = customer.note.trimmingCharacters(in: .whitespacesAndNewlines)
        var candidate = customer
        if !userManuallyPickedSeverity && !didAnalyzeCurrentNoteWithAI {
            let localAI = LocalCustomerNoteAI.shared.analyze(trimmedNote)
            candidate.severity = localAI.severity
            candidate.aiWarningSummary = localAI.shortWarning
            if candidate.tags.isEmpty && !localAI.suggestedTags.isEmpty {
                candidate.tags = localAI.suggestedTags
            }
        }

        // 1. Lưu khách hàng trước (đảm bảo Cha tồn tại trong `customers` trước khi chèn FK2/FK3 `customer_photos`)
        let persisted = store.saveCustomer(candidate)

        // 2. Xóa các ảnh đã đánh dấu xóa
        for photoId in photoIdsToDelete {
            if let existingPhoto = store.customerPhotos.first(where: { $0.id == photoId }) {
                store.deleteCustomerPhoto(existingPhoto)
            }
        }

        // 3. Lưu các ảnh nhà mới chọn vào bảng `customer_photos`
        for img in pendingNewPhotos {
            store.addCustomerPhoto(image: img, for: persisted)
        }

        onSaved?(persisted)
        dismiss()
    }
}
