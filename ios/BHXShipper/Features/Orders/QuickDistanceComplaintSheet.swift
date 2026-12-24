import SwiftUI
import CoreLocation

/// Sheet 1 chạm ngay trong Buồng lái Đi giao:
/// - Tự đo quãng đường đường bộ thực tế (Apple MapKit MKDirections) từ Siêu thị BHX -> Nhà khách / GPS hiện tại
/// - Chọn nhanh số km App tính (2/3/4/5/6/8 km hoặc nhập tay) -> Lưu thẳng vào tab Phản ánh cuối tháng
struct QuickDistanceComplaintSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let order: Order

    @State private var systemKmText: String = ""
    @State private var actualKmText: String = ""
    @State private var noteText: String = ""
    @State private var isMeasuring: Bool = false
    @State private var isSavingStoreGPS: Bool = false
    @State private var measuredResult: DistanceMeasurementResult? = nil
    @State private var errorHint: String? = nil

    private let quickSystemKmChoices: [Double] = [2, 3, 4, 5, 6, 8]

    private var linkedCustomer: Customer? {
        store.customer(forOrder: order)
    }

    private var displayName: String {
        if let name = linkedCustomer?.name.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        if !order.customerNameHint.isEmpty { return order.customerNameHint }
        return !order.invoiceCode.isEmpty ? order.invoiceCode : "Khách hàng"
    }

    private var liveGapKm: Double? {
        guard let sys = parseKm(systemKmText), let act = parseKm(actualKmText) else { return nil }
        return act - sys
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 13) {
                    // Header tóm tắt đơn hàng
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Image(systemName: "flag.fill")
                                .foregroundColor(BHXTheme.neonAmber)
                            Text(displayName)
                                .font(.headline.weight(.bold))
                            Spacer()
                            if order.needsDistanceComplaint {
                                Text("Đang phản ánh")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(BHXTheme.neonAmber.opacity(0.18))
                                    .foregroundColor(BHXTheme.neonAmber)
                                    .clipShape(Capsule())
                            }
                        }
                        HStack(spacing: 12) {
                            if !order.invoiceCode.isEmpty {
                                Text("OV: \(order.invoiceCode)")
                                    .font(.caption2.monospaced())
                                    .foregroundColor(BHXTheme.neonCyan)
                            }
                            if !order.deliveryCode.isEmpty {
                                Text("ĐGH: \(order.deliveryCode)")
                                    .font(.caption2.monospaced())
                                    .foregroundColor(BHXTheme.neonViolet)
                            }
                        }
                    }
                    .padding(14)
                    .bhxModernCard(cornerRadius: 15, accentStrip: BHXTheme.neonAmber)

                    // Khối đo quãng đường thực tế tự động bằng Apple MapKit
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Image(systemName: "road.lanes")
                                .foregroundColor(BHXTheme.neonCyan)
                            Text("Đo km thực tế từ Siêu thị BHX")
                                .font(.subheadline.weight(.bold))
                            Spacer()
                        }

                        if !store.settings.hasStoreLocation {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Chưa lưu tọa độ Siêu thị BHX. Bạn có thể vào Cài đặt lưu khi đứng ở siêu thị, hoặc bấm nút bên dưới nếu đang đứng tại siêu thị:")
                                    .font(.caption)
                                    .foregroundColor(.secondary)

                                Button {
                                    saveCurrentLocationAsStore()
                                } label: {
                                    HStack(spacing: 6) {
                                        if isSavingStoreGPS {
                                            ProgressView().scaleEffect(0.75)
                                        } else {
                                            Image(systemName: "building.2.fill")
                                        }
                                        Text("Lưu vị trí hiện tại làm Siêu thị BHX")
                                            .font(.caption.weight(.bold))
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .background(BHXTheme.neonEmerald.opacity(0.18))
                                    .foregroundColor(BHXTheme.neonEmerald)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .disabled(isSavingStoreGPS)
                            }
                        } else {
                            let storeTitle = store.settings.storeName.isEmpty ? "Siêu thị BHX" : store.settings.storeName
                            Text("Điểm gốc: \(storeTitle) (\(store.settings.storeCoordinateDisplay))")
                                .font(.caption2.monospacedDigit())
                                .foregroundColor(.secondary)

                            HStack(spacing: 8) {
                                Button {
                                    measureDistance(forceCurrentGPS: true)
                                } label: {
                                    HStack(spacing: 6) {
                                        if isMeasuring {
                                            ProgressView().scaleEffect(0.75)
                                        } else {
                                            Image(systemName: "location.fill")
                                        }
                                        Text("Đo tại đây (GPS)")
                                            .font(.caption.weight(.bold))
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(BHXTheme.captureOrbGradient(for: store.settings.visualVibe))
                                    .foregroundColor(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .disabled(isMeasuring)

                                Button {
                                    measureDistance(forceCurrentGPS: false)
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "map.fill")
                                        Text("Đo theo địa chỉ")
                                            .font(.caption.weight(.bold))
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(BHXTheme.neonCyan.opacity(0.16))
                                    .foregroundColor(BHXTheme.neonCyan)
                                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .disabled(isMeasuring)
                            }

                            if let res = measuredResult {
                                HStack(spacing: 6) {
                                    Image(systemName: "checkmark.seal.fill")
                                        .foregroundColor(BHXTheme.neonEmerald)
                                    Text("Đường chạy: \(res.formattedRoadKm) km • Đường thẳng: \(res.formattedStraightKm) km (\(res.sourceLabel))")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(BHXTheme.neonEmerald)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(BHXTheme.neonEmerald.opacity(0.13))
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }

                        if let err = errorHint {
                            Text(err)
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(.orange)
                        }
                    }
                    .padding(14)
                    .bhxModernCard(cornerRadius: 15)

                    // Khối nhập / chọn nhanh km hệ thống & km thực tế
                    VStack(alignment: .leading, spacing: 11) {
                        Text("Chọn nhanh km App tính:")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.secondary)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 7) {
                                ForEach(quickSystemKmChoices, id: \.self) { km in
                                    let kmStr = formatKm(km)
                                    let active = systemKmText == kmStr
                                    Button {
                                        BHXHaptic.light()
                                        systemKmText = kmStr
                                    } label: {
                                        Text("\(kmStr) km")
                                            .font(.caption.weight(.bold))
                                            .monospacedDigit()
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 6)
                                            .background(active ? BHXTheme.neonAmber : Color.primary.opacity(0.08))
                                            .foregroundColor(active ? .white : .primary)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("App tính (km)")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundColor(.secondary)
                                TextField("VD: 4", text: $systemKmText)
                                    .keyboardType(.decimalPad)
                                    .font(.title3.monospacedDigit().weight(.bold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .background(Color.primary.opacity(0.07))
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Thực tế giao (km)")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundColor(.secondary)
                                TextField("VD: 7.2", text: $actualKmText)
                                    .keyboardType(.decimalPad)
                                    .font(.title3.monospacedDigit().weight(.bold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .background(Color.primary.opacity(0.07))
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }

                        if let gap = liveGapKm, gap > 0 {
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                Text(String(format: "Hệ thống tính thiếu +%.1f km", gap))
                            }
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(BHXTheme.neonAmber)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Ghi chú phản ánh")
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(.secondary)
                            TextField("VD: Hẻm vòng xa, cầu cấm ngược chiều...", text: $noteText)
                                .font(.subheadline)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(Color.primary.opacity(0.07))
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                    .padding(14)
                    .bhxModernCard(cornerRadius: 15)

                    // Nút lưu phản ánh lớn 1 chạm
                    Button {
                        BHXHaptic.success()
                        store.updateOrderDistanceComplaint(
                            order,
                            needsComplaint: true,
                            systemKm: parseKm(systemKmText),
                            actualKm: parseKm(actualKmText),
                            note: noteText,
                            resolved: order.distanceComplaintResolved
                        )
                        dismiss()
                    } label: {
                        Label("Lưu vào Phản ánh cuối tháng", systemImage: "flag.fill")
                            .font(.headline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(BHXTheme.amberGradient)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .shadow(color: BHXTheme.neonAmber.opacity(0.35), radius: 10, y: 4)
                    }
                    .buttonStyle(.plain)

                    if order.needsDistanceComplaint {
                        Button(role: .destructive) {
                            BHXHaptic.light()
                            store.toggleOrderDistanceComplaint(order)
                            dismiss()
                        } label: {
                            Label("Bỏ tích phản ánh đơn này", systemImage: "flag.slash")
                                .font(.caption.weight(.bold))
                                .padding(.vertical, 8)
                        }
                    }
                }
                .padding(16)
            }
            .bhxAuroraScreen()
            .navigationTitle("Phản ánh lệch km")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
            .onAppear {
                systemKmText = order.systemDistanceKm.map { formatKm($0) } ?? ""
                actualKmText = order.actualDistanceKm.map { formatKm($0) } ?? ""
                noteText = order.distanceComplaintNote
                // Tự động đo ngay nếu đã lưu vị trí siêu thị & chưa có km thực tế
                if store.settings.hasStoreLocation && actualKmText.isEmpty {
                    measureDistance(forceCurrentGPS: false)
                }
            }
        }
    }

    private func saveCurrentLocationAsStore() {
        isSavingStoreGPS = true
        errorHint = nil
        Task {
            defer { isSavingStoreGPS = false }
            do {
                let coord = try await LocationService.shared.requestCurrentLocation()
                var updated = store.settings
                updated.storeLatitude = coord.latitude
                updated.storeLongitude = coord.longitude
                store.updateSettings(updated)
                BHXHaptic.success()
                store.showToast("Đã lưu tọa độ Siêu thị BHX!")
            } catch {
                errorHint = error.localizedDescription
            }
        }
    }

    private func measureDistance(forceCurrentGPS: Bool) {
        guard let sLat = store.settings.storeLatitude,
              let sLng = store.settings.storeLongitude else {
            errorHint = "Chưa lưu tọa độ Siêu thị BHX trong Cài đặt."
            return
        }
        let storeCoord = CLLocationCoordinate2D(latitude: sLat, longitude: sLng)
        isMeasuring = true
        errorHint = nil

        Task {
            defer { isMeasuring = false }

            var destCoord: CLLocationCoordinate2D? = nil
            var sourceLabel = "GPS hiện tại"

            if forceCurrentGPS {
                do {
                    destCoord = try await LocationService.shared.requestCurrentLocation()
                    sourceLabel = "GPS tại cửa nhà khách"
                } catch {
                    errorHint = error.localizedDescription
                    return
                }
            } else if let cust = linkedCustomer,
                      cust.hasCoordinates,
                      let cLat = cust.latitude,
                      let cLng = cust.longitude {
                destCoord = CLLocationCoordinate2D(latitude: cLat, longitude: cLng)
                sourceLabel = "GPS nhà khách"
            } else {
                let addr = !order.deliveryAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? order.deliveryAddress
                    : (linkedCustomer?.address ?? "")
                if !addr.isEmpty {
                    destCoord = await LocationService.shared.geocodeAddress(addr, near: storeCoord)
                    sourceLabel = "Địa chỉ hóa đơn"
                }
                if destCoord == nil {
                    do {
                        destCoord = try await LocationService.shared.requestCurrentLocation()
                        sourceLabel = "GPS hiện tại"
                    } catch {
                        errorHint = "Không tìm được tọa độ từ địa chỉ và chưa bật GPS."
                        return
                    }
                }
            }

            guard let target = destCoord else {
                errorHint = "Không xác định được tọa độ nhà khách."
                return
            }

            let result = await LocationService.shared.measureRouteDistance(
                from: storeCoord,
                to: target,
                sourceLabel: sourceLabel
            )
            measuredResult = result
            actualKmText = result.formattedRoadKm
            if noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                noteText = result.suggestedComplaintNote
            }
            BHXHaptic.success()
        }
    }

    private func formatKm(_ val: Double) -> String {
        if val.truncatingRemainder(dividingBy: 1) == 0 {
            return String(Int(val))
        }
        return String(format: "%.1f", val)
    }

    private func parseKm(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty, let v = Double(cleaned), v >= 0 else { return nil }
        return v
    }
}
