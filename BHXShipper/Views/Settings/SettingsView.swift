import SwiftUI
import UIKit

/// Màn hình Cài đặt gọn 3 khối chính (Gemini AI, Supabase Cloud, Bộ nhớ & Dữ liệu)
/// Các tùy chọn ít dùng được gom sạch vào màn hình con "Cài đặt đồng bộ nâng cao"
struct SettingsView: View {
    @EnvironmentObject private var store: AppStore

    @State private var draftSettings: AppSettings = AppSettings.load()
    @State private var showSupabaseKey: Bool = false

    @State private var cleanupAgeDays: Int = 0
    @State private var showCleanupConfirm = false
    @State private var storageRefreshTick: Int = 0
    @State private var exportFileURL: URL? = nil

    var body: some View {
        NavigationStack {
            Form {
                // 1. AI Đọc Hóa Đơn (gọn gàng)
                Section("AI Đọc Hóa Đơn") {
                    Toggle("Ưu tiên đọc Offline", isOn: $draftSettings.preferOfflineOCR)

                    NavigationLink {
                        GeminiKeysSettingsView(draftSettings: $draftSettings, onSave: saveSettings)
                    } label: {
                        HStack {
                            Label("Gemini API Key", systemImage: "key.fill")
                            Spacer()
                            let activeCount = draftSettings.activeGeminiKeyEntries.count
                            Text(activeCount > 0 ? "\(activeCount) Key" : "Chưa có")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(activeCount > 0 ? .green : .orange)
                        }
                    }
                }

                // 2. Cloud (chỉ hiển thị trong Cài đặt)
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

                        NavigationLink("Nâng cao") {
                            AdvancedSyncSettingsView(draftSettings: $draftSettings, onSave: saveSettings)
                        }
                    }
                }

                // 3. Bộ nhớ & Dữ liệu
                Section("Dữ liệu") {
                    let _ = storageRefreshTick
                    let totalStats = ImageStorageService.shared.totalLocalStorageStats()
                    let cleanable = store.cleanableSyncedImageStats(olderThanDays: cleanupAgeDays)

                    HStack {
                        Text("Ảnh trên máy")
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

                    NavigationLink("Tên thu ngân (\(draftSettings.savedCashierNames.count))") {
                        CashierNamesManagerView(draftSettings: $draftSettings, onSave: saveSettings)
                    }

                    Button {
                        exportLocalBackup()
                    } label: {
                        Label("Sao lưu JSON (\(store.orders.count))", systemImage: "square.and.arrow.up")
                    }
                }
            }
            .navigationTitle("Cài đặt")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { draftSettings = store.settings }
            .onChange(of: draftSettings) { _ in saveSettings() }
            .sheet(isPresented: Binding(
                get: { exportFileURL != nil },
                set: { if !$0 { exportFileURL = nil } }
            )) {
                if let url = exportFileURL {
                    ShareSheet(items: [url])
                }
            }
            .confirmationDialog(
                "Dọn ảnh đã lưu trên Cloud khỏi iPhone?",
                isPresented: $showCleanupConfirm,
                titleVisibility: .visible
            ) {
                Button("Xóa bản trên máy (Giữ trên Cloud)", role: .destructive) {
                    _ = store.cleanSyncedLocalImages(olderThanDays: cleanupAgeDays)
                    storageRefreshTick += 1
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Ảnh chưa đồng bộ lên Supabase sẽ KHÔNG bị xóa.")
            }
        }
    }

    private func saveSettings() {
        store.updateSettings(draftSettings)
    }

    private func exportLocalBackup() {
        guard let data = DatabaseManager.shared.exportBackupJSON() else { return }
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("bhx_shipper_backup_\(Int(Date().timeIntervalSince1970)).json")
        do {
            try data.write(to: tempURL, options: .atomic)
            exportFileURL = tempURL
        } catch {
            store.showToast("Không xuất được file backup")
        }
    }
}

// MARK: - Sub-screen: Quản lý nhiều Gemini API Key (Tên + Key + Loại Model riêng)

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
                                            Text(entry.displayName)
                                                .font(.subheadline.weight(.bold))
                                                .foregroundColor(entry.isEnabled ? .primary : .secondary)
                                            Text(entry.effectiveModel)
                                                .font(.caption2.weight(.semibold))
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2)
                                                .background(Color.accentColor.opacity(0.14))
                                                .foregroundColor(.accentColor)
                                                .clipShape(Capsule())
                                        }
                                        Text(entry.maskedKeyPreview)
                                            .font(.caption.monospaced())
                                            .foregroundColor(.secondary)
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
                                    .lineLimit(2)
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
                        model: GeminiModelOption.flash38.rawValue,
                        customModel: "",
                        isEnabled: true
                    )
                } label: {
                    Label("Thêm API Key", systemImage: "plus.circle.fill")
                        .fontWeight(.semibold)
                }
            } header: {
                Text("API Key (\(draftSettings.activeGeminiKeyEntries.count)/\(draftSettings.geminiKeyEntries.count))")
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
        .navigationTitle("Gemini API Key")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    isCreatingNew = true
                    let nextNum = draftSettings.geminiKeyEntries.count + 1
                    editingEntry = GeminiAPIKeyEntry(
                        name: "Gmail \(nextNum)",
                        apiKey: "",
                        model: GeminiModelOption.flash38.rawValue,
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

// MARK: - Modal Thêm / Sửa 1 Gemini API Key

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
                Section("Thông tin API Key") {
                    TextField("Tên gợi nhớ (VD: Gmail chính, Gmail 2...)", text: $entry.name)

                    HStack {
                        if showKeyText {
                            TextField("Dán Gemini API Key (AIza...)", text: $entry.apiKey)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            SecureField("Dán Gemini API Key (AIza...)", text: $entry.apiKey)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        Button { showKeyText.toggle() } label: {
                            Image(systemName: showKeyText ? "eye.slash" : "eye")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)

                        Button("Dán") {
                            if let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                               !clip.isEmpty {
                                entry.apiKey = clip
                            }
                        }
                        .font(.caption.weight(.bold))
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }

                    if !entry.cleanedKey.isEmpty && !entry.cleanedKey.hasPrefix("AIza") {
                        Text("API Key Google AI Studio chuẩn thường bắt đầu bằng 'AIza...'.")
                            .font(.caption)
                            .foregroundColor(.orange)
                    }

                    Toggle("Bật sử dụng Key này", isOn: $entry.isEnabled)
                }

                Section("Loại Model cho Key này") {
                    Picker("Model AI", selection: $entry.model) {
                        ForEach(GeminiModelOption.allCases) { opt in
                            Text(opt.displayName).tag(opt.rawValue)
                        }
                    }

                    if entry.model == GeminiModelOption.custom.rawValue {
                        TextField("Nhập tên model (VD: gemini-2.5-flash-lite)", text: $entry.customModel)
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
                            Text("Kiểm tra riêng Key này")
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
                            Label("Xóa API Key này", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "Thêm API Key" : "Sửa API Key")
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

// MARK: - Sub-screen: Cài đặt đồng bộ nâng cao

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
                Toggle("Chỉ đồng bộ khi có Wi-Fi", isOn: $draftSettings.syncWifiOnly)
                Toggle("Tự đồng bộ ban khuya (iOS BGTask)", isOn: $draftSettings.nightSyncEnabled)
                if draftSettings.nightSyncEnabled {
                    Stepper(
                        "Giờ chạy ngầm: \(String(format: "%02d:%02d", draftSettings.nightSyncHour, draftSettings.nightSyncMinute))",
                        value: $draftSettings.nightSyncHour,
                        in: 0...23
                    )
                }
                if let lastSync = store.settings.lastSyncDate {
                    HStack {
                        Text("Lần đồng bộ cuối")
                        Spacer()
                        Text(lastSync.shortDateTimeVN)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }

            Section("Công cụ kiểm tra & Khởi tạo") {
                Button {
                    onSave()
                    testSupabase()
                } label: {
                    HStack {
                        if isTestingSupabase { ProgressView() }
                        Text("Kiểm tra kết nối Supabase")
                    }
                }
                .disabled(isTestingSupabase)

                if let msg = supabaseTestResult {
                    Text(msg)
                        .font(.caption)
                        .foregroundColor(msg.contains("thành công") ? .green : .red)
                }

                Button {
                    onSave()
                    Task { await store.forceResyncAll() }
                } label: {
                    Label("Đẩy cập nhật lại toàn bộ dữ liệu", systemImage: "arrow.clockwise.icloud")
                }
                .disabled(store.isSyncing)

                Button("Xem & Copy SQL tạo bảng Supabase") {
                    showSQLSheet = true
                }
            }
        }
        .navigationTitle("Đồng bộ nâng cao")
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

// MARK: - Sub-screen: Quản lý danh sách thu ngân

private struct CashierNamesManagerView: View {
    @Binding var draftSettings: AppSettings
    let onSave: () -> Void

    @State private var newName = ""

    var body: some View {
        Form {
            Section("Thêm tên thu ngân") {
                HStack {
                    TextField("VD: Chị Lan, Anh Minh...", text: $newName)
                    Button("Thêm") {
                        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty && !draftSettings.savedCashierNames.contains(trimmed) {
                            draftSettings.savedCashierNames.append(trimmed)
                            onSave()
                            newName = ""
                        }
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            Section("Danh sách đã lưu") {
                if draftSettings.savedCashierNames.isEmpty {
                    Text("Chưa có tên thu ngân nào.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(draftSettings.savedCashierNames, id: \.self) { name in
                        Text(name)
                    }
                    .onDelete { idx in
                        draftSettings.savedCashierNames.remove(atOffsets: idx)
                        onSave()
                    }
                }
            }
        }
        .navigationTitle("Thu ngân hay giao")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - SQL Schema Viewer

private struct SupabaseSQLSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    private let sqlText = """
    -- Chạy 1 lần trong Supabase -> SQL Editor
    create table if not exists public.customers (
      id text primary key,
      name text not null default '',
      phone text not null default '',
      zalo_name text not null default '',
      zalo_link text not null default '',
      address text not null default '',
      latitude double precision,
      longitude double precision,
      map_url text not null default '',
      note text not null default '',
      severity text not null default 'neutral',
      ai_warning_summary text not null default '',
      tags jsonb not null default '[]'::jsonb,
      house_image_cloud_urls jsonb not null default '[]'::jsonb,
      loyalty_barcode text not null default '',
      loyalty_barcode_format text not null default 'CODE128',
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now()
    );

    alter table public.customers add column if not exists loyalty_barcode text not null default '';
    alter table public.customers add column if not exists loyalty_barcode_format text not null default 'CODE128';

    create unique index if not exists idx_customers_phone_unique
    on public.customers(phone) where phone <> '';

    create table if not exists public.orders (
      id text primary key,
      customer_id text references public.customers(id) on delete set null,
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
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now()
    );

    create unique index if not exists idx_orders_invoice_code_unique
    on public.orders(invoice_code) where invoice_code <> '';

    alter table public.customers disable row level security;
    alter table public.orders disable row level security;

    insert into storage.buckets (id, name, public)
    values ('receipts', 'receipts', true), ('house-photos', 'house-photos', true)
    on conflict (id) do nothing;

    drop policy if exists "Allow public read receipts & house photos" on storage.objects;
    create policy "Allow public read receipts & house photos"
    on storage.objects for select
    using (bucket_id in ('receipts', 'house-photos'));

    drop policy if exists "Allow anon upload receipts & house photos" on storage.objects;
    create policy "Allow anon upload receipts & house photos"
    on storage.objects for insert
    with check (bucket_id in ('receipts', 'house-photos'));

    drop policy if exists "Allow anon update receipts & house photos" on storage.objects;
    create policy "Allow anon update receipts & house photos"
    on storage.objects for update
    using (bucket_id in ('receipts', 'house-photos'));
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
            .navigationTitle("SQL khởi tạo Supabase")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(copied ? "Đã copy!" : "Copy SQL") {
                        UIPasteboard.general.string = sqlText
                        copied = true
                    }
                    .fontWeight(.bold)
                }
            }
        }
    }
}
