import SwiftUI
import UIKit

// MARK: - 1. Máy Tính Tiền Thối Nhanh 1 Chạm (Dùng ngoài đường khi giao khách)

struct QuickChangeCalculatorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let collectAmount: Int
    var customerName: String = ""
    var onConfirmCollected: (() -> Void)? = nil

    @State private var paidAmountText: String = ""
    @State private var selectedPaidAmount: Int = 0

    private var suggestedOptions: [Int] {
        CashDenominationCounter.suggestedAmountsPaid(for: collectAmount)
    }

    private var effectivePaidAmount: Int {
        if !paidAmountText.isEmpty {
            let digits = paidAmountText.filter { $0.isNumber }
            if let raw = Int(digits) {
                // Nếu shipper gõ nhanh "500" thay vì "500000" -> tự hiểu là 500k khi < 1000
                return raw > 0 && raw < 1000 ? raw * 1000 : raw
            }
        }
        return selectedPaidAmount
    }

    private var changeAmount: Int {
        effectivePaidAmount - collectAmount
    }

    private var breakdown: [(note: VNDBanknote, count: Int)] {
        CashDenominationCounter.changeBreakdown(for: max(0, changeAmount))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // 1. Thẻ số tiền cần thu của đơn
                    VStack(spacing: 4) {
                        if !customerName.isEmpty {
                            Text(customerName)
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.secondary)
                        }
                        Text("Số tiền cần thu khách")
                            .font(.caption.weight(.medium))
                            .foregroundColor(.secondary)
                        Text(collectAmount.vndFormatted)
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.orange)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .bhxModernCard(cornerRadius: 18)

                    // 2. Chọn nhanh số tiền khách đưa
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Khách đưa bao nhiêu?")
                            .font(.subheadline.weight(.bold))

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            ForEach(suggestedOptions, id: \.self) { amount in
                                let isPicked = (paidAmountText.isEmpty && selectedPaidAmount == amount)
                                Button {
                                    BHXHaptic.light()
                                    paidAmountText = ""
                                    selectedPaidAmount = amount
                                } label: {
                                    Text(amount == collectAmount ? "Đưa đủ" : compactVNDLabel(amount))
                                        .font(.subheadline.weight(.bold))
                                        .monospacedDigit()
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                        .background(isPicked ? BHXTheme.emerald : Color(.tertiarySystemGroupedBackground))
                                        .foregroundColor(isPicked ? .white : .primary)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        // Nhập số khác nhanh (hỗ trợ gõ 250 -> tự hiểu 250.000đ)
                        HStack(spacing: 8) {
                            Image(systemName: "keyboard")
                                .foregroundColor(.secondary)
                            TextField("Hoặc gõ số khác (VD: 500 hoặc 500000)", text: $paidAmountText)
                                .keyboardType(.numberPad)
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                            if !paidAmountText.isEmpty {
                                Button {
                                    paidAmountText = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(Color(.tertiarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .padding(14)
                    .bhxModernCard(cornerRadius: 18)

                    // 3. Kết quả TIỀN THỐI cực to (dễ đọc ngoài trời nắng)
                    if effectivePaidAmount > 0 {
                        VStack(spacing: 12) {
                            if changeAmount > 0 {
                                Text("THỐI LẠI KHÁCH")
                                    .font(.caption.weight(.bold))
                                    .tracking(0.8)
                                    .foregroundColor(.white.opacity(0.9))

                                Text(changeAmount.vndFormatted)
                                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(.white)

                                if !breakdown.isEmpty {
                                    VStack(spacing: 6) {
                                        Text("Gợi ý rút tờ tiền nhanh:")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundColor(.white.opacity(0.85))
                                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 6)], spacing: 6) {
                                            ForEach(breakdown, id: \.note.id) { item in
                                                HStack(spacing: 4) {
                                                    Text(item.note.shortLabel)
                                                        .font(.caption.weight(.bold))
                                                    Text("×\(item.count)")
                                                        .font(.caption.weight(.heavy))
                                                        .monospacedDigit()
                                                }
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 6)
                                                .background(Color.white.opacity(0.22))
                                                .foregroundColor(.white)
                                                .clipShape(Capsule())
                                            }
                                        }
                                    }
                                }
                            } else if changeAmount == 0 {
                                HStack(spacing: 8) {
                                    Image(systemName: "checkmark.seal.fill")
                                        .font(.title2)
                                    Text("Khách đưa vừa đủ — Không cần thối!")
                                        .font(.headline.weight(.bold))
                                }
                                .foregroundColor(.white)
                                .padding(.vertical, 8)
                            } else {
                                Text("KHÁCH ĐƯA CÒN THIẾU")
                                    .font(.caption.weight(.bold))
                                    .foregroundColor(.white.opacity(0.9))
                                Text(abs(changeAmount).vndFormatted)
                                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(.white)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(18)
                        .background(
                            changeAmount < 0
                                ? LinearGradient(colors: [.red, Color(red: 0.72, green: 0.1, blue: 0.1)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                : BHXTheme.emeraldGradient
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .shadow(color: (changeAmount < 0 ? Color.red : BHXTheme.emerald).opacity(0.28), radius: 10, y: 4)
                    }

                    // 4. Nút xác nhận đã thu đủ (nếu mở từ Buồng lái)
                    if let onConfirm = onConfirmCollected {
                        Button {
                            BHXHaptic.success()
                            dismiss()
                            onConfirm()
                        } label: {
                            Label("Xác nhận đã giao & thu đủ", systemImage: "checkmark.circle.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(BHXTheme.emerald)
                                .foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Tính tiền thối")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                    }
                }
            }
            .onAppear {
                // Mặc định chọn sẵn tờ phổ biến lớn hơn hoặc bằng số cần thu (VD 500k hoặc làm tròn gần nhất)
                if let firstHigher = suggestedOptions.first(where: { $0 > collectAmount }) {
                    selectedPaidAmount = firstHigher
                } else {
                    selectedPaidAmount = collectAmount
                }
            }
        }
    }

    private func compactVNDLabel(_ amount: Int) -> String {
        if amount >= 1_000_000 && amount % 1_000_000 == 0 {
            return "\(amount / 1_000_000) triệu"
        }
        if amount >= 1_000 && amount % 1_000 == 0 {
            return "\(amount / 1_000)k"
        }
        return amount.vndFormatted
    }
}

// MARK: - 2. Máy Đếm Mệnh Giá Tiền Nộp Két (Nhúng trực tiếp trong Đối soát túi tiền)

struct CashDenominationCounterView: View {
    @EnvironmentObject private var store: AppStore

    let expectedCashInPocket: Int

    @State private var editingFundText: String = ""
    @State private var showCustomFundEditor: Bool = false

    private var openingFund: Int {
        store.settings.openingChangeFund
    }

    private var totalCounted: Int {
        store.cashCounter.totalCountedAmount
    }

    /// Tiền hàng thực tế trong túi (sau khi trừ quỹ tiền lẻ cá nhân đầu ca)
    private var netSalesCash: Int {
        totalCounted - openingFund
    }

    private var diffFromExpected: Int {
        netSalesCash - expectedCashInPocket
    }

    private var statusColor: Color {
        if totalCounted == 0 && expectedCashInPocket > 0 { return .secondary }
        if diffFromExpected == 0 { return BHXTheme.emerald }
        return diffFromExpected > 0 ? .blue : .red
    }

    var body: some View {
        VStack(spacing: 12) {
            // 1. Thẻ so sánh realtime: Tiền đếm thực tế vs Tiền mặt phải nộp
            VStack(spacing: 10) {
                HStack {
                    Text("Kiểm tra tiền mặt trong túi")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.secondary)
                    Spacer()
                    if totalCounted > 0 || expectedCashInPocket == 0 {
                        let statusText: String = {
                            if diffFromExpected == 0 { return "KHỚP 100%" }
                            if diffFromExpected > 0 { return "THỪA +\(diffFromExpected.vndFormatted)" }
                            return "THIẾU \(diffFromExpected.vndFormatted)"
                        }()
                        HStack(spacing: 4) {
                            Image(systemName: diffFromExpected == 0 ? "checkmark.seal.fill" : (diffFromExpected > 0 ? "arrow.up.circle.fill" : "exclamationmark.triangle.fill"))
                            Text(statusText)
                                .monospacedDigit()
                        }
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(statusColor.opacity(0.14))
                        .foregroundColor(statusColor)
                        .clipShape(Capsule())
                    }
                }

                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tiền hàng thực đếm")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Text(netSalesCash.vndFormatted)
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(statusColor)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Phải có trong túi")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Text(expectedCashInPocket.vndFormatted)
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                            .foregroundColor(.primary)
                    }
                }

                Divider()

                HStack {
                    Text("Tổng đếm: \(totalCounted.vndFormatted) (\(store.cashCounter.totalNoteCount) tờ)")
                        .font(.caption2.weight(.medium))
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                    Spacer()
                    if store.cashCounter.totalNoteCount > 0 {
                        Button("Đếm lại (0)") {
                            BHXHaptic.light()
                            store.updateCashCounter { $0.reset() }
                        }
                        .font(.caption2.weight(.bold))
                        .foregroundColor(.red)
                    }
                }
            }
            .padding(14)
            .bhxModernCard(cornerRadius: 16, accentStrip: statusColor)

            // 2. Quỹ tiền lẻ cá nhân đầu ca (tự động trừ ra khỏi tổng đếm!)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Quỹ tiền lẻ đầu ca (tiền túi)", systemImage: "wallet.pass.fill")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(openingFund.vndFormatted)
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                        .foregroundColor(BHXTheme.emerald)
                }

                HStack(spacing: 6) {
                    ForEach([0, 200_000, 300_000, 500_000], id: \.self) { preset in
                        let active = (openingFund == preset)
                        Button {
                            BHXHaptic.light()
                            var updated = store.settings
                            updated.openingChangeFund = preset
                            store.updateSettings(updated)
                        } label: {
                            Text(preset == 0 ? "0đ" : "\(preset / 1000)k")
                                .font(.caption.weight(.bold))
                                .monospacedDigit()
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(active ? BHXTheme.emerald : Color(.tertiarySystemGroupedBackground))
                                .foregroundColor(active ? .white : .primary)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        editingFundText = openingFund > 0 ? "\(openingFund)" : ""
                        showCustomFundEditor = true
                    } label: {
                        Image(systemName: "pencil")
                            .font(.caption.weight(.bold))
                            .frame(width: 34, height: 30)
                            .background(Color(.tertiarySystemGroupedBackground))
                            .foregroundColor(.secondary)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Nhập quỹ tiền lẻ tùy chỉnh")
                }
            }
            .padding(12)
            .bhxModernCard(cornerRadius: 14)

            // 3. Bảng 9 mệnh giá tiền Việt Nam (500k -> 1k)
            VStack(spacing: 0) {
                ForEach(VNDBanknote.allNotes) { note in
                    let qty = store.cashCounter.count(for: note.value)
                    let subtotal = qty * note.value

                    HStack(spacing: 10) {
                        Text(note.shortLabel)
                            .font(.subheadline.weight(.heavy))
                            .monospacedDigit()
                            .foregroundColor(.white)
                            .frame(width: 58, height: 30)
                            .background(note.tint)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                        HStack(spacing: 6) {
                            Button {
                                BHXHaptic.light()
                                store.updateCashCounter { $0.increment(note.value, by: -1) }
                            } label: {
                                Image(systemName: "minus")
                                    .font(.caption.weight(.bold))
                                    .frame(width: 32, height: 32)
                                    .background(Color(.tertiarySystemGroupedBackground))
                                    .foregroundColor(qty > 0 ? .primary : .secondary.opacity(0.4))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .disabled(qty == 0)

                            TextField(
                                "0",
                                value: Binding(
                                    get: { store.cashCounter.count(for: note.value) },
                                    set: { newVal in store.updateCashCounter { $0.setCount(newVal, for: note.value) } }
                                ),
                                format: .number
                            )
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.center)
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                            .frame(width: 44, height: 32)
                            .background(qty > 0 ? note.tint.opacity(0.12) : Color(.tertiarySystemGroupedBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                            Button {
                                BHXHaptic.light()
                                store.updateCashCounter { $0.increment(note.value, by: 1) }
                            } label: {
                                Image(systemName: "plus")
                                    .font(.caption.weight(.bold))
                                    .frame(width: 32, height: 32)
                                    .background(note.tint.opacity(0.16))
                                    .foregroundColor(note.tint)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }

                        Spacer()

                        Text(subtotal > 0 ? subtotal.vndFormatted : "—")
                            .font(.subheadline.weight(subtotal > 0 ? .bold : .regular))
                            .monospacedDigit()
                            .foregroundColor(subtotal > 0 ? .primary : .secondary.opacity(0.5))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)

                    if note.id != VNDBanknote.allNotes.last?.id {
                        Divider().padding(.leading, 80)
                    }
                }
            }
            .bhxModernCard(cornerRadius: 16)
        }
        .alert("Quỹ tiền lẻ đầu ca (VNĐ)", isPresented: $showCustomFundEditor) {
            TextField("VD: 300000", text: $editingFundText)
                .keyboardType(.numberPad)
            Button("Lưu") {
                let digits = editingFundText.filter { $0.isNumber }
                let raw = Int(digits) ?? 0
                let normalized = raw > 0 && raw < 1000 ? raw * 1000 : raw
                var updated = store.settings
                updated.openingChangeFund = normalized
                store.updateSettings(updated)
            }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Số tiền lẻ cá nhân bạn tự mang đầu ca sẽ được tự trừ ra khi so khớp tiền hàng.")
        }
    }
}

// MARK: - 3. Bộ Tin Nhắn Mẫu Zalo 1 Chạm

struct ZaloTemplateContext: Identifiable {
    let id = UUID().uuidString
    let phone: String
    var customZaloLink: String? = nil
    var customerName: String = ""
    var amountText: String = ""
    var totalAmountText: String = ""
    var dateText: String = ""
    var slotText: String = ""
    var itemName: String = ""
    var address: String = ""
    var invoiceCode: String = ""
    var deliveryCode: String = ""
    var preferredCategory: ZaloTemplateCategory? = nil
    var onOpened: (() -> Void)? = nil
}

struct ZaloQuickTemplateSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let context: ZaloTemplateContext

    @State private var showAddTemplateSheet: Bool = false

    private var sortedTemplates: [ZaloQuickTemplate] {
        let list = store.settings.zaloTemplates
        guard let pref = context.preferredCategory else { return list }
        let top = list.filter { $0.category == pref }
        let rest = list.filter { $0.category != pref }
        return top + rest
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    // Header thông tin khách + nút mở Zalo thuần
                    HStack(spacing: 10) {
                        ZStack {
                            Color.blue.opacity(0.14)
                            Image(systemName: "message.fill")
                                .font(.title3)
                                .foregroundColor(.blue)
                        }
                        .frame(width: 42, height: 42)
                        .clipShape(Circle())

                        VStack(alignment: .leading, spacing: 2) {
                            Text(context.customerName.isEmpty ? "Khách hàng" : context.customerName)
                                .font(.subheadline.weight(.bold))
                                .lineLimit(1)
                            Text(context.phone)
                                .font(.caption.monospacedDigit())
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button {
                            BHXHaptic.light()
                            ExternalAppsHelper.openZalo(phone: context.phone, customLink: context.customZaloLink)
                            context.onOpened?()
                            store.showToast("Đã copy SĐT & mở Zalo")
                            dismiss()
                        } label: {
                            Text("Mở nhanh")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Color.blue.opacity(0.14))
                                .foregroundColor(.blue)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(12)
                    .bhxModernCard(cornerRadius: 16)

                    // Danh sách mẫu tin tự điền sẵn
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Chạm mẫu → Copy & mở Zalo (Dán → Gửi)")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.secondary)
                            Spacer()
                            Button {
                                showAddTemplateSheet = true
                            } label: {
                                Label("Thêm mẫu", systemImage: "plus")
                                    .font(.caption2.weight(.bold))
                                    .foregroundColor(BHXTheme.emerald)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 4)

                        if sortedTemplates.isEmpty {
                            VStack(spacing: 8) {
                                Text("Bạn chưa có mẫu tin nhắn nào")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(.secondary)
                                Button {
                                    showAddTemplateSheet = true
                                } label: {
                                    Label("Tạo mẫu đầu tiên", systemImage: "plus.circle.fill")
                                        .font(.caption.weight(.bold))
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(BHXTheme.emerald)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(20)
                            .bhxModernCard(cornerRadius: 14)
                        } else {
                            ForEach(sortedTemplates) { tpl in
                                let rendered = tpl.rendered(
                                    customerName: context.customerName,
                                    phone: context.phone,
                                    amountText: context.amountText,
                                    totalAmountText: context.totalAmountText,
                                    dateText: context.dateText,
                                    slotText: context.slotText,
                                    itemName: context.itemName,
                                    address: context.address,
                                    invoiceCode: context.invoiceCode,
                                    deliveryCode: context.deliveryCode
                                )
                                let isRecommended = (tpl.category == context.preferredCategory)

                                Button {
                                    BHXHaptic.medium()
                                    ExternalAppsHelper.openZaloWithMessage(
                                        phone: context.phone,
                                        customLink: context.customZaloLink,
                                        message: rendered
                                    )
                                    context.onOpened?()
                                    store.showToast("Đã copy lời nhắn & mở Zalo — Bấm Dán để gửi!")
                                    dismiss()
                                } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack(spacing: 6) {
                                            Image(systemName: tpl.category.iconName)
                                                .font(.caption.weight(.bold))
                                                .foregroundColor(tpl.category.tintColor)
                                            Text(tpl.title)
                                                .font(.subheadline.weight(.bold))
                                                .foregroundColor(.primary)
                                            Spacer()
                                            if isRecommended {
                                                Text("Gợi ý")
                                                    .font(.system(size: 10, weight: .bold))
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 2)
                                                    .background(tpl.category.tintColor.opacity(0.16))
                                                    .foregroundColor(tpl.category.tintColor)
                                                    .clipShape(Capsule())
                                            }
                                            Image(systemName: "paperplane.circle.fill")
                                                .font(.title3)
                                                .foregroundColor(.blue)
                                        }

                                        Text(rendered)
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                            .multilineTextAlignment(.leading)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .padding(13)
                                    .bhxModernCard(cornerRadius: 14, accentStrip: isRecommended ? tpl.category.tintColor : nil)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Tin nhắn mẫu Zalo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                }
            }
            .sheet(isPresented: $showAddTemplateSheet) {
                ZaloTemplateFormSheet(existing: nil) { newTpl in
                    var updated = store.settings
                    updated.zaloTemplates.append(newTpl)
                    store.updateSettings(updated)
                }
            }
        }
    }
}

// MARK: - 4. Màn hình quản lý / tự soạn mẫu tin Zalo bằng công thức trong Cài đặt

struct ZaloTemplatesEditorView: View {
    @Binding var draftSettings: AppSettings
    let onSave: () -> Void

    @State private var editingTemplate: ZaloQuickTemplate? = nil
    @State private var showAddNew: Bool = false

    var body: some View {
        List {
            // Bảng tra cứu công thức tham số động
            Section {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(ZaloFormulaToken.all) { item in
                        HStack(spacing: 4) {
                            Text(item.token)
                                .font(.caption2.weight(.bold).monospaced())
                                .foregroundColor(BHXTheme.emerald)
                            Text("= \(item.label)")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(BHXTheme.emerald.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("Công thức tham số tự điền")
            } footer: {
                Text("Khi soạn mẫu bên dưới, chèn các công thức này — lúc gửi cho khách app sẽ tự thay bằng Tên, Tiền thu, Địa chỉ, Món hàng thật của đơn.")
            }

            Section {
                if draftSettings.zaloTemplates.isEmpty {
                    Text("Chưa có mẫu nào — bấm \"Thêm mẫu tin mới\" bên dưới để tự tạo.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(draftSettings.zaloTemplates) { tpl in
                        Button {
                            editingTemplate = tpl
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Image(systemName: tpl.category.iconName)
                                        .foregroundColor(tpl.category.tintColor)
                                    Text(tpl.title)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundColor(.primary)
                                    Spacer()
                                    Text(tpl.category.displayName)
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                                Text(tpl.body)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(2)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .onDelete { offsets in
                        draftSettings.zaloTemplates.remove(atOffsets: offsets)
                        onSave()
                    }
                    .onMove { source, destination in
                        draftSettings.zaloTemplates.move(fromOffsets: source, toOffset: destination)
                        onSave()
                    }
                }
            } header: {
                Text("Mẫu của bạn (\(draftSettings.zaloTemplates.count))")
            }

            Section {
                Button {
                    showAddNew = true
                } label: {
                    Label("Thêm mẫu tin mới", systemImage: "plus.circle.fill")
                        .fontWeight(.semibold)
                        .foregroundColor(BHXTheme.emerald)
                }

                Button("Tải lại bộ mẫu gợi ý") {
                    draftSettings.zaloTemplates = ZaloQuickTemplate.defaults
                    onSave()
                }
                .foregroundColor(.orange)
            }
        }
        .navigationTitle("Mẫu tin nhắn Zalo")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                EditButton()
            }
        }
        .sheet(isPresented: $showAddNew) {
            ZaloTemplateFormSheet(existing: nil) { saved in
                draftSettings.zaloTemplates.append(saved)
                onSave()
            }
        }
        .sheet(item: $editingTemplate) { tpl in
            ZaloTemplateFormSheet(existing: tpl) { saved in
                if let idx = draftSettings.zaloTemplates.firstIndex(where: { $0.id == saved.id }) {
                    draftSettings.zaloTemplates[idx] = saved
                }
                onSave()
            }
        }
    }
}

private struct ZaloTemplateFormSheet: View {
    @Environment(\.dismiss) private var dismiss

    let existing: ZaloQuickTemplate?
    let onSave: (ZaloQuickTemplate) -> Void

    @State private var title: String = ""
    @State private var category: ZaloTemplateCategory = .custom
    @State private var messageBody: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Thông tin mẫu") {
                    TextField("Tên gợi nhớ (VD: Báo giao hàng, Để trước cửa...)", text: $title)
                    Picker("Ngữ cảnh gợi ý", selection: $category) {
                        ForEach(ZaloTemplateCategory.allCases) { cat in
                            Label(cat.displayName, systemImage: cat.iconName).tag(cat)
                        }
                    }
                }

                Section {
                    TextEditor(text: $messageBody)
                        .frame(minHeight: 110)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Chạm để chèn công thức:")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.secondary)

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 118), spacing: 6)], spacing: 6) {
                            ForEach(ZaloFormulaToken.all) { item in
                                Button {
                                    BHXHaptic.light()
                                    let needsSpace = !messageBody.isEmpty && !messageBody.hasSuffix(" ") && !messageBody.hasSuffix("\n")
                                    messageBody += (needsSpace ? " " : "") + item.token
                                } label: {
                                    HStack(spacing: 3) {
                                        Text(item.token)
                                            .font(.caption2.weight(.bold).monospaced())
                                        Text(item.label)
                                            .font(.caption2)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 6)
                                    .background(BHXTheme.emerald.opacity(0.12))
                                    .foregroundColor(BHXTheme.emerald)
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Nội dung mẫu tin")
                }

                if !messageBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Section("Xem trước khi gửi khách (dữ liệu mẫu)") {
                        Text(ZaloQuickTemplate.samplePreview(for: messageBody))
                            .font(.subheadline)
                            .foregroundColor(.primary)
                            .padding(.vertical, 2)
                    }
                }
            }
            .navigationTitle(existing == nil ? "Tạo mẫu Zalo" : "Sửa mẫu Zalo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        let saved = ZaloQuickTemplate(
                            id: existing?.id ?? UUID().uuidString,
                            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                            category: category,
                            body: messageBody.trimmingCharacters(in: .whitespacesAndNewlines)
                        )
                        onSave(saved)
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || messageBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                if let e = existing {
                    title = e.title
                    category = e.category
                    messageBody = e.body
                }
            }
        }
    }
}
