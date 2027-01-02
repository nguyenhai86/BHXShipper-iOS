import SwiftUI
import UIKit

enum PromiseListFilter: String, CaseIterable, Identifiable {
    case open = "Đang mở"
    case owed = "Nợ hàng"
    case restock = "Hẹn hàng"
    case done = "Đã xong"

    var id: String { rawValue }
}

/// Danh sách toàn bộ Hẹn có hàng & Nợ hàng khách — tìm nhanh theo TÊN MÓN HÀNG (VD: "sữa chua") + 1 chạm Gọi / Zalo / Xong
struct CustomerPromisesSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var selectedFilter: PromiseListFilter = .open
    @State private var searchText: String = ""
    @State private var showAddSheet = false
    @State private var editingPromise: CustomerPromise? = nil
    @State private var viewingOrderId: String? = nil

    private var filteredPromises: [CustomerPromise] {
        let base: [CustomerPromise]
        switch selectedFilter {
        case .open:
            base = store.openPromises
        case .owed:
            base = store.openOwedItemPromises
        case .restock:
            base = store.openRestockPromises
        case .done:
            base = store.customerPromises
                .filter { $0.isCompleted }
                .sorted { ($0.completedAt ?? $0.updatedAt) > ($1.completedAt ?? $1.updatedAt) }
        }

        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).vietnameseNormalized
        guard !q.isEmpty else { return base }

        return base.filter { p in
            let linkedCust = store.customer(forPromise: p)
            let linkedOrder = store.order(forPromise: p)
            let custName = linkedCust?.name ?? p.customerNameSnapshot
            let phone = linkedCust?.normalizedPhone ?? (p.customerPhone ?? "")
            let ov = linkedOrder?.invoiceCode ?? ""
            return p.itemName.vietnameseNormalized.contains(q) ||
                custName.vietnameseNormalized.contains(q) ||
                p.note.vietnameseNormalized.contains(q) ||
                phone.contains(q) ||
                ov.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                filterBar
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 6)

                if filteredPromises.isEmpty {
                    emptyStateView
                } else {
                    List {
                        ForEach(filteredPromises) { promise in
                            promiseRow(promise)
                                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) {
                                        store.deletePromise(promise)
                                    } label: {
                                        Label("Xóa", systemImage: "trash")
                                    }
                                    Button {
                                        editingPromise = promise
                                    } label: {
                                        Label("Sửa", systemImage: "pencil")
                                    }
                                    .tint(.blue)
                                }
                                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                    Button {
                                        store.togglePromiseCompleted(promise)
                                    } label: {
                                        Label(promise.isCompleted ? "Mở lại" : "Xong", systemImage: promise.isCompleted ? "arrow.uturn.backward" : "checkmark")
                                    }
                                    .tint(promise.isCompleted ? .orange : .green)
                                }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .bhxAuroraScreen()
            .navigationTitle("Hẹn & Nợ hàng")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Tìm món hàng (VD: sữa chua), tên khách...")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                    .accessibilityLabel("Thêm hẹn / nợ hàng")
                }
            }
            .sheet(isPresented: $showAddSheet) {
                PromiseFormSheet()
            }
            .sheet(item: $editingPromise) { promise in
                PromiseFormSheet(existingPromise: promise)
            }
            .navigationDestination(isPresented: Binding(
                get: { viewingOrderId != nil },
                set: { if !$0 { viewingOrderId = nil } }
            )) {
                if let oid = viewingOrderId {
                    OrderDetailView(orderId: oid)
                }
            }
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterPill(.open, count: store.openPromises.count, tint: .accentColor)
                filterPill(.owed, count: store.openOwedItemPromises.count, tint: .purple)
                filterPill(.restock, count: store.openRestockPromises.count, tint: .indigo)
                filterPill(.done, count: store.customerPromises.filter { $0.isCompleted }.count, tint: .green)
            }
        }
    }

    private func filterPill(_ filter: PromiseListFilter, count: Int, tint: Color) -> some View {
        let active = selectedFilter == filter
        return Button {
            selectedFilter = filter
        } label: {
            HStack(spacing: 4) {
                Text(filter.rawValue)
                if count > 0 {
                    Text("\(count)")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(active ? Color.white.opacity(0.25) : tint.opacity(0.14))
                        .clipShape(Capsule())
                }
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(active ? tint : Color(.secondarySystemGroupedBackground))
            .foregroundColor(active ? .white : .primary)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: selectedFilter == .done ? "checkmark.seal" : "shippingbox")
                .font(.system(size: 38))
                .foregroundColor(.secondary.opacity(0.6))
            Text(searchText.isEmpty ? "Chưa có mục nào" : "Không khớp \"\(searchText)\"")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.secondary)
            if searchText.isEmpty && selectedFilter != .done {
                Button {
                    showAddSheet = true
                } label: {
                    Label("Thêm ghi chú", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func promiseRow(_ promise: CustomerPromise) -> some View {
        let linkedCust = store.customer(forPromise: promise)
        let linkedOrder = store.order(forPromise: promise)
        let displayName: String = {
            if let name = linkedCust?.name, !name.isEmpty { return name }
            if !promise.customerNameSnapshot.isEmpty { return promise.customerNameSnapshot }
            return "Khách lẻ"
        }()
        let phone = linkedCust?.normalizedPhone ?? (promise.customerPhone?.normalizedVNPhone ?? "")
        let hasNoZalo = linkedCust?.hasNoZalo ?? false

        return HStack(spacing: 10) {
            ZStack {
                (promise.isCompleted ? Color.green : promise.kind.color).opacity(0.14)
                Image(systemName: promise.isCompleted ? "checkmark" : promise.kind.iconName)
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(promise.isCompleted ? .green : promise.kind.color)
            }
            .frame(width: 36, height: 36)
            .clipShape(Circle())

            VStack(alignment: .leading, spacing: 5) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(promise.itemName)
                            .font(.subheadline.weight(.bold))
                            .strikethrough(promise.isCompleted, color: .secondary)
                            .foregroundColor(promise.isCompleted ? .secondary : .primary)
                            .lineLimit(2)
                        Spacer(minLength: 4)
                    }

                    HStack(spacing: 6) {
                        Text(displayName)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.secondary)
                            .lineLimit(1)

                        Text(promise.kind.shortLabel)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(promise.kind.color.opacity(0.14))
                            .foregroundColor(promise.kind.color)
                            .clipShape(Capsule())

                        if let due = promise.dueDate {
                            Text(due.shortDateVN)
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(.orange)
                        }
                    }

                    if !promise.note.isEmpty {
                        Text(promise.note)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    editingPromise = promise
                }

                if let ord = linkedOrder {
                    let codeLabel: String = {
                        if !ord.invoiceCode.isEmpty { return ord.invoiceCode }
                        if !ord.deliveryCode.isEmpty { return ord.deliveryCode }
                        return String(ord.id.prefix(8))
                    }()
                    Button {
                        BHXHaptic.light()
                        viewingOrderId = ord.id
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.text.fill")
                                .font(.caption2)
                            Text("Xem đơn \(codeLabel)")
                                .font(.caption2.weight(.bold).monospaced())
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .bold))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(BHXTheme.emerald.opacity(0.14))
                        .foregroundColor(BHXTheme.emerald)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 6) {
                if !phone.isEmpty {
                    CircleIconButton(systemName: "phone.fill", tint: .green, size: 30, accessibilityLabel: "Gọi khách") {
                        ExternalAppsHelper.callPhone(phone)
                    }
                    if !hasNoZalo {
                        CircleIconButton(systemName: "message.fill", tint: .blue, size: 30, accessibilityLabel: "Zalo") {
                            ExternalAppsHelper.openZalo(phone: phone, customLink: linkedCust?.effectiveZaloURL)
                            store.showToast("Đã copy & mở Zalo")
                        }
                    }
                }
                CircleIconButton(
                    systemName: promise.isCompleted ? "arrow.uturn.backward" : "checkmark",
                    tint: promise.isCompleted ? .orange : .green,
                    size: 30,
                    accessibilityLabel: promise.isCompleted ? "Mở lại" : "Đánh dấu xong"
                ) {
                    store.togglePromiseCompleted(promise)
                }
            }
        }
        .padding(13)
        .bhxModernCard(cornerRadius: 18)
    }
}

/// Form thêm / sửa nhanh Hẹn có hàng hoặc Nợ hàng khách (gắn sẵn Khách / Đơn nếu mở từ Chi tiết)
struct PromiseFormSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let existingPromise: CustomerPromise?
    let prefillCustomer: Customer?
    let prefillOrder: Order?

    @State private var kind: CustomerPromiseKind = .restockAlert
    @State private var itemName: String = ""
    @State private var note: String = ""
    @State private var hasDueDate: Bool = false
    @State private var dueDate: Date = Date()

    @State private var selectedCustomerId: String? = nil
    @State private var manualCustomerName: String = ""
    @State private var manualCustomerPhone: String = ""
    @State private var customerSearchText: String = ""
    @State private var showCustomerPicker = false

    init(
        existingPromise: CustomerPromise? = nil,
        prefillCustomer: Customer? = nil,
        prefillOrder: Order? = nil
    ) {
        self.existingPromise = existingPromise
        self.prefillCustomer = prefillCustomer
        self.prefillOrder = prefillOrder
    }

    private var selectedCustomer: Customer? {
        store.customer(forId: selectedCustomerId)
    }

    private var matchingCustomers: [Customer] {
        let q = customerSearchText.trimmingCharacters(in: .whitespacesAndNewlines).vietnameseNormalized
        if q.isEmpty {
            return Array(store.customers.prefix(25))
        }
        return store.customers.filter {
            $0.name.vietnameseNormalized.contains(q) ||
            $0.normalizedPhone.contains(q) ||
            $0.zaloName.vietnameseNormalized.contains(q)
        }
    }

    private var canSave: Bool {
        !itemName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Loại", selection: $kind) {
                        ForEach(CustomerPromiseKind.allCases) { k in
                            Label(k.displayName, systemImage: k.iconName).tag(k)
                        }
                    }
                    .pickerStyle(.segmented)

                    TextField(
                        kind == .owedItem ? "Món nợ (VD: 1 lốc sữa chua...)" : "Món hẹn (VD: Sữa chua ít đường...)",
                        text: $itemName
                    )
                }

                Section("Khách hàng") {
                    if let cust = selectedCustomer {
                        HStack(spacing: 10) {
                            Image(systemName: "person.crop.circle.fill")
                                .font(.title3)
                                .foregroundColor(.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cust.name.isEmpty ? "Khách \(cust.phoneLast4)" : cust.name)
                                    .font(.subheadline.weight(.bold))
                                if !cust.normalizedPhone.isEmpty {
                                    Text(cust.normalizedPhone)
                                        .font(.caption.monospacedDigit())
                                        .foregroundColor(.secondary)
                                }
                            }
                            Spacer()
                            if prefillCustomer == nil && prefillOrder == nil {
                                Button("Đổi") {
                                    showCustomerPicker = true
                                }
                                .font(.caption.weight(.bold))
                            }
                        }
                    } else {
                        Button {
                            showCustomerPicker = true
                        } label: {
                            Label("Chọn từ danh bạ khách (\(store.customers.count))", systemImage: "person.text.rectangle")
                        }

                        TextField("Hoặc nhập tên khách (VD: Cô Thành)", text: $manualCustomerName)
                        TextField("SĐT khách (tùy chọn)", text: $manualCustomerPhone)
                            .keyboardType(.phonePad)
                    }

                    if let ord = prefillOrder ?? existingPromise.flatMap({ store.order(forPromise: $0) }) {
                        let codeLabel: String = {
                            if !ord.invoiceCode.isEmpty { return ord.invoiceCode }
                            if !ord.deliveryCode.isEmpty { return ord.deliveryCode }
                            return String(ord.id.prefix(8))
                        }()
                        NavigationLink {
                            OrderDetailView(orderId: ord.id)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "doc.text.fill")
                                    .font(.subheadline)
                                    .foregroundColor(BHXTheme.emerald)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Xem hóa đơn liên kết")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(.primary)
                                    Text("\(codeLabel) • \(ord.collectAmount.vndFormatted)")
                                        .font(.caption.monospaced())
                                        .foregroundColor(BHXTheme.emerald)
                                }
                            }
                        }
                    }
                }

                Section {
                    Toggle(isOn: $hasDueDate) {
                        Label("Ngày hẹn", systemImage: "calendar")
                    }
                    if hasDueDate {
                        DatePicker("Ngày", selection: $dueDate, displayedComponents: .date)
                            .environment(\.locale, Locale(identifier: "vi_VN"))
                    }
                    TextField("Ghi chú thêm", text: $note, axis: .vertical)
                        .lineLimit(2...4)
                }

                if let existing = existingPromise {
                    Section {
                        Button(role: .destructive) {
                            store.deletePromise(existing)
                            dismiss()
                        } label: {
                            Label("Xóa ghi chú này", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(existingPromise == nil ? "Ghi Hẹn / Nợ hàng" : "Sửa ghi chú")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        saveAndDismiss()
                    }
                    .fontWeight(.bold)
                    .disabled(!canSave)
                }
            }
            .sheet(isPresented: $showCustomerPicker) {
                customerPickerSheet
            }
            .onAppear {
                loadInitialState()
            }
        }
    }

    private var customerPickerSheet: some View {
        NavigationStack {
            List {
                if selectedCustomerId != nil {
                    Button {
                        selectedCustomerId = nil
                        showCustomerPicker = false
                    } label: {
                        Label("Không gắn danh bạ (nhập tay)", systemImage: "person.badge.minus")
                            .foregroundColor(.orange)
                    }
                }
                ForEach(matchingCustomers) { cust in
                    Button {
                        selectedCustomerId = cust.id
                        manualCustomerName = cust.name
                        manualCustomerPhone = cust.normalizedPhone
                        showCustomerPicker = false
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cust.name.isEmpty ? "Khách \(cust.phoneLast4)" : cust.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(.primary)
                                if !cust.normalizedPhone.isEmpty {
                                    Text(cust.normalizedPhone)
                                        .font(.caption.monospacedDigit())
                                        .foregroundColor(.secondary)
                                }
                            }
                            Spacer()
                            if cust.id == selectedCustomerId {
                                Image(systemName: "checkmark")
                                    .foregroundColor(.accentColor)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Chọn khách hàng")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $customerSearchText, prompt: "Tìm tên hoặc SĐT...")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { showCustomerPicker = false }
                }
            }
        }
    }

    private func loadInitialState() {
        if let existing = existingPromise {
            kind = existing.kind
            itemName = existing.itemName
            note = existing.note
            if let due = existing.dueDate {
                hasDueDate = true
                dueDate = due
            }
            selectedCustomerId = existing.customerId
            manualCustomerName = existing.customerNameSnapshot
            manualCustomerPhone = existing.customerPhone ?? ""
            return
        }

        if let ord = prefillOrder {
            kind = .owedItem
            if let linked = prefillCustomer ?? store.customer(forOrder: ord) {
                selectedCustomerId = linked.id
                manualCustomerName = linked.name
                manualCustomerPhone = linked.normalizedPhone
            } else {
                manualCustomerName = ord.customerNameHint
                manualCustomerPhone = ord.customerPhoneHint
            }
        } else if let cust = prefillCustomer {
            kind = .restockAlert
            selectedCustomerId = cust.id
            manualCustomerName = cust.name
            manualCustomerPhone = cust.normalizedPhone
        }
    }

    private func saveAndDismiss() {
        let now = Date()
        var model = existingPromise ?? CustomerPromise(
            id: UUID().uuidString,
            customerId: selectedCustomerId,
            customerPhone: nil,
            orderId: prefillOrder?.id,
            kind: kind,
            itemName: itemName,
            customerNameSnapshot: manualCustomerName,
            note: note,
            dueDate: hasDueDate ? dueDate : nil,
            isCompleted: false,
            completedAt: nil,
            syncStatus: .pending,
            createdAt: now,
            updatedAt: now
        )
        model.kind = kind
        model.itemName = itemName
        model.note = note
        model.dueDate = hasDueDate ? dueDate : nil
        model.customerId = selectedCustomerId
        model.customerNameSnapshot = selectedCustomer?.name ?? manualCustomerName
        if prefillOrder != nil && existingPromise == nil {
            model.orderId = prefillOrder?.id
        }

        store.savePromise(model, newCustomerPhone: selectedCustomer?.normalizedPhone ?? manualCustomerPhone)
        dismiss()
    }
}
