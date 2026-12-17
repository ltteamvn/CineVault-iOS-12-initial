import Foundation
import WebKit

/// In-app WKURLSchemeHandler used on iOS 12.0 – 16.x when Proxy is enabled.
/// Streams video/media/images byte-by-byte in real time via `URLSessionDataDelegate`
/// (zero full-file buffering delay when pressing Play) and safely rewrites HTML/CSS attributes.
final class LegacyProxySchemeHandler: NSObject, WKURLSchemeHandler, URLSessionDataDelegate, URLSessionTaskDelegate {
    static let httpScheme = "cvhttp"
    static let httpsScheme = "cvhttps"

    private final class TaskContext {
        let schemeTask: WKURLSchemeTask
        let schemeTaskID: ObjectIdentifier
        let reqURL: URL
        let targetURL: URL
        var dataTask: URLSessionDataTask?
        var httpResponse: HTTPURLResponse?
        var isTextToRewrite: Bool = false
        var textBuffer = Data()
        var cancelled: Bool = false

        init(schemeTask: WKURLSchemeTask, reqURL: URL, targetURL: URL) {
            self.schemeTask = schemeTask
            self.schemeTaskID = ObjectIdentifier(schemeTask)
            self.reqURL = reqURL
            self.targetURL = targetURL
        }
    }

    private let lock = NSLock()
    private var contextsByDataTaskID: [Int: TaskContext] = [:]
    private var contextsBySchemeTaskID: [ObjectIdentifier: TaskContext] = [:]
    private let profile: ProxyProfile?
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 0 // allow long video streams
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = true
        config.httpCookieAcceptPolicy = .always
        config.httpCookieStorage = HTTPCookieStorage.shared

        if enabled, let profile = profile, profile.isValid {
            if useRelay {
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
                    return URLSession(configuration: config, delegate: self, delegateQueue: nil)
                }
            }
            if #available(iOS 17.0, *), let proxyConfig = ProxyManager.buildProxyConfiguration(from: profile) {
                config.proxyConfigurations = [proxyConfig]
            } else if let dict = ProxyManager.buildConnectionProxyDictionary(from: profile) {
                config.connectionProxyDictionary = dict
            }
        }
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()
    private let enabled: Bool
    private let useRelay: Bool

    private static let attrURLRegex = try? NSRegularExpression(
        pattern: #"(?i)\b(href|src|data-src|data-original|data-lazy-src|data-bg|poster|action)\s*=\s*(["'])(https?://|//)"#,
        options: []
    )
    private static let cssURLRegex = try? NSRegularExpression(
        pattern: #"(?i)url\(\s*(["']?)(https?://|//)"#,
        options: []
    )

    init(profile: ProxyProfile?, enabled: Bool, useRelay: Bool) {
        self.profile = profile
        self.enabled = enabled
        self.useRelay = useRelay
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

    // MARK: - WKURLSchemeHandler
    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let reqURL = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(NSError(domain: "CineVaultProxy", code: -1, userInfo: nil))
            return
        }

        let targetURL = Self.restoreOriginalScheme(reqURL)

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

        var cleanedHeaders: [String: String] = [:]
        if let rawHeaders = urlSchemeTask.request.allHTTPHeaderFields {
            for (k, v) in rawHeaders {
                let lowerKey = k.lowercased()
                if lowerKey == "host" || lowerKey == "content-length" { continue }
                if lowerKey == "referer" || lowerKey == "origin" {
                    cleanedHeaders[k] = v
                        .replacingOccurrences(of: "\(Self.httpsScheme)://", with: "https://")
                        .replacingOccurrences(of: "\(Self.httpScheme)://", with: "http://")
                } else {
                    cleanedHeaders[k] = v
                }
            }
        }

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

        let ctx = TaskContext(schemeTask: urlSchemeTask, reqURL: reqURL, targetURL: targetURL)
        let dataTask = session.dataTask(with: request)
        ctx.dataTask = dataTask

        lock.lock()
        contextsByDataTaskID[dataTask.taskIdentifier] = ctx
        contextsBySchemeTaskID[ctx.schemeTaskID] = ctx
        lock.unlock()

        dataTask.resume()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        let key = ObjectIdentifier(urlSchemeTask)
        lock.lock()
        let ctx = contextsBySchemeTaskID.removeValue(forKey: key)
        if let ctx = ctx {
            ctx.cancelled = true
            if let id = ctx.dataTask?.taskIdentifier {
                contextsByDataTaskID.removeValue(forKey: id)
            }
        }
        lock.unlock()
        ctx?.dataTask?.cancel()
    }

    // MARK: - URLSessionDataDelegate (Real-time Streaming!)
    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        lock.lock()
        guard let ctx = contextsByDataTaskID[dataTask.taskIdentifier], !ctx.cancelled else {
            lock.unlock()
            completionHandler(.cancel)
            return
        }

        guard let httpResp = response as? HTTPURLResponse else {
            lock.unlock()
            ctx.schemeTask.didReceive(response)
            completionHandler(.allow)
            return
        }

        ctx.httpResponse = httpResp
        let finalRealURL = httpResp.url ?? ctx.targetURL
        if let rawRespHeaders = httpResp.allHeaderFields as? [String: String] {
            let cookies = HTTPCookie.cookies(withResponseHeaderFields: rawRespHeaders, for: finalRealURL)
            for cookie in cookies {
                HTTPCookieStorage.shared.setCookie(cookie)
            }
        }

        let mime = (httpResp.mimeType ?? "").lowercased()
        let isText = mime.contains("text/html") || mime.contains("text/css")
        ctx.isTextToRewrite = isText

        if isText {
            // Buffer HTML/CSS so we can safely rewrite attribute URLs before delivering
            lock.unlock()
            completionHandler(.allow)
            return
        }

        // For video (.mp4, .m3u8, .ts), images, fonts, JS, binary: deliver response header IMMEDIATELY!
        var respHeaders: [String: String] = [:]
        for (k, v) in httpResp.allHeaderFields {
            if let ks = k as? String, let vs = v as? String {
                let lk = ks.lowercased()
                if lk == "content-security-policy" || lk == "x-frame-options" { continue }
                respHeaders[ks] = vs
            }
        }
        respHeaders["Access-Control-Allow-Origin"] = "*"
        respHeaders["Access-Control-Allow-Methods"] = "GET, POST, PUT, DELETE, OPTIONS, HEAD"
        respHeaders["Access-Control-Allow-Headers"] = "*"

        let adjusted = HTTPURLResponse(
            url: ctx.reqURL,
            statusCode: httpResp.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: respHeaders
        ) ?? httpResp

        lock.unlock()
        ctx.schemeTask.didReceive(adjusted)
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        guard let ctx = contextsByDataTaskID[dataTask.taskIdentifier], !ctx.cancelled else {
            lock.unlock()
            return
        }

        if ctx.isTextToRewrite {
            if ctx.textBuffer.count < 8 * 1024 * 1024 {
                ctx.textBuffer.append(data)
            }
            lock.unlock()
            return
        }

        lock.unlock()
        // Stream video/image/media bytes immediately without buffering!
        ctx.schemeTask.didReceive(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        guard let ctx = contextsByDataTaskID.removeValue(forKey: task.taskIdentifier) else {
            lock.unlock()
            return
        }
        contextsBySchemeTaskID.removeValue(forKey: ctx.schemeTaskID)
        let wasCancelled = ctx.cancelled
        lock.unlock()

        if wasCancelled { return }

        if let error = error {
            ctx.schemeTask.didFailWithError(error)
            return
        }

        if ctx.isTextToRewrite, let httpResp = ctx.httpResponse {
            let finalRealURL = httpResp.url ?? ctx.targetURL
            let mime = (httpResp.mimeType ?? "").lowercased()
            let defaultScheme = (finalRealURL.scheme?.lowercased() == "http") ? Self.httpScheme : Self.httpsScheme
            var outData = ctx.textBuffer

            var respHeaders: [String: String] = [:]
            for (k, v) in httpResp.allHeaderFields {
                if let ks = k as? String, let vs = v as? String {
                    let lk = ks.lowercased()
                    if lk == "content-length" || lk == "content-encoding" || lk == "content-security-policy" || lk == "x-frame-options" {
                        continue
                    }
                    respHeaders[ks] = vs
                }
            }
            respHeaders["Access-Control-Allow-Origin"] = "*"
            respHeaders["Access-Control-Allow-Methods"] = "GET, POST, PUT, DELETE, OPTIONS, HEAD"
            respHeaders["Access-Control-Allow-Headers"] = "*"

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
            let adjusted = HTTPURLResponse(
                url: ctx.reqURL,
                statusCode: httpResp.statusCode,
                httpVersion: "HTTP/1.1",
                headerFields: respHeaders
            ) ?? httpResp

            ctx.schemeTask.didReceive(adjusted)
            if !outData.isEmpty {
                ctx.schemeTask.didReceive(outData)
            }
        }

        ctx.schemeTask.didFinish()
    }

    // MARK: - URLSessionTaskDelegate (Redirects & Proxy Auth)
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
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
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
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

    // MARK: - Safe Rewriting
    private static func rewriteHTMLSafely(_ html: String, baseOriginalURL: URL, defaultScheme: String) -> String {
        var result = html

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

        result = rewriteCSSURLs(result, defaultScheme: defaultScheme)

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
