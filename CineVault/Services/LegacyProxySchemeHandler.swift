import Foundation
import WebKit

/// In-app WKURLSchemeHandler used on iOS 12.0 – 16.x when Proxy is enabled.
/// Routes `cvhttp://` and `cvhttps://` through a proxied `URLSession` with:
/// - Clean header & redirect handling (avoids `kCFErrorDomainCFNetwork 310`)
/// - Shared `HTTPCookieStorage` + JS cookie sync (prevents repeating cookie banners)
/// - HTML attribute & CSS `url(...)` rewriting without corrupting `<script>` bodies
/// - Permissive CORS headers so webfont icons & thumbnails load cleanly
final class LegacyProxySchemeHandler: NSObject, WKURLSchemeHandler {
    static let httpScheme = "cvhttp"
    static let httpsScheme = "cvhttps"

    private let lock = NSLock()
    private var activeTasks: [ObjectIdentifier: URLSessionDataTask] = [:]
    private var cancelledTasks: Set<ObjectIdentifier> = []
    private let session: URLSession
    private let authDelegate: ProxyAuthSessionDelegate

    private static let attrURLRegex = try? NSRegularExpression(
        pattern: #"(?i)\b(href|src|data-src|data-original|data-lazy-src|data-bg|poster|action)\s*=\s*(["'])(https?://|//)"#,
        options: []
    )
    private static let cssURLRegex = try? NSRegularExpression(
        pattern: #"(?i)url\(\s*(["']?)(https?://|//)"#,
        options: []
    )

    init(profile: ProxyProfile?, enabled: Bool, useRelay: Bool) {
        let delegate = ProxyAuthSessionDelegate(profile: profile)
        self.authDelegate = delegate
        self.session = ProxyManager.makeProxiedURLSession(
            profile: profile,
            enabled: enabled,
            delegate: delegate,
            preferRelayOnLegacy: useRelay
        )
        super.init()
    }

    deinit {
        session.invalidateAndCancel()
    }

    static func rewriteToCustomScheme(_ url: URL) -> URL {
        guard var comp = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return url }
        if comp.scheme?.lowercased() == "http" {
            comp.scheme = httpScheme
        } else if comp.scheme?.lowercased() == "https" {
            comp.scheme = httpsScheme
        }
        return comp.url ?? url
    }

    static func restoreOriginalScheme(_ url: URL) -> URL {
        guard var comp = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return url }
        if comp.scheme?.lowercased() == httpScheme {
            comp.scheme = "http"
        } else if comp.scheme?.lowercased() == httpsScheme {
            comp.scheme = "https"
        }
        return comp.url ?? url
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let reqURL = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(NSError(domain: "CineVaultProxy", code: -1, userInfo: nil))
            return
        }

        let targetURL = Self.restoreOriginalScheme(reqURL)

        // Respond immediately to CORS preflight requests on custom scheme
        if urlSchemeTask.request.httpMethod?.uppercased() == "OPTIONS" {
            let headers = [
                "Access-Control-Allow-Origin": "*",
                "Access-Control-Allow-Methods": "GET, POST, PUT, DELETE, OPTIONS, HEAD",
                "Access-Control-Allow-Headers": "*",
                "Access-Control-Max-Age": "86400"
            ]
            if let resp = HTTPURLResponse(url: reqURL, statusCode: 204, httpVersion: "HTTP/1.1", headerFields: headers) {
                urlSchemeTask.didReceive(resp)
                urlSchemeTask.didFinish()
                return
            }
        }

        var request = URLRequest(url: targetURL)
        request.httpMethod = urlSchemeTask.request.httpMethod ?? "GET"
        request.httpBody = urlSchemeTask.request.httpBody

        // Sanitize headers coming from WKWebView (strip Host, restore https:// in Origin/Referer)
        var cleanedHeaders: [String: String] = [:]
        if let rawHeaders = urlSchemeTask.request.allHTTPHeaderFields {
            for (k, v) in rawHeaders {
                let lowerKey = k.lowercased()
                if lowerKey == "host" || lowerKey == "content-length" {
                    continue
                }
                if lowerKey == "referer" || lowerKey == "origin" {
                    let fixed = v
                        .replacingOccurrences(of: "\(Self.httpsScheme)://", with: "https://")
                        .replacingOccurrences(of: "\(Self.httpScheme)://", with: "http://")
                    cleanedHeaders[k] = fixed
                } else {
                    cleanedHeaders[k] = v
                }
            }
        }

        // Attach stored cookies for this target URL
        if let storedCookies = HTTPCookieStorage.shared.cookies(for: targetURL), !storedCookies.isEmpty {
            let cookieHeader = HTTPCookie.requestHeaderFields(with: storedCookies)
            for (ck, cv) in cookieHeader {
                if let existing = cleanedHeaders[ck], !existing.isEmpty {
                    cleanedHeaders[ck] = "\(existing); \(cv)"
                } else {
                    cleanedHeaders[ck] = cv
                }
            }
        }

        request.allHTTPHeaderFields = cleanedHeaders

        let taskKey = ObjectIdentifier(urlSchemeTask)
        let dataTask = session.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self else { return }

            self.lock.lock()
            let isCancelled = self.cancelledTasks.contains(taskKey)
            self.activeTasks.removeValue(forKey: taskKey)
            self.cancelledTasks.remove(taskKey)
            self.lock.unlock()

            if isCancelled { return }

            if let error = error {
                urlSchemeTask.didFailWithError(error)
                return
            }

            guard let response = response else {
                urlSchemeTask.didFailWithError(NSError(domain: "CineVaultProxy", code: -2, userInfo: nil))
                return
            }

            guard let httpResp = response as? HTTPURLResponse else {
                urlSchemeTask.didReceive(response)
                if let data = data { urlSchemeTask.didReceive(data) }
                urlSchemeTask.didFinish()
                return
            }

            // Persist any Set-Cookie headers from upstream response
            let finalRealURL = httpResp.url ?? targetURL
            if let rawRespHeaders = httpResp.allHeaderFields as? [String: String] {
                let cookies = HTTPCookie.cookies(withResponseHeaderFields: rawRespHeaders, for: finalRealURL)
                for cookie in cookies {
                    HTTPCookieStorage.shared.setCookie(cookie)
                }
            }

            // Build CORS-friendly headers for WKWebView custom scheme
            var respHeaders: [String: String] = [:]
            for (k, v) in httpResp.allHeaderFields {
                if let ks = k as? String, let vs = v as? String {
                    let lk = ks.lowercased()
                    // Avoid stale content-length mismatch if we rewrite HTML/CSS
                    if lk == "content-length" || lk == "content-encoding" || lk == "content-security-policy" || lk == "x-frame-options" {
                        continue
                    }
                    respHeaders[ks] = vs
                }
            }
            respHeaders["Access-Control-Allow-Origin"] = "*"
            respHeaders["Access-Control-Allow-Methods"] = "GET, POST, PUT, DELETE, OPTIONS, HEAD"
            respHeaders["Access-Control-Allow-Headers"] = "*"

            let mime = (httpResp.mimeType ?? "").lowercased()
            let defaultScheme = (finalRealURL.scheme?.lowercased() == "http") ? Self.httpScheme : Self.httpsScheme
            var outData = data ?? Data()

            if mime.contains("text/html"),
               let html = String(data: outData, encoding: .utf8) ?? String(data: outData, encoding: .isoLatin1) {
                let rewritten = Self.rewriteHTMLSafely(html, baseOriginalURL: finalRealURL, defaultScheme: defaultScheme)
                if let encoded = rewritten.data(using: .utf8) {
                    outData = encoded
                    respHeaders["Content-Type"] = "text/html; charset=utf-8"
                }
            } else if mime.contains("text/css"),
                      let css = String(data: outData, encoding: .utf8) {
                let rewritten = Self.rewriteCSSURLs(css, defaultScheme: defaultScheme)
                if let encoded = rewritten.data(using: .utf8) {
                    outData = encoded
                }
            }

            respHeaders["Content-Length"] = "\(outData.count)"

            let adjustedResponse = HTTPURLResponse(
                url: reqURL,
                statusCode: httpResp.statusCode,
                httpVersion: "HTTP/1.1",
                headerFields: respHeaders
            ) ?? response

            urlSchemeTask.didReceive(adjustedResponse)
            if !outData.isEmpty {
                urlSchemeTask.didReceive(outData)
            }
            urlSchemeTask.didFinish()
        }

        lock.lock()
        activeTasks[taskKey] = dataTask
        lock.unlock()
        dataTask.resume()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        let taskKey = ObjectIdentifier(urlSchemeTask)
        lock.lock()
        cancelledTasks.insert(taskKey)
        let task = activeTasks.removeValue(forKey: taskKey)
        lock.unlock()
        task?.cancel()
    }

    // MARK: - Safe Rewriting (Leaves <script> code untouched)
    private static func rewriteHTMLSafely(_ html: String, baseOriginalURL: URL, defaultScheme: String) -> String {
        var result = html

        // 1. Rewrite HTML URL attributes (href, src, data-src, poster, action, etc.)
        if let regex = attrURLRegex {
            let ns = result as NSString
            let matches = regex.matches(in: result, options: [], range: NSRange(location: 0, length: ns.length))
            if !matches.isEmpty {
                let mutable = NSMutableString(string: result)
                for match in matches.reversed() {
                    let attr = ns.substring(with: match.range(at: 1))
                    let quote = ns.substring(with: match.range(at: 2))
                    let schemePart = ns.substring(with: match.range(at: 3)).lowercased()
                    let targetScheme: String
                    if schemePart == "http://" {
                        targetScheme = "\(httpScheme)://"
                    } else if schemePart == "https://" {
                        targetScheme = "\(httpsScheme)://"
                    } else {
                        targetScheme = "\(defaultScheme)://"
                    }
                    mutable.replaceCharacters(in: match.range, with: "\(attr)=\(quote)\(targetScheme)")
                }
                result = mutable as String
            }
        }

        // 2. Rewrite CSS url(...) references
        result = rewriteCSSURLs(result, defaultScheme: defaultScheme)

        // 3. Inject <base> tag matching final redirected host so relative paths & thumbnails resolve properly
        let customBaseURL = rewriteToCustomScheme(baseOriginalURL).absoluteString
        let baseTag = "<base href=\"\(customBaseURL)\">"
        if let headRange = result.range(of: "<head>", options: .caseInsensitive) {
            result.insert(contentsOf: baseTag, at: headRange.upperBound)
        } else if let htmlRange = result.range(of: "<html", options: .caseInsensitive),
                  let closeTag = result[htmlRange.upperBound...].firstIndex(of: ">") {
            let insertIdx = result.index(after: closeTag)
            result.insert(contentsOf: "<head>\(baseTag)</head>", at: insertIdx)
        }

        return result
    }

    private static func rewriteCSSURLs(_ text: String, defaultScheme: String) -> String {
        guard let regex = cssURLRegex else { return text }
        let ns = text as NSString
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return text }
        let mutable = NSMutableString(string: text)
        for match in matches.reversed() {
            let quote = ns.substring(with: match.range(at: 1))
            let schemePart = ns.substring(with: match.range(at: 2)).lowercased()
            let targetScheme: String
            if schemePart == "http://" {
                targetScheme = "\(httpScheme)://"
            } else if schemePart == "https://" {
                targetScheme = "\(httpsScheme)://"
            } else {
                targetScheme = "\(defaultScheme)://"
            }
            mutable.replaceCharacters(in: match.range, with: "url(\(quote)\(targetScheme)")
        }
        return mutable as String
    }
}
