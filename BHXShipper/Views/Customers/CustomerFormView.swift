import SwiftUI
import UIKit

/// Form Thêm / Sửa khách hàng tinh gọn (6 mục gọn gàng):
/// - Chặn trùng tuyệt đối 1 SĐT = 1 Tên khách hàng duy nhất
/// - Gõ lưu ý tự phân tích màu AI (4 nút chấm màu 1 hàng) + 6 nhãn hay dùng nhất
/// - 1 chạm Lấy GPS hiện tại HOẶC 1 chạm Dán link Google Maps thẳng từ Clipboard
struct CustomerFormView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let existingCustomer: Customer?
    var prefillCustomer: Customer? = nil
    var onSaved: ((Customer) -> Void)? = nil

    @State private var customer: Customer = Customer()
    @State private var initialNote: String = ""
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

    var body: some View {
        NavigationStack {
            Form {
                // 1. Tên & SĐT (1 SĐT = 1 khách duy nhất)
                Section("Khách hàng") {
                    TextField("Tên khách hàng (VD: Chị Hồng)", text: $customer.name)
                        .textInputAutocapitalization(.words)
                    TextField("Số điện thoại (đủ 10 số)", text: $customer.phone)
                        .keyboardType(.phonePad)

                    if let owner = duplicatePhoneOwner {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(
                                "SĐT \(owner.normalizedPhone) đã thuộc về \"\(owner.name)\". Mỗi SĐT chỉ được có 1 khách hàng!",
                                systemImage: "exclamationmark.triangle.fill"
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.red)

                            Button("Mở hồ sơ \"\(owner.name)\" để sửa") {
                                customer = owner
                                initialNote = owner.note.trimmingCharacters(in: .whitespacesAndNewlines)
                                didAnalyzeCurrentNoteWithAI = false
                            }
                            .font(.caption.weight(.bold))
                        }
                        .padding(.vertical, 3)
                    }
                }

                // 2. Lưu ý + 4 nút chấm màu AI + nút Phân tích AI + 1 hàng chip nhãn gọn
                Section("Lưu ý & Mức độ màu (AI phân tích)") {
                    TextField("Ghi chú (VD: Hay bùng hàng, khó tính, yêu cầu bỏ bọc...)", text: $customer.note, axis: .vertical)
                        .lineLimit(2...5)
                        .onChange(of: customer.note) { newVal in
                            didAnalyzeCurrentNoteWithAI = false
                            let trimmed = newVal.trimmingCharacters(in: .whitespacesAndNewlines)
                            if trimmed.isEmpty && !userManuallyPickedSeverity {
                                customer.severity = .neutral
                                customer.aiWarningSummary = ""
                            }
                        }

                    // Nút chạy AI phân tích trực tiếp ngay trên form (tránh phân loại loạn từ khóa)
                    if !customer.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        HStack(spacing: 8) {
                            Button {
                                analyzeNoteWithAI()
                            } label: {
                                HStack(spacing: 6) {
                                    if isAnalyzingNoteAI {
                                        ProgressView()
                                            .scaleEffect(0.8)
                                    } else {
                                        Image(systemName: "sparkles")
                                    }
                                    Text(isAnalyzingNoteAI ? "AI đang phân tích..." : "Phân tích lưu ý bằng AI")
                                        .font(.caption.weight(.semibold))
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.accentColor.opacity(0.14))
                                .foregroundColor(.accentColor)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(isAnalyzingNoteAI)

                            Spacer()

                            if !customer.aiWarningSummary.isEmpty {
                                Text(customer.aiWarningSummary)
                                    .font(.caption2.weight(.medium))
                                    .foregroundColor(customer.severity.color)
                                    .lineLimit(1)
                            }
                        }
                    }

                    // 4 nút màu gọn 1 hàng
                    HStack(spacing: 8) {
                        ForEach(CustomerSeverity.allCases) { sev in
                            let selected = (customer.severity == sev)
                            Button {
                                userManuallyPickedSeverity = true
                                customer.severity = sev
                            } label: {
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(sev.color)
                                        .frame(width: 10, height: 10)
                                    Text(sev.shortName)
                                        .font(.caption2.weight(selected ? .bold : .medium))
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 8)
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

                    // 1 hàng 6 nhãn nhanh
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
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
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

                // 3. Địa chỉ + 2 nút 1 chạm (GPS & Dán link Maps từ Clipboard)
                Section("Địa chỉ & Google Maps") {
                    TextField("Địa chỉ văn bản (VD: Gần chùa Phú Thọ...)", text: $customer.address, axis: .vertical)
                        .lineLimit(2...3)

                    if let coord = customer.coordinateDisplay {
                        HStack {
                            Label("GPS: \(coord)", systemImage: "mappin.and.ellipse")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.green)
                            Spacer()
                            Button("Xóa") {
                                customer.latitude = nil
                                customer.longitude = nil
                                customer.mapUrl = ""
                            }
                            .font(.caption)
                            .foregroundColor(.red)
                        }
                    }

                    HStack(spacing: 10) {
                        Button {
                            grabCurrentGPS()
                        } label: {
                            HStack(spacing: 5) {
                                if isLocatingGPS { ProgressView() } else { Image(systemName: "location.fill") }
                                Text("Lấy GPS ngay")
                            }
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.bordered)
                        .disabled(isLocatingGPS)

                        Button {
                            pasteAndExtractMapsFromClipboard()
                        } label: {
                            HStack(spacing: 5) {
                                if isParsingMapLink { ProgressView() } else { Image(systemName: "doc.on.clipboard") }
                                Text("Dán link Maps")
                            }
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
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

                // 4. Hình nhà khách hàng
                Section("Hình nhà khách (\(customer.houseImageLocalPaths.count))") {
                    HStack(spacing: 10) {
                        Button {
                            showHouseCamera = true
                        } label: {
                            Label("Chụp nhà", systemImage: "camera.fill")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            showHouseLibrary = true
                        } label: {
                            Label("Thư viện", systemImage: "photo")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }

                    if !customer.houseImageLocalPaths.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(customer.houseImageLocalPaths, id: \.self) { path in
                                    ZStack(alignment: .topTrailing) {
                                        if let img = ImageStorageService.shared.loadImage(relativePath: path) {
                                            Image(uiImage: img)
                                                .resizable()
                                                .aspectRatio(contentMode: .fill)
                                                .frame(width: 82, height: 82)
                                                .clipped()
                                                .cornerRadius(10)
                                        }
                                        Button {
                                            if let idx = customer.houseImageLocalPaths.firstIndex(of: path) {
                                                customer.houseImageLocalPaths.remove(at: idx)
                                                if idx < customer.houseImageCloudUrls.count {
                                                    customer.houseImageCloudUrls.remove(at: idx)
                                                }
                                            }
                                            ImageStorageService.shared.deleteImage(relativePath: path)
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

                // 5. Mã tích điểm (Đọc Barcode từ ảnh chụp màn hình & tạo lại mã vạch sắc nét)
                Section("Mã tích điểm (Barcode)") {
                    Button {
                        showBarcodeImagePicker = true
                    } label: {
                        HStack(spacing: 8) {
                            if isReadingBarcode {
                                ProgressView()
                            } else {
                                Image(systemName: "barcode.viewfinder")
                            }
                            Text("Đọc Barcode từ ảnh chụp màn hình khách gửi")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    .disabled(isReadingBarcode)

                    HStack {
                        TextField("Mã số tích điểm (hoặc tự đọc từ ảnh)", text: $customer.loyaltyBarcode)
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
                                .frame(maxHeight: 150)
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

                // 6. Tên Zalo (tùy chọn)
                Section("Zalo (tùy chọn)") {
                    TextField("Tên hiển thị Zalo nếu khác tên thật", text: $customer.zaloName)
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
                        saveWithOptionalAIUpgrade()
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
                    initialNote = existing.note.trimmingCharacters(in: .whitespacesAndNewlines)
                } else if let prefill = prefillCustomer {
                    customer = prefill
                    initialNote = prefill.note.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            .sheet(isPresented: $showHouseCamera) {
                ImagePicker(sourceType: .camera) { img in appendHousePhoto(img) }
                    .ignoresSafeArea()
            }
            .sheet(isPresented: $showHouseLibrary) {
                ImagePicker(sourceType: .photoLibrary) { img in appendHousePhoto(img) }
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
                barcodeStatusMessage = "Đã đọc & tái tạo mã thành công: \(detected.code)"
            } else if let aiFallback = await GeminiService.shared.extractLoyaltyBarcodeFallback(image, settings: store.settings) {
                customer.loyaltyBarcode = aiFallback
                customer.loyaltyBarcodeFormat = .code128
                barcodeStatusMessage = "AI đã đọc & tái tạo mã: \(aiFallback)"
            } else {
                barcodeStatusMessage = "Không tìm thấy mã vạch / QR rõ ràng trong ảnh vừa chọn."
            }
        }
    }

    private func appendHousePhoto(_ img: UIImage) {
        if let path = ImageStorageService.shared.saveImage(img, folder: .housePhotos, maxDimension: 1600, quality: 0.78) {
            customer.houseImageLocalPaths.append(path)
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
                statusMessage = String(format: "Đã lấy GPS: %.5f, %.5f", coord.latitude, coord.longitude)
            } catch {
                statusMessage = "Lỗi GPS: \(error.localizedDescription)"
            }
        }
    }

    private func pasteAndExtractMapsFromClipboard() {
        guard let raw = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            statusMessage = "Clipboard đang trống — hãy copy link Google Maps hoặc tọa độ trước."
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
                statusMessage = String(format: "Đã tách tọa độ: %.5f, %.5f", coord.lat, coord.lng)
            } else {
                statusMessage = "Không tìm thấy tọa độ trong link vừa copy."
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
            // Cập nhật gọn gàng tối đa 3 nhãn chuẩn từ AI (không nối dồn gây loạn nhãn)
            if !result.suggestedTags.isEmpty {
                customer.tags = Array(result.suggestedTags.prefix(3))
            }
            didAnalyzeCurrentNoteWithAI = true
        }
    }

    private func saveWithOptionalAIUpgrade() {
        let appStore = store
        let settings = store.settings
        let trimmedNote = customer.note.trimmingCharacters(in: .whitespacesAndNewlines)
        let noteChanged = (trimmedNote != initialNote)
        let shouldRunAI = !userManuallyPickedSeverity
            && !trimmedNote.isEmpty
            && !didAnalyzeCurrentNoteWithAI
            && (noteChanged || customer.aiWarningSummary.isEmpty)

        // Nếu chưa phân tích AI trước khi bấm Lưu, gán tạm mức phân loại nhanh để hiển thị ngay lập tức
        var savedCustomer = customer
        if shouldRunAI && !settings.isGeminiConfigured {
            let offline = GeminiService.shared.classifyCustomerNoteOffline(trimmedNote)
            savedCustomer.severity = offline.severity
            savedCustomer.aiWarningSummary = offline.shortWarning
            if savedCustomer.tags.isEmpty {
                savedCustomer.tags = Array(offline.suggestedTags.prefix(3))
            }
        }

        appStore.saveCustomer(savedCustomer)
        onSaved?(savedCustomer)
        dismiss()

        // Gọi Gemini AI phân tích ngữ nghĩa lưu ý ở nền (chỉ khi nội dung lưu ý thực sự thay đổi để tiết kiệm quota & phân loại chuẩn)
        if shouldRunAI && settings.isGeminiConfigured {
            let customerId = savedCustomer.id
            Task {
                let aiResult = await GeminiService.shared.classifyCustomerNoteAI(trimmedNote, settings: settings)
                await MainActor.run {
                    if var latest = appStore.customer(forId: customerId),
                       latest.note.trimmingCharacters(in: .whitespacesAndNewlines) == trimmedNote {
                        latest.severity = aiResult.severity
                        latest.aiWarningSummary = aiResult.shortWarning
                        if !aiResult.suggestedTags.isEmpty {
                            latest.tags = Array(aiResult.suggestedTags.prefix(3))
                        }
                        appStore.saveCustomer(latest)
                    }
                }
            }
        }
    }
}
