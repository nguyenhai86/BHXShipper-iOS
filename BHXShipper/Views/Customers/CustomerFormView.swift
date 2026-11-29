import SwiftUI
import UIKit

struct CustomerFormView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let existingCustomer: Customer?
    var prefillCustomer: Customer? = nil
    var onSaved: ((Customer) -> Void)? = nil

    @State private var customer: Customer = Customer()
    @State private var mapLinkInput: String = ""
    @State private var isLocatingGPS = false
    @State private var isParsingMapLink = false
    @State private var isAnalyzingNoteAI = false
    @State private var isUpdatingSeverityProgrammatically = false
    @State private var userManuallyPickedSeverity = false
    @State private var statusMessage: String? = nil

    @State private var showHouseCamera = false
    @State private var showHouseLibrary = false
    @State private var customTagInput = ""

    private var allAvailableTags: [String] {
        var list = Customer.defaultTags
        for t in store.settings.customCustomerTags where !list.contains(t) {
            list.append(t)
        }
        for t in customer.tags where !list.contains(t) {
            list.append(t)
        }
        return list
    }

    private var duplicatePhoneOwner: Customer? {
        store.findDuplicatePhoneCustomer(phone: customer.phone, excludingId: customer.id)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Thông tin liên hệ & Zalo") {
                    TextField("Tên khách hàng (VD: Chị Hồng)", text: $customer.name)
                        .textInputAutocapitalization(.words)
                    TextField("Số điện thoại (đủ 10 số)", text: $customer.phone)
                        .keyboardType(.phonePad)

                    if let owner = duplicatePhoneOwner {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(
                                "SĐT \(owner.normalizedPhone) đã thuộc về khách \"\(owner.name)\". Mỗi số điện thoại chỉ được có 1 tên khách hàng duy nhất!",
                                systemImage: "exclamationmark.triangle.fill"
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.red)

                            Button("Mở & cập nhật hồ sơ \"\(owner.name)\"") {
                                customer = owner
                                mapLinkInput = owner.mapUrl
                            }
                            .font(.caption.weight(.bold))
                        }
                        .padding(.vertical, 4)
                    }

                    TextField("Tên Zalo (tùy chọn)", text: $customer.zaloName)
                    if !customer.normalizedPhone.isEmpty {
                        HStack {
                            Text("Link Zalo tự động")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Spacer()
                            Button("Mở tìm Zalo") {
                                ExternalAppsHelper.openZalo(phone: customer.phone, customLink: customer.effectiveZaloURL)
                            }
                            .font(.caption.weight(.bold))
                        }
                    }
                }

                Section {
                    TextField("Ghi chú lưu ý (VD: Khách khó tính, hay bùng hàng, yêu cầu bỏ bọc...)", text: $customer.note, axis: .vertical)
                        .lineLimit(3...6)
                        .onChange(of: customer.note) { newVal in
                            if !userManuallyPickedSeverity {
                                let offline = GeminiService.shared.classifyCustomerNoteOffline(newVal)
                                isUpdatingSeverityProgrammatically = true
                                customer.severity = offline.severity
                                isUpdatingSeverityProgrammatically = false
                                customer.aiWarningSummary = offline.shortWarning
                                for tag in offline.suggestedTags where !customer.tags.contains(tag) {
                                    customer.tags.append(tag)
                                }
                            }
                        }

                    Button {
                        runAINoteClassification()
                    } label: {
                        HStack {
                            if isAnalyzingNoteAI {
                                ProgressView()
                            } else {
                                Image(systemName: "sparkles")
                            }
                            Text("AI phân tích ghi chú & gán mức độ màu")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    .disabled(customer.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isAnalyzingNoteAI)

                    Picker("Mức độ màu cảnh báo", selection: $customer.severity) {
                        ForEach(CustomerSeverity.allCases) { sev in
                            Label(sev.displayName, systemImage: sev.iconName)
                                .tag(sev)
                        }
                    }
                    .onChange(of: customer.severity) { _ in
                        if !isUpdatingSeverityProgrammatically {
                            userManuallyPickedSeverity = true
                        }
                    }

                    if !customer.aiWarningSummary.isEmpty {
                        TextField("Tóm tắt cảnh báo ngắn", text: $customer.aiWarningSummary)
                            .font(.caption)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Nhãn lưu ý (chọn nhiều):")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        FlowTagGrid(tags: allAvailableTags, selectedTags: $customer.tags, accentColor: customer.severity.color)

                        HStack {
                            TextField("Thêm nhãn riêng...", text: $customTagInput)
                                .font(.caption)
                            Button("Thêm") {
                                let trimmed = customTagInput.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !trimmed.isEmpty {
                                    if !customer.tags.contains(trimmed) { customer.tags.append(trimmed) }
                                    if !store.settings.customCustomerTags.contains(trimmed) {
                                        var s = store.settings
                                        s.customCustomerTags.append(trimmed)
                                        store.updateSettings(s)
                                    }
                                    customTagInput = ""
                                }
                            }
                            .font(.caption.weight(.bold))
                            .disabled(customTagInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                } header: {
                    Text("Lưu ý khách hàng (AI tự gán nhãn màu)")
                } footer: {
                    Text("Khi bạn gõ lưu ý, ứng dụng tự động phân tích gán màu Đỏ (rủi ro cao/bom hàng), Cam (khó tính/bỏ bọc), Xanh (khách tốt) và tự bật cảnh báo khi chụp đơn mới của khách này.")
                }

                Section("Địa chỉ & Tọa độ Google Maps") {
                    TextField("Địa chỉ văn bản (VD: Gần chùa Phú Thọ...)", text: $customer.address, axis: .vertical)
                        .lineLimit(2...4)

                    if let coord = customer.coordinateDisplay {
                        HStack {
                            Label("Tọa độ: \(coord)", systemImage: "mappin.and.ellipse")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.green)
                            Spacer()
                            Button("Xóa") {
                                customer.latitude = nil
                                customer.longitude = nil
                            }
                            .font(.caption)
                            .foregroundColor(.red)
                        }
                    }

                    Button {
                        grabCurrentGPS()
                    } label: {
                        HStack {
                            if isLocatingGPS {
                                ProgressView()
                            } else {
                                Image(systemName: "location.fill")
                            }
                            Text("Lấy tọa độ vị trí hiện tại (GPS iPhone)")
                        }
                    }
                    .disabled(isLocatingGPS)

                    VStack(alignment: .leading, spacing: 6) {
                        TextField("Dán link Google Maps hoặc tọa độ (13.78, 109.21)", text: $mapLinkInput)
                            .font(.caption)
                        Button {
                            parsePastedMapLink()
                        } label: {
                            HStack {
                                if isParsingMapLink { ProgressView() }
                                Text("Tách tọa độ từ link Google Maps")
                                    .font(.caption.weight(.bold))
                            }
                        }
                        .disabled(mapLinkInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isParsingMapLink)
                    }
                }

                Section("Hình ảnh nhà khách hàng (\(customer.houseImageLocalPaths.count))") {
                    HStack(spacing: 12) {
                        Button {
                            showHouseCamera = true
                        } label: {
                            Label("Chụp ảnh nhà", systemImage: "camera.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            showHouseLibrary = true
                        } label: {
                            Label("Thư viện", systemImage: "photo")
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
                                                .frame(width: 90, height: 90)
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

                if let msg = statusMessage {
                    Section {
                        Text(msg)
                            .font(.caption)
                            .foregroundColor(.blue)
                    }
                }
            }
            .navigationTitle(existingCustomer == nil ? "Thêm khách hàng" : "Sửa khách hàng")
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
                    mapLinkInput = existing.mapUrl
                } else if let prefill = prefillCustomer {
                    customer = prefill
                }
            }
            .sheet(isPresented: $showHouseCamera) {
                ImagePicker(sourceType: .camera) { img in
                    appendHousePhoto(img)
                }
                .ignoresSafeArea()
            }
            .sheet(isPresented: $showHouseLibrary) {
                ImagePicker(sourceType: .photoLibrary) { img in
                    appendHousePhoto(img)
                }
                .ignoresSafeArea()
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
                statusMessage = String(format: "Đã lấy tọa độ GPS thành công: %.6f, %.6f", coord.latitude, coord.longitude)
            } catch {
                statusMessage = "Lỗi GPS: \(error.localizedDescription)"
            }
        }
    }

    private func parsePastedMapLink() {
        isParsingMapLink = true
        statusMessage = nil
        let raw = mapLinkInput
        Task {
            defer { isParsingMapLink = false }
            if let coord = await LocationService.extractCoordinates(from: raw) {
                customer.latitude = coord.lat
                customer.longitude = coord.lng
                customer.mapUrl = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                statusMessage = String(format: "Đã tách tọa độ: %.6f, %.6f", coord.lat, coord.lng)
            } else {
                statusMessage = "Không tìm thấy tọa độ trong chuỗi/link vừa dán."
            }
        }
    }

    private func runAINoteClassification() {
        isAnalyzingNoteAI = true
        statusMessage = nil
        let text = customer.note
        Task {
            defer { isAnalyzingNoteAI = false }
            let result = await GeminiService.shared.classifyCustomerNoteAI(text, settings: store.settings)
            isUpdatingSeverityProgrammatically = true
            customer.severity = result.severity
            isUpdatingSeverityProgrammatically = false
            userManuallyPickedSeverity = false
            customer.aiWarningSummary = result.shortWarning
            for tag in result.suggestedTags where !customer.tags.contains(tag) {
                customer.tags.append(tag)
            }
            statusMessage = "AI đã gán mức độ: \(result.severity.displayName)"
        }
    }

    private func saveWithOptionalAIUpgrade() {
        let trimmedNote = customer.note.trimmingCharacters(in: .whitespacesAndNewlines)
        let appStore = store
        let savedCustomer = customer
        let settingsSnapshot = store.settings
        let manualOverride = userManuallyPickedSeverity

        appStore.saveCustomer(savedCustomer)
        onSaved?(savedCustomer)
        dismiss()

        // Nếu có ghi chú và có bật Gemini API -> chạy ngầm nâng cấp phân tích ngữ nghĩa không làm chậm thao tác Lưu
        if !trimmedNote.isEmpty && settingsSnapshot.isGeminiConfigured {
            Task { @MainActor in
                let aiResult = await GeminiService.shared.classifyCustomerNoteAI(trimmedNote, settings: settingsSnapshot)
                var upgraded = savedCustomer
                if !manualOverride {
                    upgraded.severity = aiResult.severity
                }
                upgraded.aiWarningSummary = aiResult.shortWarning
                for tag in aiResult.suggestedTags where !upgraded.tags.contains(tag) {
                    upgraded.tags.append(tag)
                }
                appStore.saveCustomer(upgraded)
            }
        }
    }
}

private struct FlowTagGrid: View {
    let tags: [String]
    @Binding var selectedTags: [String]
    let accentColor: Color

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 115), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(tags, id: \.self) { tag in
                let isSelected = selectedTags.contains(tag)
                Button {
                    if isSelected {
                        selectedTags.removeAll { $0 == tag }
                    } else {
                        selectedTags.append(tag)
                    }
                } label: {
                    Text(tag)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                        .background(isSelected ? accentColor : Color(.tertiarySystemBackground))
                        .foregroundColor(isSelected ? .white : .primary)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
