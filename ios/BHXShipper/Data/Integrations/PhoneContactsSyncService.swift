import Foundation
import Contacts

/// Đồng bộ danh bạ khách hàng BHX Shipper <-> Danh bạ gốc trên iPhone (Apple Contacts framework — 100% tương thích SideStore):
/// - Toàn bộ khách BHX được gom gọn vào 1 Danh sách / Nhóm riêng tên **"Bách Hóa Xanh"** trong Danh bạ iPhone (không làm lộn xộn danh bạ cá nhân)
/// - Tự chọn đúng Container hỗ trợ Group (ưu tiên iCloud -> On My iPhone) để 100% tạo được nhóm **"Bách Hóa Xanh"**
/// - Tự động Thêm / Sửa / Xóa liên hệ trong nhóm; bảo vệ tuyệt đối liên hệ cá nhân sẵn có
final class PhoneContactsSyncService: @unchecked Sendable {
    static let shared = PhoneContactsSyncService()

    private let contactStore = CNContactStore()
    private let workQueue = DispatchQueue(label: "com.bhxshipper.contacts.sync", qos: .utility)

    private let bhxGroupName = "Bách Hóa Xanh"
    private let bhxOrgTag = "Bách Hóa Xanh"
    private let legacyBhxOrgTags: Set<String> = ["Bách Hóa Xanh", "BHX Shipper"]
    private let mapStorageKey = "bhx_phone_contacts_id_map_v1"
    private let externalIdsKey = "bhx_phone_contacts_external_ids_v1"
    private let mapLock = NSLock()

    private init() {}

    /// Chỉ sử dụng các trường không bị Apple khóa entitlement (an toàn 100% trên SideStore / iOS 16–26)
    private var fetchKeys: [CNKeyDescriptor] {
        [
            CNContactIdentifierKey as CNKeyDescriptor,
            CNContactGivenNameKey as CNKeyDescriptor,
            CNContactFamilyNameKey as CNKeyDescriptor,
            CNContactOrganizationNameKey as CNKeyDescriptor,
            CNContactJobTitleKey as CNKeyDescriptor,
            CNContactPhoneNumbersKey as CNKeyDescriptor,
            CNContactPostalAddressesKey as CNKeyDescriptor
        ]
    }

    // MARK: - Authorization

    var isAuthorized: Bool {
        let status = CNContactStore.authorizationStatus(for: .contacts)
        if status == .authorized { return true }
        if #available(iOS 18.0, *), status == .limited { return true }
        return false
    }

    func requestAccessIfNeeded() async -> Bool {
        let status = CNContactStore.authorizationStatus(for: .contacts)
        if status == .authorized { return true }
        if #available(iOS 18.0, *), status == .limited { return true }
        guard status == .notDetermined else { return false }

        return await withCheckedContinuation { continuation in
            contactStore.requestAccess(for: .contacts) { granted, _ in
                continuation.resume(returning: granted)
            }
        }
    }

    // MARK: - Single Customer Sync (Add / Edit / Delete)

    /// Tự động thêm hoặc cập nhật 1 khách hàng vào Danh bạ iPhone (chạy nền, không làm khựng UI)
    func syncUpsertCustomer(_ customer: Customer, previousPhone: String? = nil, enabled: Bool) {
        guard enabled else { return }
        let cleanPhone = customer.normalizedPhone
        guard cleanPhone.count >= 9 else { return }

        Task.detached(priority: .utility) { [weak self] in
            guard let self = self else { return }
            let granted = await self.requestAccessIfNeeded()
            guard granted else { return }
            self.workQueue.sync {
                _ = self.upsertContactSync(customer, previousPhone: previousPhone)
            }
        }
    }

    /// Tự động xóa liên hệ khỏi Danh bạ iPhone khi xóa khách hàng trong app
    /// (An toàn tuyệt đối: CHỈ xóa liên hệ do BHX Shipper tạo/quản lý, KHÔNG xóa liên hệ cá nhân sẵn có!)
    func syncDeleteCustomer(_ customer: Customer, enabled: Bool) {
        guard enabled else { return }

        Task.detached(priority: .utility) { [weak self] in
            guard let self = self else { return }
            guard self.isAuthorized else { return }
            self.workQueue.sync {
                self.deleteContactSync(customer)
            }
        }
    }

    // MARK: - Bulk Sync All Customers

    struct BulkSyncResult {
        var synced: Int = 0
        var skippedNoPhone: Int = 0
        var failed: Int = 0
        var permissionDenied: Bool = false
    }

    func syncAllCustomers(_ customers: [Customer]) async -> BulkSyncResult {
        let granted = await requestAccessIfNeeded()
        guard granted else {
            return BulkSyncResult(permissionDenied: true)
        }

        return await withCheckedContinuation { continuation in
            workQueue.async { [weak self] in
                guard let self = self else {
                    continuation.resume(returning: BulkSyncResult())
                    return
                }
                var result = BulkSyncResult()
                for cust in customers {
                    if cust.normalizedPhone.count < 9 {
                        result.skippedNoPhone += 1
                        continue
                    }
                    if self.upsertContactSync(cust, previousPhone: nil) {
                        result.synced += 1
                    } else {
                        result.failed += 1
                    }
                }
                continuation.resume(returning: result)
            }
        }
    }

    // MARK: - Core CNContactStore Operations (Serial Queue Only)

    private func upsertContactSync(_ customer: Customer, previousPhone: String?) -> Bool {
        let cleanPhone = customer.normalizedPhone
        guard cleanPhone.count >= 9 else { return false }

        let displayName = customer.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Khách \(customer.phoneLast4)"
            : customer.name.trimmingCharacters(in: .whitespacesAndNewlines)

        let jobTitleText: String = {
            if !customer.aiWarningSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return customer.aiWarningSummary.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if customer.severity != .neutral {
                return customer.severity.displayName
            }
            return customer.zaloName.trimmingCharacters(in: .whitespacesAndNewlines)
        }()

        // 1. Tìm liên hệ đã ánh xạ trước đó theo customer.id
        var existingContact: CNContact? = nil
        if let mappedId = loadContactMap()[customer.id] {
            existingContact = try? contactStore.unifiedContact(withIdentifier: mappedId, keysToFetch: fetchKeys)
        }

        // 2. Dự phòng: tìm theo SĐT mới (tránh tạo trùng trong Danh bạ iPhone)
        if existingContact == nil {
            existingContact = findContactByPhone(cleanPhone, bhxOnly: false)
        }

        // 3. Dự phòng: nếu khách vừa đổi SĐT, tìm liên hệ BHX theo SĐT cũ để cập nhật sang SĐT mới
        if existingContact == nil, let oldPhone = previousPhone?.normalizedVNPhone, oldPhone.count >= 9, oldPhone != cleanPhone {
            existingContact = findContactByPhone(oldPhone, bhxOnly: true)
        }

        if let found = existingContact, let mutable = found.mutableCopy() as? CNMutableContact {
            let isBHXManaged = legacyBhxOrgTags.contains(found.organizationName) && !isExternalContact(found.identifier)

            if isBHXManaged {
                mutable.givenName = displayName
                mutable.familyName = ""
                mutable.organizationName = bhxOrgTag
                mutable.jobTitle = jobTitleText
                mutable.phoneNumbers = [
                    CNLabeledValue(label: CNLabelPhoneNumberMobile, value: CNPhoneNumber(stringValue: cleanPhone))
                ]
                applyAddress(customer.address, to: mutable)
            } else {
                // Liên hệ cá nhân có sẵn của người dùng -> giữ nguyên tên cá nhân nếu đã có, chỉ bổ sung nếu còn thiếu & đánh dấu external để không xóa nhầm
                markAsExternalContact(found.identifier)
                if mutable.givenName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                    mutable.familyName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    mutable.givenName = displayName
                }
                if mutable.postalAddresses.isEmpty {
                    applyAddress(customer.address, to: mutable)
                }
            }

            let saveReq = CNSaveRequest()
            saveReq.update(mutable)
            do {
                try contactStore.execute(saveReq)
                saveContactMapping(customerId: customer.id, contactIdentifier: found.identifier)
                if isBHXManaged {
                    ensureContactInBHXGroup(contactIdentifier: found.identifier)
                }
                return true
            } catch {
                print("[PhoneContacts] Update failed: \(error)")
                AppErrorLogger.shared.log(
                    level: .warn,
                    category: .integration,
                    source: "PhoneContactsSyncService.update",
                    message: "Cập nhật danh bạ iPhone thất bại",
                    detail: error.localizedDescription
                )
                return false
            }
        } else {
            // Tìm (hoặc tạo) nhóm "Bách Hóa Xanh" và container hỗ trợ Group TRƯỚC khi tạo liên hệ
            // để liên hệ và nhóm "Bách Hóa Xanh" luôn nằm CÙNG 1 Container (bắt buộc của Apple Contacts!)
            let groupContext = resolveOrCreateBHXGroupAndContainer()

            let newContact = CNMutableContact()
            newContact.givenName = displayName
            newContact.organizationName = bhxOrgTag
            newContact.jobTitle = jobTitleText
            newContact.phoneNumbers = [
                CNLabeledValue(label: CNLabelPhoneNumberMobile, value: CNPhoneNumber(stringValue: cleanPhone))
            ]
            applyAddress(customer.address, to: newContact)

            let saveReq = CNSaveRequest()
            saveReq.add(newContact, toContainerWithIdentifier: groupContext?.containerId)
            do {
                try contactStore.execute(saveReq)
                saveContactMapping(customerId: customer.id, contactIdentifier: newContact.identifier)
                if let grp = groupContext?.group {
                    addContactIdentifier(newContact.identifier, toGroup: grp)
                } else {
                    ensureContactInBHXGroup(contactIdentifier: newContact.identifier)
                }
                return true
            } catch {
                print("[PhoneContacts] Add failed: \(error)")
                AppErrorLogger.shared.log(
                    level: .warn,
                    category: .integration,
                    source: "PhoneContactsSyncService.add",
                    message: "Thêm khách hàng vào danh bạ iPhone thất bại",
                    detail: error.localizedDescription
                )
                return false
            }
        }
    }

    private func deleteContactSync(_ customer: Customer) {
        var map = loadContactMap()
        let mappedId = map[customer.id]

        if let id = mappedId, isExternalContact(id) {
            // Không xóa liên hệ cá nhân sẵn có của người dùng
            map.removeValue(forKey: customer.id)
            persistContactMap(map)
            return
        }

        var targetContact: CNContact? = nil
        if let id = mappedId {
            targetContact = try? contactStore.unifiedContact(withIdentifier: id, keysToFetch: fetchKeys)
        }
        if targetContact == nil {
            let cleanPhone = customer.normalizedPhone
            if cleanPhone.count >= 9 {
                targetContact = findContactByPhone(cleanPhone, bhxOnly: true)
            }
        }

        // Lớp bảo vệ kép: CHỈ xóa liên hệ thuộc "Bách Hóa Xanh" / "BHX Shipper"
        if let found = targetContact,
           legacyBhxOrgTags.contains(found.organizationName),
           let mutable = found.mutableCopy() as? CNMutableContact {
            let req = CNSaveRequest()
            req.delete(mutable)
            try? contactStore.execute(req)
        }

        map.removeValue(forKey: customer.id)
        persistContactMap(map)
    }

    private func findContactByPhone(_ normalizedPhone: String, bhxOnly: Bool) -> CNContact? {
        let req = CNContactFetchRequest(keysToFetch: fetchKeys)
        var matched: CNContact? = nil
        try? contactStore.enumerateContacts(with: req) { contact, stop in
            if bhxOnly && !self.legacyBhxOrgTags.contains(contact.organizationName) {
                return
            }
            for labeled in contact.phoneNumbers {
                if labeled.value.stringValue.normalizedVNPhone == normalizedPhone {
                    matched = contact
                    stop.pointee = true
                    return
                }
            }
        }
        return matched
    }

    private func applyAddress(_ rawAddress: String, to contact: CNMutableContact) {
        let trimmed = rawAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            contact.postalAddresses = []
            return
        }
        let postal = CNMutablePostalAddress()
        postal.street = trimmed
        postal.country = "Việt Nam"
        contact.postalAddresses = [
            CNLabeledValue(label: CNLabelHome, value: postal)
        ]
    }

    /// Tìm hoặc tạo nhóm **"Bách Hóa Xanh"** trong đúng Container hỗ trợ Group (ưu tiên mặc định -> iCloud CardDAV -> Local trên iPhone)
    private func resolveOrCreateBHXGroupAndContainer() -> (containerId: String, group: CNGroup)? {
        let allContainers = (try? contactStore.containers(matching: nil)) ?? []
        guard !allContainers.isEmpty else { return nil }

        let defaultId = contactStore.defaultContainerIdentifier()
        // Ưu tiên: 1) Default container (nếu hỗ trợ Group) -> 2) iCloud / CardDAV -> 3) Local (Trên iPhone) -> 4) Các container còn lại
        let orderedContainers = allContainers.sorted { a, b in
            func rank(_ c: CNContainer) -> Int {
                if c.identifier == defaultId && (c.type == .cardDAV || c.type == .local) { return 0 }
                if c.type == .cardDAV { return 1 }
                if c.type == .local { return 2 }
                if c.identifier == defaultId { return 3 }
                return 4
            }
            return rank(a) < rank(b)
        }

        // Bước 1: Kiểm tra xem nhóm "Bách Hóa Xanh" (hoặc nhóm cũ "BHX Shipper") đã tồn tại ở container nào chưa
        for container in orderedContainers {
            let groups = (try? contactStore.groups(matching: CNGroup.predicateForGroupsInContainer(withIdentifier: container.identifier))) ?? []
            if let existing = groups.first(where: { $0.name.caseInsensitiveCompare(bhxGroupName) == .orderedSame }) {
                return (container.identifier, existing)
            }
            if let legacy = groups.first(where: { $0.name == "BHX Shipper" }),
               let mutableLegacy = legacy.mutableCopy() as? CNMutableGroup {
                mutableLegacy.name = bhxGroupName
                let renameReq = CNSaveRequest()
                renameReq.update(mutableLegacy)
                try? contactStore.execute(renameReq)
                let refreshed = (try? contactStore.groups(matching: CNGroup.predicateForGroupsInContainer(withIdentifier: container.identifier)))?
                    .first(where: { $0.identifier == legacy.identifier }) ?? legacy
                return (container.identifier, refreshed)
            }
        }

        // Bước 2: Chưa có -> Tạo mới nhóm "Bách Hóa Xanh" trong container đầu tiên hỗ trợ tạo Group
        for container in orderedContainers {
            let newGroup = CNMutableGroup()
            newGroup.name = bhxGroupName
            let createReq = CNSaveRequest()
            createReq.add(newGroup, toContainerWithIdentifier: container.identifier)
            if (try? contactStore.execute(createReq)) != nil {
                let groups = (try? contactStore.groups(matching: CNGroup.predicateForGroupsInContainer(withIdentifier: container.identifier))) ?? []
                if let created = groups.first(where: { $0.name == bhxGroupName }) {
                    return (container.identifier, created)
                }
            }
        }
        return nil
    }

    private func ensureContactInBHXGroup(contactIdentifier: String) {
        // Tìm đúng container đang chứa contact này để gắn vào nhóm "Bách Hóa Xanh" cùng container
        let containers = (try? contactStore.containers(
            matching: CNContainer.predicateForContainerOfContact(withIdentifier: contactIdentifier)
        )) ?? []

        if let container = containers.first {
            let groups = (try? contactStore.groups(matching: CNGroup.predicateForGroupsInContainer(withIdentifier: container.identifier))) ?? []
            if let existing = groups.first(where: { $0.name.caseInsensitiveCompare(bhxGroupName) == .orderedSame }) {
                addContactIdentifier(contactIdentifier, toGroup: existing)
                return
            }
            let newGroup = CNMutableGroup()
            newGroup.name = bhxGroupName
            let createReq = CNSaveRequest()
            createReq.add(newGroup, toContainerWithIdentifier: container.identifier)
            if (try? contactStore.execute(createReq)) != nil {
                let refreshed = (try? contactStore.groups(matching: CNGroup.predicateForGroupsInContainer(withIdentifier: container.identifier))) ?? []
                if let created = refreshed.first(where: { $0.name == bhxGroupName }) {
                    addContactIdentifier(contactIdentifier, toGroup: created)
                    return
                }
            }
        }

        if let ctx = resolveOrCreateBHXGroupAndContainer() {
            addContactIdentifier(contactIdentifier, toGroup: ctx.group)
        }
    }

    private func addContactIdentifier(_ contactIdentifier: String, toGroup group: CNGroup) {
        // Kiểm tra đã nằm trong nhóm chưa để tránh thêm trùng
        let members = (try? contactStore.unifiedContacts(
            matching: CNContact.predicateForContactsInGroup(withIdentifier: group.identifier),
            keysToFetch: [CNContactIdentifierKey as CNKeyDescriptor]
        )) ?? []
        if members.contains(where: { $0.identifier == contactIdentifier }) {
            return
        }

        guard let savedContact = try? contactStore.unifiedContact(
            withIdentifier: contactIdentifier,
            keysToFetch: [CNContactIdentifierKey as CNKeyDescriptor]
        ) else { return }

        let addMemberReq = CNSaveRequest()
        addMemberReq.addMember(savedContact, to: group)
        try? contactStore.execute(addMemberReq)
    }

    // MARK: - Local Mapping Persistence

    private func loadContactMap() -> [String: String] {
        mapLock.lock()
        defer { mapLock.unlock() }
        return UserDefaults.standard.dictionary(forKey: mapStorageKey) as? [String: String] ?? [:]
    }

    private func saveContactMapping(customerId: String, contactIdentifier: String) {
        mapLock.lock()
        defer { mapLock.unlock() }
        var map = UserDefaults.standard.dictionary(forKey: mapStorageKey) as? [String: String] ?? [:]
        map[customerId] = contactIdentifier
        UserDefaults.standard.set(map, forKey: mapStorageKey)
    }

    private func persistContactMap(_ map: [String: String]) {
        mapLock.lock()
        defer { mapLock.unlock() }
        UserDefaults.standard.set(map, forKey: mapStorageKey)
    }

    private func isExternalContact(_ identifier: String) -> Bool {
        mapLock.lock()
        defer { mapLock.unlock() }
        let arr = UserDefaults.standard.stringArray(forKey: externalIdsKey) ?? []
        return arr.contains(identifier)
    }

    private func markAsExternalContact(_ identifier: String) {
        mapLock.lock()
        defer { mapLock.unlock() }
        var arr = UserDefaults.standard.stringArray(forKey: externalIdsKey) ?? []
        if !arr.contains(identifier) {
            arr.append(identifier)
            UserDefaults.standard.set(arr, forKey: externalIdsKey)
        }
    }
}
