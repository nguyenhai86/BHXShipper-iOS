import SwiftUI
import UIKit

/// Tab Chào hàng — Lưu khách hàng tiềm năng theo món hàng (VD: Sữa chua, Mì Hảo Hảo)
/// + Hiển thị ưu tiên khách đang "Hẹn có hàng" khớp món ở trên cùng
/// + Gọi / Zalo 1 chạm tự đánh dấu "Đã mời hôm nay" để tránh gọi trùng
struct SalesLeadsView: View {
    @EnvironmentObject private var store: AppStore

    @State private var searchText: String = ""
    @State private var selectedProductKey: String? = nil
    @State private var showAddSheet: Bool = false
    @State private var editingInterest: CustomerInterest? = nil
    @State private var editingPromise: CustomerPromise? = nil
    @State private var zaloContext: ZaloTemplateContext? = nil

    private var productGroups: [SalesProductGroup] {
        store.salesProductGroups
    }

    private var selectedProductDisplayName: String? {
        guard let key = selectedProductKey else { return nil }
        return productGroups.first(where: { $0.productKey == key })?.displayName
    }

    private var totalAllCount: Int {
        store.customerInterests.count + store.openRestockPromises.count
    }

    /// Khách đang "Hẹn có hàng" (từ bảng `customer_promises`) khớp chip / tìm kiếm — đẩy lên trên cùng
    private var matchingRestockPromises: [CustomerPromise] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).vietnameseNormalized
        return store.openRestockPromises.filter { p in
            if let key = selectedProductKey {
                let pKey = CustomerInterest.makeProductKey(from: p.itemName)
                let matchesChip = (pKey == key) || pKey.contains(key) || key.contains(pKey)
                if !matchesChip { return false }
            }
            if !q.isEmpty {
                let linkedCust = store.customer(forPromise: p)
                let custName = linkedCust?.name ?? p.customerNameSnapshot
                let phone = linkedCust?.normalizedPhone ?? (p.customerPhone ?? "")
                let matchedQuery =
                    p.itemName.vietnameseNormalized.contains(q) ||
                    custName.vietnameseNormalized.contains(q) ||
                    p.note.vietnameseNormalized.contains(q) ||
                    phone.contains(q)
                if !matchedQuery { return false }
            }
            return true
        }
    }

    /// Danh sách Khách tiềm năng đã lọc & sắp xếp: Chưa mời hôm nay lên đầu -> Ưu tiên ★ -> Lâu chưa mời nhất
    private var filteredInterests: [CustomerInterest] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).vietnameseNormalized
        let matched = store.customerInterests.filter { item in
            if let key = selectedProductKey, item.effectiveProductKey != key {
                return false
            }
            if !q.isEmpty {
                let linkedCust = store.customer(forInterest: item)
                let custName = linkedCust?.name ?? item.customerNameSnapshot
                let phone = linkedCust?.normalizedPhone ?? (item.customerPhone ?? "")
                let matchedQuery =
                    item.productName.vietnameseNormalized.contains(q) ||
                    item.effectiveProductKey.contains(q) ||
                    custName.vietnameseNormalized.contains(q) ||
                    item.note.vietnameseNormalized.contains(q) ||
                    phone.contains(q)
                if !matchedQuery { return false }
            }
            return true
        }

        return matched.sorted { a, b in
            let aToday = a.wasContactedToday
            let bToday = b.wasContactedToday
            if aToday != bToday { return !aToday }
            if a.isHighPriority != b.isHighPriority { return a.isHighPriority }
            let aDate = a.lastContactedAt ?? Date.distantPast
            let bDate = b.lastContactedAt ?? Date.distantPast
            if aDate != bDate { return aDate < bDate }
            return a.updatedAt > b.updatedAt
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !productGroups.isEmpty {
                    productChipsBar
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 6)
                }

                if matchingRestockPromises.isEmpty && filteredInterests.isEmpty {
                    emptyStateView
                } else {
                    leadsList
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Chào hàng")
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Tìm món (sữa chua, hảo hảo), tên, SĐT..."
            )
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                    .accessibilityLabel("Thêm khách chào hàng")
                }
            }
            .sheet(isPresented: $showAddSheet) {
                CustomerInterestFormSheet(initialProductName: selectedProductDisplayName)
            }
            .sheet(item: $editingInterest) { interest in
                CustomerInterestFormSheet(existingInterest: interest)
            }
            .sheet(item: $editingPromise) { promise in
                PromiseFormSheet(existingPromise: promise)
            }
            .sheet(item: $zaloContext) { ctx in
                ZaloQuickTemplateSheet(context: ctx)
            }
            .onChange(of: store.customerInterests) { _ in
                if let key = selectedProductKey, !productGroups.contains(where: { $0.productKey == key }) {
                    selectedProductKey = nil
                }
            }
        }
    }

    // MARK: - Product Filter Chips

    private var productChipsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                productChip(
                    title: "Tất cả",
                    count: totalAllCount,
                    isActive: selectedProductKey == nil,
                    tint: .accentColor
                ) {
                    selectedProductKey = nil
                }

                ForEach(productGroups) { group in
                    let isSelected = (selectedProductKey == group.productKey)
                    productChip(
                        title: group.displayName,
                        count: group.totalCount,
                        isActive: isSelected,
                        tint: group.restockPromiseCount > 0 && group.interestCount == 0 ? .indigo : .teal
                    ) {
                        selectedProductKey = isSelected ? nil : group.productKey
                    }
                }
            }
        }
    }

    private func productChip(
        title: String,
        count: Int,
        isActive: Bool,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                    .lineLimit(1)
                if count > 0 {
                    Text("\(count)")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(isActive ? Color.white.opacity(0.26) : tint.opacity(0.14))
                        .clipShape(Capsule())
                }
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(isActive ? tint : Color(.secondarySystemGroupedBackground))
            .foregroundColor(isActive ? .white : .primary)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Main List

    private var leadsList: some View {
        List {
            // 1. Ưu tiên trên cùng: Khách đang "Hẹn có hàng" khớp món
            if !matchingRestockPromises.isEmpty {
                Section {
                    ForEach(matchingRestockPromises) { promise in
                        restockPromiseRow(promise)
                            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                Button {
                                    store.togglePromiseCompleted(promise)
                                } label: {
                                    Label("Đã báo", systemImage: "checkmark")
                                }
                                .tint(.green)
                            }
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
                    }
                } header: {
                    HStack(spacing: 6) {
                        Image(systemName: "bell.badge.fill")
                            .foregroundColor(.indigo)
                        Text("Đang hẹn có hàng (\(matchingRestockPromises.count))")
                            .font(.caption.weight(.bold))
                            .foregroundColor(.indigo)
                    }
                    .textCase(nil)
                }
            }

            // 2. Khách tiềm năng đã lưu
            if !filteredInterests.isEmpty {
                Section {
                    ForEach(filteredInterests) { interest in
                        interestRow(interest)
                            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                if interest.wasContactedToday {
                                    Button {
                                        store.resetInterestContacted(interest)
                                    } label: {
                                        Label("Chưa mời", systemImage: "arrow.uturn.backward")
                                    }
                                    .tint(.orange)
                                } else {
                                    Button {
                                        store.markInterestContacted(interest, silent: false)
                                    } label: {
                                        Label("Đã mời", systemImage: "checkmark")
                                    }
                                    .tint(.green)
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    store.deleteInterest(interest)
                                } label: {
                                    Label("Xóa", systemImage: "trash")
                                }
                                Button {
                                    editingInterest = interest
                                } label: {
                                    Label("Sửa", systemImage: "pencil")
                                }
                                .tint(.blue)
                                Button {
                                    store.toggleInterestHighPriority(interest)
                                } label: {
                                    Label(interest.isHighPriority ? "Bỏ sao" : "Ưu tiên", systemImage: interest.isHighPriority ? "star.slash" : "star.fill")
                                }
                                .tint(.orange)
                            }
                    }
                } header: {
                    let notCalledToday = filteredInterests.filter { !$0.wasContactedToday }.count
                    HStack(spacing: 6) {
                        Text("Khách tiềm năng (\(filteredInterests.count))")
                            .font(.caption.weight(.bold))
                            .foregroundColor(.secondary)
                        Spacer()
                        if notCalledToday < filteredInterests.count {
                            Text("Còn \(notCalledToday) chưa mời")
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(.teal)
                        }
                    }
                    .textCase(nil)
                }
            }

            Color.clear
                .frame(height: 92)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .background(Color(.systemGroupedBackground))
    }

    // MARK: - Row: Hẹn có hàng (Ưu tiên)

    private func restockPromiseRow(_ promise: CustomerPromise) -> some View {
        let linkedCust = store.customer(forPromise: promise)
        let displayName: String = {
            if let name = linkedCust?.name, !name.isEmpty { return name }
            if !promise.customerNameSnapshot.isEmpty { return promise.customerNameSnapshot }
            return "Khách lẻ"
        }()
        let phone = linkedCust?.normalizedPhone ?? (promise.customerPhone?.normalizedVNPhone ?? "")
        let hasNoZalo = linkedCust?.hasNoZalo ?? false
        let zaloURL = linkedCust?.effectiveZaloURL ?? (phone.isEmpty ? "" : "https://zalo.me/\(phone)")

        return HStack(spacing: 10) {
            ZStack {
                Color.indigo.opacity(0.14)
                Image(systemName: "megaphone.fill")
                    .font(.subheadline)
                    .foregroundColor(.indigo)
            }
            .frame(width: 38, height: 38)
            .clipShape(Circle())

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(displayName)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                    Text("Hẹn hàng")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.indigo.opacity(0.14))
                        .foregroundColor(.indigo)
                        .clipShape(Capsule())
                }

                HStack(spacing: 5) {
                    Text(promise.itemName)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.indigo)
                        .lineLimit(1)
                    if !promise.note.isEmpty {
                        Text("• \(promise.note)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }

                if !phone.isEmpty {
                    Text(phone)
                        .font(.caption2.monospacedDigit())
                        .foregroundColor(.secondary)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                editingPromise = promise
            }

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                if !phone.isEmpty {
                    CircleIconButton(systemName: "phone.fill", tint: .green, size: 32, accessibilityLabel: "Gọi khách") {
                        ExternalAppsHelper.callPhone(phone)
                    }
                    if !hasNoZalo && !zaloURL.isEmpty {
                        CircleIconButton(systemName: "message.fill", tint: .blue, size: 32, accessibilityLabel: "Zalo mẫu báo hàng") {
                            zaloContext = ZaloTemplateContext(
                                phone: phone,
                                customZaloLink: zaloURL,
                                customerName: displayName,
                                itemName: promise.itemName,
                                address: linkedCust?.address ?? "",
                                preferredCategory: .salesOffer
                            )
                        }
                    }
                }
                CircleIconButton(systemName: "checkmark", tint: .indigo, size: 32, accessibilityLabel: "Đánh dấu đã báo") {
                    store.togglePromiseCompleted(promise)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .bhxModernCard(cornerRadius: 15, accentStrip: .indigo)
    }

    // MARK: - Row: Khách tiềm năng

    private func interestRow(_ interest: CustomerInterest) -> some View {
        let linkedCust = store.customer(forInterest: interest)
        let displayName: String = {
            if let name = linkedCust?.name, !name.isEmpty { return name }
            if !interest.customerNameSnapshot.isEmpty { return interest.customerNameSnapshot }
            return "Khách lẻ"
        }()
        let phone = linkedCust?.normalizedPhone ?? (interest.customerPhone?.normalizedVNPhone ?? "")
        let hasNoZalo = linkedCust?.hasNoZalo ?? false
        let zaloURL = linkedCust?.effectiveZaloURL ?? (phone.isEmpty ? "" : "https://zalo.me/\(phone)")
        let contactedToday = interest.wasContactedToday

        let avatarTint: Color = contactedToday ? .green : (interest.isHighPriority ? .orange : .teal)
        let avatarIcon: String = contactedToday ? "checkmark" : (interest.isHighPriority ? "star.fill" : "tag.fill")

        return HStack(spacing: 10) {
            ZStack {
                avatarTint.opacity(0.14)
                Image(systemName: avatarIcon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(avatarTint)
            }
            .frame(width: 38, height: 38)
            .clipShape(Circle())

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(displayName)
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(contactedToday ? .secondary : .primary)
                        .lineLimit(1)

                    if selectedProductKey == nil {
                        Text(interest.productName)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.teal.opacity(contactedToday ? 0.08 : 0.14))
                            .foregroundColor(contactedToday ? .secondary : .teal)
                            .clipShape(Capsule())
                            .lineLimit(1)
                    }
                }

                if !interest.note.isEmpty {
                    Text(interest.note)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }

                HStack(spacing: 6) {
                    if !phone.isEmpty {
                        Text(phone)
                            .font(.caption2.monospacedDigit())
                            .foregroundColor(.secondary)
                        Text("•")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    Text(interest.lastContactedLabel)
                        .font(.caption2.weight(contactedToday ? .semibold : .regular))
                        .foregroundColor(contactedToday ? .green : .secondary)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                editingInterest = interest
            }

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                if !phone.isEmpty {
                    CircleIconButton(systemName: "phone.fill", tint: .green, size: 32, accessibilityLabel: "Gọi mời khách") {
                        store.markInterestContacted(interest)
                        ExternalAppsHelper.callPhone(phone)
                    }
                    if !hasNoZalo && !zaloURL.isEmpty {
                        CircleIconButton(systemName: "message.fill", tint: .blue, size: 32, accessibilityLabel: "Nhắn Zalo mời khách") {
                            zaloContext = ZaloTemplateContext(
                                phone: phone,
                                customZaloLink: zaloURL,
                                customerName: displayName,
                                itemName: interest.productName,
                                address: linkedCust?.address ?? "",
                                preferredCategory: .salesOffer,
                                onOpened: {
                                    store.markInterestContacted(interest)
                                }
                            )
                        }
                    }
                } else {
                    CircleIconButton(
                        systemName: contactedToday ? "arrow.uturn.backward" : "checkmark",
                        tint: contactedToday ? .orange : .green,
                        size: 32,
                        accessibilityLabel: contactedToday ? "Đặt lại chưa mời" : "Đánh dấu đã mời"
                    ) {
                        if contactedToday {
                            store.resetInterestContacted(interest)
                        } else {
                            store.markInterestContacted(interest, silent: false)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .bhxModernCard(cornerRadius: 15, accentStrip: interest.isHighPriority && !contactedToday ? .orange : nil)
        .opacity(contactedToday ? 0.65 : 1.0)
    }

    // MARK: - Empty State

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "megaphone")
                .font(.system(size: 40))
                .foregroundColor(.secondary.opacity(0.55))
            Text(searchText.isEmpty ? "Chưa có khách chào hàng" : "Không tìm thấy \"\(searchText)\"")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.secondary)
            if searchText.isEmpty {
                Text("Lưu món khách hay mua (sữa chua, mì Hảo Hảo...) để khi có hàng gọi mời nhanh.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)

                Button {
                    showAddSheet = true
                } label: {
                    Label("Thêm khách tiềm năng", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Form Thêm / Sửa Khách Tiềm Năng (Hỗ trợ chọn 1 hoặc nhiều khách cùng lúc)

struct CustomerInterestFormSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let existingInterest: CustomerInterest?
    let preselectedCustomer: Customer?
    let initialProductName: String?

    @State private var productName: String = ""
    @State private var note: String = ""
    @State private var isHighPriority: Bool = false

    // Chọn từ danh bạ (hỗ trợ chọn nhiều khách khi thêm mới từ tab Chào hàng)
    @State private var customerSearch: String = ""
    @State private var selectedCustomerIds: Set<String> = []
    @State private var isManualCustomer: Bool = false
    @State private var manualCustomerName: String = ""
    @State private var manualCustomerPhone: String = ""

    init(
        existingInterest: CustomerInterest? = nil,
        preselectedCustomer: Customer? = nil,
        initialProductName: String? = nil
    ) {
        self.existingInterest = existingInterest
        self.preselectedCustomer = preselectedCustomer
        self.initialProductName = initialProductName
    }

    private var isEditing: Bool { existingInterest != nil }
    private var isSingleCustomerLocked: Bool { preselectedCustomer != nil }

    private var suggestedProducts: [String] {
        let saved = store.savedSalesProductNames
        if !saved.isEmpty {
            let q = productName.trimmingCharacters(in: .whitespacesAndNewlines).vietnameseNormalized
            if q.isEmpty { return Array(saved.prefix(12)) }
            return saved.filter { $0.vietnameseNormalized.contains(q) && $0.vietnameseNormalized != q }
        }
        return ["Sữa chua", "Mì Hảo Hảo", "Trái cây", "Sữa tươi", "Dầu ăn", "Nước mắm"]
    }

    private var filteredCustomers: [Customer] {
        let q = customerSearch.trimmingCharacters(in: .whitespacesAndNewlines).vietnameseNormalized
        let base = store.customers.sorted { a, b in
            let aSel = selectedCustomerIds.contains(a.id)
            let bSel = selectedCustomerIds.contains(b.id)
            if aSel != bSel { return aSel }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
        guard !q.isEmpty else { return Array(base.prefix(30)) }
        return base.filter { c in
            c.name.vietnameseNormalized.contains(q) ||
            c.normalizedPhone.contains(q) ||
            c.phoneLast4.contains(q)
        }
    }

    private var canSave: Bool {
        let hasProduct = !productName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard hasProduct else { return false }
        if isSingleCustomerLocked { return true }
        if isManualCustomer {
            return !manualCustomerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                manualCustomerPhone.normalizedVNPhone.count >= 9
        }
        return !selectedCustomerIds.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                // 1. Món hàng quan tâm + gợi ý nhanh
                Section("Món hàng") {
                    TextField("VD: Sữa chua, Mì Hảo Hảo...", text: $productName)
                        .textInputAutocapitalization(.sentences)

                    if !suggestedProducts.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(suggestedProducts, id: \.self) { name in
                                    Button {
                                        productName = name
                                    } label: {
                                        Text(name)
                                            .font(.caption.weight(.medium))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(Color.teal.opacity(0.12))
                                            .foregroundColor(.teal)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    TextField("Ghi chú (VD: ít đường, lấy thùng/lốc...)", text: $note)

                    Toggle(isOn: $isHighPriority) {
                        Label("Ưu tiên (Rất hay mua)", systemImage: "star.fill")
                            .foregroundColor(isHighPriority ? .orange : .primary)
                    }
                    .tint(.orange)
                }

                // 2. Khách hàng
                if let locked = preselectedCustomer {
                    Section("Khách hàng") {
                        HStack(spacing: 10) {
                            Image(systemName: "person.crop.circle.fill")
                                .foregroundColor(.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(locked.name.isEmpty ? "Khách \(locked.phoneLast4)" : locked.name)
                                    .font(.subheadline.weight(.semibold))
                                if !locked.normalizedPhone.isEmpty {
                                    Text(locked.normalizedPhone)
                                        .font(.caption.monospacedDigit())
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                } else {
                    Section {
                        Picker("Nguồn khách", selection: $isManualCustomer) {
                            Text(isEditing ? "Chọn danh bạ" : "Chọn từ danh bạ").tag(false)
                            Text("Nhập tay / Khách mới").tag(true)
                        }
                        .pickerStyle(.segmented)

                        if isManualCustomer {
                            TextField("Tên khách (VD: Cô Thành)", text: $manualCustomerName)
                                .textInputAutocapitalization(.words)
                            TextField("Số điện thoại (tùy chọn)", text: $manualCustomerPhone)
                                .keyboardType(.phonePad)
                        } else {
                            HStack(spacing: 8) {
                                Image(systemName: "magnifyingglass")
                                    .foregroundColor(.secondary)
                                TextField("Tìm tên hoặc SĐT khách...", text: $customerSearch)
                                    .textInputAutocapitalization(.never)
                                if !customerSearch.isEmpty {
                                    Button {
                                        customerSearch = ""
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundColor(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            if !selectedCustomerIds.isEmpty && !isEditing {
                                Text("Đã chọn \(selectedCustomerIds.count) khách")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.teal)
                            }

                            if filteredCustomers.isEmpty {
                                Text("Không tìm thấy khách phù hợp")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            } else {
                                ForEach(filteredCustomers) { cust in
                                    let isPicked = selectedCustomerIds.contains(cust.id)
                                    Button {
                                        if isEditing {
                                            selectedCustomerIds = [cust.id]
                                        } else {
                                            if isPicked {
                                                selectedCustomerIds.remove(cust.id)
                                            } else {
                                                selectedCustomerIds.insert(cust.id)
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                                                .foregroundColor(isPicked ? .teal : .secondary)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(cust.name.isEmpty ? "Khách \(cust.phoneLast4)" : cust.name)
                                                    .font(.subheadline.weight(.medium))
                                                    .foregroundColor(.primary)
                                                if !cust.normalizedPhone.isEmpty {
                                                    Text(cust.normalizedPhone)
                                                        .font(.caption2.monospacedDigit())
                                                        .foregroundColor(.secondary)
                                                }
                                            }
                                            Spacer()
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    } header: {
                        Text(isEditing ? "Khách hàng" : "Chọn khách (chọn được nhiều)")
                    }
                }

                // 3. Xóa khi đang sửa
                if let existing = existingInterest {
                    Section {
                        Button(role: .destructive) {
                            store.deleteInterest(existing)
                            dismiss()
                        } label: {
                            Label("Xóa khỏi danh sách chào hàng", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(isEditing ? "Sửa chào hàng" : "Thêm khách chào hàng")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        performSave()
                    }
                    .fontWeight(.bold)
                    .disabled(!canSave)
                }
            }
            .onAppear {
                loadInitialState()
            }
        }
    }

    private func loadInitialState() {
        if let existing = existingInterest {
            productName = existing.productName
            note = existing.note
            isHighPriority = existing.isHighPriority
            if let cid = existing.customerId, store.customer(forId: cid) != nil {
                selectedCustomerIds = [cid]
                isManualCustomer = false
            } else {
                isManualCustomer = true
                manualCustomerName = existing.customerNameSnapshot
                manualCustomerPhone = existing.customerPhone ?? ""
            }
        } else {
            if let initProd = initialProductName, !initProd.isEmpty {
                productName = initProd
            }
            if let cust = preselectedCustomer {
                selectedCustomerIds = [cust.id]
            }
        }
    }

    private func performSave() {
        let trimmedProduct = productName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedProduct.isEmpty else { return }

        if var existing = existingInterest {
            existing.productName = trimmedProduct
            existing.productKey = CustomerInterest.makeProductKey(from: trimmedProduct)
            existing.note = note
            existing.isHighPriority = isHighPriority

            if let locked = preselectedCustomer {
                existing.customerId = locked.id
                existing.customerPhone = locked.normalizedPhone.isEmpty ? nil : locked.normalizedPhone
                existing.customerNameSnapshot = locked.name
                store.saveInterest(existing)
            } else if isManualCustomer {
                existing.customerId = nil
                existing.customerNameSnapshot = manualCustomerName
                let cleanPhone = manualCustomerPhone.normalizedVNPhone
                existing.customerPhone = cleanPhone.isEmpty ? nil : cleanPhone
                store.saveInterest(existing, newCustomerPhone: cleanPhone.isEmpty ? nil : cleanPhone)
            } else if let cid = selectedCustomerIds.first, let cust = store.customer(forId: cid) {
                existing.customerId = cust.id
                existing.customerPhone = cust.normalizedPhone.isEmpty ? nil : cust.normalizedPhone
                existing.customerNameSnapshot = cust.name
                store.saveInterest(existing)
            }
            dismiss()
            return
        }

        // Thêm mới
        if let locked = preselectedCustomer {
            let item = CustomerInterest(
                customerId: locked.id,
                customerPhone: locked.normalizedPhone.isEmpty ? nil : locked.normalizedPhone,
                customerNameSnapshot: locked.name,
                productName: trimmedProduct,
                productKey: CustomerInterest.makeProductKey(from: trimmedProduct),
                note: note,
                isHighPriority: isHighPriority
            )
            store.saveInterest(item)
        } else if isManualCustomer {
            let cleanPhone = manualCustomerPhone.normalizedVNPhone
            let item = CustomerInterest(
                customerId: nil,
                customerPhone: cleanPhone.isEmpty ? nil : cleanPhone,
                customerNameSnapshot: manualCustomerName,
                productName: trimmedProduct,
                productKey: CustomerInterest.makeProductKey(from: trimmedProduct),
                note: note,
                isHighPriority: isHighPriority
            )
            store.saveInterest(item, newCustomerPhone: cleanPhone.isEmpty ? nil : cleanPhone)
        } else {
            let ids = Array(selectedCustomerIds)
            if ids.count == 1, let cid = ids.first, let cust = store.customer(forId: cid) {
                let item = CustomerInterest(
                    customerId: cust.id,
                    customerPhone: cust.normalizedPhone.isEmpty ? nil : cust.normalizedPhone,
                    customerNameSnapshot: cust.name,
                    productName: trimmedProduct,
                    productKey: CustomerInterest.makeProductKey(from: trimmedProduct),
                    note: note,
                    isHighPriority: isHighPriority
                )
                store.saveInterest(item)
            } else if ids.count > 1 {
                store.saveInterestsForCustomers(
                    customerIds: ids,
                    productName: trimmedProduct,
                    note: note,
                    isHighPriority: isHighPriority
                )
            }
        }
        dismiss()
    }
}
