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
}
