import Foundation
import Network
import WebKit

struct ProxyCheckResult: Equatable {
    let success: Bool
    let ipAddress: String?
    let country: String?
    let latencyMs: Int?
    let message: String
}

enum ProxyManager {
    /// Builds an iOS 17+ `ProxyConfiguration` for IPv4, IPv6, or hostname proxies.
    @available(iOS 17.0, *)
    static func buildProxyConfiguration(from profile: ProxyProfile?) -> ProxyConfiguration? {
        guard let profile = profile, profile.isValid else { return nil }
        let host = NWEndpoint.Host(profile.sanitizedHost)
        guard let port = NWEndpoint.Port(rawValue: UInt16(profile.port)) else { return nil }
        let endpoint = NWEndpoint.hostPort(host: host, port: port)

        var config: ProxyConfiguration
        switch profile.protocolType {
        case .httpConnect:
            config = ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: nil)
        case .httpsTLS:
            config = ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: NWProtocolTLS.Options())
        case .socks5:
            config = ProxyConfiguration(socksv5Proxy: endpoint)
        }

        let user = profile.username.trimmingCharacters(in: .whitespacesAndNewlines)
        if !user.isEmpty {
            config.applyCredential(username: user, password: profile.password)
        }
        return config
    }

    /// Builds a `connectionProxyDictionary` compatible with iOS 12–16 `URLSessionConfiguration`.
    static func buildConnectionProxyDictionary(from profile: ProxyProfile?) -> [AnyHashable: Any]? {
        guard let profile = profile, profile.isValid else { return nil }
        let host = profile.sanitizedHost
        let port = profile.port
        var dict: [AnyHashable: Any] = [:]

        switch profile.protocolType {
        case .httpConnect, .httpsTLS:
            dict["HTTPEnable"] = 1
            dict["HTTPProxy"] = host
            dict["HTTPPort"] = port
            dict["HTTPSEnable"] = 1
            dict["HTTPSProxy"] = host
            dict["HTTPSPort"] = port
        case .socks5:
            dict["SOCKSEnable"] = 1
            dict["SOCKSProxy"] = host
            dict["SOCKSPort"] = port
        }

        let user = profile.username.trimmingCharacters(in: .whitespacesAndNewlines)
        if !user.isEmpty {
            dict["HTTPUser"] = user
            dict["HTTPPass"] = profile.password
            dict["SOCKSUser"] = user
            dict["SOCKSPassword"] = profile.password
        }
        return dict
    }

    /// Creates a `URLSession` routed exclusively through the in-app proxy (works on iOS 12 through iOS 18+).
    static func makeProxiedURLSession(
        profile: ProxyProfile?,
        enabled: Bool,
        delegate: URLSessionDelegate? = nil
    ) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 25
        config.requestCachePolicy = .reloadIgnoringLocalCacheData

        if enabled, let profile = profile, profile.isValid {
            if #available(iOS 17.0, *), let proxyConfig = buildProxyConfiguration(from: profile) {
                config.proxyConfigurations = [proxyConfig]
            } else if let dict = buildConnectionProxyDictionary(from: profile) {
                config.connectionProxyDictionary = dict
            }
        }
        return URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    /// Creates a `WKWebsiteDataStore` with per-webview proxy applied on iOS 17.0+.
    static func makeWebsiteDataStore(
        storeUUID: UUID,
        proxyEnabled: Bool,
        profile: ProxyProfile?
    ) -> WKWebsiteDataStore {
        if #available(iOS 17.0, *) {
            let store = WKWebsiteDataStore(forIdentifier: storeUUID)
            if proxyEnabled, let proxyConfig = buildProxyConfiguration(from: profile) {
                store.proxyConfigurations = [proxyConfig]
            } else {
                store.proxyConfigurations = []
            }
            return store
        }
        return WKWebsiteDataStore.default()
    }

    static var usesLegacySchemeProxy: Bool {
        if #available(iOS 17.0, *) {
            return false
        }
        return true
    }

    /// Smart parser for strings pasted like `1.2.3.4:8080`, `[2001:db8::1]:1080`, or `user:pass@1.2.3.4:8080`.
    static func parseHostInput(_ raw: String) -> (host: String, port: Int?, username: String?, password: String?) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var parsedUser: String?
        var parsedPass: String?

        if let atIdx = text.lastIndex(of: "@") {
            let credPart = String(text[..<atIdx])
            text = String(text[text.index(after: atIdx)...])
            if let colonIdx = credPart.firstIndex(of: ":") {
                parsedUser = String(credPart[..<colonIdx])
                parsedPass = String(credPart[credPart.index(after: colonIdx)...])
            } else {
                parsedUser = credPart
            }
        }

        if text.hasPrefix("[") {
            if let closeBracket = text.firstIndex(of: "]") {
                let ipv6 = String(text[text.index(after: text.startIndex)..<closeBracket])
                let remainder = String(text[text.index(after: closeBracket)...])
                if remainder.hasPrefix(":"), let p = Int(remainder.dropFirst()), (1...65535).contains(p) {
                    return (ipv6, p, parsedUser, parsedPass)
                }
                return (ipv6, nil, parsedUser, parsedPass)
            }
        }

        let colonCount = text.filter { $0 == ":" }.count
        if colonCount >= 2 {
            return (text, nil, parsedUser, parsedPass)
        }

        if colonCount == 1, let colonIdx = text.firstIndex(of: ":") {
            let hostPart = String(text[..<colonIdx])
            let portStr = String(text[text.index(after: colonIdx)...])
            if let p = Int(portStr), (1...65535).contains(p) {
                return (hostPart, p, parsedUser, parsedPass)
            }
        }

        return (text, nil, parsedUser, parsedPass)
    }

    /// Tests external IP and latency through the configured in-app proxy (iOS 12–18+ compatible).
    static func testProxyConnection(
        profile: ProxyProfile?,
        enabled: Bool,
        completion: @escaping (ProxyCheckResult) -> Void
    ) {
        if enabled && !(profile?.isValid ?? false) {
            DispatchQueue.main.async {
                completion(ProxyCheckResult(
                    success: false,
                    ipAddress: nil,
                    country: nil,
                    latencyMs: nil,
                    message: "Proxy chưa hợp lệ. Hãy kiểm tra Host (IPv4/IPv6) và Port."
                ))
            }
            return
        }

        let authDelegate = ProxyAuthSessionDelegate(profile: profile)
        let session = makeProxiedURLSession(profile: profile, enabled: enabled, delegate: authDelegate)
        let start = Date()

        guard let url = URL(string: "https://ipwho.is/") else {
            DispatchQueue.main.async {
                completion(ProxyCheckResult(success: false, ipAddress: nil, country: nil, latencyMs: nil, message: "URL kiểm tra không hợp lệ."))
            }
            return
        }

        session.dataTask(with: url) { data, response, error in
            let elapsedMs = Int(Date().timeIntervalSince(start) * 1000)

            if let error = error {
                session.invalidateAndCancel()
                DispatchQueue.main.async {
                    completion(ProxyCheckResult(
                        success: false,
                        ipAddress: nil,
                        country: nil,
                        latencyMs: elapsedMs,
                        message: "Không thể kết nối qua Proxy: \(error.localizedDescription)"
                    ))
                }
                return
            }

            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode), let data = data else {
                session.invalidateAndCancel()
                DispatchQueue.main.async {
                    completion(ProxyCheckResult(
                        success: false,
                        ipAddress: nil,
                        country: nil,
                        latencyMs: elapsedMs,
                        message: "Proxy phản hồi mã lỗi HTTP."
                    ))
                }
                return
            }

            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let ip = json["ip"] as? String {
                let country = (json["country"] as? String) ?? (json["country_code"] as? String)
                session.invalidateAndCancel()
                DispatchQueue.main.async {
                    completion(ProxyCheckResult(
                        success: true,
                        ipAddress: ip,
                        country: country,
                        latencyMs: elapsedMs,
                        message: enabled ? "Kết nối Proxy thành công" : "Đang dùng mạng trực tiếp (Proxy tắt)"
                    ))
                }
                return
            }

            // Fallback to api64.ipify.org
            if let fallback = URL(string: "https://api64.ipify.org?format=json") {
                session.dataTask(with: fallback) { fbData, _, _ in
                    session.invalidateAndCancel()
                    if let fbData = fbData,
                       let fbJson = try? JSONSerialization.jsonObject(with: fbData) as? [String: Any],
                       let ip = fbJson["ip"] as? String {
                        DispatchQueue.main.async {
                            completion(ProxyCheckResult(
                                success: true,
                                ipAddress: ip,
                                country: nil,
                                latencyMs: elapsedMs,
                                message: enabled ? "Kết nối Proxy thành công" : "Đang dùng mạng trực tiếp"
                            ))
                        }
                        return
                    }
                    DispatchQueue.main.async {
                        completion(ProxyCheckResult(
                            success: false,
                            ipAddress: nil,
                            country: nil,
                            latencyMs: elapsedMs,
                            message: "Không đọc được thông tin IP trả về."
                        ))
                    }
                }.resume()
            } else {
                session.invalidateAndCancel()
            }
        }.resume()
    }
}

final class ProxyAuthSessionDelegate: NSObject, URLSessionDelegate, URLSessionTaskDelegate {
    private let profile: ProxyProfile?

    init(profile: ProxyProfile?) {
        self.profile = profile
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if challenge.protectionSpace.isProxy(),
           let profile = profile,
           !profile.username.isEmpty {
            let cred = URLCredential(user: profile.username, password: profile.password, persistence: .forSession)
            completionHandler(.useCredential, cred)
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }
}
