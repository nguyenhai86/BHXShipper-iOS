import Foundation
import UIKit

@MainActor
enum ExternalAppsHelper {
    /// Mở / tìm Zalo 1 chạm theo SĐT (tự copy SĐT vào clipboard dự phòng trường hợp khách tắt tìm qua link)
    static func openZalo(phone: String, customLink: String? = nil) {
        let cleanPhone = phone.normalizedVNPhone
        if !cleanPhone.isEmpty {
            UIPasteboard.general.string = cleanPhone
        }

        let targetURLString: String
        if let custom = customLink?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            targetURLString = custom
        } else if !cleanPhone.isEmpty {
            targetURLString = "https://zalo.me/\(cleanPhone)"
        } else {
            return
        }

        if let url = URL(string: targetURLString) {
            UIApplication.shared.open(url)
        }
    }

    /// Copy sẵn nội dung tin nhắn mẫu vào Clipboard rồi mở thẳng khung chat Zalo của khách (shipper chỉ cần Dán -> Gửi)
    static func openZaloWithMessage(phone: String, customLink: String? = nil, message: String) {
        let cleanPhone = phone.normalizedVNPhone
        let trimmedMsg = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedMsg.isEmpty {
            UIPasteboard.general.string = trimmedMsg
        } else if !cleanPhone.isEmpty {
            UIPasteboard.general.string = cleanPhone
        }

        let targetURLString: String
        if let custom = customLink?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            targetURLString = custom
        } else if !cleanPhone.isEmpty {
            targetURLString = "https://zalo.me/\(cleanPhone)"
        } else {
            return
        }

        if let url = URL(string: targetURLString) {
            UIApplication.shared.open(url)
        }
    }

    /// Gọi điện thoại 1 chạm
    static func callPhone(_ phone: String) {
        let clean = phone.normalizedVNPhone
        guard !clean.isEmpty, let url = URL(string: "tel://\(clean)") else { return }
        UIApplication.shared.open(url)
    }

    /// Mở chỉ đường Google Maps 1 chạm (ưu tiên tọa độ GPS nếu có, fallback về địa chỉ văn bản)
    static func openGoogleMaps(latitude: Double?, longitude: Double?, address: String) {
        if let lat = latitude, let lng = longitude {
            let appURLString = "comgooglemaps://?daddr=\(lat),\(lng)&directionsmode=driving"
            if let appURL = URL(string: appURLString), UIApplication.shared.canOpenURL(appURL) {
                UIApplication.shared.open(appURL)
                return
            }
            if let webURL = URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(lat),\(lng)&travelmode=driving") {
                UIApplication.shared.open(webURL)
            }
            return
        }

        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return
        }
        let appURLString = "comgooglemaps://?daddr=\(encoded)&directionsmode=driving"
        if let appURL = URL(string: appURLString), UIApplication.shared.canOpenURL(appURL) {
            UIApplication.shared.open(appURL)
            return
        }
        if let webURL = URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(encoded)&travelmode=driving") {
            UIApplication.shared.open(webURL)
        }
    }

    /// Mở tuyến đường Google Maps nhiều điểm dừng (tối đa 10 điểm — ưu tiên GPS từng khách, fallback địa chỉ văn bản)
    @discardableResult
    static func openGoogleMapsMultiStopRoute(stops: [(latitude: Double?, longitude: Double?, address: String)]) -> Int {
        var resolved: [String] = []
        var seen: Set<String> = []

        for stop in stops {
            let token: String
            if let lat = stop.latitude, let lng = stop.longitude {
                token = "\(lat),\(lng)"
            } else {
                let trimmed = stop.address.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                token = trimmed
            }
            let dedupeKey = token.lowercased()
            if !seen.contains(dedupeKey) {
                seen.insert(dedupeKey)
                resolved.append(token)
            }
            if resolved.count >= 10 { break }
        }

        guard !resolved.isEmpty else { return 0 }
        if resolved.count == 1, let first = stops.first(where: { ($0.latitude != nil && $0.longitude != nil) || !$0.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            openGoogleMaps(latitude: first.latitude, longitude: first.longitude, address: first.address)
            return 1
        }

        var components = URLComponents(string: "https://www.google.com/maps/dir/")
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "api", value: "1"),
            URLQueryItem(name: "destination", value: resolved.last),
            URLQueryItem(name: "travelmode", value: "driving")
        ]
        let waypoints = resolved.dropLast()
        if !waypoints.isEmpty {
            queryItems.append(URLQueryItem(name: "waypoints", value: waypoints.joined(separator: "|")))
        }
        components?.queryItems = queryItems

        if let url = components?.url {
            UIApplication.shared.open(url)
            return resolved.count
        }
        return 0
    }
}
