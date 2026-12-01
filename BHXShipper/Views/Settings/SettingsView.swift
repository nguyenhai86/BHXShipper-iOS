import SwiftUI
import UIKit

/// Màn hình Cài đặt gọn 3 khối chính (Gemini AI, Supabase Cloud, Bộ nhớ & Dữ liệu)
/// Các tùy chọn ít dùng được gom sạch vào màn hình con "Cài đặt đồng bộ nâng cao"
struct SettingsView: View {
    @EnvironmentObject private var store: AppStore

    @State private var draftSettings: AppSettings = AppSettings.load()
    @State private var showGeminiKey: Bool = false
    @State private var showSupabaseKey: Bool = false
    @State private var isTestingGemini = false
    @State private var geminiTestResult: String? = nil

    @State private var cleanupAgeDays: Int = 0
    @State private var showCleanupConfirm = false
    @State private var storageRefreshTick: Int = 0
    @State private var exportFileURL: URL? = nil

    var body: some View {
        NavigationStack {
            Form {
                // 1. Gemini AI & Offline Vision
                Section {
                    Toggle("Ưu tiên đọc Offline trên iPhone (0 tốn lượt AI)", isOn: $draftSettings.preferOfflineOCR)

                    HStack(alignment: .top) {
                        if showGeminiKey {
                            TextField("Dán 1 hoặc nhiều Gemini API Key (mỗi dòng 1 key)", text: $draftSettings.geminiApiKey, axis: .vertical)
                                .lineLimit(1...4)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            SecureField("Dán 1 hoặc nhiều Gemini API Key (AIza...)", text: $draftSettings.geminiApiKey)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        Button { showGeminiKey.toggle() } label: {
                            Image(systemName: showGeminiKey ? "eye.slash" : "eye")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }

                    let keys = draftSettings.geminiApiKeys
                    if keys.count > 1 {
                        Text("Đã nhận \(keys.count) API Key — tự động xoay sang key kế tiếp khi dính giới hạn 20 lượt/ngày!")
                            .font(.caption)
                            .foregroundColor(.green)
                    } else if let first = keys.first, !first.hasPrefix("AIza") {
                        Text("API Key Google AI Studio chuẩn bắt đầu bằng 'AIza...'.")
                            .font(.caption)
                            .foregroundColor(.orange)
                    }

                    Picker("Model AI chính", selection: $draftSettings.geminiModel) {
                        ForEach(GeminiModelOption.allCases) { opt in
                            Text(opt.displayName).tag(opt.rawValue)
                        }
                    }

                    if draftSettings.geminiModel == GeminiModelOption.custom.rawValue {
                        TextField("Tên model (VD: gemini-2.5-flash-lite)", text: $draftSettings.customGeminiModel)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }

                    Button {
                        saveSettings()
                        testGemini()
                    } label: {
                        HStack {
                            if isTestingGemini { ProgressView() }
                            Text("Kiểm tra kết nối Gemini")
                        }
                    }
                    .disabled(keys.isEmpty || isTestingGemini)

                    if let msg = geminiTestResult {
                        Text(msg)
                            .font(.caption)
                            .foregroundColor(msg.contains("thành công") ? .green : .red)
                    }
                } header: {
                    Text("AI Đọc Hóa Đơn")
                } footer: {
                    Text("Khi dính lỗi 429 hết lượt miễn phí trong ngày, app tự đổi sang model dự phòng / API Key kế tiếp, hoặc tự đọc Offline bằng Apple Vision trên iPhone không giới hạn lượt!")
                }

                // 2. Supabase Cloud (gọn, đẩy tùy chọn kỹ thuật vào màn hình con)
                Section {
                    Toggle("Đồng bộ Cloud (Supabase)", isOn: $draftSettings.cloudSyncEnabled)

                    if draftSettings.cloudSyncEnabled {
                        TextField("Project URL (https://xxx.supabase.co)", text: $draftSettings.supabaseUrl)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)

                        HStack {
                            if showSupabaseKey {
                                TextField("Publishable Key (sb_publishable_...)", text: $draftSettings.supabaseAnonKey)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                            } else {
                                SecureField("Publishable Key (sb_publishable_...)", text: $draftSettings.supabaseAnonKey)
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
                                Label("Cập nhật lên Cloud (\(store.pendingSyncCount) mục)", systemImage: "icloud.and.arrow.up")
                                    .fontWeight(.semibold)
                            }
                        }
                        .disabled(store.isSyncing)

                        Button {
                            saveSettings()
                            Task { await store.pullFromCloud() }
                        } label: {
                            Label("Tải / Khôi phục từ Cloud về máy", systemImage: "icloud.and.arrow.down")
                                .foregroundColor(.blue)
                        }
                        .disabled(store.isSyncing)

                        if let msg = store.lastSyncMessage {
                            Text(msg)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }

                        NavigationLink("Cài đặt đồng bộ nâng cao") {
                            AdvancedSyncSettingsView(draftSettings: $draftSettings, onSave: saveSettings)
                        }
                    }
                } header: {
                    Text("Supabase Cloud")
                }

                // 3. Bộ nhớ & Dữ liệu
                Section {
                    let _ = storageRefreshTick
                    let totalStats = ImageStorageService.shared.totalLocalStorageStats()
                    let cleanable = store.cleanableSyncedImageStats(olderThanDays: cleanupAgeDays)

                    HStack {
                        Text("Ảnh trên iPhone")
                        Spacer()
                        Text("\(totalStats.fileCount) ảnh • \(ImageStorageService.formatBytes(totalStats.totalBytes))")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.secondary)
                    }

                    Picker("Phạm vi dọn ảnh đã lên Cloud", selection: $cleanupAgeDays) {
                        Text("Tất cả đã lên Cloud").tag(0)
                        Text("Cũ hơn 7 ngày").tag(7)
                        Text("Cũ hơn 30 ngày").tag(30)
                    }

                    Button(role: .destructive) {
                        showCleanupConfirm = true
                    } label: {
                        HStack {
                            Label("Dọn ảnh trên iPhone", systemImage: "trash.circle")
                            Spacer()
                            Text("\(cleanable.fileCount) ảnh (\(ImageStorageService.formatBytes(cleanable.totalBytes)))")
                                .font(.caption)
                        }
                    }
                    .disabled(cleanable.fileCount == 0)

                    NavigationLink("Quản lý tên thu ngân (\(draftSettings.savedCashierNames.count))") {
                        CashierNamesManagerView(draftSettings: $draftSettings, onSave: saveSettings)
                    }

                    Button {
                        exportLocalBackup()
                    } label: {
                        Label("Xuất file sao lưu JSON (\(store.orders.count) đơn)", systemImage: "square.and.arrow.up")
                    }
                } header: {
                    Text("Bộ nhớ & Dữ liệu")
                } footer: {
                    Text("Chức năng dọn ảnh chỉ xóa file lưu tạm trên máy của những ảnh đã sao lưu xong trên Supabase Cloud.")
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

    private func testGemini() {
        isTestingGemini = true
        geminiTestResult = nil
        Task {
            defer { isTestingGemini = false }
            let result = await GeminiService.shared.testConnection(settings: draftSettings)
            switch result {
            case .success(let msg): geminiTestResult = msg
            case .failure(let err): geminiTestResult = err.localizedDescription
            }
        }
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
