import Foundation
import SwiftUI
import UIKit
import CoreLocation

extension AppStore {
    // MARK: - 2. Customer Photos CRUD (FK2 customer_id & FK3 customer_phone)

    func photos(for customer: Customer) -> [CustomerPhoto] {
        let byId = photosByCustomerId[customer.id] ?? []
        let cleanPhone = customer.normalizedPhone
        guard !cleanPhone.isEmpty, let byPhone = photosByPhone[cleanPhone], !byPhone.isEmpty else {
            return byId
        }
        if byId.isEmpty { return byPhone }
        var seen = Set(byId.map { $0.id })
        var merged = byId
        for p in byPhone where seen.insert(p.id).inserted {
            merged.append(p)
        }
        return merged.sorted {
            if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
            return $0.createdAt < $1.createdAt
        }
    }

    @discardableResult
    func addCustomerPhoto(image: UIImage, for customer: Customer) -> CustomerPhoto? {
        guard let relPath = ImageStorageService.shared.saveImage(
            image,
            folder: .housePhotos,
            fileName: "house_\(customer.id.prefix(8))_\(UUID().uuidString.prefix(6))",
            maxDimension: 1200,
            quality: 0.68
        ) else {
            return nil
        }

        let currentPhotos = photos(for: customer)
        let nextOrder = (currentPhotos.map { $0.sortOrder }.max() ?? -1) + 1
        let cleanPhone = customer.normalizedPhone
        let photo = CustomerPhoto(
            id: UUID().uuidString,
            customerId: customer.id,
            customerPhone: cleanPhone.isEmpty ? nil : cleanPhone,
            localPath: relPath,
            cloudUrl: nil,
            sortOrder: nextOrder,
            syncStatus: .pending,
            createdAt: Date(),
            updatedAt: Date()
        )
        DatabaseManager.shared.upsertCustomerPhoto(photo)
        reloadAll()
        return photo
    }

    /// Lưu liên tiếp 1–10 ảnh nhà khách trong 1 đợt chụp (nén gọn 1200px, đồng bộ thứ tự & chỉ reload 1 lần)
    @discardableResult
    func addCustomerPhotos(_ images: [UIImage], for customer: Customer) -> Int {
        guard !images.isEmpty else { return 0 }
        let cleanPhone = customer.normalizedPhone
        var nextOrder = (photos(for: customer).map { $0.sortOrder }.max() ?? -1) + 1
        var saved = 0

        for image in images {
            guard let relPath = ImageStorageService.shared.saveImage(
                image,
                folder: .housePhotos,
                fileName: "house_\(customer.id.prefix(8))_\(UUID().uuidString.prefix(6))",
                maxDimension: 1200,
                quality: 0.68
            ) else { continue }

            let photo = CustomerPhoto(
                id: UUID().uuidString,
                customerId: customer.id,
                customerPhone: cleanPhone.isEmpty ? nil : cleanPhone,
                localPath: relPath,
                cloudUrl: nil,
                sortOrder: nextOrder,
                syncStatus: .pending,
                createdAt: Date(),
                updatedAt: Date()
            )
            DatabaseManager.shared.upsertCustomerPhoto(photo)
            nextOrder += 1
            saved += 1
        }

        if saved > 0 {
            reloadAll()
            let label = customer.name.isEmpty ? "khách" : customer.name
            showToast("Đã lưu \(saved) ảnh nhà \(label)")
        }
        return saved
    }

    /// Cập nhật nhanh tọa độ GPS 1 chạm (giữ nguyên địa chỉ chữ, cập nhật link Google Maps & đánh dấu chờ đồng bộ Cloud)
    func updateCustomerGPS(_ customer: Customer, latitude: Double, longitude: Double) {
        var updated = customer
        updated.latitude = latitude
        updated.longitude = longitude
        updated.mapUrl = String(format: "https://www.google.com/maps?q=%.6f,%.6f", latitude, longitude)
        saveCustomer(updated)
        let label = updated.name.isEmpty ? "khách" : updated.name
        showToast("Đã lưu GPS nhà \(label)")
    }

    /// Tìm hoặc tự tạo hồ sơ khách hàng từ đơn hàng khi cần lưu GPS / chụp ảnh nhà 1 chạm
    func resolveOrCreateCustomer(for order: Order) -> Customer? {
        if let existing = customer(forOrder: order) {
            return existing
        }
        let cleanPhone = order.customerPhoneHint.normalizedVNPhone
        guard cleanPhone.count >= 9 else { return nil }
        if let linked = upsertCustomerFromOrderInfo(
            name: order.customerNameHint,
            phone: cleanPhone,
            address: order.deliveryAddress
        ) {
            var updatedOrder = order
            updatedOrder.customerId = linked.customer.id
            updatedOrder.customerPhone = linked.customer.normalizedPhone.isEmpty ? nil : linked.customer.normalizedPhone
            saveOrder(updatedOrder)
            return customer(forId: linked.customer.id) ?? linked.customer
        }
        return nil
    }

    /// Khách hàng còn thiếu tọa độ GPS hoặc chưa có ảnh nhà
    func isCustomerMissingLocationOrPhoto(_ customer: Customer) -> Bool {
        !customer.hasCoordinates || photos(for: customer).isEmpty
    }

    /// Các đơn khách đang nợ tiền (dùng cho cảnh báo tức thì khi chụp đơn mới)
    func unpaidOrders(for customer: Customer) -> [Order] {
        let custOrders = orders(for: customer)
        return custOrders.filter { $0.isCustomerOwing }
    }

    /// Các mục Hẹn hàng / Nợ hàng đang mở của 1 khách hàng
    func openPromises(for customer: Customer) -> [CustomerPromise] {
        promises(for: customer).filter { $0.isOpen }
    }

    func deleteCustomerPhoto(_ photo: CustomerPhoto) {
        if let path = photo.localPath {
            ImageStorageService.shared.deleteImage(relativePath: path)
        }
        DatabaseManager.shared.deleteCustomerPhoto(id: photo.id)
        reloadAll()
    }


    // MARK: - 4. Customer Lookup, Strict Phone FK & CRUD

    func customer(forId id: String?) -> Customer? {
        guard let id = id, !id.isEmpty else { return nil }
        return customersById[id]
    }

    /// Tra cứu đúng 1 khách hàng của đơn qua FK4 (`customerPhone`), dự phòng FK5 (`customerId`) — O(1)
    func customer(forOrder order: Order) -> Customer? {
        if let fkPhone = order.customerPhone?.normalizedVNPhone, !fkPhone.isEmpty,
           let byPhone = customersByPhone[fkPhone] {
            return byPhone
        }
        return customer(forId: order.customerId)
    }

    /// Chuẩn hóa tên khách thành mảng từ nguyên không dấu, loại bỏ danh xưng đầu (`A/C`, `Anh`, `Chị`, `Cô`, `Chú`, `Bác`, `Em`, `Ông`, `Bà`)
    func normalizedCustomerNameTokens(_ raw: String) -> [String] {
        let normalized = raw.vietnameseNormalized
        let rawTokens = normalized.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        let leadingHonorifics: Set<String> = [
            "a", "c", "ac", "anh", "chi", "co", "chu", "bac", "em", "ong", "ba", "mr", "ms", "mrs"
        ]
        var idx = 0
        while idx < rawTokens.count && leadingHonorifics.contains(rawTokens[idx]) {
            idx += 1
        }
        return Array(rawTokens[idx...])
    }

    /// Khoảng cách chỉnh sửa Levenshtein (chỉ dùng cho tầng 3 khi OCR sai đúng 1 ký tự ở tên >= 4 chữ cái)
    func levenshteinDistance(_ lhs: String, _ rhs: String) -> Int {
        let a = Array(lhs)
        let b = Array(rhs)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        var curr = Array(repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            curr[0] = i
            for j in 1...b.count {
                let cost = (a[i - 1] == b[j - 1]) ? 0 : 1
                curr[j] = min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost)
            }
            swap(&prev, &curr)
        }
        return prev[b.count]
    }

    /// So khớp tên chặt theo từ nguyên (VD: "A/C Diễm" khớp "Chị Huỳnh Thị Kiều Diễm", không khớp nhầm "An" với "Thành")
    /// Khi `allowOneCharTypo == true` (tầng 3 kèm điều kiện trùng khớp chính xác 4 số cuối): cho phép sai 1 ký tự OCR trên từ >= 4 chữ cái (VD "Duyem" ~ "Duyen")
    func customerNamesMatch(_ lhs: String, _ rhs: String, allowOneCharTypo: Bool = false) -> Bool {
        let tokensA = normalizedCustomerNameTokens(lhs)
        let tokensB = normalizedCustomerNameTokens(rhs)
        guard !tokensA.isEmpty, !tokensB.isEmpty else { return false }

        let shorter = tokensA.count <= tokensB.count ? tokensA : tokensB
        let longer = tokensA.count <= tokensB.count ? tokensB : tokensA

        // Tránh khớp nhầm khi 1 bên chỉ có mỗi chữ lót chung chung như "Thị" / "Văn" / "Khách"
        let genericOnly: Set<String> = ["thi", "van", "khach", "le", "hang"]
        if shorter.count == 1 && genericOnly.contains(shorter[0]) {
            return false
        }

        let longerSet = Set(longer)
        if shorter.allSatisfy({ longerSet.contains($0) }) {
            return true
        }
        guard allowOneCharTypo else { return false }

        return shorter.allSatisfy { token in
            if longerSet.contains(token) { return true }
            guard token.count >= 4 else { return false }
            return longer.contains { candidate in
                candidate.count >= 4 && abs(candidate.count - token.count) <= 1 && levenshteinDistance(token, candidate) == 1
            }
        }
    }

    /// Tìm khách hàng khớp chặt theo 4 tầng:
    /// - Tầng 1: SĐT đầy đủ (>= 9 số)
    /// - Tầng 3: Trùng chính xác 4 số cuối + trùng tên (ưu tiên khớp tuyệt đối; dự phòng cho phép sai 1 ký tự OCR nếu duy nhất 1 khách khớp!)
    func findMatchingCustomer(phone: String, last4: String, nameHint: String) -> Customer? {
        let cleanPhone = phone.normalizedVNPhone
        if cleanPhone.count >= 9 {
            if let exact = customers.first(where: { $0.normalizedPhone == cleanPhone }) {
                return exact
            }
        }

        let targetLast4 = last4.count == 4 ? last4 : cleanPhone.phoneLast4
        guard targetLast4.count == 4 else { return nil }

        let strictMatches = customers.filter { cust in
            cust.phoneLast4 == targetLast4 && customerNamesMatch(cust.name, nameHint, allowOneCharTypo: false)
        }
        if strictMatches.count == 1 {
            return strictMatches.first
        }
        if !strictMatches.isEmpty {
            return nil // Có >= 2 khách trùng tên & 4 số cuối -> không tự đoán!
        }

        // Dự phòng sai 1 ký tự OCR ở tên (VD "Duyem" vs "Duyen") — CHỈ nhận khi trùng đúng 4 số cuối & DUY NHẤT 1 khách!
        let fuzzyMatches = customers.filter { cust in
            cust.phoneLast4 == targetLast4 && customerNamesMatch(cust.name, nameHint, allowOneCharTypo: true)
        }
        return fuzzyMatches.count == 1 ? fuzzyMatches.first : nil
    }

    /// Cấp độ 4: Tra cứu danh bạ có hỗ trợ phục hồi 1 chữ số SĐT bị sọc trắng đầu in nhiệt (VD: "***7661" cứu về "***7561")
    /// Chỉ kích hoạt khi khớp chính xác tên khách + lệch ĐÚNG 1 chữ số trong 4 số cuối + DUY NHẤT 1 khách trong danh bạ!
    func findMatchingCustomerWithStreakRecovery(phone: String, last4: String, nameHint: String) -> (customer: Customer?, recoveredFromStreak: Bool) {
        if let exact = findMatchingCustomer(phone: phone, last4: last4, nameHint: nameHint) {
            return (exact, false)
        }
        let targetLast4 = last4.filter { $0.isNumber }
        guard targetLast4.count == 4, !normalizedCustomerNameTokens(nameHint).isEmpty else {
            return (nil, false)
        }

        let targetChars = Array(targetLast4)
        let streakMatches = customers.filter { cust in
            let c4 = cust.phoneLast4
            guard c4.count == 4, customerNamesMatch(cust.name, nameHint, allowOneCharTypo: false) else {
                return false
            }
            let cChars = Array(c4)
            var diffs = 0
            for i in 0..<4 where targetChars[i] != cChars[i] {
                diffs += 1
            }
            return diffs == 1
        }
        if streakMatches.count == 1 {
            return (streakMatches.first, true)
        }
        return (nil, false)
    }

    /// Tầng 2 (MỚI): Nhận diện khách tự động cho ảnh App BHX bị che SĐT (icon con mắt gạch chéo)
    /// Khớp theo Họ tên đầy đủ (>= 2 từ) HOẶC Tên + Địa chỉ trùng số nhà/đường -> CHỈ nhận khi khớp DUY NHẤT 1 khách có SĐT!
    func findCustomerForHiddenPhoneAppCard(name: String, address: String) -> Customer? {
        let nameTokens = normalizedCustomerNameTokens(name)
        guard !nameTokens.isEmpty else { return nil }

        let addressStopWords: Set<String> = [
            "phuong", "xa", "quan", "huyen", "tinh", "thanh", "pho", "tp", "duong", "hem", "to", "khu", "ap", "thon", "so", "viet", "nam"
        ]
        func meaningfulAddressTokens(_ raw: String) -> Set<String> {
            let parts = raw.vietnameseNormalized
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { $0.count >= 2 && !addressStopWords.contains($0) }
            return Set(parts)
        }

        let targetAddrTokens = meaningfulAddressTokens(address)
        let eligible = customers.filter { $0.normalizedPhone.count >= 9 }

        // Nhánh A: Họ tên đầy đủ (>= 2 từ không phải danh xưng)
        if nameTokens.count >= 2 {
            let fullMatches = eligible.filter { cust in
                let custTokens = normalizedCustomerNameTokens(cust.name)
                return custTokens.count >= 2 && customerNamesMatch(cust.name, name, allowOneCharTypo: false)
            }
            if fullMatches.count == 1 {
                return fullMatches.first
            }
            if fullMatches.count > 1 && targetAddrTokens.count >= 2 {
                let narrowed = fullMatches.filter { cust in
                    meaningfulAddressTokens(cust.address).intersection(targetAddrTokens).count >= 2
                }
                if narrowed.count == 1 {
                    return narrowed.first
                }
            }
        }

        // Nhánh B: Tên ngắn + Địa chỉ khớp rõ (>= 2 từ địa chỉ khác từ chung như số nhà + tên đường)
        if targetAddrTokens.count >= 2 {
            let addrMatches = eligible.filter { cust in
                customerNamesMatch(cust.name, name, allowOneCharTypo: false) &&
                meaningfulAddressTokens(cust.address).intersection(targetAddrTokens).count >= 2
            }
            if addrMatches.count == 1 {
                return addrMatches.first
            }
        }
        return nil
    }

    /// Gợi ý khách hàng phù hợp nhất cho nháp trước khi bấm Lưu (dùng cho nút Gán khách ngay tại CaptureOrderView)
    func suggestedCustomers(phoneLast4: String, phoneHint: String, nameHint: String) -> [Customer] {
        let targetLast4 = phoneLast4.count == 4 ? phoneLast4 : phoneHint.phoneLast4
        var scored: [(customer: Customer, score: Int)] = []
        for cust in customers {
            var score = 0
            let sameLast4 = targetLast4.count == 4 && cust.phoneLast4 == targetLast4
            let sameName = !nameHint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                customerNamesMatch(cust.name, nameHint, allowOneCharTypo: true)
            if sameLast4 && sameName {
                score = 3
            } else if sameLast4 {
                score = 2
            } else if sameName {
                score = 1
            }
            if score > 0 {
                scored.append((cust, score))
            }
        }
        return scored
            .sorted { a, b in
                if a.score != b.score { return a.score > b.score }
                return a.customer.name.localizedCompare(b.customer.name) == .orderedAscending
            }
            .map { $0.customer }
    }

    /// Gợi ý khách hàng phù hợp nhất cho 1 đơn (đẩy lên đầu ListView khi người dùng bấm Gán khách)
    func suggestedCustomers(for order: Order) -> [Customer] {
        let targetLast4 = order.customerPhoneLast4.count == 4
            ? order.customerPhoneLast4
            : order.customerPhoneHint.phoneLast4
        let hintName = order.customerNameHint

        var scored: [(customer: Customer, score: Int)] = []
        for cust in customers {
            var score = 0
            let sameLast4 = targetLast4.count == 4 && cust.phoneLast4 == targetLast4
            let sameName = !hintName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && customerNamesMatch(cust.name, hintName)
            if sameLast4 && sameName {
                score = 3
            } else if sameLast4 {
                score = 2
            } else if sameName {
                score = 1
            }
            if score > 0 {
                scored.append((cust, score))
            }
        }
        return scored
            .sorted { a, b in
                if a.score != b.score { return a.score > b.score }
                return a.customer.name.localizedCompare(b.customer.name) == .orderedAscending
            }
            .map { $0.customer }
    }

    /// Gán (hoặc gỡ) 1 khách hàng từ danh bạ vào đơn hàng — bảo toàn FK4 (`customer_phone`) & FK5 (`customer_id`)
    func assignCustomer(_ customer: Customer?, to order: Order) {
        var updated = order
        if let cust = customer {
            let cleanPhone = cust.normalizedPhone
            updated.customerId = cust.id
            updated.customerPhone = cleanPhone.isEmpty ? nil : cleanPhone
            if !cust.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                updated.customerNameHint = cust.name
            }
            if !cleanPhone.isEmpty {
                updated.customerPhoneHint = cleanPhone
                if cleanPhone.phoneLast4.count == 4 {
                    updated.customerPhoneLast4 = cleanPhone.phoneLast4
                }
            }
            if updated.deliveryAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                !cust.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                updated.deliveryAddress = cust.address
            }
            saveOrder(updated)
            showToast("Đã gán: \(cust.name.isEmpty ? cleanPhone : cust.name)")
        } else {
            updated.customerId = nil
            updated.customerPhone = nil
            updated.customerPhoneHint = ""
            updated.updatedAt = Date()
            updated.syncStatus = .pending
            DatabaseManager.shared.upsertOrder(updated)
            reloadAll()
            showToast("Đã gỡ liên kết khách")
        }
    }

    /// Liên kết khách hàng hiện có theo SĐT — KHÔNG tạo mới / KHÔNG ghi thừa nếu dữ liệu đã đủ & không đổi!
    @discardableResult
    func upsertCustomerFromOrderInfo(
        name: String,
        phone: String,
        address: String
    ) -> (customer: Customer, outcome: CustomerLinkOutcome)? {
        let cleanPhone = phone.normalizedVNPhone
        guard cleanPhone.count >= 9 else { return nil }

        let cleanName = name.cleanedBHXCustomerName
        let cleanAddr = address.cleanedBHXAddress

        if var existing = customers.first(where: { $0.normalizedPhone == cleanPhone }) {
            var changed = false
            if existing.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !cleanName.isEmpty {
                existing.name = cleanName
                changed = true
            }
            if existing.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !cleanAddr.isEmpty {
                existing.address = cleanAddr
                changed = true
            }
            if changed {
                existing.updatedAt = Date()
                existing.syncStatus = .pending
                saveCustomer(existing)
                return (customers.first(where: { $0.id == existing.id }) ?? existing, .updated)
            }
            return (existing, .linkedUnchanged)
        } else {
            let newCustomer = Customer(
                name: cleanName.isEmpty ? "Khách \(cleanPhone.phoneLast4)" : cleanName,
                phone: cleanPhone,
                zaloLink: "https://zalo.me/\(cleanPhone)",
                address: cleanAddr,
                syncStatus: .pending,
                createdAt: Date(),
                updatedAt: Date()
            )
            saveCustomer(newCustomer)
            return (customers.first(where: { $0.id == newCustomer.id }) ?? newCustomer, .created)
        }
    }

    func findDuplicatePhoneCustomer(phone: String, excludingId: String? = nil) -> Customer? {
        let cleanPhone = phone.normalizedVNPhone
        guard !cleanPhone.isEmpty else { return nil }
        return customers.first { c in
            c.normalizedPhone == cleanPhone && c.id != excludingId
        }
    }

    /// Lưu khách hàng và trả về bản ghi chính thức sau khi áp dụng quy tắc UNIQUE `phone` (gộp nếu trùng SĐT)
    @discardableResult
    func saveCustomer(_ customer: Customer) -> Customer {
        let previousPhone = customers.first(where: { $0.id == customer.id })?.normalizedPhone
        var updated = customer
        updated.name = updated.name.cleanedBHXCustomerName
        updated.address = updated.address.cleanedBHXAddress
        updated.phone = updated.phone.normalizedVNPhone
        if updated.zaloLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !updated.phone.isEmpty {
            updated.zaloLink = "https://zalo.me/\(updated.phone)"
        }

        // Ràng buộc nghiệp vụ: 1 SĐT = 1 Khách hàng duy nhất -> gộp + chuyển toàn bộ đơn & ảnh nhà sang chủ SĐT
        if !updated.phone.isEmpty,
           var existing = findDuplicatePhoneCustomer(phone: updated.phone, excludingId: updated.id) {
            if existing.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !updated.name.isEmpty {
                existing.name = updated.name
            }
            if existing.address.isEmpty && !updated.address.isEmpty { existing.address = updated.address }
            if existing.zaloName.isEmpty && !updated.zaloName.isEmpty { existing.zaloName = updated.zaloName }
            if updated.hasNoZalo { existing.hasNoZalo = true }
            if existing.latitude == nil, let lat = updated.latitude, let lng = updated.longitude {
                existing.latitude = lat
                existing.longitude = lng
            }
            if existing.mapUrl.isEmpty && !updated.mapUrl.isEmpty { existing.mapUrl = updated.mapUrl }
            if !updated.note.isEmpty && existing.note.isEmpty {
                existing.note = updated.note
                existing.severity = updated.severity
                existing.aiWarningSummary = updated.aiWarningSummary
            }
            if existing.loyaltyBarcode.isEmpty && !updated.loyaltyBarcode.isEmpty {
                existing.loyaltyBarcode = updated.loyaltyBarcode
                existing.loyaltyBarcodeFormat = updated.loyaltyBarcodeFormat
            }
            for tag in updated.tags where !existing.tags.contains(tag) {
                existing.tags.append(tag)
            }
            existing.updatedAt = Date()
            existing.syncStatus = .pending
            DatabaseManager.shared.upsertCustomer(existing)
            DatabaseManager.shared.relinkCustomerChildren(
                fromCustomerId: updated.id,
                toCustomerId: existing.id,
                toPhone: existing.normalizedPhone.isEmpty ? nil : existing.normalizedPhone
            )
            reloadAll()
            linkUnlinkedOrders(for: existing)
            let mergedResult = customers.first(where: { $0.id == existing.id }) ?? existing
            PhoneContactsSyncService.shared.syncUpsertCustomer(
                mergedResult,
                previousPhone: previousPhone,
                enabled: settings.phoneContactsSyncEnabled
            )
            showToast("Đã gộp vào \(existing.name) (\(existing.phone))")
            return mergedResult
        }

        updated.updatedAt = Date()
        updated.syncStatus = .pending
        DatabaseManager.shared.upsertCustomer(updated)
        reloadAll()
        linkUnlinkedOrders(for: updated)
        let savedResult = customers.first(where: { $0.id == updated.id }) ?? updated
        PhoneContactsSyncService.shared.syncUpsertCustomer(
            savedResult,
            previousPhone: previousPhone,
            enabled: settings.phoneContactsSyncEnabled
        )
        return savedResult
    }

    func linkUnlinkedOrders(for customer: Customer) {
        let phone = customer.normalizedPhone
        let last4 = customer.phoneLast4
        guard !phone.isEmpty else { return }

        var anyChanged = false
        for var order in orders where (order.customerId == nil || order.customerPhone == nil) {
            let phoneMatch = (!order.customerPhoneHint.isEmpty && order.customerPhoneHint.normalizedVNPhone == phone)
            let idMatch = (order.customerId == customer.id)
            let last4Match = (
                order.customerId == nil &&
                order.customerPhoneLast4 == last4 &&
                last4.count == 4 &&
                customerNamesMatch(customer.name, order.customerNameHint)
            )
            if phoneMatch || idMatch || last4Match {
                order.customerId = customer.id
                order.customerPhone = phone
                if order.customerPhoneHint.isEmpty { order.customerPhoneHint = phone }
                if order.customerPhoneLast4.isEmpty { order.customerPhoneLast4 = last4 }
                if order.deliveryAddress.isEmpty && !customer.address.isEmpty {
                    order.deliveryAddress = customer.address
                }
                order.updatedAt = Date()
                order.syncStatus = .pending
                DatabaseManager.shared.upsertOrder(order)
                anyChanged = true
            }
        }
        if anyChanged {
            reloadAll()
        }
    }

    func deleteCustomer(_ customer: Customer) {
        for photo in photos(for: customer) {
            if let path = photo.localPath {
                ImageStorageService.shared.deleteImage(relativePath: path)
            }
        }
        // DatabaseManager tự ON DELETE CASCADE xóa customer_photos + SET NULL trên orders + enqueueDeletion!
        DatabaseManager.shared.deleteCustomer(id: customer.id)
        PhoneContactsSyncService.shared.syncDeleteCustomer(customer, enabled: settings.phoneContactsSyncEnabled)
        reloadAll()
    }

    /// Đồng bộ toàn bộ khách hàng hiện có trong app sang Danh bạ iPhone (Thêm/Cập nhật, không xóa liên hệ cá nhân)
    func syncAllCustomersToPhoneContacts() async {
        let result = await PhoneContactsSyncService.shared.syncAllCustomers(customers)
        if result.permissionDenied {
            showToast("Hãy cấp quyền Danh bạ trong Cài đặt iPhone")
        } else if result.failed > 0 {
            showToast("Đã đồng bộ \(result.synced) khách (\(result.failed) lỗi)")
        } else {
            showToast("Đã đồng bộ \(result.synced) khách vào nhóm Bách Hóa Xanh")
        }
    }

    /// Dọn sạch dữ liệu rác cũ (tên lặp "Anh Anh / Chị Chị", địa chỉ lặp đôi phường/tỉnh, "Tính" -> "Tỉnh", ghi chú nút "Chọn Bắt đầu giao", năm OCR sai)
    @discardableResult
    func cleanLegacyDirtyData() -> (customersFixed: Int, ordersFixed: Int) {
        var customersFixed = 0
        var ordersFixed = 0
        let now = Date()
        let cal = Calendar.current
        let twoDaysAhead = cal.date(byAdding: .day, value: 2, to: now) ?? now
        let currentYear = cal.component(.year, from: now)

        for var cust in customers {
            let newName = cust.name.cleanedBHXCustomerName
            let newAddr = cust.address.cleanedBHXAddress
            let newNote = cust.note.cleanedBHXNote
            if newName != cust.name || newAddr != cust.address || newNote != cust.note {
                cust.name = newName
                cust.address = newAddr
                cust.note = newNote
                cust.updatedAt = now
                cust.syncStatus = .pending
                DatabaseManager.shared.upsertCustomer(cust)
                customersFixed += 1
            }
        }

        for var ord in orders {
            var changed = false
            let newCustName = ord.customerNameHint.cleanedBHXCustomerName
            let newRecvName = ord.receiverName.cleanedBHXCustomerName
            let newAddr = ord.deliveryAddress.cleanedBHXAddress
            let newNote = ord.note.cleanedBHXNote
            if newCustName != ord.customerNameHint { ord.customerNameHint = newCustName; changed = true }
            if newRecvName != ord.receiverName { ord.receiverName = newRecvName; changed = true }
            if newAddr != ord.deliveryAddress { ord.deliveryAddress = newAddr; changed = true }
            if newNote != ord.note { ord.note = newNote; changed = true }

            // Tự sửa ngày giao bị OCR đọc nhầm năm tương lai (VD 2028 -> 2026)
            if ord.deliveryTime > twoDaysAhead {
                var comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: ord.deliveryTime)
                comps.year = currentYear
                if let fixed = cal.date(from: comps) {
                    ord.deliveryTime = fixed
                    changed = true
                }
            }
            // Tự sửa điểm sử dụng vô lý từ lỗi Offline OCR cũ (pointsUsed >= totalAmount khi vẫn thu tiền)
            if ord.totalAmount > 0 && ord.collectAmount > 0 && ord.pointsUsed > 0 {
                if ord.pointsUsed >= ord.totalAmount ||
                    (ord.pointsUsed == ord.collectAmount && abs(ord.totalAmount - ord.collectAmount) < ord.pointsUsed / 2) {
                    ord.pointsUsed = 0
                    changed = true
                }
            }
            if ord.totalAmount == 0 && ord.collectAmount > 0 {
                ord.totalAmount = ord.collectAmount
                changed = true
            }

            if changed {
                ord.updatedAt = now
                ord.syncStatus = .pending
                DatabaseManager.shared.upsertOrder(ord)
                ordersFixed += 1
            }
        }

        let batchesFixed = reconcileHandoverBatches()
        if customersFixed > 0 || ordersFixed > 0 || batchesFixed > 0 {
            reloadAll()
            let batchPart = batchesFixed > 0 ? ", \(batchesFixed) đợt nộp" : ""
            showToast("Đã làm sạch \(customersFixed) khách, \(ordersFixed) đơn\(batchPart)")
        } else {
            showToast("Dữ liệu đã sạch sẵn rồi!")
        }
        return (customersFixed, ordersFixed)
    }

    func orders(for customer: Customer) -> [Order] {
        let byId = ordersByCustomerId[customer.id] ?? []
        let cleanPhone = customer.normalizedPhone
        let byPhone = cleanPhone.isEmpty ? [] : (ordersByPhone[cleanPhone] ?? [])

        if byPhone.isEmpty {
            return byId
        }
        if byId.isEmpty {
            return byPhone
        }
        var seen = Set<String>(minimumCapacity: byId.count + byPhone.count)
        var merged: [Order] = []
        merged.reserveCapacity(byId.count + byPhone.count)
        for o in byId where seen.insert(o.id).inserted {
            merged.append(o)
        }
        for o in byPhone where seen.insert(o.id).inserted {
            merged.append(o)
        }
        return merged.sorted { $0.deliveryTime > $1.deliveryTime }
    }

}
