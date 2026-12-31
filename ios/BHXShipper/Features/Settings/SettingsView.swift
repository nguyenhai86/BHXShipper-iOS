import SwiftUI
import UIKit
import CoreLocation
import UniformTypeIdentifiers

/// Màn hình Cài đặt V4.0 tối giản (3 khối: AI, Cloud Supabase, Dữ liệu)
struct SettingsView: View {
    @EnvironmentObject private var store: AppStore

    @State private var draftSettings: AppSettings = AppSettings.load()
    @State private var showSupabaseKey: Bool = false

    @State private var cleanupAgeDays: Int = 0
    @State private var showCleanupConfirm = false
    @State private var storageRefreshTick: Int = 0
    @State private var exportFileURL: URL? = nil
    @State private var showImportJSONPicker = false
    @State private var isSendingTestNotif = false
    @State private var isSyncingPhoneContacts = false
    @State private var isCapturingStoreGPS = false
    @State private var storeMapsLinkInput = ""
    @State private var logErrorCount: Int = AppErrorLogger.shared.errorCount()
    @State private var logTotalCount: Int = AppErrorLogger.shared.allEntries().count
    @State private var isPullingWebConfig = false
    @State private var isPushingWebConfig = false
    @State private var showImportCodeSheet = false
    @State private var importCodeInput = ""
    @State private var webSyncStatusText: String? = nil
    @State private var webSyncStatusIsError = false
    @State private var showCloudSyncPin = false

    private var reminderTimeBinding: Binding<Date> {
        Binding(
            get: {
                var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
                comps.hour = draftSettings.debtReminderHour
                comps.minute = draftSettings.debtReminderMinute
                return Calendar.current.date(from: comps) ?? Date()
            },
            set: { newDate in
                let comps = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                draftSettings.debtReminderHour = comps.hour ?? 21
                draftSettings.debtReminderMinute = comps.minute ?? 0
            }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                // 0. Giao diện Hyper-Aurora V8 (3 phong cách đồng bộ bản Web Laptop)
                Section {
                    HStack(spacing: 8) {
                        ForEach(VisualVibeOption.allCases) { option in
                            let isSelected = draftSettings.visualVibe == option
                            Button {
                                BHXHaptic.light()
                                withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) {
                                    draftSettings.visualVibe = option
                                }
                                saveSettings()
                            } label: {
                                VStack(spacing: 6) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(vibePreviewGradient(for: option))
                                            .frame(height: 44)
                                            .overlay(
                                                Image(systemName: option.iconName)
                                                    .font(.subheadline.weight(.bold))
                                                    .foregroundColor(option == .aurora ? BHXTheme.deepEmerald : .white)
                                            )
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .strokeBorder(
                                                        isSelected ? BHXTheme.accentColor(for: option) : Color.primary.opacity(0.12),
                                                        lineWidth: isSelected ? 2.0 : 0.8
                                                    )
                                            )

                                        if isSelected {
                                            VStack {
                                                HStack {
                                                    Spacer()
                                                    Image(systemName: "checkmark.circle.fill")
                                                        .font(.caption.weight(.bold))
                                                        .foregroundColor(BHXTheme.accentColor(for: option))
                                                        .background(Circle().fill(Color.black.opacity(0.6)))
                                                        .padding(4)
                                                }
                                                Spacer()
                                            }
                                        }
                                    }

                                    Text(option.shortLabel)
                                        .font(.caption.weight(isSelected ? .heavy : .semibold))
                                        .foregroundColor(isSelected ? BHXTheme.accentColor(for: option) : .primary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))

                    Toggle(isOn: $draftSettings.liteModeEnabled) {
                        Label("Chế độ Siêu Nhẹ (Tiết kiệm pin)", systemImage: "bolt.batteryblock.fill")
                    }
                    .onChange(of: draftSettings.liteModeEnabled) { _ in
                        BHXHaptic.light()
                        saveSettings()
                    }
                } header: {
                    Text("Giao diện Hyper-Aurora V8")
                } footer: {
                    Text(draftSettings.liteModeEnabled
                         ? "Đang bật Siêu Nhẹ: tắt nền cực quang, blur & bóng đổ để máy cực mát và tiết kiệm pin suốt ca giao."
                         : draftSettings.visualVibe.subtitle)
                }

                // 1. Mạng 4G & AI Đọc Hóa Đơn (Hỗ trợ cả Google Gemini & OpenAI ChatGPT xoay vòng tự động)
                Section {
                    Toggle(isOn: $draftSettings.forceCellularOnly) {
                        Label("Chỉ dùng 4G/5G (chặn Wi-Fi)", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    .onChange(of: draftSettings.forceCellularOnly) { _ in
                        saveSettings()
                    }

                    NavigationLink {
                        GeminiKeysSettingsView(draftSettings: $draftSettings, onSave: saveSettings)
                    } label: {
                        HStack {
                            Label("AI API Key (Gemini & ChatGPT)", systemImage: "key.fill")
                            Spacer()
                            let activeCount = draftSettings.activeGeminiKeyEntries.count
                            Text(activeCount > 0 ? "\(activeCount) Key" : "Chưa có")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(activeCount > 0 ? .green : .orange)
                        }
                    }

                    NavigationLink {
                        DiagnosticLogsView(settings: draftSettings)
                    } label: {
                        HStack {
                            Label("Nhật ký lỗi hệ thống (Log)", systemImage: "doc.text.magnifyingglass")
                            Spacer()
                            if logErrorCount > 0 {
                                Text("\(logErrorCount) lỗi")
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(Color.red.opacity(0.18))
                                    .foregroundColor(.red)
                                    .clipShape(Capsule())
                            } else if logTotalCount > 0 {
                                Text("\(logTotalCount) dòng")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.orange)
                            } else {
                                Text("Sạch")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.green)
                            }
                        }
                    }
                } header: {
                    Text("Mạng, AI & Nhật ký lỗi")
                } footer: {
                    Text(draftSettings.forceCellularOnly
                         ? "App luôn đi 100% qua 4G/5G kể cả khi iPhone đang bắt Wi-Fi yếu. Mọi lỗi toàn phần mềm (AI, Mạng, Cloud, Camera, SQLite...) đều được lưu vào Nhật ký lỗi (tự che API Key) để xuất gửi kiểm tra."
                         : "Đang dùng mạng mặc định của iPhone (Wi-Fi / 4G). Mọi lỗi toàn phần mềm đều tự động lưu vào Nhật ký lỗi để xuất gửi kiểm tra.")
                }

                // 1.2. Buồng lái, Mục tiêu ca & Mẫu tin nhắn Zalo công thức (V6.0)
                Section {
                    NavigationLink {
                        ZaloTemplatesEditorView(draftSettings: $draftSettings, onSave: saveSettings)
                    } label: {
                        HStack {
                            Label("Mẫu tin nhắn Zalo", systemImage: "text.bubble.fill")
                            Spacer()
                            Text("\(draftSettings.zaloTemplates.count) mẫu")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundColor(BHXTheme.emerald)
                        }
                    }

                    Stepper(value: $draftSettings.dailyOrderGoal, in: 0...80, step: 5) {
                        HStack {
                            Label("Mục tiêu đơn / ngày", systemImage: "flag.checkered")
                            Spacer()
                            Text(draftSettings.dailyOrderGoal == 0 ? "Tắt" : "\(draftSettings.dailyOrderGoal) đơn")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundColor(draftSettings.dailyOrderGoal == 0 ? .secondary : BHXTheme.emerald)
                        }
                    }

                    HStack {
                        Label("Thưởng ước tính / đơn", systemImage: "sparkles")
                        Spacer()
                        TextField("0", value: $draftSettings.estimatedBonusPerOrder, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .frame(width: 96)
                        Text("đ")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    HStack {
                        Label("Quỹ tiền lẻ đầu ca", systemImage: "wallet.pass.fill")
                        Spacer()
                        TextField("0", value: $draftSettings.openingChangeFund, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .frame(width: 110)
                        Text("đ")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                } header: {
                    Text("Buồng lái & Mẫu Zalo")
                } footer: {
                    Text("Tự soạn mẫu Zalo dùng công thức {ten}, {tien}, {dia_chi}, {mon}...; Quỹ tiền lẻ đầu ca tự trừ ra khi đếm tờ tiền nộp thu ngân.")
                }

                // 1.3. Vị trí Siêu thị BHX gốc để tự động đo quãng đường thực tế (Apple MapKit miễn phí)
                Section {
                    HStack {
                        Label("Tên siêu thị", systemImage: "building.2.fill")
                        Spacer()
                        TextField("VD: BHX Quang Trung", text: $draftSettings.storeName)
                            .multilineTextAlignment(.trailing)
                    }

                    HStack {
                        Label("Tọa độ gốc", systemImage: "mappin.and.ellipse")
                        Spacer()
                        if draftSettings.hasStoreLocation {
                            Text(draftSettings.storeCoordinateDisplay)
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .foregroundColor(BHXTheme.neonEmerald)
                        } else {
                            Text("Chưa lưu")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.orange)
                        }
                    }

                    Button {
                        isCapturingStoreGPS = true
                        Task {
                            defer { isCapturingStoreGPS = false }
                            do {
                                let coord = try await LocationService.shared.requestCurrentLocation()
                                draftSettings.storeLatitude = coord.latitude
                                draftSettings.storeLongitude = coord.longitude
                                saveSettings()
                                BHXHaptic.success()
                                store.showToast("Đã lưu vị trí Siêu thị BHX!")
                            } catch {
                                store.showToast(error.localizedDescription)
                            }
                        }
                    } label: {
                        HStack {
                            if isCapturingStoreGPS {
                                ProgressView().scaleEffect(0.8)
                            } else {
                                Image(systemName: "location.fill")
                            }
                            Text(draftSettings.hasStoreLocation ? "Cập nhật GPS siêu thị tại đây" : "Lưu vị trí siêu thị tại đây (GPS)")
                                .fontWeight(.semibold)
                        }
                        .foregroundColor(BHXTheme.neonCyan)
                    }
                    .disabled(isCapturingStoreGPS)

                    HStack(spacing: 8) {
                        TextField("Hoặc dán link Google Maps / tọa độ...", text: $storeMapsLinkInput)
                            .font(.caption)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Áp dụng") {
                            let raw = storeMapsLinkInput.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !raw.isEmpty else { return }
                            Task {
                                if let parsed = await LocationService.extractCoordinates(from: raw) {
                                    draftSettings.storeLatitude = parsed.lat
                                    draftSettings.storeLongitude = parsed.lng
                                    storeMapsLinkInput = ""
                                    saveSettings()
                                    BHXHaptic.success()
                                    store.showToast("Đã lấy tọa độ siêu thị từ link!")
                                } else {
                                    store.showToast("Không nhận diện được tọa độ trong link")
                                }
                            }
                        }
                        .font(.caption.weight(.bold))
                        .disabled(storeMapsLinkInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if draftSettings.hasStoreLocation {
                        Button(role: .destructive) {
                            draftSettings.storeLatitude = nil
                            draftSettings.storeLongitude = nil
                            saveSettings()
                            store.showToast("Đã xóa tọa độ siêu thị")
                        } label: {
                            Label("Xóa tọa độ siêu thị", systemImage: "trash")
                                .font(.caption)
                        }
                    }
                } header: {
                    Text("Vị trí Siêu thị BHX (Đo km lệch)")
                } footer: {
                    Text("Lưu 1 lần khi đứng ở siêu thị (hoặc dán link Google Maps siêu thị). Khi đi giao bấm 1 chạm là tự đo đường chạy thực tế (km) bằng Apple MapKit miễn phí.")
                }

                // 1.5. Thông báo nhắc nợ tiền & hẹn/nợ hàng (hằng ngày trên iPhone)
                Section("Nhắc hằng ngày") {
                    Toggle(isOn: $draftSettings.debtReminderEnabled) {
                        Label("Nhắc nợ tiền & hẹn hàng", systemImage: "bell.badge.fill")
                    }
                    .onChange(of: draftSettings.debtReminderEnabled) { enabled in
                        if enabled {
                            Task {
                                let ok = await DebtReminderNotificationService.shared.requestAuthorization()
                                if !ok {
                                    store.showToast("Hãy bật quyền Thông báo trong Cài đặt iPhone")
                                }
                            }
                        }
                    }

                    if draftSettings.debtReminderEnabled {
                        DatePicker(
                            "Giờ nhắc mỗi ngày",
                            selection: reminderTimeBinding,
                            displayedComponents: .hourAndMinute
                        )
                        .environment(\.locale, Locale(identifier: "vi_VN"))

                        HStack {
                            let debtCount = store.unpaidCustomerOrders.count
                            let promiseCount = store.openPromises.count
                            VStack(alignment: .leading, spacing: 2) {
                                Text(debtCount > 0 ? "Nợ tiền: \(debtCount) đơn (\(store.totalCustomerOwedAmount.vndFormatted))" : "Không có khách nợ tiền")
                                    .font(.caption)
                                    .foregroundColor(debtCount > 0 ? .red : .secondary)
                                if promiseCount > 0 {
                                    Text("Hẹn / Nợ hàng: \(promiseCount) mục")
                                        .font(.caption)
                                        .foregroundColor(.purple)
                                }
                            }
                            Spacer()
                            Button {
                                isSendingTestNotif = true
                                Task {
                                    let sent = await DebtReminderNotificationService.shared.sendTestNotification(
                                        orders: store.orders,
                                        promises: store.customerPromises,
                                        settings: draftSettings
                                    )
                                    isSendingTestNotif = false
                                    store.showToast(sent ? "Sẽ báo sau 3 giây!" : "Chưa cấp quyền Thông báo iPhone")
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    if isSendingTestNotif { ProgressView().scaleEffect(0.75) }
                                    Image(systemName: "paperplane.fill")
                                    Text("Thử 3s")
                                }
                                .font(.caption.weight(.bold))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(isSendingTestNotif)
                        }
                    }
                }

                // 2. Cloud (Supabase — chỉ hiện duy nhất trong Cài đặt)
                Section("Cloud (Supabase)") {
                    Toggle("Đồng bộ Cloud", isOn: $draftSettings.cloudSyncEnabled)

                    if draftSettings.cloudSyncEnabled {
                        TextField("Project URL", text: $draftSettings.supabaseUrl)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)

                        HStack {
                            if showSupabaseKey {
                                TextField("Publishable Key", text: $draftSettings.supabaseAnonKey)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                            } else {
                                SecureField("Publishable Key", text: $draftSettings.supabaseAnonKey)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                            }
                            Button { showSupabaseKey.toggle() } label: {
                                Image(systemName: showSupabaseKey ? "eye.slash" : "eye")
                                    .foregroundColor(.secondary)
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            saveSettings()
                            Task { await store.syncNow() }
                        } label: {
                            HStack {
                                if store.isSyncing { ProgressView() }
                                Label("Cập nhật Cloud (\(store.pendingSyncCount))", systemImage: "icloud.and.arrow.up")
                                    .fontWeight(.semibold)
                            }
                        }
                        .disabled(store.isSyncing)

                        Button {
                            saveSettings()
                            Task { await store.pullFromCloud() }
                        } label: {
                            Label("Tải từ Cloud", systemImage: "icloud.and.arrow.down")
                                .foregroundColor(.blue)
                        }
                        .disabled(store.isSyncing)

                        if let msg = store.lastSyncMessage {
                            Text(msg)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }

                        NavigationLink {
                            AdvancedSyncSettingsView(draftSettings: $draftSettings, onSave: saveSettings)
                        } label: {
                            Label("Nâng cao & SQL", systemImage: "slider.horizontal.3")
                        }
                    }

                }

                // 2.5. Đồng bộ Cài đặt 2 chiều Web Laptop ↔ iPhone (Cloudflare KV & Mã BHXCFG1/2)
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.shield.fill")
                            .foregroundColor(.orange)
                        if showCloudSyncPin {
                            TextField("Mã PIN đồng bộ Cloudflare (nhập 1 lần)", text: $draftSettings.cloudSyncPin)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.subheadline.monospaced())
                        } else {
                            SecureField("Mã PIN đồng bộ Cloudflare (nhập 1 lần)", text: $draftSettings.cloudSyncPin)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.subheadline.monospaced())
                        }
                        Button {
                            showCloudSyncPin.toggle()
                        } label: {
                            Image(systemName: showCloudSyncPin ? "eye.slash" : "eye")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        Task { await pullConfigFromWeb() }
                    } label: {
                        HStack(spacing: 10) {
                            if isPullingWebConfig {
                                ProgressView()
                            } else {
                                Image(systemName: "arrow.down.circle.fill")
                                    .foregroundColor(BHXTheme.emerald)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(isPullingWebConfig ? "Đang tải cài đặt từ Web..." : "Tải cài đặt từ Web về iPhone")
                                    .fontWeight(.bold)
                                    .foregroundColor(BHXTheme.emerald)
                                Text("1 chạm nạp hết Supabase + AI Key + Mẫu Zalo từ Cloudflare")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .disabled(isPullingWebConfig || isPushingWebConfig)

                    Button {
                        Task { await pushConfigToWeb() }
                    } label: {
                        HStack(spacing: 10) {
                            if isPushingWebConfig {
                                ProgressView()
                            } else {
                                Image(systemName: "arrow.up.circle")
                                    .foregroundColor(.blue)
                            }
                            Text(isPushingWebConfig ? "Đang đẩy cài đặt lên Web..." : "Đẩy cài đặt iPhone lên Web (Cloudflare)")
                                .fontWeight(.semibold)
                                .foregroundColor(.blue)
                        }
                    }
                    .disabled(isPullingWebConfig || isPushingWebConfig)

                    Button {
                        importCodeInput = ""
                        showImportCodeSheet = true
                    } label: {
                        Label("Dán mã BHXCFG / Link từ Web", systemImage: "doc.on.clipboard")
                            .fontWeight(.medium)
                    }

                    Button {
                        saveSettings()
                        if let link = draftSettings.makeWebMagicLink() {
                            UIPasteboard.general.string = link
                            store.showToast("Đã copy Link 1 chạm Web Laptop — gửi qua Zalo rồi mở trên máy tính!")
                        }
                    } label: {
                        Label("Copy Link chuyển Key sang Web Laptop", systemImage: "laptopcomputer.and.iphone")
                            .fontWeight(.medium)
                            .foregroundColor(.secondary)
                    }

                    if let statusMsg = webSyncStatusText {
                        Text(statusMsg)
                            .font(.caption)
                            .foregroundColor(webSyncStatusIsError ? .red : BHXTheme.emerald)
                    }
                } header: {
                    Text("Đồng bộ Cài đặt Web ↔ iPhone")
                } footer: {
                    Text("Cài mới app trên iPhone chỉ cần bấm 'Tải cài đặt từ Web về iPhone' là tự nhận toàn bộ AI Key (Gemini, OpenRouter, ChatGPT), Supabase & Mẫu Zalo mà không cần nhập tay.")
                }

                // 3. Dữ liệu & Thu ngân (6 bảng chuẩn V4.0)
                Section("Dữ liệu") {
                    let _ = storageRefreshTick
                    let totalStats = ImageStorageService.shared.totalLocalStorageStats()
                    let cleanable = store.cleanableSyncedImageStats(olderThanDays: cleanupAgeDays)

                    HStack {
                        Label("Ảnh trên máy", systemImage: "internaldrive")
                        Spacer()
                        Text("\(totalStats.fileCount) • \(ImageStorageService.formatBytes(totalStats.totalBytes))")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.secondary)
                    }

                    Picker("Dọn ảnh cũ", selection: $cleanupAgeDays) {
                        Text("Tất cả đã lên Cloud").tag(0)
                        Text("> 7 ngày").tag(7)
                        Text("> 30 ngày").tag(30)
                    }

                    Button(role: .destructive) {
                        showCleanupConfirm = true
                    } label: {
                        HStack {
                            Label("Dọn ảnh tạm", systemImage: "trash.circle")
                            Spacer()
                            Text("\(cleanable.fileCount) (\(ImageStorageService.formatBytes(cleanable.totalBytes)))")
                                .font(.caption)
                        }
                    }
                    .disabled(cleanable.fileCount == 0)

                    NavigationLink {
                        CashiersManagerView()
                    } label: {
                        HStack {
                            Label("Thu ngân / Két", systemImage: "person.badge.key.fill")
                            Spacer()
                            Text("\(store.cashiers.count)")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.secondary)
                        }
                    }

                    Toggle(isOn: $draftSettings.phoneContactsSyncEnabled) {
                        Label("Đồng bộ Danh bạ iPhone", systemImage: "person.crop.circle.badge.checkmark")
                    }
                    .onChange(of: draftSettings.phoneContactsSyncEnabled) { enabled in
                        if enabled {
                            Task {
                                let ok = await PhoneContactsSyncService.shared.requestAccessIfNeeded()
                                if !ok {
                                    store.showToast("Hãy bật quyền Danh bạ trong Cài đặt iPhone")
                                }
                            }
                        }
                    }

                    if draftSettings.phoneContactsSyncEnabled {
                        Button {
                            isSyncingPhoneContacts = true
                            Task {
                                await store.syncAllCustomersToPhoneContacts()
                                isSyncingPhoneContacts = false
                            }
                        } label: {
                            HStack {
                                if isSyncingPhoneContacts { ProgressView().scaleEffect(0.8) }
                                Label("Đồng bộ ngay (\(store.customers.count) khách)", systemImage: "arrow.triangle.2.circlepath")
                                    .font(.subheadline.weight(.semibold))
                            }
                        }
                        .disabled(isSyncingPhoneContacts || store.customers.isEmpty)
                    }

                    Button {
                        _ = store.cleanLegacyDirtyData()
                    } label: {
                        Label("Dọn dữ liệu rác (tên / địa chỉ lặp)", systemImage: "sparkles")
                    }

                    Button {
                        exportLocalBackup()
                    } label: {
                        HStack {
                            Label("Sao lưu JSON", systemImage: "square.and.arrow.up")
                            Spacer()
                            Text("\(store.orders.count) đơn • \(store.customers.count) khách")
                                .font(.caption2.monospacedDigit())
                                .foregroundColor(.secondary)
                        }
                    }

                    Button {
                        showImportJSONPicker = true
                    } label: {
                        Label("Nhập từ JSON", systemImage: "square.and.arrow.down")
                    }
                }

                Section {
                    Color.clear
                        .frame(height: 76)
                        .listRowBackground(Color.clear)
                }
            }
            .bhxAuroraScreen()
            .navigationTitle("Cài đặt")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                draftSettings = store.settings
                logErrorCount = AppErrorLogger.shared.errorCount()
                logTotalCount = AppErrorLogger.shared.allEntries().count
            }
            .onReceive(NotificationCenter.default.publisher(for: AppErrorLogger.didUpdateNotification)) { _ in
                logErrorCount = AppErrorLogger.shared.errorCount()
                logTotalCount = AppErrorLogger.shared.allEntries().count
            }
            .onChange(of: draftSettings) { _ in saveSettings() }
            .sheet(isPresented: Binding(
                get: { exportFileURL != nil },
                set: { if !$0 { exportFileURL = nil } }
            )) {
                if let url = exportFileURL {
                    ShareSheet(items: [url])
                }
            }
            .fileImporter(
                isPresented: $showImportJSONPicker,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let first = urls.first {
                        _ = store.importBackupJSON(from: first)
                        storageRefreshTick += 1
                    }
                case .failure(let err):
                    AppErrorLogger.shared.log(
                        level: .error,
                        category: .backup,
                        source: "SettingsView.fileImporter",
                        message: "Không thể mở file JSON sao lưu",
                        detail: err.localizedDescription
                    )
                    store.showToast("Không thể mở file JSON")
                }
            }
            .confirmationDialog(
                "Dọn ảnh đã lưu trên Cloud?",
                isPresented: $showCleanupConfirm,
                titleVisibility: .visible
            ) {
                Button("Xóa bản trên máy", role: .destructive) {
                    _ = store.cleanSyncedLocalImages(olderThanDays: cleanupAgeDays)
                    storageRefreshTick += 1
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Ảnh chưa lên Cloud sẽ không bị xóa.")
            }
        }
        .sheet(isPresented: $showImportCodeSheet) {
            WebConfigCodeImportSheet(
                codeInput: $importCodeInput,
                onApply: { rawCode in
                    applyImportedWebCode(rawCode)
                }
            )
        }
    }

    @MainActor
    private func pullConfigFromWeb() async {
        guard !isPullingWebConfig else { return }
        isPullingWebConfig = true
        webSyncStatusText = nil
        webSyncStatusIsError = false
        defer { isPullingWebConfig = false }

        let pin = draftSettings.cloudSyncPin
        do {
            let payload = try await AppSettings.fetchFromCloudflareWeb(pin: pin)
            var updated = draftSettings
            let summary = updated.applyWebConfigPayload(payload)
            draftSettings = updated
            saveSettings()
            BHXHaptic.success()

            let supaPart = summary.supabaseConfigured ? "Supabase OK" : "Chưa có Supabase"
            let status = "Đã nạp từ Web: \(summary.enabledKeys)/\(summary.totalKeys) AI Key đang bật, \(supaPart), \(summary.templateCount) mẫu Zalo."
            webSyncStatusText = status
            webSyncStatusIsError = false
            store.showToast(status)

            if summary.supabaseConfigured && store.orders.isEmpty {
                await store.pullFromCloud()
            }
        } catch {
            BHXHaptic.warning()
            let errText = error.localizedDescription
            webSyncStatusText = "Lỗi tải từ Web: \(errText)"
            webSyncStatusIsError = true
            store.showToast("Lỗi tải từ Web: \(errText)")
        }
    }

    @MainActor
    private func pushConfigToWeb() async {
        guard !isPushingWebConfig else { return }
        saveSettings()
        isPushingWebConfig = true
        webSyncStatusText = nil
        webSyncStatusIsError = false
        defer { isPushingWebConfig = false }

        let snapshot = draftSettings
        do {
            _ = try await snapshot.pushToCloudflareWeb(pin: snapshot.cloudSyncPin)
            BHXHaptic.success()
            let keyCount = snapshot.activeGeminiKeyEntries.count
            let status = "Đã đẩy \(keyCount) AI Key, Supabase & \(snapshot.zaloTemplates.count) mẫu Zalo lên Web (Cloudflare)!"
            webSyncStatusText = status
            webSyncStatusIsError = false
            store.showToast(status)
        } catch {
            BHXHaptic.warning()
            let errText = error.localizedDescription
            webSyncStatusText = "Lỗi đẩy lên Web: \(errText)"
            webSyncStatusIsError = true
            store.showToast("Lỗi đẩy lên Web: \(errText)")
        }
    }

    private func applyImportedWebCode(_ rawCode: String) -> String? {
        var updated = draftSettings
        do {
            let summary = try updated.applyWebTransferCode(rawCode)
            draftSettings = updated
            saveSettings()
            BHXHaptic.success()

            let supaPart = summary.supabaseConfigured ? "Supabase OK" : "Chưa có Supabase"
            let status = "Đã nạp mã từ Web: \(summary.enabledKeys)/\(summary.totalKeys) AI Key, \(supaPart), \(summary.templateCount) mẫu Zalo."
            webSyncStatusText = status
            webSyncStatusIsError = false
            showImportCodeSheet = false
            store.showToast(status)

            if summary.supabaseConfigured && store.orders.isEmpty {
                Task { await store.pullFromCloud() }
            }
            return nil
        } catch {
            BHXHaptic.warning()
            AppErrorLogger.shared.log(
                level: .warn,
                category: .sync,
                source: "SettingsView.applyImportedWebCode",
                message: "Không nạp được mã cấu hình BHXCFG từ Web",
                detail: error.localizedDescription
            )
            return error.localizedDescription
        }
    }

    private func vibePreviewGradient(for option: VisualVibeOption) -> LinearGradient {
        switch option {
        case .cyber:
            return LinearGradient(
                colors: [
                    Color(red: 0.03, green: 0.14, blue: 0.28),
                    Color(red: 0.06, green: 0.42, blue: 0.48),
                    Color(red: 0.24, green: 0.14, blue: 0.52)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .hyper:
            return LinearGradient(
                colors: [
                    Color(red: 0.54, green: 0.10, blue: 0.48),
                    Color(red: 0.28, green: 0.12, blue: 0.58),
                    Color(red: 0.06, green: 0.38, blue: 0.62)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .aurora:
            return LinearGradient(
                colors: [
                    Color(red: 0.86, green: 0.96, blue: 1.00),
                    Color(red: 0.92, green: 0.90, blue: 1.00),
                    Color(red: 0.85, green: 0.99, blue: 0.93)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private func saveSettings() {
        store.updateSettings(draftSettings)
    }

    private func exportLocalBackup() {
        guard let data = DatabaseManager.shared.exportBackupJSON() else { return }
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("bhx_shipper_v4_backup_\(Int(Date().timeIntervalSince1970)).json")
        do {
            try data.write(to: tempURL, options: .atomic)
            exportFileURL = tempURL
        } catch {
            AppErrorLogger.shared.log(
                level: .error,
                category: .backup,
                source: "SettingsView.exportLocalBackup",
                message: "Lỗi xuất file sao lưu JSON",
                detail: error.localizedDescription
            )
            store.showToast("Lỗi xuất backup")
        }
    }
}

// MARK: - Sheet dán mã cấu hình BHXCFG1 / BHXCFG2 / Link từ Web Laptop

private struct WebConfigCodeImportSheet: View {
    @Binding var codeInput: String
    let onApply: (String) -> String?
    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String? = nil

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        if let clip = UIPasteboard.general.string, !clip.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            codeInput = clip
                            errorMessage = onApply(clip)
                        } else {
                            errorMessage = "Clipboard đang trống — hãy copy mã BHXCFG hoặc Link Riêng từ Web trước."
                        }
                    } label: {
                        Label("Dán từ Clipboard & Nạp ngay", systemImage: "doc.on.clipboard.fill")
                            .fontWeight(.bold)
                            .foregroundColor(BHXTheme.emerald)
                    }
                } header: {
                    Text("Nạp nhanh 1 chạm")
                } footer: {
                    Text("Trên Web Laptop vào Cài đặt → bấm 'Copy mã nén' (BHXCFG2) hoặc 'Copy Link Riêng', gửi qua Zalo sang iPhone rồi copy và bấm nút trên.")
                }

                Section("Hoặc dán thủ công vào ô dưới") {
                    TextEditor(text: $codeInput)
                        .font(.caption.monospaced())
                        .frame(minHeight: 110)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Button {
                        errorMessage = onApply(codeInput)
                    } label: {
                        Label("Nạp mã cấu hình", systemImage: "checkmark.circle.fill")
                            .fontWeight(.semibold)
                    }
                    .disabled(codeInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if let err = errorMessage {
                    Section {
                        Text(err)
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                }
            }
            .navigationTitle("Nhập cài đặt từ Web")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Sub-screen: Quản lý nhiều AI API Key (Hỗ trợ cả Google Gemini & OpenAI ChatGPT)

private struct GeminiKeysSettingsView: View {
    @Binding var draftSettings: AppSettings
    let onSave: () -> Void

    @State private var editingEntry: GeminiAPIKeyEntry? = nil
    @State private var isCreatingNew: Bool = false
    @State private var testResults: [String: (ok: Bool, message: String)] = [:]
    @State private var isTestingAll: Bool = false

    var body: some View {
        List {
            Section {
                if draftSettings.geminiKeyEntries.isEmpty {
                    Text("Chưa có API Key")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                } else {
                    ForEach($draftSettings.geminiKeyEntries) { $entry in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 10) {
                                Button {
                                    isCreatingNew = false
                                    editingEntry = entry
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(spacing: 6) {
                                            Text(entry.providerLabel)
                                                .font(.caption2.weight(.heavy))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(providerBadgeColor(entry.provider).opacity(0.18))
                                                .foregroundColor(providerBadgeColor(entry.provider))
                                                .clipShape(Capsule())
                                            Text(entry.displayName)
                                                .font(.subheadline.weight(.bold))
                                                .foregroundColor(entry.isEnabled ? .primary : .secondary)
                                                .lineLimit(1)
                                        }
                                        HStack(spacing: 6) {
                                            Text(entry.effectiveModel)
                                                .font(.caption2.weight(.semibold))
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2)
                                                .background(Color.accentColor.opacity(0.14))
                                                .foregroundColor(.accentColor)
                                                .clipShape(Capsule())
                                            Text(entry.maskedKeyPreview)
                                                .font(.caption.monospaced())
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Toggle("", isOn: $entry.isEnabled)
                                    .labelsHidden()
                                    .onChange(of: entry.isEnabled) { _ in onSave() }
                            }

                            if let res = testResults[entry.id] {
                                Text(res.message)
                                    .font(.caption2)
                                    .foregroundColor(res.ok ? .green : .red)
                                    .lineLimit(3)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { offsets in
                        draftSettings.geminiKeyEntries.remove(atOffsets: offsets)
                        onSave()
                    }
                }

                Button {
                    isCreatingNew = true
                    let nextNum = draftSettings.geminiKeyEntries.count + 1
                    editingEntry = GeminiAPIKeyEntry(
                        name: "Gmail \(nextNum)",
                        apiKey: "",
                        model: GeminiModelOption.flashLite35.rawValue,
                        customModel: "",
                        isEnabled: true
                    )
                } label: {
                    Label("Thêm Gemini Key Miễn phí (AIza...)", systemImage: "plus.circle.fill")
                        .fontWeight(.semibold)
                }

                Button {
                    isCreatingNew = true
                    let orCount = draftSettings.geminiKeyEntries.filter { $0.isOpenRouter }.count + 1
                    editingEntry = GeminiAPIKeyEntry(
                        name: orCount == 1 ? "OpenRouter Free" : "OpenRouter \(orCount)",
                        apiKey: "",
                        model: GeminiModelOption.openRouterFreeAuto.rawValue,
                        customModel: "",
                        isEnabled: true
                    )
                } label: {
                    Label("Thêm OpenRouter Key Miễn phí (sk-or-...)", systemImage: "bolt.shield.fill")
                        .fontWeight(.semibold)
                        .foregroundColor(.purple)
                }

                Button {
                    isCreatingNew = true
                    let groqCount = draftSettings.geminiKeyEntries.filter { $0.isGroq }.count + 1
                    editingEntry = GeminiAPIKeyEntry(
                        name: groqCount == 1 ? "Groq Free" : "Groq \(groqCount)",
                        apiKey: "",
                        model: GeminiModelOption.groqQwen38.rawValue,
                        customModel: "",
                        isEnabled: true
                    )
                } label: {
                    Label("Thêm Groq Key Miễn phí (gsk_...)", systemImage: "hare.fill")
                        .fontWeight(.semibold)
                        .foregroundColor(.orange)
                }

                Button {
                    isCreatingNew = true
                    let chatGPTCount = draftSettings.geminiKeyEntries.filter { $0.isOpenAI }.count + 1
                    editingEntry = GeminiAPIKeyEntry(
                        name: chatGPTCount == 1 ? "ChatGPT" : "ChatGPT \(chatGPTCount)",
                        apiKey: "",
                        model: GeminiModelOption.gpt4oMini.rawValue,
                        customModel: "",
                        isEnabled: true
                    )
                } label: {
                    Label("Thêm ChatGPT Key (sk-...)", systemImage: "sparkles")
                        .fontWeight(.semibold)
                        .foregroundColor(.green)
                }
            } header: {
                Text("Key đang bật (\(draftSettings.activeGeminiKeyEntries.count)/\(draftSettings.geminiKeyEntries.count))")
            } footer: {
                Text("Hỗ trợ xoay vòng đều 100% qua Gemini, OpenRouter (Free), Groq (Free) và ChatGPT. Nếu 1 Key dính bất kỳ lỗi nào sẽ lập tức chuyển sang Key khác cứu đơn.")
            }

            if !draftSettings.activeGeminiKeyEntries.isEmpty {
                Section {
                    Button {
                        onSave()
                        testAllEnabledKeys()
                    } label: {
                        HStack {
                            if isTestingAll { ProgressView() }
                            Label("Kiểm tra tất cả Key", systemImage: "checkmark.shield.fill")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(isTestingAll)
                }
            }
        }
        .navigationTitle("AI API Key")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    isCreatingNew = true
                    let nextNum = draftSettings.geminiKeyEntries.count + 1
                    editingEntry = GeminiAPIKeyEntry(
                        name: "AI Key \(nextNum)",
                        apiKey: "",
                        model: GeminiModelOption.flashLite35.rawValue,
                        customModel: "",
                        isEnabled: true
                    )
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(item: $editingEntry) { item in
            GeminiKeyEditorSheet(
                entry: item,
                isNew: isCreatingNew,
                onSaveEntry: { saved in
                    if let idx = draftSettings.geminiKeyEntries.firstIndex(where: { $0.id == saved.id }) {
                        draftSettings.geminiKeyEntries[idx] = saved
                    } else {
                        draftSettings.geminiKeyEntries.append(saved)
                    }
                    onSave()
                },
                onDeleteEntry: isCreatingNew ? nil : { idToDelete in
                    draftSettings.geminiKeyEntries.removeAll { $0.id == idToDelete }
                    onSave()
                }
            )
        }
    }

    private func providerBadgeColor(_ provider: AIKeyProvider) -> Color {
        switch provider {
        case .gemini: return .blue
        case .openRouter: return .purple
        case .groq: return .orange
        case .openAI: return .green
        }
    }

    private func testAllEnabledKeys() {
        let active = draftSettings.activeGeminiKeyEntries
        guard !active.isEmpty else { return }
        isTestingAll = true
        testResults = [:]

        Task {
            await withTaskGroup(of: (String, Bool, String).self) { group in
                for entry in active {
                    group.addTask {
                        let result = await GeminiService.shared.testKeyEntry(entry)
                        switch result {
                        case .success(let msg): return (entry.id, true, msg)
                        case .failure(let err): return (entry.id, false, err.localizedDescription)
                        }
                    }
                }
                for await (id, ok, msg) in group {
                    testResults[id] = (ok, msg)
                }
            }
            isTestingAll = false
        }
    }
}

// MARK: - Modal Thêm / Sửa 1 AI API Key (Gemini, OpenRouter, Groq, ChatGPT)

private struct GeminiKeyEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State var entry: GeminiAPIKeyEntry
    let isNew: Bool
    let onSaveEntry: (GeminiAPIKeyEntry) -> Void
    let onDeleteEntry: ((String) -> Void)?

    @State private var showKeyText: Bool = false
    @State private var isTestingSingle: Bool = false
    @State private var singleTestResult: (ok: Bool, msg: String)? = nil

    var body: some View {
        NavigationStack {
            Form {
                Section("API Key (Gemini / OpenRouter / Groq / ChatGPT)") {
                    TextField("Tên (VD: Gmail 1, OpenRouter, Groq...)", text: $entry.name)

                    HStack {
                        if showKeyText {
                            TextField("AIza... / sk-or-... / gsk_... / sk-...", text: $entry.apiKey)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            SecureField("AIza... / sk-or-... / gsk_... / sk-...", text: $entry.apiKey)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        Button { showKeyText.toggle() } label: {
                            Image(systemName: showKeyText ? "eye.slash" : "eye")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)

                        Button {
                            if let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                               !clip.isEmpty {
                                entry.apiKey = clip
                            }
                        } label: {
                            Image(systemName: "doc.on.clipboard")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    .onChange(of: entry.apiKey) { newVal in
                        let cleaned = newVal.components(separatedBy: .whitespacesAndNewlines).joined()
                        let lower = cleaned.lowercased()
                        let isGenericName = entry.name.hasPrefix("Gmail") || entry.name.hasPrefix("AI Key") || entry.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        if lower.hasPrefix("sk-or-") {
                            if !entry.model.contains("/") && !entry.model.hasSuffix(":free") {
                                entry.model = GeminiModelOption.openRouterFreeAuto.rawValue
                            }
                            if isGenericName { entry.name = "OpenRouter Free" }
                        } else if lower.hasPrefix("gsk_") {
                            if !entry.model.lowercased().hasPrefix("qwen/") {
                                entry.model = GeminiModelOption.groqQwen38.rawValue
                            }
                            if isGenericName { entry.name = "Groq Free" }
                        } else if lower.hasPrefix("sk-") {
                            if entry.model.lowercased().contains("gemini") || entry.model.contains("/") {
                                entry.model = GeminiModelOption.gpt4oMini.rawValue
                            }
                            if isGenericName { entry.name = "ChatGPT" }
                        } else if cleaned.hasPrefix("AIza") {
                            if entry.model.contains("/") || entry.model.lowercased().hasPrefix("gpt-") {
                                entry.model = GeminiModelOption.flashLite35.rawValue
                            }
                        }
                    }

                    if !entry.cleanedKey.isEmpty {
                        switch entry.provider {
                        case .openRouter:
                            Label("Đã nhận diện OpenRouter Key (Vision miễn phí)", systemImage: "checkmark.seal.fill")
                                .font(.caption)
                                .foregroundColor(.purple)
                        case .groq:
                            Label("Đã nhận diện Groq Key (Vision siêu nhanh miễn phí)", systemImage: "checkmark.seal.fill")
                                .font(.caption)
                                .foregroundColor(.orange)
                        case .openAI:
                            Label("Đã nhận diện OpenAI ChatGPT Key", systemImage: "checkmark.seal.fill")
                                .font(.caption)
                                .foregroundColor(.green)
                        case .gemini:
                            if entry.cleanedKey.hasPrefix("AIza") {
                                Label("Đã nhận diện Google Gemini Key", systemImage: "checkmark.seal.fill")
                                    .font(.caption)
                                    .foregroundColor(.blue)
                            } else {
                                Text("Hỗ trợ: Gemini (AIza...), OpenRouter (sk-or-...), Groq (gsk_...), ChatGPT (sk-...)")
                                    .font(.caption)
                                    .foregroundColor(.orange)
                            }
                        }
                    }

                    Toggle("Bật Key", isOn: $entry.isEnabled)
                }

                Section("Model") {
                    Picker("Loại Model", selection: $entry.model) {
                        ForEach(GeminiModelOption.allCases) { opt in
                            Text(opt.displayName).tag(opt.rawValue)
                        }
                    }

                    if entry.model == GeminiModelOption.custom.rawValue {
                        TextField(
                            entry.isOpenRouter ? "VD: google/gemma-4-31b-it:free" : (entry.isGroq ? "VD: qwen/qwen3.8-27b" : (entry.isOpenAI ? "VD: gpt-4o-mini" : "VD: gemini-3.5-flash-lite")),
                            text: $entry.customModel
                        )
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    }
                }

                Section {
                    Button {
                        testSingleKey()
                    } label: {
                        HStack {
                            if isTestingSingle { ProgressView() }
                            Label("Kiểm tra Key", systemImage: "checkmark.shield")
                        }
                    }
                    .disabled(entry.cleanedKey.isEmpty || isTestingSingle)

                    if let res = singleTestResult {
                        Text(res.msg)
                            .font(.caption)
                            .foregroundColor(res.ok ? .green : .red)
                    }
                }

                if let onDelete = onDeleteEntry {
                    Section {
                        Button(role: .destructive) {
                            onDelete(entry.id)
                            dismiss()
                        } label: {
                            Label("Xóa Key", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "Thêm AI Key" : "Sửa AI Key")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        entry.apiKey = entry.cleanedKey
                        onSaveEntry(entry)
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .disabled(entry.cleanedKey.isEmpty)
                }
            }
        }
    }

    private func testSingleKey() {
        isTestingSingle = true
        singleTestResult = nil
        Task {
            defer { isTestingSingle = false }
            let result = await GeminiService.shared.testKeyEntry(entry)
            switch result {
            case .success(let msg): singleTestResult = (true, msg)
            case .failure(let err): singleTestResult = (false, err.localizedDescription)
            }
        }
    }
}

// MARK: - Sub-screen: Đồng bộ nâng cao

private struct AdvancedSyncSettingsView: View {
    @EnvironmentObject private var store: AppStore
    @Binding var draftSettings: AppSettings
    let onSave: () -> Void

    @State private var isTestingSupabase = false
    @State private var supabaseTestResult: String? = nil
    @State private var showSQLSheet = false

    var body: some View {
        Form {
            Section("Lịch chạy ngầm") {
                if !draftSettings.forceCellularOnly {
                    Toggle("Chỉ qua Wi-Fi", isOn: $draftSettings.syncWifiOnly)
                }
                Toggle("Tự đồng bộ đêm", isOn: $draftSettings.nightSyncEnabled)
                if draftSettings.nightSyncEnabled {
                    Stepper(
                        "Giờ: \(String(format: "%02d:%02d", draftSettings.nightSyncHour, draftSettings.nightSyncMinute))",
                        value: $draftSettings.nightSyncHour,
                        in: 0...23
                    )
                }
                if let lastSync = store.settings.lastSyncDate {
                    HStack {
                        Text("Lần cuối")
                        Spacer()
                        Text(lastSync.shortDateTimeVN)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }

            Section("Công cụ") {
                Button {
                    onSave()
                    testSupabase()
                } label: {
                    HStack {
                        if isTestingSupabase { ProgressView() }
                        Label("Kiểm tra kết nối", systemImage: "network")
                    }
                }
                .disabled(isTestingSupabase)

                if let msg = supabaseTestResult {
                    Text(msg)
                        .font(.caption)
                        .foregroundColor(msg.contains("thành công") || msg.contains("OK") ? .green : .red)
                }

                Button {
                    onSave()
                    Task { await store.forceResyncAll() }
                } label: {
                    Label("Đẩy lại toàn bộ 7 bảng", systemImage: "arrow.clockwise.icloud")
                }
                .disabled(store.isSyncing)

                Button {
                    showSQLSheet = true
                } label: {
                    Label("Copy SQL V5 (7 bảng & 12 FK)", systemImage: "doc.plaintext")
                }
            }
        }
        .navigationTitle("Cloud nâng cao")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showSQLSheet) {
            SupabaseSQLSheet()
        }
    }

    private func testSupabase() {
        isTestingSupabase = true
        supabaseTestResult = nil
        Task {
            defer { isTestingSupabase = false }
            let result = await SupabaseSyncService.shared.testConnection(settings: draftSettings)
            switch result {
            case .success(let msg): supabaseTestResult = msg
            case .failure(let err): supabaseTestResult = err.localizedDescription
            }
        }
    }
}

// MARK: - Sub-screen: Quản lý bảng Thu ngân (`cashiers` — FK1 & FK7)

private struct CashiersManagerView: View {
    @EnvironmentObject private var store: AppStore

    @State private var newName = ""
    @State private var editingCashier: Cashier? = nil
    @State private var editNameText = ""

    var body: some View {
        Form {
            Section("Thêm thu ngân") {
                HStack {
                    TextField("VD: Chị Lan, Anh Minh...", text: $newName)
                        .textInputAutocapitalization(.words)
                    Button {
                        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty {
                            store.findOrCreateCashier(named: trimmed)
                            newName = ""
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            Section {
                ForEach(store.activeCashiers) { cashier in
                    let batchCount = store.handoverBatches.filter { $0.cashierId == cashier.id }.count
                    HStack(spacing: 10) {
                        Image(systemName: cashier.isSafeDeposit ? "lock.shield.fill" : "person.crop.circle.fill")
                            .foregroundColor(cashier.isSafeDeposit ? .orange : BHXTheme.emerald)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(cashier.name)
                                .font(.subheadline.weight(.semibold))
                            if batchCount > 0 {
                                Text("\(batchCount) đợt nộp tiền")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                        if !cashier.isSafeDeposit {
                            Button {
                                BHXHaptic.light()
                                store.setCashierActive(cashier, isActive: false)
                            } label: {
                                Text("Nghỉ việc")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.orange.opacity(0.16))
                                    .foregroundColor(.orange)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)

                            Button {
                                editingCashier = cashier
                                editNameText = cashier.name
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .padding(4)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if !cashier.isSafeDeposit {
                            if batchCount == 0 {
                                Button(role: .destructive) {
                                    store.deleteCashier(cashier)
                                } label: {
                                    Label("Xóa", systemImage: "trash")
                                }
                            }
                            Button {
                                store.setCashierActive(cashier, isActive: false)
                            } label: {
                                Label("Nghỉ việc", systemImage: "person.crop.circle.badge.minus")
                            }
                            .tint(.orange)
                        }
                    }
                }
            } header: {
                Text("Đang làm việc (\(store.activeCashiers.count))")
            } footer: {
                Text("Khi có thu ngân bị cắt/nghỉ việc, bấm 'Nghỉ việc' để ẩn khỏi bảng Nộp tiền (tránh bấm nhầm) mà vẫn giữ nguyên 100% lịch sử nộp tiền cũ. Sau đó thêm thu ngân mới ở ô trên.")
            }

            if !store.archivedCashiers.isEmpty {
                Section {
                    ForEach(store.archivedCashiers) { cashier in
                        let batchCount = store.handoverBatches.filter { $0.cashierId == cashier.id }.count
                        HStack(spacing: 10) {
                            Image(systemName: "person.crop.circle.badge.xmark")
                                .foregroundColor(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cashier.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundColor(.secondary)
                                Text(batchCount > 0 ? "Đã nghỉ • \(batchCount) đợt lịch sử" : "Đã nghỉ")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Button {
                                BHXHaptic.success()
                                store.setCashierActive(cashier, isActive: true)
                            } label: {
                                Text("Làm lại")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(BHXTheme.emerald.opacity(0.16))
                                    .foregroundColor(BHXTheme.emerald)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if batchCount == 0 {
                                Button(role: .destructive) {
                                    store.deleteCashier(cashier)
                                } label: {
                                    Label("Xóa", systemImage: "trash")
                                }
                            }
                            Button {
                                store.setCashierActive(cashier, isActive: true)
                            } label: {
                                Label("Làm lại", systemImage: "arrow.uturn.backward")
                            }
                            .tint(BHXTheme.emerald)
                        }
                    }
                } header: {
                    Text("Đã nghỉ — Lưu lịch sử (\(store.archivedCashiers.count))")
                }
            }
        }
        .navigationTitle("Thu ngân / Két")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Đổi tên thu ngân", isPresented: Binding(
            get: { editingCashier != nil },
            set: { if !$0 { editingCashier = nil } }
        )) {
            TextField("Tên mới", text: $editNameText)
            Button("Lưu") {
                if var c = editingCashier {
                    c.name = editNameText.trimmingCharacters(in: .whitespacesAndNewlines)
                    store.saveCashier(c)
                }
                editingCashier = nil
            }
            Button("Hủy", role: .cancel) { editingCashier = nil }
        } message: {
            Text("Chỉ dùng để sửa lỗi chính tả. Nếu thay thu ngân mới, hãy bấm 'Nghỉ việc' người cũ rồi thêm người mới để không làm đổi tên các đợt nộp cũ!")
        }
    }
}

// MARK: - SQL Schema Viewer V4.0 (Khớp 100% với supabase_schema.sql)

private struct SupabaseSQLSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    private let sqlText = """
    -- BHX Shipper iOS V5 — 7 Bảng & 12 Khóa ngoại
    create table if not exists public.cashiers (
      id text primary key,
      name text not null unique,
      is_safe_deposit boolean not null default false,
      is_active boolean not null default true,
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now()
    );
    alter table public.cashiers add column if not exists is_active boolean not null default true;

    insert into public.cashiers (id, name, is_safe_deposit, is_active)
    values ('cashier_safe_deposit', 'Đưa két', true, true)
    on conflict (id) do nothing;

    create table if not exists public.customers (
      id text primary key,
      name text not null default '',
      phone text unique,
      zalo_name text not null default '',
      zalo_link text not null default '',
      has_no_zalo boolean not null default false,
      address text not null default '',
      latitude double precision,
      longitude double precision,
      map_url text not null default '',
      note text not null default '',
      severity text not null default 'neutral',
      ai_warning_summary text not null default '',
      tags jsonb not null default '[]'::jsonb,
      loyalty_barcode text not null default '',
      loyalty_barcode_format text not null default 'CODE128',
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now()
    );

    alter table public.customers add column if not exists has_no_zalo boolean not null default false;
    alter table public.customers add column if not exists loyalty_barcode text not null default '';
    alter table public.customers add column if not exists loyalty_barcode_format text not null default 'CODE128';
    alter table public.customers alter column phone drop not null;
    alter table public.customers alter column phone drop default;
    update public.customers set phone = null where phone = '';

    create index if not exists idx_customers_phone on public.customers(phone);
    create unique index if not exists idx_customers_phone_unique on public.customers(phone) where phone is not null and phone <> '';
    create index if not exists idx_customers_severity on public.customers(severity);

    create table if not exists public.customer_photos (
      id text primary key,
      customer_id text not null references public.customers(id) on delete cascade,
      customer_phone text references public.customers(phone) on update cascade on delete set null,
      cloud_url text,
      sort_order integer not null default 0,
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now()
    );

    create index if not exists idx_customer_photos_customer_id on public.customer_photos(customer_id);
    create index if not exists idx_customer_photos_customer_phone on public.customer_photos(customer_phone);

    create table if not exists public.handover_batches (
      id text primary key,
      cashier_id text not null references public.cashiers(id) on update cascade on delete restrict,
      cashier_name text not null default '',
      total_amount integer not null default 0,
      order_count integer not null default 0,
      collage_cloud_url text,
      handover_time timestamptz not null default now(),
      note text not null default '',
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now()
    );

    create index if not exists idx_handover_batches_cashier_id on public.handover_batches(cashier_id);
    create index if not exists idx_handover_batches_time on public.handover_batches(handover_time desc);

    create table if not exists public.orders (
      id text primary key,
      customer_id text references public.customers(id) on delete set null,
      customer_phone text references public.customers(phone) on update cascade on delete set null,
      handover_batch_id text references public.handover_batches(id) on delete set null,
      cashier_id text references public.cashiers(id) on update cascade on delete set null,
      batch_capture_id text,
      order_type text not null default 'GIAO_HANG',
      payment_method text not null default 'TIEN_MAT',
      status text not null default 'CHO_NOP_TIEN',
      invoice_code text not null default '',
      delivery_code text not null default '',
      delivery_slot text not null default '',
      summary text not null default '',
      delivery_time timestamptz not null default now(),
      total_amount integer not null default 0,
      collect_amount integer not null default 0,
      transfer_amount integer not null default 0,
      points_used integer not null default 0,
      customer_name_hint text not null default '',
      customer_phone_hint text not null default '',
      customer_phone_last4 text not null default '',
      receiver_name text not null default '',
      receiver_phone text not null default '',
      delivery_address text not null default '',
      cashier_name text not null default '',
      handover_time timestamptz,
      cloud_image_url text,
      ocr_status text not null default 'DONE',
      note text not null default '',
      staff_code text not null default '',
      customer_paid boolean not null default true,
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now()
    );

    alter table public.orders add column if not exists customer_phone text references public.customers(phone) on update cascade on delete set null;
    alter table public.orders add column if not exists handover_batch_id text references public.handover_batches(id) on delete set null;
    alter table public.orders add column if not exists cashier_id text references public.cashiers(id) on update cascade on delete set null;
    alter table public.orders add column if not exists customer_paid boolean not null default true;

    create index if not exists idx_orders_delivery_time on public.orders(delivery_time desc);
    create index if not exists idx_orders_invoice_code on public.orders(invoice_code);
    create unique index if not exists idx_orders_invoice_code_unique on public.orders(invoice_code) where invoice_code <> '';
    create index if not exists idx_orders_delivery_code on public.orders(delivery_code);
    create index if not exists idx_orders_customer_id on public.orders(customer_id);
    create index if not exists idx_orders_customer_phone on public.orders(customer_phone);
    create index if not exists idx_orders_handover_batch_id on public.orders(handover_batch_id);
    create index if not exists idx_orders_cashier_id on public.orders(cashier_id);

    create table if not exists public.customer_promises (
      id text primary key,
      customer_id text references public.customers(id) on delete cascade,
      customer_phone text references public.customers(phone) on update cascade on delete set null,
      order_id text references public.orders(id) on delete set null,
      kind text not null default 'HEN_CO_HANG',
      item_name text not null default '',
      customer_name_snapshot text not null default '',
      note text not null default '',
      due_date timestamptz,
      is_completed boolean not null default false,
      completed_at timestamptz,
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now()
    );

    create index if not exists idx_customer_promises_customer_id on public.customer_promises(customer_id);
    create index if not exists idx_customer_promises_customer_phone on public.customer_promises(customer_phone);
    create index if not exists idx_customer_promises_order_id on public.customer_promises(order_id);
    create index if not exists idx_customer_promises_completed on public.customer_promises(is_completed);

    create table if not exists public.customer_interests (
      id text primary key,
      customer_id text references public.customers(id) on delete cascade,
      customer_phone text references public.customers(phone) on update cascade on delete set null,
      customer_name_snapshot text not null default '',
      product_name text not null default '',
      product_key text not null default '',
      note text not null default '',
      is_high_priority boolean not null default false,
      last_contacted_at timestamptz,
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now()
    );

    create index if not exists idx_customer_interests_customer_id on public.customer_interests(customer_id);
    create index if not exists idx_customer_interests_customer_phone on public.customer_interests(customer_phone);
    create index if not exists idx_customer_interests_product_key on public.customer_interests(product_key);

    alter table public.cashiers disable row level security;
    alter table public.customers disable row level security;
    alter table public.customer_photos disable row level security;
    alter table public.handover_batches disable row level security;
    alter table public.orders disable row level security;
    alter table public.customer_promises disable row level security;
    alter table public.customer_interests disable row level security;

    insert into storage.buckets (id, name, public)
    values ('receipts', 'receipts', true), ('house-photos', 'house-photos', true), ('collages', 'collages', true)
    on conflict (id) do nothing;

    drop policy if exists "Allow public read bhx buckets" on storage.objects;
    create policy "Allow public read bhx buckets"
    on storage.objects for select
    using (bucket_id in ('receipts', 'house-photos', 'collages'));

    drop policy if exists "Allow anon upload bhx buckets" on storage.objects;
    create policy "Allow anon upload bhx buckets"
    on storage.objects for insert
    with check (bucket_id in ('receipts', 'house-photos', 'collages'));

    drop policy if exists "Allow anon update bhx buckets" on storage.objects;
    create policy "Allow anon update bhx buckets"
    on storage.objects for update
    using (bucket_id in ('receipts', 'house-photos', 'collages'));
    """

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(sqlText)
                    .font(.system(.caption2, design: .monospaced))
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(10)
                    .textSelection(.enabled)
                    .padding(16)
            }
            .navigationTitle("SQL V4.0 Supabase")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(copied ? "Đã copy!" : "Copy") {
                        UIPasteboard.general.string = sqlText
                        copied = true
                    }
                    .fontWeight(.bold)
                }
            }
        }
    }
}

// MARK: - Sub-screen: Nhật ký lỗi toàn hệ thống (App-wide Diagnostic Logs & Export)

private struct DiagnosticLogsView: View {
    @EnvironmentObject private var store: AppStore
    let settings: AppSettings

    @State private var entries: [AppLogEntry] = AppErrorLogger.shared.allEntries()
    @State private var selectedLevelFilter: String = "ALL" // ALL | ERROR | WARN
    @State private var selectedCategory: AppLogCategory? = nil
    @State private var expandedIds: Set<String> = []
    @State private var shareFileURL: URL? = nil
    @State private var showClearConfirm: Bool = false

    private static let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "vi_VN")
        df.dateFormat = "HH:mm:ss dd/MM"
        return df
    }()

    private var filteredEntries: [AppLogEntry] {
        entries.filter { e in
            if selectedLevelFilter == "ERROR" && e.level != .error { return false }
            if selectedLevelFilter == "WARN" && e.level != .warn { return false }
            if let cat = selectedCategory, e.category != cat { return false }
            return true
        }
    }

    private var errorCount: Int { entries.filter { $0.level == .error }.count }
    private var warnCount: Int { entries.filter { $0.level == .warn }.count }

    var body: some View {
        List {
            // Khối tổng quan + Xuất log nhanh
            Section {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(entries.count)")
                            .font(.title2.weight(.heavy).monospacedDigit())
                        Text("Tổng log")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(errorCount)")
                            .font(.title2.weight(.heavy).monospacedDigit())
                            .foregroundColor(errorCount > 0 ? .red : .green)
                        Text("Lỗi (Error)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(warnCount)")
                            .font(.title2.weight(.heavy).monospacedDigit())
                            .foregroundColor(warnCount > 0 ? .orange : .secondary)
                        Text("Cảnh báo")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 4)

                HStack(spacing: 10) {
                    Button {
                        let report = AppErrorLogger.shared.buildDiagnosticTextReport(
                            settings: settings,
                            ordersCount: store.orders.count,
                            customersCount: store.customers.count
                        )
                        UIPasteboard.general.string = report
                        BHXHaptic.success()
                        store.showToast("Đã copy toàn bộ Log (đã che API Key)!")
                    } label: {
                        Label("Copy Log", systemImage: "doc.on.doc.fill")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.blue)

                    Button {
                        if let url = AppErrorLogger.shared.exportDiagnosticTextFile(
                            settings: settings,
                            ordersCount: store.orders.count,
                            customersCount: store.customers.count
                        ) {
                            shareFileURL = url
                        } else {
                            store.showToast("Không tạo được file Log")
                        }
                    } label: {
                        Label("Xuất file .txt", systemImage: "square.and.arrow.up.fill")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
            } header: {
                Text("Xuất báo cáo chẩn đoán")
            } footer: {
                Text("Tự động ghi mọi lỗi toàn hệ thống (AI Gemini/ChatGPT, Mạng 4G/5G, Cloud Supabase, Camera, Vision OCR, SQLite, Ổ đĩa, GPS/Danh bạ, Crash). Mọi API Key & Token đều được TỰ ĐỘNG CHE AN TOÀN trước khi lưu và xuất.")
            }

            // Bộ lọc
            Section("Lọc nhật ký") {
                Picker("Mức độ", selection: $selectedLevelFilter) {
                    Text("Tất cả (\(entries.count))").tag("ALL")
                    Text("Chỉ Lỗi (\(errorCount))").tag("ERROR")
                    Text("Cảnh báo (\(warnCount))").tag("WARN")
                }
                .pickerStyle(.segmented)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        filterChip(title: "Tất cả mục", active: selectedCategory == nil) {
                            selectedCategory = nil
                        }
                        ForEach(AppLogCategory.allCases) { cat in
                            let cnt = entries.filter { $0.category == cat }.count
                            if cnt > 0 || selectedCategory == cat {
                                filterChip(title: "\(cat.rawValue) (\(cnt))", active: selectedCategory == cat) {
                                    selectedCategory = (selectedCategory == cat) ? nil : cat
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            // Danh sách log
            Section("Chi tiết (\(filteredEntries.count) dòng)") {
                if filteredEntries.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.title)
                            .foregroundColor(.green)
                        Text("Không có lỗi nào trong mục đang lọc")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                } else {
                    ForEach(filteredEntries) { entry in
                        let isExpanded = expandedIds.contains(entry.id)
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                if isExpanded {
                                    expandedIds.remove(entry.id)
                                } else {
                                    expandedIds.insert(entry.id)
                                }
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    Text(entry.level.badgeLabel)
                                        .font(.caption2.weight(.heavy))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(levelColor(entry.level).opacity(0.18))
                                        .foregroundColor(levelColor(entry.level))
                                        .clipShape(Capsule())

                                    Text(entry.category.rawValue)
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.secondary.opacity(0.16))
                                        .foregroundColor(.primary)
                                        .clipShape(Capsule())

                                    if let code = entry.httpStatus {
                                        Text("HTTP \(code)")
                                            .font(.caption2.weight(.bold).monospacedDigit())
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(Color.red.opacity(0.14))
                                            .foregroundColor(.red)
                                            .clipShape(Capsule())
                                    }

                                    Spacer()

                                    Text(Self.timeFormatter.string(from: entry.timestamp))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundColor(.secondary)
                                }

                                Text(entry.message)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(.primary)
                                    .fixedSize(horizontal: false, vertical: true)

                                HStack(spacing: 8) {
                                    Text(entry.source)
                                        .font(.caption2.monospaced())
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                    if let ms = entry.durationMs {
                                        Text("• \(ms)ms")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }

                                if isExpanded {
                                    if !entry.metadata.isEmpty {
                                        let metaSummary = entry.metadata.keys.sorted()
                                            .map { "\($0): \(entry.metadata[$0] ?? "")" }
                                            .joined(separator: "  •  ")
                                        Text(metaSummary)
                                            .font(.caption2.monospaced())
                                            .foregroundColor(.secondary)
                                            .padding(8)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(Color(.tertiarySystemBackground))
                                            .cornerRadius(8)
                                    }

                                    if let detail = entry.detail, !detail.isEmpty {
                                        Text(detail)
                                            .font(.system(.caption2, design: .monospaced))
                                            .foregroundColor(.primary)
                                            .textSelection(.enabled)
                                            .padding(8)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(Color(.secondarySystemBackground))
                                            .cornerRadius(8)
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !entries.isEmpty {
                Section {
                    Button(role: .destructive) {
                        showClearConfirm = true
                    } label: {
                        Label("Xóa sạch toàn bộ Log", systemImage: "trash")
                    }
                }
            }
        }
        .navigationTitle("Nhật ký lỗi hệ thống")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            entries = AppErrorLogger.shared.allEntries()
        }
        .onReceive(NotificationCenter.default.publisher(for: AppErrorLogger.didUpdateNotification)) { _ in
            entries = AppErrorLogger.shared.allEntries()
        }
        .sheet(isPresented: Binding(
            get: { shareFileURL != nil },
            set: { if !$0 { shareFileURL = nil } }
        )) {
            if let url = shareFileURL {
                ShareSheet(items: [url])
            }
        }
        .confirmationDialog(
            "Xóa toàn bộ nhật ký lỗi?",
            isPresented: $showClearConfirm,
            titleVisibility: .visible
        ) {
            Button("Xóa sạch", role: .destructive) {
                AppErrorLogger.shared.clearAll()
                entries = []
                store.showToast("Đã xóa sạch nhật ký lỗi")
            }
            Button("Hủy", role: .cancel) {}
        }
    }

    private func levelColor(_ level: AppLogLevel) -> Color {
        switch level {
        case .error: return .red
        case .warn: return .orange
        case .info: return .blue
        }
    }

    private func filterChip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.bold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(active ? Color.accentColor : Color(.tertiarySystemFill))
                .foregroundColor(active ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

