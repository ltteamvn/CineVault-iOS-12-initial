import Foundation
import UIKit
import Darwin

enum ProxyProtocolType: String, Codable, CaseIterable {
    case httpConnect = "HTTP / HTTPS"
    case httpsTLS = "HTTPS (TLS)"
    case socks5 = "SOCKS5"
}

struct ProxyProfile: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var host: String
    var port: Int
    var protocolType: ProxyProtocolType
    var username: String = ""
    var password: String = ""

    /// Strips square brackets around IPv6 addresses like `[2001:db8::1]` and trims whitespace.
    var sanitizedHost: String {
        var trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("[") && trimmed.hasSuffix("]") {
            trimmed = String(trimmed.dropFirst().dropLast())
        }
        return trimmed
    }

    var isValid: Bool {
        !sanitizedHost.isEmpty && (1...65535).contains(port)
    }

    var ipVersionLabel: String {
        let clean = sanitizedHost
        var addr4 = in_addr()
        if inet_pton(AF_INET, clean, &addr4) == 1 {
            return "IPv4"
        }
        var addr6 = in6_addr()
        if inet_pton(AF_INET6, clean, &addr6) == 1 {
            return "IPv6"
        }
        return clean.isEmpty ? "Chưa cấu hình" : "Host"
    }

    var maskedEndpointSummary: String {
        let ver = ipVersionLabel
        guard isValid else { return "Chưa cấu hình" }
        return "\(protocolType.rawValue) • \(ver) :\(port)"
    }
}

struct FavoriteSite: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var subtitle: String
    var urlString: String
    var iconSymbol: String
    var accentHex: String

    var normalizedURL: URL? {
        var raw = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        raw = raw.replacingOccurrences(of: " ", with: "")
        guard !raw.isEmpty else { return nil }
        let lower = raw.lowercased()
        if lower.hasPrefix("http://") {
            let rest = String(raw.dropFirst("http://".count))
            return URL(string: "http://\(rest)")
        }
        if lower.hasPrefix("https://") {
            let rest = String(raw.dropFirst("https://".count))
            return URL(string: "https://\(rest)")
        }
        if !raw.contains(".") {
            return URL(string: "https://\(raw).com")
        }
        return URL(string: "https://\(raw)")
    }

    var accentColor: UIColor {
        UIColor(hex: accentHex) ?? UIColor(red: 0.15, green: 0.65, blue: 0.95, alpha: 1.0)
    }
}

enum OrientationMode: String, Codable, CaseIterable {
    case auto = "Tự động"
    case portrait = "Dọc"
    case landscape = "Ngang"

    var symbolName: String {
        switch self {
        case .auto: return "rectangle.2.swap"
        case .portrait: return "iphone"
        case .landscape: return "iphone.landscape"
        }
    }
}

struct PlaybackSnapshot: Codable, Equatable {
    var urlString: String
    var pageTitle: String
    var shortcutTitle: String
    var currentTime: Double
    var duration: Double
    var videoSrc: String?
    var updatedAt: Date

    var formattedProgress: String {
        let cur = TimeFormatter.format(seconds: currentTime)
        if duration > 0 && duration.isFinite {
            return "\(cur) / \(TimeFormatter.format(seconds: duration))"
        }
        return cur
    }

    var progressRatio: Float {
        guard duration > 0, duration.isFinite, currentTime >= 0 else { return 0 }
        return Float(min(max(currentTime / duration, 0), 1))
    }
}

struct BrowserTab: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var shortcutID: UUID?
    var title: String
    var currentURLString: String
    var accentHex: String = "#0EA5E9"
    var iconSymbol: String = "play.rectangle.fill"
    var lastVideoTime: Double = 0
    var videoDuration: Double = 0
    var lastVideoSrc: String?
    var createdAt: Date = Date()
    var lastActiveAt: Date = Date()

    var accentColor: UIColor {
        UIColor(hex: accentHex) ?? UIColor(red: 0.05, green: 0.65, blue: 0.91, alpha: 1.0)
    }

    var formattedResumeTime: String? {
        guard lastVideoTime >= 2 else { return nil }
        return TimeFormatter.format(seconds: lastVideoTime)
    }
}

enum TimeFormatter {
    static func format(seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "00:00" }
        let total = Int(seconds.rounded(.down))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}

extension UIColor {
    convenience init?(hex: String) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        }
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else {
            return nil
        }
        let r = CGFloat((value >> 16) & 0xFF) / 255.0
        let g = CGFloat((value >> 8) & 0xFF) / 255.0
        let b = CGFloat(value & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: 1.0)
    }

    static var cvBackground: UIColor { UIColor(red: 0.031, green: 0.043, blue: 0.071, alpha: 1.0) }
    static var cvCard: UIColor { UIColor(red: 0.075, green: 0.098, blue: 0.149, alpha: 1.0) }
    static var cvElevated: UIColor { UIColor(red: 0.102, green: 0.133, blue: 0.200, alpha: 1.0) }
    static var cvCyan: UIColor { UIColor(red: 0.055, green: 0.788, blue: 0.933, alpha: 1.0) }
    static var cvEmerald: UIColor { UIColor(red: 0.063, green: 0.800, blue: 0.545, alpha: 1.0) }
    static var cvOrange: UIColor { UIColor(red: 0.980, green: 0.600, blue: 0.120, alpha: 1.0) }
    static var cvRed: UIColor { UIColor(red: 0.937, green: 0.267, blue: 0.267, alpha: 1.0) }
}
