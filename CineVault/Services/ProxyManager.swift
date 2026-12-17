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
        delegate: URLSessionDelegate? = nil,
        preferRelayOnLegacy: Bool = false
    ) -> URLSession {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = true
        config.httpCookieAcceptPolicy = .always
        config.httpCookieStorage = HTTPCookieStorage.shared

        if enabled, let profile = profile, profile.isValid {
            if preferRelayOnLegacy {
                LocalProxyRelay.shared.configure(enabled: true, profile: profile)
                if let localPort = LocalProxyRelay.shared.ensureRunning() {
                    config.connectionProxyDictionary = [
                        "HTTPEnable": 1,
                        "HTTPProxy": "127.0.0.1",
                        "HTTPPort": Int(localPort),
                        "HTTPSEnable": 1,
                        "HTTPSProxy": "127.0.0.1",
                        "HTTPSPort": Int(localPort)
                    ]
                    return URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
                }
            }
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
        profile: ProxyProfile?,
        useRelay: Bool = true
    ) -> WKWebsiteDataStore {
        LocalProxyRelay.shared.configure(enabled: proxyEnabled, profile: profile)
        if #available(iOS 17.0, *) {
            let store = WKWebsiteDataStore(forIdentifier: storeUUID)
            if proxyEnabled, let profile = profile, profile.isValid {
                if useRelay,
                   let localPort = LocalProxyRelay.shared.ensureRunning(),
                   let nwPort = NWEndpoint.Port(rawValue: localPort) {
                    let localEndpoint = NWEndpoint.hostPort(host: NWEndpoint.Host("127.0.0.1"), port: nwPort)
                    store.proxyConfigurations = [ProxyConfiguration(httpCONNECTProxy: localEndpoint, tlsOptions: nil)]
                } else if let directConfig = buildProxyConfiguration(from: profile) {
                    store.proxyConfigurations = [directConfig]
                }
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

    /// Smart parser for strings pasted like:
    /// - `89.106.0.223:29742:lytran:lytran` (`host:port:user:pass`)
    /// - `user:pass@89.106.0.223:29742`
    /// - `socks5://user:pass@host:port` or `http://host:port`
    /// - `[2001:db8::1]:1080` or `[2001:db8::1]:1080:user:pass`
    /// - `host:port` or `host|port|user|pass`
    static func parseHostInput(_ raw: String) -> (host: String, port: Int?, username: String?, password: String?, protocolType: ProxyProtocolType?) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var detectedProto: ProxyProtocolType?

        let lower = text.lowercased()
        if lower.hasPrefix("socks5://") {
            detectedProto = .socks5
            text = String(text.dropFirst("socks5://".count))
        } else if lower.hasPrefix("socks://") {
            detectedProto = .socks5
            text = String(text.dropFirst("socks://".count))
        } else if lower.hasPrefix("https://") {
            detectedProto = .httpsTLS
            text = String(text.dropFirst("https://".count))
        } else if lower.hasPrefix("http://") {
            detectedProto = .httpConnect
            text = String(text.dropFirst("http://".count))
        }

        // Remove trailing slash if pasted from URL
        while text.hasSuffix("/") {
            text.removeLast()
        }

        var parsedUser: String?
        var parsedPass: String?

        // Format: user:pass@host:port or user:pass@[ipv6]:port
        if let atIdx = text.lastIndex(of: "@") {
            let credPart = String(text[..<atIdx])
            text = String(text[text.index(after: atIdx)...])
            if let colonIdx = credPart.firstIndex(of: ":") {
                parsedUser = String(credPart[..<colonIdx])
                parsedPass = String(credPart[credPart.index(after: colonIdx)...])
            } else if !credPart.isEmpty {
                parsedUser = credPart
            }
        }

        // Format: [2001:db8::1]:1080 or [2001:db8::1]:1080:user:pass
        if text.hasPrefix("[") {
            if let closeBracket = text.firstIndex(of: "]") {
                let ipv6 = String(text[text.index(after: text.startIndex)..<closeBracket])
                let remainder = String(text[text.index(after: closeBracket)...])
                if remainder.hasPrefix(":") {
                    let tailParts = remainder.dropFirst().split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
                    if let first = tailParts.first, let p = Int(first), (1...65535).contains(p) {
                        let u = tailParts.count >= 2 && !tailParts[1].isEmpty ? tailParts[1] : parsedUser
                        let pw = tailParts.count >= 3 ? tailParts[2] : parsedPass
                        return (ipv6, p, u, pw, detectedProto)
                    }
                }
                return (ipv6, nil, parsedUser, parsedPass, detectedProto)
            }
        }

        // Format: pipe-delimited `host|port|user|pass`
        if text.contains("|") {
            let pipeParts = text.split(separator: "|", maxSplits: 3, omittingEmptySubsequences: false).map { String($0).trimmingCharacters(in: .whitespaces) }
            if pipeParts.count >= 2, let p = Int(pipeParts[1]), (1...65535).contains(p) {
                let u = pipeParts.count >= 3 && !pipeParts[2].isEmpty ? pipeParts[2] : parsedUser
                let pw = pipeParts.count >= 4 ? pipeParts[3] : parsedPass
                return (pipeParts[0], p, u, pw, detectedProto)
            }
        }

        // Pure IPv6 without brackets (e.g., 2001:db8::1)
        var addr6 = in6_addr()
        if inet_pton(AF_INET6, text, &addr6) == 1 {
            return (text, nil, parsedUser, parsedPass, detectedProto)
        }

        // Colon-separated formats
        let colonParts = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)

        // Format: host:port:user:pass (e.g., 89.106.0.223:29742:lytran:lytran)
        if colonParts.count >= 4,
           colonParts[0].contains("."),
           let p = Int(colonParts[1]), (1...65535).contains(p) {
            let u = colonParts[2]
            let pw = colonParts[3...].joined(separator: ":")
            return (colonParts[0], p, u, pw, detectedProto)
        }

        // Format: user:pass:host:port
        if colonParts.count == 4,
           colonParts[2].contains("."),
           let p = Int(colonParts[3]), (1...65535).contains(p) {
            return (colonParts[2], p, colonParts[0], colonParts[1], detectedProto)
        }

        // Format: host:port:user
        if colonParts.count == 3,
           colonParts[0].contains("."),
           let p = Int(colonParts[1]), (1...65535).contains(p) {
            return (colonParts[0], p, colonParts[2], parsedPass, detectedProto)
        }

        // Format: host:port
        if colonParts.count == 2,
           let p = Int(colonParts[1]), (1...65535).contains(p) {
            return (colonParts[0], p, parsedUser, parsedPass, detectedProto)
        }

        // Plain IPv6 with 2+ colons that didn't match above
        if colonParts.count >= 3 {
            return (text, nil, parsedUser, parsedPass, detectedProto)
        }

        return (text, nil, parsedUser, parsedPass, detectedProto)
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
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        if let url = response.url,
           let headers = response.allHeaderFields as? [String: String] {
            let cookies = HTTPCookie.cookies(withResponseHeaderFields: headers, for: url)
            for cookie in cookies {
                HTTPCookieStorage.shared.setCookie(cookie)
            }
        }
        var nextReq = request
        if let nextURL = nextReq.url,
           let stored = HTTPCookieStorage.shared.cookies(for: nextURL),
           !stored.isEmpty {
            let cookieFields = HTTPCookie.requestHeaderFields(with: stored)
            for (k, v) in cookieFields {
                nextReq.setValue(v, forHTTPHeaderField: k)
            }
        }
        completionHandler(nextReq)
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
