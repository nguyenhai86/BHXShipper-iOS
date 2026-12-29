import Foundation
import Combine
import CoreLocation
import MapKit

struct DistanceMeasurementResult {
    let roadDistanceKm: Double
    let straightDistanceKm: Double
    let destinationCoordinate: CLLocationCoordinate2D
    let sourceLabel: String
    let usedFallbackEstimate: Bool

    var formattedRoadKm: String {
        String(format: "%.1f", roadDistanceKm)
    }

    var formattedStraightKm: String {
        String(format: "%.1f", straightDistanceKm)
    }

    var suggestedComplaintNote: String {
        let approx = usedFallbackEstimate ? " (ước lượng)" : ""
        return "Đo thực tế từ siêu thị (\(sourceLabel)): \(formattedRoadKm) km\(approx), đường thẳng \(formattedStraightKm) km"
    }
}

@MainActor
final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = LocationService()

    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocationCoordinate2D, Error>?

    @Published var isLocating: Bool = false

    private override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    /// Lấy tọa độ GPS hiện tại bằng 1 chạm
    func requestCurrentLocation() async throws -> CLLocationCoordinate2D {
        isLocating = true
        defer { isLocating = false }

        let status = manager.authorizationStatus
        if status == .denied || status == .restricted {
            throw NSError(
                domain: "LocationService",
                code: 403,
                userInfo: [NSLocalizedDescriptionKey: "Bạn chưa cấp quyền Vị trí cho ứng dụng trong Cài đặt iPhone."]
            )
        }

        return try await withCheckedThrowingContinuation { cont in
            self.continuation = cont
            if status == .notDetermined {
                manager.requestWhenInUseAuthorization()
            } else {
                manager.requestLocation()
            }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            let status = manager.authorizationStatus
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                if self.continuation != nil {
                    manager.requestLocation()
                }
            } else if status == .denied || status == .restricted {
                self.continuation?.resume(throwing: NSError(
                    domain: "LocationService",
                    code: 403,
                    userInfo: [NSLocalizedDescriptionKey: "Không có quyền truy cập GPS."]
                ))
                self.continuation = nil
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            if let coord = locations.first?.coordinate {
                self.continuation?.resume(returning: coord)
                self.continuation = nil
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.continuation?.resume(throwing: error)
            self.continuation = nil
        }
    }

    // MARK: - Đo Quãng Đường Thực Tế Từ Siêu Thị BHX (Apple MapKit — Miễn Phí 100%)

    /// Tính quãng đường đường bộ thực tế (MKDirections) + đường chim bay giữa Siêu thị BHX và điểm giao
    func measureRouteDistance(
        from storeCoord: CLLocationCoordinate2D,
        to destCoord: CLLocationCoordinate2D,
        sourceLabel: String
    ) async -> DistanceMeasurementResult {
        let storeLoc = CLLocation(latitude: storeCoord.latitude, longitude: storeCoord.longitude)
        let destLoc = CLLocation(latitude: destCoord.latitude, longitude: destCoord.longitude)
        let straightMeters = storeLoc.distance(from: destLoc)
        let straightKm = max(0.1, (straightMeters / 1000.0 * 10.0).rounded() / 10.0)

        // Thử đo đường ô tô trước, nếu thất bại thử đường đi bộ (hẻm nhỏ)
        let transportTypes: [MKDirectionsTransportType] = [.automobile, .walking]
        for transport in transportTypes {
            let req = MKDirections.Request()
            req.source = MKMapItem(placemark: MKPlacemark(coordinate: storeCoord))
            req.destination = MKMapItem(placemark: MKPlacemark(coordinate: destCoord))
            req.transportType = transport
            req.requestsAlternateRoutes = false

            let directions = MKDirections(request: req)
            if let response = try? await directions.calculate(),
               let route = response.routes.first,
               route.distance > 0 {
                let roadKm = max(0.1, (route.distance / 1000.0 * 10.0).rounded() / 10.0)
                return DistanceMeasurementResult(
                    roadDistanceKm: roadKm,
                    straightDistanceKm: straightKm,
                    destinationCoordinate: destCoord,
                    sourceLabel: sourceLabel,
                    usedFallbackEstimate: false
                )
            }
        }

        // Fallback an toàn nếu offline hoặc hẻm chưa có trên bản đồ Apple
        let estimatedKm = max(0.1, (straightKm * 1.25 * 10.0).rounded() / 10.0)
        return DistanceMeasurementResult(
            roadDistanceKm: estimatedKm,
            straightDistanceKm: straightKm,
            destinationCoordinate: destCoord,
            sourceLabel: sourceLabel,
            usedFallbackEstimate: true
        )
    }

    /// Đổi địa chỉ giao hàng trên hóa đơn thành tọa độ GPS để đo km từ xa (khi không đứng ở nhà khách)
    func geocodeAddress(_ address: String, near storeCoord: CLLocationCoordinate2D? = nil) async -> CLLocationCoordinate2D? {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Nếu địa chỉ chứa sẵn tọa độ/link Google Maps
        if let direct = await Self.extractCoordinates(from: trimmed) {
            return CLLocationCoordinate2D(latitude: direct.lat, longitude: direct.lng)
        }

        // 1. Thử MKLocalSearch gần siêu thị BHX (chính xác cao tại địa phương)
        if let near = storeCoord {
            let searchReq = MKLocalSearch.Request()
            searchReq.naturalLanguageQuery = trimmed
            searchReq.region = MKCoordinateRegion(
                center: near,
                latitudinalMeters: 25_000,
                longitudinalMeters: 25_000
            )
            let search = MKLocalSearch(request: searchReq)
            if let res = try? await search.start(),
               let coord = res.mapItems.first?.placemark.coordinate {
                return coord
            }
        }

        // 2. Fallback CLGeocoder kèm Việt Nam
        let query = trimmed.lowercased().contains("việt nam") || trimmed.lowercased().contains("vietnam")
            ? trimmed
            : "\(trimmed), Việt Nam"
        let geocoder = CLGeocoder()
        if let placemarks = try? await geocoder.geocodeAddressString(query),
           let coord = placemarks.first?.location?.coordinate {
            return coord
        }
        return nil
    }

    // MARK: - Google Maps Link & Coordinate Parser

    /// Phân tích tọa độ trực tiếp từ chuỗi tọa độ (10.7769, 106.7009) hoặc link Google Maps (kể cả link rút gọn maps.app.goo.gl)
    static func extractCoordinates(from input: String) async -> (lat: Double, lng: Double)? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 1. Thử bóc trực tiếp từ chuỗi nhập vào
        if let direct = parseCoordinatesRegex(trimmed) {
            return direct
        }

        // 2. Nếu là link rút gọn Google Maps (maps.app.goo.gl / goo.gl/maps) -> theo redirect để lấy URL đầy đủ
        if let url = URL(string: trimmed),
           let host = url.host?.lowercased(),
           (host.contains("goo.gl") || host.contains("google.com") || host.contains("maps.apple.com")) {
            do {
                var request = URLRequest(url: url)
                request.httpMethod = "GET"
                request.timeoutInterval = 10
                let (_, response) = try await CellularHTTPClient.shared.data(for: request)
                if let finalURL = response.url?.absoluteString,
                   let parsed = parseCoordinatesRegex(finalURL) {
                    return parsed
                }
            } catch {
                print("[LocationService] Redirect resolve failed: \(error.localizedDescription)")
                AppErrorLogger.shared.log(
                    level: .warn,
                    category: .integration,
                    source: "LocationService.resolveCoordinates",
                    message: "Không mở rộng được link rút gọn bản đồ",
                    detail: error.localizedDescription
                )
            }
        }
        return nil
    }

    private static func parseCoordinatesRegex(_ text: String) -> (Double, Double)? {
        let patterns = [
            // @13.7829673,109.2196634
            #"@(-?\d{1,2}\.\d+),\s*(-?\d{1,3}\.\d+)"#,
            // !3d13.7829673!4d109.2196634
            #"!3d(-?\d{1,2}\.\d+)!4d(-?\d{1,3}\.\d+)"#,
            // q=13.7829673,109.2196634 hoặc ll=... hoặc query=...
            #"(?:q|ll|query|destination)=(-?\d{1,2}\.\d+)(?:,|%2C)\s*(-?\d{1,3}\.\d+)"#,
            // Dán trực tiếp: 13.782967, 109.219663
            #"(-?\d{1,2}\.\d{3,}),\s*(-?\d{1,3}\.\d{3,})"#
        ]

        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               match.numberOfRanges >= 3,
               let r1 = Range(match.range(at: 1), in: text),
               let r2 = Range(match.range(at: 2), in: text),
               let lat = Double(text[r1]),
               let lng = Double(text[r2]),
               abs(lat) <= 90 && abs(lng) <= 180 {
                return (lat, lng)
            }
        }
        return nil
    }
}
