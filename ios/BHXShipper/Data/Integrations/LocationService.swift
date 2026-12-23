import Foundation
import Combine
import CoreLocation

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
