import Foundation
import SwiftUI
import UIKit
import CoreLocation

extension AppStore {
    // MARK: - 48h Pending App Delivery Info Cache & Duplicate Pre-Check

    /// Kiểm tra nhanh mã OV đã tồn tại kèm ảnh bill hay chưa (chặn gửi Gemini ngay ở Giai đoạn 1 để 0 tốn lượt API!)
    func hasExistingOrderWithReceiptImage(invoiceCode: String) -> Bool {
        let norm = invoiceCode.normalizedOVCode
        guard norm.isValidBHXInvoiceCode else { return false }
        return orders.contains { order in
            order.invoiceCode.normalizedOVCode == norm &&
            (order.localImagePath != nil || !(order.cloudImageUrl ?? "").isEmpty)
        }
    }

    /// Đánh dấu / Bỏ đánh dấu "Không có Zalo" bằng cột chuẩn `hasNoZalo`
    func toggleCustomerNoZalo(_ customer: Customer) {
        var updated = customer
        updated.hasNoZalo.toggle()
        saveCustomer(updated)
        showToast(updated.hasNoZalo ? "Đã đánh dấu Không Zalo" : "Đã bật lại Zalo")
    }

    func loadPendingAppInfos() {
        guard let data = UserDefaults.standard.data(forKey: pendingAppInfoStorageKey),
              let decoded = try? JSONDecoder().decode([PendingAppDeliveryInfo].self, from: data) else {
            pendingAppInfos = []
            return
        }
        let cutoff = Date().addingTimeInterval(-48 * 3600)
        pendingAppInfos = decoded.filter { $0.createdAt >= cutoff }
    }

    func persistPendingAppInfos() {
        let cutoff = Date().addingTimeInterval(-48 * 3600)
        pendingAppInfos = pendingAppInfos.filter { $0.createdAt >= cutoff }
        if let data = try? JSONEncoder().encode(pendingAppInfos) {
            UserDefaults.standard.set(data, forKey: pendingAppInfoStorageKey)
        }
    }

    func storePendingAppInfo(from draft: DraftScannedOrder) -> Bool {
        let hasUsefulInfo =
            !draft.invoiceCode.isEmpty ||
            !draft.deliveryCode.isEmpty ||
            !draft.deliverySlot.isEmpty ||
            !draft.receiverName.isEmpty ||
            !draft.receiverPhone.isEmpty ||
            !draft.deliveryAddress.isEmpty ||
            !draft.note.isEmpty ||
            !draft.customerPhoneLast4.isEmpty
        guard hasUsefulInfo else { return false }

        let normInv = draft.invoiceCode.normalizedOVCode
        let last4 = draft.customerPhoneLast4.count == 4 ? draft.customerPhoneLast4 : draft.customerPhoneHint.phoneLast4

        pendingAppInfos.removeAll { existing in
            if !normInv.isEmpty && existing.invoiceCode == normInv { return true }
            if !draft.deliveryCode.isEmpty && existing.deliveryCode == draft.deliveryCode { return true }
            return false
        }

        let item = PendingAppDeliveryInfo(
            invoiceCode: normInv,
            deliveryCode: draft.deliveryCode,
            deliverySlot: draft.deliverySlot,
            customerName: draft.customerNameHint,
            customerPhone: draft.customerPhoneHint.normalizedVNPhone,
            customerPhoneLast4: last4,
            receiverName: draft.receiverName,
            receiverPhone: draft.receiverPhone.normalizedVNPhone,
            deliveryAddress: draft.deliveryAddress,
            note: draft.note,
            createdAt: Date()
        )
        pendingAppInfos.insert(item, at: 0)
        if pendingAppInfos.count > 60 {
            pendingAppInfos = Array(pendingAppInfos.prefix(60))
        }
        persistPendingAppInfos()
        return true
    }

    func findMatchingPendingAppInfo(
        invoiceCode: String,
        deliveryCode: String = "",
        phoneLast4: String,
        nameHint: String
    ) -> PendingAppDeliveryInfo? {
        let cutoff = Date().addingTimeInterval(-48 * 3600)
        let active = pendingAppInfos.filter { $0.createdAt >= cutoff }
        guard !active.isEmpty else { return nil }

        let normInv = invoiceCode.normalizedOVCode
        if !normInv.isEmpty, let exact = active.first(where: { $0.invoiceCode == normInv }) {
            return exact
        }

        let cleanDelCode = deliveryCode.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanDelCode.isEmpty, let exactDel = active.first(where: { $0.deliveryCode == cleanDelCode }) {
            return exactDel
        }

        if phoneLast4.count == 4 {
            let matches = active.filter { info in
                guard info.customerPhoneLast4 == phoneLast4 else { return false }
                if !normInv.isEmpty && !info.invoiceCode.isEmpty && info.invoiceCode != normInv {
                    return false
                }
                return true
            }
            if matches.isEmpty { return nil }

            let nameMatched = matches.filter { customerNamesMatch($0.customerName, nameHint) }
            if nameMatched.count == 1 {
                return nameMatched.first
            }
            if matches.count == 1, let only = matches.first {
                // Nếu chỉ có đúng 1 ảnh App cùng 4 số cuối trong kho đệm 48h: chỉ ghép khi không mâu thuẫn tên
                let hasBothNames = !only.customerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                    !nameHint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if !hasBothNames || customerNamesMatch(only.customerName, nameHint) {
                    return only
                }
            }
            return nil
        }
        return nil
    }

    func consumePendingAppInfo(id: String?) {
        guard let id = id, !id.isEmpty else { return }
        pendingAppInfos.removeAll { $0.id == id }
        persistPendingAppInfos()
    }

    func removePendingAppInfo(id: String) {
        pendingAppInfos.removeAll { $0.id == id }
        persistPendingAppInfos()
    }

    func clearAllPendingAppInfos() {
        pendingAppInfos.removeAll()
        persistPendingAppInfos()
        showToast("Đã xóa kho đệm App BHX")
    }


    // MARK: - 2-Way Auto-Match & Merge Engine (Bill giấy <-> Ảnh chụp màn hình App BHX)

    func buildReviewDrafts(
        from analysis: GeminiImageAnalysisResult,
        originalImage: UIImage,
        preCroppedImage: UIImage? = nil
    ) -> [DraftScannedOrder] {
        var drafts: [DraftScannedOrder] = []

        for item in analysis.items {
            var invCode = (item.invoiceCode ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            var delCode = (item.deliveryCode ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

            if invCode.uppercased().contains("_SOOL_") {
                let parts = invCode.components(separatedBy: "_SOOL_")
                invCode = parts.first ?? invCode
                if delCode.isEmpty, parts.count > 1 {
                    delCode = parts[1]
                }
            }
            invCode = invCode.normalizedOVCode

            // QUY TẮC BẮT BUỘC: Hóa đơn giấy phải có Số CT bắt đầu bằng OV và đủ 17 ký tự
            if analysis.sourceType == .receiptPhoto && !invCode.isValidBHXInvoiceCode {
                continue
            }

            let isStorePickup: Bool
            if let pickup = item.isStorePickup {
                isStorePickup = pickup
            } else if let hasShipLine = item.hasShippingFeeLine {
                isStorePickup = !hasShipLine
            } else {
                isStorePickup = false
            }

            let orderType: OrderType = isStorePickup ? .storePickup : .delivery
            let transferAmt = item.transferAmount ?? 0
            let rawPM = (item.paymentMethod ?? "").vietnameseNormalized

            let isBankTransferStore: Bool = {
                if rawPM.contains("chuyen") || rawPM.contains("transfer") || rawPM.contains("ck") {
                    return true
                }
                if item.hasBankTransferLine == true {
                    return true
                }
                if transferAmt > 0 && (item.collectAmount == nil || item.collectAmount == 0) {
                    return true
                }
                return false
            }()

            let totalAmt = item.totalAmount ?? (transferAmt > 0 ? transferAmt : (item.collectAmount ?? 0))
            let collectAmt: Int
            if let explicitCollect = item.collectAmount {
                collectAmt = explicitCollect
            } else if isBankTransferStore {
                collectAmt = 0
            } else {
                collectAmt = totalAmt
            }

            let paymentMethod: PaymentMethod = (isBankTransferStore && collectAmt == 0) ? .bankTransferStore : .cash
            let autoStatus = Order.defaultStatus(
                orderType: orderType,
                paymentMethod: paymentMethod,
                collectAmount: collectAmt
            )

            let parsedDate = Date.fromBHXString(item.deliveryTimeText) ?? Date()
            var cleanPhone = (item.customerPhone ?? "").normalizedVNPhone
            var last4 = (item.customerPhoneLast4?.filter({ $0.isNumber })).flatMap({ $0.count == 4 ? $0 : nil })
                ?? (cleanPhone.count >= 4 ? cleanPhone.phoneLast4 : "")
            let custName = (item.customerName ?? "").cleanedBHXCustomerName
            let cleanAddr = (item.deliveryAddress ?? "").cleanedBHXAddress

            // Tầng 2 (MỚI): Nếu ảnh App BHX bị che SĐT (icon con mắt gạch) -> tự tra danh bạ theo Tên đầy đủ / Tên + Địa chỉ trước khi ghép đơn!
            var hiddenPhoneMatchedCustomer: Customer? = nil
            if analysis.sourceType == .appScreenshot && cleanPhone.count < 9 {
                if let byNameAddr = findCustomerForHiddenPhoneAppCard(name: custName, address: cleanAddr) {
                    hiddenPhoneMatchedCustomer = byNameAddr
                    cleanPhone = byNameAddr.normalizedPhone
                    if last4.count != 4 && cleanPhone.count >= 4 {
                        last4 = cleanPhone.phoneLast4
                    }
                }
            }

            let cropped: UIImage?
            if analysis.sourceType == .receiptPhoto {
                if let alreadyCropped = preCroppedImage {
                    cropped = alreadyCropped
                } else {
                    let allBoxes = analysis.items.compactMap { $0.boundingBox }.filter { $0.count == 4 }
                    cropped = ImageStorageService.shared.cropAndRotateReceipt(
                        from: originalImage,
                        boundingBox: item.boundingBox,
                        rotationDegrees: item.rotationDegrees ?? 0,
                        siblingBoxes: allBoxes
                    )
                }
            } else {
                cropped = nil
            }

            let (matchedOrder, reason, matchException) = findExistingOrderToMerge(
                sourceType: analysis.sourceType,
                invoiceCode: invCode,
                deliveryCode: delCode,
                phoneLast4: last4,
                customerName: custName,
                collectAmount: collectAmt,
                deliveryTime: parsedDate
            )

            var dupWarning: String? = nil
            var isDupBlocked = false
            if let existing = matchedOrder,
               analysis.sourceType == .receiptPhoto,
               !invCode.isEmpty,
               existing.invoiceCode.normalizedOVCode == invCode,
               (existing.localImagePath != nil || !(existing.cloudImageUrl ?? "").isEmpty) {
                dupWarning = "Trùng \(invCode) — không lưu trùng"
                isDupBlocked = true
            }

            var resolvedDelCode = delCode
            var resolvedSlot = item.deliverySlot ?? ""
            var resolvedCustName = custName
            var resolvedPhone = cleanPhone
            var resolvedLast4 = last4
            var resolvedReceiverName = (item.receiverName ?? "").cleanedBHXCustomerName
            var resolvedReceiverPhone = (item.receiverPhone ?? "").normalizedVNPhone
            var resolvedAddress = (item.deliveryAddress ?? "").cleanedBHXAddress
            var resolvedNote = (item.note ?? "").cleanedBHXNote
            var matchedPendingInfoId: String? = nil
            var finalMatchReason = isDupBlocked ? nil : reason
            var exceptionNote: String? = isDupBlocked ? nil : matchException

            var resolvedOrderType = orderType
            var resolvedStatus = autoStatus

            if analysis.sourceType == .receiptPhoto && !isDupBlocked && matchedOrder == nil,
               let pendingInfo = findMatchingPendingAppInfo(
                invoiceCode: invCode,
                deliveryCode: delCode,
                phoneLast4: last4,
                nameHint: custName
               ) {
                if !pendingInfo.invoiceCode.isEmpty && !invCode.isEmpty && pendingInfo.invoiceCode != invCode {
                    exceptionNote = "Trùng •••\(last4) nhưng khác Mã OV (\(pendingInfo.invoiceCode))"
                } else {
                    matchedPendingInfoId = pendingInfo.id
                    if resolvedDelCode.isEmpty { resolvedDelCode = pendingInfo.deliveryCode }
                    if resolvedSlot.isEmpty { resolvedSlot = pendingInfo.deliverySlot }
                    if !pendingInfo.customerName.isEmpty { resolvedCustName = pendingInfo.customerName }
                    if resolvedPhone.isEmpty { resolvedPhone = pendingInfo.customerPhone }
                    if resolvedLast4.isEmpty { resolvedLast4 = pendingInfo.customerPhoneLast4 }
                    if resolvedReceiverName.isEmpty { resolvedReceiverName = pendingInfo.receiverName }
                    if resolvedReceiverPhone.isEmpty { resolvedReceiverPhone = pendingInfo.receiverPhone }
                    if resolvedAddress.isEmpty { resolvedAddress = pendingInfo.deliveryAddress }
                    if !pendingInfo.note.isEmpty {
                        resolvedNote = resolvedNote.isEmpty ? pendingInfo.note : "\(resolvedNote)\n\(pendingInfo.note)"
                    }
                    // Nếu ghép được ảnh App giao hàng (có Mã ĐGH / Địa chỉ / Mốc giao) -> chắc chắn là GIAO_HANG!
                    if !pendingInfo.deliveryCode.isEmpty || !pendingInfo.deliveryAddress.isEmpty || !pendingInfo.deliverySlot.isEmpty {
                        resolvedOrderType = .delivery
                        resolvedStatus = Order.defaultStatus(
                            orderType: .delivery,
                            paymentMethod: paymentMethod,
                            collectAmount: collectAmt
                        )
                    }
                    finalMatchReason = "Ghép từ kho đệm App BHX"
                    if !invCode.isEmpty && pendingInfo.invoiceCode == invCode &&
                        last4.count == 4 && pendingInfo.customerPhoneLast4.count == 4 && last4 != pendingInfo.customerPhoneLast4 {
                        exceptionNote = "Trùng OV nhưng SĐT App khác •••\(last4)"
                    }
                }
            }

            let hadFullPhoneBeforeCustomerMatch = resolvedPhone.count >= 9 && hiddenPhoneMatchedCustomer == nil
            let streakLookup: (customer: Customer?, recoveredFromStreak: Bool)
            if let hidden = hiddenPhoneMatchedCustomer {
                streakLookup = (hidden, false)
            } else {
                streakLookup = findMatchingCustomerWithStreakRecovery(
                    phone: resolvedPhone,
                    last4: resolvedLast4,
                    nameHint: resolvedCustName
                )
            }
            let matchedCustomer = streakLookup.customer
            let recoveredFromStreak = streakLookup.recoveredFromStreak

            if let existingCust = matchedCustomer {
                if hiddenPhoneMatchedCustomer != nil {
                    if !existingCust.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && resolvedCustName.isEmpty {
                        resolvedCustName = existingCust.name
                    }
                    if resolvedAddress.isEmpty && !existingCust.address.isEmpty {
                        resolvedAddress = existingCust.address
                    }
                    if finalMatchReason == nil {
                        finalMatchReason = "Tự tìm SĐT từ danh bạ (\(existingCust.name))"
                    }
                } else if hadFullPhoneBeforeCustomerMatch {
                    if existingCust.normalizedPhone == resolvedPhone,
                       !resolvedCustName.isEmpty,
                       !existingCust.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       !customerNamesMatch(existingCust.name, resolvedCustName) {
                        exceptionNote = exceptionNote ?? "SĐT đã lưu '\(existingCust.name)' ≠ '\(resolvedCustName)'"
                    }
                } else if analysis.sourceType == .receiptPhoto && matchedPendingInfoId == nil {
                    // Tầng 2 + Cấp độ 4: Tự gán khách hàng khớp tên + 4 số cuối (hoặc cứu 1 số SĐT bị sọc trắng đầu in nhiệt!)
                    let originalLast4 = resolvedLast4
                    if !existingCust.normalizedPhone.isEmpty {
                        resolvedPhone = existingCust.normalizedPhone
                        if existingCust.phoneLast4.count == 4 {
                            resolvedLast4 = existingCust.phoneLast4
                        }
                    }
                    if !existingCust.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        resolvedCustName = existingCust.name
                    }
                    if resolvedAddress.isEmpty && !existingCust.address.isEmpty {
                        resolvedAddress = existingCust.address
                    }
                    if finalMatchReason == nil {
                        finalMatchReason = recoveredFromStreak
                            ? "Cứu sọc SĐT •••\(originalLast4)→•••\(resolvedLast4) (\(existingCust.name))"
                            : "Khớp •••\(resolvedLast4) + tên (\(existingCust.name))"
                    }
                }
            } else if analysis.sourceType == .receiptPhoto && !hadFullPhoneBeforeCustomerMatch && resolvedLast4.count == 4 {
                let multiSameLast4AndName = customers.filter {
                    $0.phoneLast4 == resolvedLast4 && customerNamesMatch($0.name, resolvedCustName)
                }
                if multiSameLast4AndName.count > 1 {
                    exceptionNote = exceptionNote ?? "Có \(multiSameLast4AndName.count) khách trùng •••\(resolvedLast4) & tên — chọn tay trong đơn"
                }
            }

            let draft = DraftScannedOrder(
                isSelected: !isDupBlocked,
                sourceType: analysis.sourceType,
                invoiceCode: invCode,
                deliveryCode: resolvedDelCode,
                deliverySlot: resolvedSlot,
                summary: item.summary ?? "",
                deliveryTime: parsedDate,
                orderType: resolvedOrderType,
                paymentMethod: paymentMethod,
                status: resolvedStatus,
                totalAmount: totalAmt,
                collectAmount: collectAmt,
                transferAmount: transferAmt,
                pointsUsed: item.pointsUsed ?? 0,
                customerNameHint: resolvedCustName,
                customerPhoneHint: resolvedPhone,
                customerPhoneLast4: resolvedLast4,
                receiverName: resolvedReceiverName,
                receiverPhone: resolvedReceiverPhone,
                deliveryAddress: resolvedAddress,
                note: resolvedNote,
                staffCode: item.staffCode ?? "",
                croppedImage: cropped,
                sourceOriginalImage: originalImage,
                useCroppedImage: true,
                matchedExistingOrderId: matchedOrder?.id,
                matchReason: finalMatchReason,
                mergeWithExisting: matchedOrder != nil && !isDupBlocked,
                duplicateWarning: dupWarning,
                isDuplicateBlocked: isDupBlocked,
                exceptionWarning: exceptionNote,
                matchedCustomerId: matchedCustomer?.id,
                matchedPendingAppInfoId: matchedPendingInfoId
            )
            drafts.append(draft)
        }

        return drafts
    }

    func mergeDraftsWithinBatch(_ incoming: [DraftScannedOrder]) -> [DraftScannedOrder] {
        var result: [DraftScannedOrder] = []
        // Lưu lại các thẻ App BHX đã từng ghép trong cùng đợt để nếu 1 khách có 2 bill giấy cùng chuyến -> bill thứ 2 vẫn được gán đủ SĐT & địa chỉ!
        var usedAppCardsByLast4: [String: [DraftScannedOrder]] = [:]

        for draft in incoming {
            let draftOV = draft.invoiceCode.normalizedOVCode
            let draftLast4 = draft.customerPhoneLast4

            var matchedIndex: Int? = nil
            var matchByOV = false
            var conflictingOVFound = false
            var ambiguousLast4Count = 0

            if !draftOV.isEmpty {
                matchedIndex = result.firstIndex { existing in
                    existing.sourceType != draft.sourceType &&
                    !existing.invoiceCode.isEmpty &&
                    existing.invoiceCode.normalizedOVCode == draftOV
                }
                if matchedIndex != nil { matchByOV = true }
            }

            if matchedIndex == nil && !draft.deliveryCode.isEmpty {
                matchedIndex = result.firstIndex { existing in
                    existing.sourceType != draft.sourceType &&
                    !existing.deliveryCode.isEmpty &&
                    existing.deliveryCode == draft.deliveryCode
                }
            }

            if matchedIndex == nil && draftLast4.count == 4 {
                var last4Candidates: [Int] = []
                for (idx, existing) in result.enumerated() {
                    guard existing.sourceType != draft.sourceType,
                          existing.customerPhoneLast4 == draftLast4 else { continue }
                    let existOV = existing.invoiceCode.normalizedOVCode
                    if !existOV.isEmpty && !draftOV.isEmpty && existOV != draftOV {
                        conflictingOVFound = true
                        continue
                    }
                    last4Candidates.append(idx)
                }
                ambiguousLast4Count = last4Candidates.count
                // Ưu tiên ứng viên khớp cả tên (VD: "A/C Nha" khớp "Chị NGUYEN THI CAM NHA") trước khi fallback phần tử đầu
                let nameMatched = last4Candidates.filter { idx in
                    customerNamesMatch(result[idx].customerNameHint, draft.customerNameHint, allowOneCharTypo: true)
                }
                matchedIndex = nameMatched.first ?? last4Candidates.first
            }

            if let matchIdx = matchedIndex {
                var merged = result[matchIdx]
                let receiptPart = (merged.sourceType == .receiptPhoto) ? merged : draft
                let appPart = (merged.sourceType == .appScreenshot) ? merged : draft

                if appPart.customerPhoneLast4.count == 4 {
                    usedAppCardsByLast4[appPart.customerPhoneLast4, default: []].append(appPart)
                }

                merged.sourceType = .receiptPhoto
                merged.croppedImage = receiptPart.croppedImage
                merged.sourceOriginalImage = receiptPart.sourceOriginalImage
                merged.useCroppedImage = receiptPart.useCroppedImage

                merged.invoiceCode = !receiptPart.invoiceCode.isEmpty ? receiptPart.invoiceCode : appPart.invoiceCode
                merged.deliveryCode = !appPart.deliveryCode.isEmpty ? appPart.deliveryCode : receiptPart.deliveryCode
                merged.deliverySlot = !appPart.deliverySlot.isEmpty ? appPart.deliverySlot : receiptPart.deliverySlot
                merged.summary = !receiptPart.summary.isEmpty ? receiptPart.summary : appPart.summary
                merged.deliveryTime = receiptPart.deliveryTime
                let appHasDeliveryEvidence = appPart.orderType == .delivery &&
                    (!appPart.deliveryCode.isEmpty || !appPart.deliveryAddress.isEmpty || !appPart.deliverySlot.isEmpty)
                merged.orderType = appHasDeliveryEvidence ? .delivery : receiptPart.orderType
                merged.paymentMethod = receiptPart.paymentMethod
                merged.status = Order.defaultStatus(
                    orderType: merged.orderType,
                    paymentMethod: merged.paymentMethod,
                    collectAmount: receiptPart.collectAmount
                )
                merged.ocrEngineLabel = receiptPart.ocrEngineLabel
                merged.aiFallbackReason = receiptPart.aiFallbackReason
                merged.visionRawText = receiptPart.visionRawText
                merged.totalAmount = receiptPart.totalAmount
                merged.collectAmount = receiptPart.collectAmount
                merged.transferAmount = receiptPart.transferAmount
                merged.pointsUsed = receiptPart.pointsUsed
                merged.staffCode = receiptPart.staffCode

                merged.customerNameHint = !appPart.customerNameHint.isEmpty ? appPart.customerNameHint : receiptPart.customerNameHint
                merged.customerPhoneHint = !appPart.customerPhoneHint.isEmpty ? appPart.customerPhoneHint : receiptPart.customerPhoneHint
                merged.customerPhoneLast4 = !receiptPart.customerPhoneLast4.isEmpty ? receiptPart.customerPhoneLast4 : appPart.customerPhoneLast4
                merged.receiverName = !appPart.receiverName.isEmpty ? appPart.receiverName : receiptPart.receiverName
                merged.receiverPhone = !appPart.receiverPhone.isEmpty ? appPart.receiverPhone : receiptPart.receiverPhone
                merged.deliveryAddress = !appPart.deliveryAddress.isEmpty ? appPart.deliveryAddress : receiptPart.deliveryAddress
                if !appPart.note.isEmpty {
                    merged.note = receiptPart.note.isEmpty ? appPart.note : "\(receiptPart.note)\n\(appPart.note)"
                }
                if let cid = appPart.matchedCustomerId ?? receiptPart.matchedCustomerId {
                    merged.matchedCustomerId = cid
                }
                merged.matchReason = matchByOV
                    ? "Khớp OV"
                    : "Khớp •••\(merged.customerPhoneLast4)"

                if matchByOV &&
                    receiptPart.customerPhoneLast4.count == 4 &&
                    appPart.customerPhoneLast4.count == 4 &&
                    receiptPart.customerPhoneLast4 != appPart.customerPhoneLast4 {
                    merged.exceptionWarning = "Trùng OV nhưng khác 4 số cuối (\(receiptPart.customerPhoneLast4) ≠ \(appPart.customerPhoneLast4))"
                } else if ambiguousLast4Count > 1 {
                    merged.exceptionWarning = "\(ambiguousLast4Count) đơn cùng •••\(draftLast4) — kiểm tra lại"
                } else {
                    merged.exceptionWarning = appPart.exceptionWarning ?? receiptPart.exceptionWarning
                }
                result[matchIdx] = merged
            } else {
                var unmatched = draft
                // Nghiệp vụ khách đặt 2 bill cùng chuyến với 1 ảnh App BHX: tự chia sẻ SĐT, tên đầy đủ & địa chỉ sang bill thứ 2!
                if unmatched.sourceType == .receiptPhoto,
                   unmatched.customerPhoneHint.count < 9,
                   draftLast4.count == 4,
                   let reusableApps = usedAppCardsByLast4[draftLast4],
                   let sameCustomerApp = reusableApps.first(where: {
                       customerNamesMatch($0.customerNameHint, unmatched.customerNameHint, allowOneCharTypo: true)
                   }) {
                    if !sameCustomerApp.customerNameHint.isEmpty { unmatched.customerNameHint = sameCustomerApp.customerNameHint }
                    if !sameCustomerApp.customerPhoneHint.isEmpty { unmatched.customerPhoneHint = sameCustomerApp.customerPhoneHint }
                    if unmatched.deliveryAddress.isEmpty && !sameCustomerApp.deliveryAddress.isEmpty {
                        unmatched.deliveryAddress = sameCustomerApp.deliveryAddress
                    }
                    if unmatched.matchedCustomerId == nil {
                        unmatched.matchedCustomerId = sameCustomerApp.matchedCustomerId
                    }
                    if unmatched.matchReason == nil {
                        unmatched.matchReason = "Cùng khách •••\(draftLast4) (\(sameCustomerApp.customerNameHint))"
                    }
                } else if conflictingOVFound && unmatched.sourceType == .appScreenshot {
                    unmatched.exceptionWarning = "Trùng •••\(draftLast4) nhưng khác Mã OV"
                }
                result.append(unmatched)
            }
        }

        for i in result.indices {
            if result[i].sourceType == .appScreenshot &&
                result[i].matchedExistingOrderId == nil &&
                result[i].exceptionWarning == nil {
                result[i].exceptionWarning = "Chưa khớp Mã OV hoặc •••4 số đơn nào"
            }
        }

        return result
    }

    func findExistingOrderToMerge(
        sourceType: GeminiImageSourceType,
        invoiceCode: String,
        deliveryCode: String,
        phoneLast4: String,
        customerName: String,
        collectAmount: Int,
        deliveryTime: Date
    ) -> (order: Order?, reason: String?, exception: String?) {
        if !invoiceCode.isEmpty {
            if let exact = orders.first(where: { $0.invoiceCode.normalizedOVCode == invoiceCode }) {
                var exc: String? = nil
                let existingLast4 = exact.customerPhoneLast4.count == 4 ? exact.customerPhoneLast4 : exact.customerPhoneHint.phoneLast4
                if phoneLast4.count == 4 && existingLast4.count == 4 && phoneLast4 != existingLast4 {
                    exc = "Trùng OV nhưng khác 4 số cuối (\(existingLast4) ≠ \(phoneLast4))"
                }
                return (exact, "Khớp OV", exc)
            }
        }

        if !deliveryCode.isEmpty {
            if let exact = orders.first(where: { $0.deliveryCode == deliveryCode }) {
                return (exact, "Khớp ĐGH", nil)
            }
        }

        if phoneLast4.count == 4 {
            var conflictingOV = false
            let candidates = orders.filter { order in
                let sameLast4 = (order.customerPhoneLast4 == phoneLast4 || order.customerPhoneHint.phoneLast4 == phoneLast4)
                let within48h = abs(order.deliveryTime.timeIntervalSince(deliveryTime)) <= 48 * 3600
                guard sameLast4 && within48h else { return false }

                if !invoiceCode.isEmpty && !order.invoiceCode.isEmpty && order.invoiceCode.normalizedOVCode != invoiceCode {
                    conflictingOV = true
                    return false
                }

                if sourceType == .appScreenshot {
                    return order.deliveryAddress.isEmpty || order.customerPhoneHint.isEmpty || order.deliveryCode.isEmpty || order.customerId == nil
                } else {
                    return order.localImagePath == nil
                }
            }

            if let best = candidates.first(where: { order in
                if collectAmount > 0 && order.collectAmount > 0 && abs(order.collectAmount - collectAmount) <= 1000 {
                    return true
                }
                if customerNamesMatch(order.customerNameHint, customerName, allowOneCharTypo: true) {
                    return true
                }
                return false
            }) ?? candidates.first {
                let exc = candidates.count > 1 ? "\(candidates.count) đơn trùng •••\(phoneLast4)" : nil
                return (best, "Khớp •••\(phoneLast4)", exc)
            }

            if conflictingOV && sourceType == .appScreenshot {
                return (nil, nil, "Trùng •••\(phoneLast4) nhưng khác Mã OV")
            }
        }

        return (nil, nil, nil)
    }

    func commitReviewDrafts(_ drafts: [DraftScannedOrder], originalImage: UIImage) -> (savedNew: Int, merged: Int, savedCustomersOnly: Int) {
        let selected = drafts.filter { d in
            guard d.isSelected && !d.isDuplicateBlocked else { return false }
            if d.sourceType == .receiptPhoto && !d.invoiceCode.isValidBHXInvoiceCode {
                return false
            }
            return true
        }
        guard !selected.isEmpty else { return (0, 0, 0) }

        let receiptDrafts = selected.filter { $0.sourceType == .receiptPhoto }
        let receiptDraftsCount = receiptDrafts.count
        let batchId = receiptDraftsCount > 1 ? UUID().uuidString : nil

        // Chỉ lưu thêm ảnh chụp gốc (nén gọn 1400px/0.65) cho những ảnh chứa >= 2 hóa đơn đặt cạnh nhau;
        // 1 ảnh chỉ có 1 hóa đơn -> KHÔNG lưu trùng bản gốc thứ 2 để tiết kiệm 50% dung lượng!
        var sourceImageCounts: [ObjectIdentifier: Int] = [:]
        for d in receiptDrafts {
            let src = d.sourceOriginalImage ?? originalImage
            sourceImageCounts[ObjectIdentifier(src), default: 0] += 1
        }
        var savedBatchPathBySource: [ObjectIdentifier: String] = [:]

        var savedNew = 0
        var mergedCount = 0
        var savedCustomersOnly = 0
        var seenInvoiceCodesInCommit: Set<String> = []

        for draft in selected {
            let normInv = draft.invoiceCode.normalizedOVCode
            if !normInv.isEmpty && draft.sourceType == .receiptPhoto {
                if seenInvoiceCodesInCommit.contains(normInv) { continue }
                seenInvoiceCodesInCommit.insert(normInv)
            }

            var savedReceiptPath: String? = nil
            var originalBatchPath: String? = nil
            if draft.sourceType == .receiptPhoto {
                let fallbackOrig = draft.sourceOriginalImage ?? originalImage
                let srcId = ObjectIdentifier(fallbackOrig)
                if (sourceImageCounts[srcId] ?? 0) > 1 {
                    if let cachedPath = savedBatchPathBySource[srcId] {
                        originalBatchPath = cachedPath
                    } else if let createdBatchPath = ImageStorageService.shared.saveImage(
                        fallbackOrig,
                        folder: .receipts,
                        fileName: "batch_\(UUID().uuidString.prefix(12))",
                        maxDimension: 1400,
                        quality: 0.65
                    ) {
                        savedBatchPathBySource[srcId] = createdBatchPath
                        originalBatchPath = createdBatchPath
                    }
                }

                let rawChosen = (draft.useCroppedImage ? draft.croppedImage : nil) ?? fallbackOrig
                let trimmedImage = draft.useCroppedImage && draft.croppedImage != nil
                    ? rawChosen
                    : ImageStorageService.shared.trimBackgroundAroundReceipt(rawChosen)
                savedReceiptPath = ImageStorageService.shared.saveImage(
                    trimmedImage,
                    folder: .receipts,
                    fileName: "receipt_\(UUID().uuidString)",
                    maxDimension: 1280,
                    quality: 0.68
                )
            }

            var resolvedCustomerId = draft.matchedCustomerId
            var resolvedCustomerPhone: String? = customer(forId: draft.matchedCustomerId).flatMap {
                $0.normalizedPhone.isEmpty ? nil : $0.normalizedPhone
            }
            var updatedCustomerFromApp = false
            if draft.customerPhoneHint.count >= 9 {
                if let res = upsertCustomerFromOrderInfo(
                    name: draft.customerNameHint,
                    phone: draft.customerPhoneHint,
                    address: draft.deliveryAddress
                ) {
                    resolvedCustomerId = res.customer.id
                    let p = res.customer.normalizedPhone
                    resolvedCustomerPhone = p.isEmpty ? nil : p
                    updatedCustomerFromApp = (res.outcome == .created || res.outcome == .updated)
                }
            }

            if draft.mergeWithExisting,
               let existingId = draft.matchedExistingOrderId,
               var existing = orders.first(where: { $0.id == existingId }) {
                if !draft.invoiceCode.isEmpty { existing.invoiceCode = draft.invoiceCode.normalizedOVCode }
                if !draft.deliveryCode.isEmpty { existing.deliveryCode = draft.deliveryCode }
                if !draft.deliverySlot.isEmpty { existing.deliverySlot = draft.deliverySlot }
                if !draft.customerNameHint.isEmpty && (existing.customerNameHint.isEmpty || draft.sourceType == .appScreenshot) {
                    existing.customerNameHint = draft.customerNameHint
                }
                if !draft.customerPhoneHint.isEmpty { existing.customerPhoneHint = draft.customerPhoneHint }
                if !draft.customerPhoneLast4.isEmpty { existing.customerPhoneLast4 = draft.customerPhoneLast4 }
                if !draft.receiverName.isEmpty { existing.receiverName = draft.receiverName }
                if !draft.receiverPhone.isEmpty { existing.receiverPhone = draft.receiverPhone }
                if !draft.deliveryAddress.isEmpty { existing.deliveryAddress = draft.deliveryAddress }
                if !draft.note.isEmpty {
                    existing.note = existing.note.isEmpty ? draft.note : "\(existing.note)\n\(draft.note)"
                }
                if let cid = resolvedCustomerId { existing.customerId = cid }
                if let cPhone = resolvedCustomerPhone { existing.customerPhone = cPhone }

                if draft.sourceType == .receiptPhoto {
                    if !draft.summary.isEmpty { existing.summary = draft.summary }
                    existing.deliveryTime = draft.deliveryTime
                    existing.orderType = draft.orderType
                    existing.paymentMethod = draft.paymentMethod
                    existing.totalAmount = draft.totalAmount
                    existing.collectAmount = draft.collectAmount
                    existing.transferAmount = draft.transferAmount
                    existing.pointsUsed = draft.pointsUsed
                    if !draft.staffCode.isEmpty { existing.staffCode = draft.staffCode }
                    if let newImg = savedReceiptPath {
                        existing.localImagePath = newImg
                        existing.cloudImageUrl = nil
                    }
                    if let bPath = originalBatchPath { existing.originalBatchImagePath = bPath }
                    existing.ocrStatus = .done
                    if existing.status != .handedOver && existing.status != .cancelled {
                        existing.status = draft.status
                    }
                } else {
                    if existing.status != .paidOnline && existing.collectAmount == 0 && draft.collectAmount > 0 {
                        existing.collectAmount = draft.collectAmount
                        if existing.totalAmount == 0 {
                            existing.totalAmount = draft.totalAmount
                        }
                    }
                }

                existing.updatedAt = Date()
                existing.syncStatus = .pending
                DatabaseManager.shared.upsertOrder(existing)
                mergedCount += 1
            } else if draft.sourceType == .appScreenshot {
                // QUY TẮC BẮT BUỘC: Ảnh App BHX tuyệt đối KHÔNG tạo đơn mới
                let cached = storePendingAppInfo(from: draft)
                if updatedCustomerFromApp || cached {
                    savedCustomersOnly += 1
                }
            } else {
                let newOrder = Order(
                    id: UUID().uuidString,
                    customerId: resolvedCustomerId,
                    customerPhone: resolvedCustomerPhone,
                    handoverBatchId: nil,
                    cashierId: nil,
                    batchCaptureId: batchId,
                    orderType: draft.orderType,
                    paymentMethod: draft.paymentMethod,
                    status: draft.status,
                    invoiceCode: draft.invoiceCode.normalizedOVCode,
                    deliveryCode: draft.deliveryCode,
                    deliverySlot: draft.deliverySlot,
                    summary: draft.summary,
                    deliveryTime: draft.deliveryTime,
                    totalAmount: draft.totalAmount,
                    collectAmount: draft.collectAmount,
                    transferAmount: draft.transferAmount,
                    pointsUsed: draft.pointsUsed,
                    customerNameHint: draft.customerNameHint,
                    customerPhoneHint: draft.customerPhoneHint,
                    customerPhoneLast4: draft.customerPhoneLast4,
                    receiverName: draft.receiverName,
                    receiverPhone: draft.receiverPhone,
                    deliveryAddress: draft.deliveryAddress,
                    cashierName: "",
                    handoverTime: nil,
                    localImagePath: savedReceiptPath,
                    cloudImageUrl: nil,
                    originalBatchImagePath: originalBatchPath,
                    ocrStatus: .done,
                    syncStatus: .pending,
                    note: draft.note,
                    staffCode: draft.staffCode,
                    customerPaid: draft.customerPaid,
                    createdAt: Date(),
                    updatedAt: Date()
                )
                DatabaseManager.shared.upsertOrder(newOrder)
                consumePendingAppInfo(id: draft.matchedPendingAppInfoId)
                savedNew += 1
            }
        }

        reloadAll()
        BackgroundSyncManager.shared.scheduleNightSync(settings: settings)
        return (savedNew, mergedCount, savedCustomersOnly)
    }

}
