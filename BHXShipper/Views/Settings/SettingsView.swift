import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore

    @State private var draftSettings: AppSettings = AppSettings.load()
    @State private var showGeminiKey: Bool = false
    @State private var showSupabaseKey: Bool = false
    @State private var isTestingGemini = false
    @State private var geminiTestResult: String? = nil

    @State private var isTestingSupabase = false
    @State private var supabaseTestResult: String? = nil

    @State private var showSQLSheet = false
    @State private var newCashierName = ""
    @State private var exportFileURL: URL? = nil

    var body: some View {
        NavigationStack {
            Form {
                // 1. Gemini AI Section
                Section {
                    HStack {
                        if showGeminiKey {
                            TextField("Dán Gemini API Key (bắt đầu bằng AIza...)", text: $draftSettings.geminiApiKey)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            SecureField("Dán Gemini API Key (bắt đầu bằng AIza...)", text: $draftSettings.geminiApiKey)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        Button {
                            showGeminiKey.toggle()
                        } label: {
                            Image(systemName: showGeminiKey ? "eye.slash" : "eye")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }

                    let cleanKey = draftSettings.geminiApiKey.components(separatedBy: .whitespacesAndNewlines).joined()
                    if !cleanKey.isEmpty && !cleanKey.hasPrefix("AIza") {
                        Text("Lưu ý: API Key từ Google AI Studio thường bắt đầu bằng 'AIza...'. Hãy kiểm tra tránh dán nhầm chữ khác vào ô API Key.")
                            .font(.caption)
                            .foregroundColor(.orange)
                    }

                    Picker("Model AI", selection: $draftSettings.geminiModel) {
                        ForEach(GeminiModelOption.allCases) { opt in
                            Text(opt.displayName).tag(opt.rawValue)
                        }
                    }

                    if draftSettings.geminiModel == GeminiModelOption.custom.rawValue {
                        TextField("Nhập tên model (VD: gemini-3.8-flash)", text: $draftSettings.customGeminiModel)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }

                    Button {
                        saveSettings()
                        testGemini()
                    } label: {
                        HStack {
                            if isTestingGemini { ProgressView() }
                            Text("Kiểm tra kết nối Gemini API")
                        }
                    }
                    .disabled(draftSettings.geminiApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isTestingGemini)

                    if let msg = geminiTestResult {
                        Text(msg)
                            .font(.caption)
                            .foregroundColor(msg.contains("thành công") ? .green : .red)
                    }
                } header: {
                    Text("Trí tuệ nhân tạo Gemini API")
                } footer: {
                    Text("Khuyên dùng Gemini 3.8 Flash: miễn phí trên Google AI Studio (aistudio.google.com), 15 đơn/ngày rất dư dả token, cắt & đọc hóa đơn BHX trong 1–3 giây.")
                }

                // 2. Supabase Cloud Sync Section (Bật sau khi sẵn sàng)
                Section {
                    Toggle("Bật đồng bộ Cloud (Supabase)", isOn: $draftSettings.cloudSyncEnabled)

                    if draftSettings.cloudSyncEnabled {
                        TextField("Supabase Project URL (https://xxx.supabase.co)", text: $draftSettings.supabaseUrl)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)

                        HStack {
                            if showSupabaseKey {
                                TextField("Publishable Key (sb_publishable_...) hoặc Anon Key", text: $draftSettings.supabaseAnonKey)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                            } else {
                                SecureField("Publishable Key (sb_publishable_...) hoặc Anon Key", text: $draftSettings.supabaseAnonKey)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                            }
                            Button {
                                showSupabaseKey.toggle()
                            } label: {
                                Image(systemName: showSupabaseKey ? "eye.slash" : "eye")
                                    .foregroundColor(.secondary)
                            }
                            .buttonStyle(.plain)
                        }

                        Toggle("Chỉ đồng bộ khi có Wi-Fi", isOn: $draftSettings.syncWifiOnly)
                        Toggle("Tự chạy ngầm vào ban khuya (iOS BGTask)", isOn: $draftSettings.nightSyncEnabled)

                        if draftSettings.nightSyncEnabled {
                            Stepper(
                                "Giờ đồng bộ khuya: \(String(format: "%02d:%02d", draftSettings.nightSyncHour, draftSettings.nightSyncMinute))",
                                value: $draftSettings.nightSyncHour,
                                in: 0...23
                            )
                        }

                        HStack {
                            Text("Đang chờ đồng bộ")
                            Spacer()
                            Text("\(store.pendingSyncCount) mục")
                                .fontWeight(.bold)
                                .foregroundColor(store.pendingSyncCount > 0 ? .orange : .green)
                        }

                        if let lastSync = store.settings.lastSyncDate {
                            HStack {
                                Text("Lần đồng bộ gần nhất")
                                Spacer()
                                Text(lastSync.shortDateTimeVN)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }

                        Button {
                            saveSettings()
                            testSupabase()
                        } label: {
                            HStack {
                                if isTestingSupabase { ProgressView() }
                                Text("Kiểm tra kết nối Supabase")
                            }
                        }
                        .disabled(isTestingSupabase)

                        Button {
                            saveSettings()
                            Task { await store.syncNow() }
                        } label: {
                            HStack {
                                if store.isSyncing { ProgressView() }
                                Label("Cập nhật ngay lên Supabase (\(store.pendingSyncCount) mục)", systemImage: "icloud.and.arrow.up")
                                    .fontWeight(.semibold)
                            }
                        }
                        .disabled(store.isSyncing)

                        Button {
                            saveSettings()
                            Task { await store.forceResyncAll() }
                        } label: {
                            Label("Đẩy cập nhật lại toàn bộ dữ liệu", systemImage: "arrow.clockwise.icloud")
                                .font(.subheadline)
                        }
                        .disabled(store.isSyncing)

                        if let msg = supabaseTestResult ?? store.lastSyncMessage {
                            Text(msg)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    Button("Xem & Copy SQL tạo bảng Supabase") {
                        showSQLSheet = true
                    }
                    .font(.subheadline)
                } header: {
                    Text("Lưu trữ Cloud (Supabase)")
                } footer: {
                    Text("Mọi đơn hàng & ảnh luôn lưu tức thì trên iPhone trước để đảm bảo tốc độ chụp nhanh nhất. Khi bật Supabase, dữ liệu sẽ tự đồng bộ chạy ngầm khi rảnh (Wi-Fi) hoặc vào ban khuya.")
                }

                // 3. Saved Cashier Names
                Section("Danh sách Thu ngân hay giao tiền") {
                    HStack {
                        TextField("Thêm tên thu ngân...", text: $newCashierName)
                        Button("Thêm") {
                            let trimmed = newCashierName.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty && !draftSettings.savedCashierNames.contains(trimmed) {
                                draftSettings.savedCashierNames.append(trimmed)
                                saveSettings()
                                newCashierName = ""
                            }
                        }
                        .disabled(newCashierName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    ForEach(draftSettings.savedCashierNames, id: \.self) { name in
                        Text(name)
                    }
                    .onDelete { idx in
                        draftSettings.savedCashierNames.remove(atOffsets: idx)
                        saveSettings()
                    }
                }

                // 4. Local Backup
                Section("Sao lưu dữ liệu cục bộ") {
                    HStack {
                        Text("Tổng đơn đang lưu trên máy")
                        Spacer()
                        Text("\(store.orders.count) đơn")
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Text("Tổng khách hàng trong danh bạ")
                        Spacer()
                        Text("\(store.customers.count) khách")
                            .foregroundColor(.secondary)
                    }

                    Button {
                        exportLocalBackup()
                    } label: {
                        Label("Xuất file sao lưu JSON", systemImage: "square.and.arrow.up")
                    }
                }
            }
            .navigationTitle("Cài đặt")
            .onAppear {
                draftSettings = store.settings
            }
            .onChange(of: draftSettings) { _ in
                saveSettings()
            }
            .sheet(isPresented: $showSQLSheet) {
                SupabaseSQLSheet()
            }
            .sheet(isPresented: Binding(
                get: { exportFileURL != nil },
                set: { if !$0 { exportFileURL = nil } }
            )) {
                if let url = exportFileURL {
                    ShareSheet(items: [url])
                }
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
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now()
    );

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
      shipping_fee integer not null default 0,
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

    -- Đảm bảo cho phép INSERT / UPDATE / DELETE trên 2 bảng cá nhân
    alter table public.customers disable row level security;
    alter table public.orders disable row level security;

    -- Tạo 2 bucket lưu ảnh (receipts và house-photos)
    insert into storage.buckets (id, name, public)
    values ('receipts', 'receipts', true), ('house-photos', 'house-photos', true)
    on conflict (id) do nothing;

    -- Policy cho phép upload & xem ảnh trong 2 bucket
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
                VStack(alignment: .leading, spacing: 12) {
                    Text("Khi bạn muốn bật đồng bộ Supabase, chỉ cần tạo dự án miễn phí tại supabase.com, vào SQL Editor dán đoạn SQL này chạy 1 lần, sau đó dán Project URL & Anon Key vào Cài đặt.")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Text(sqlText)
                        .font(.system(.caption2, design: .monospaced))
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.secondarySystemBackground))
                        .cornerRadius(10)
                        .textSelection(.enabled)
                }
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
