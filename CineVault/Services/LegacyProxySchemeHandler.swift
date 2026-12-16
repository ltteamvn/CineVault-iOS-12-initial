import Foundation
import WebKit

/// In-app WKURLSchemeHandler used on iOS 12.0 – 16.x when Proxy is enabled,
/// routing `cvhttp://` and `cvhttps://` requests through a proxied `URLSession`
/// without altering any device-wide VPN or Wi-Fi proxy settings.
final class LegacyProxySchemeHandler: NSObject, WKURLSchemeHandler {
    static let httpScheme = "cvhttp"
    static let httpsScheme = "cvhttps"

    private let lock = NSLock()
    private var activeTasks: [ObjectIdentifier: URLSessionDataTask] = [:]
    private var cancelledTasks: Set<ObjectIdentifier> = []
    private var session: URLSession
    private var authDelegate: ProxyAuthSessionDelegate

    init(profile: ProxyProfile?, enabled: Bool) {
        let delegate = ProxyAuthSessionDelegate(profile: profile)
        self.authDelegate = delegate
        self.session = ProxyManager.makeProxiedURLSession(
            profile: profile,
            enabled: enabled,
            delegate: delegate,
            preferRelayOnLegacy: true
        )
        super.init()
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
        var request = URLRequest(url: targetURL)
        request.httpMethod = urlSchemeTask.request.httpMethod ?? "GET"
        request.allHTTPHeaderFields = urlSchemeTask.request.allHTTPHeaderFields
        request.httpBody = urlSchemeTask.request.httpBody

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

            // Rewrite HTML links & references to custom scheme so sub-resources route through the proxy too
            if let httpResp = response as? HTTPURLResponse,
               let mime = httpResp.mimeType?.lowercased(),
               mime.contains("text/html"),
               let rawData = data,
               let html = String(data: rawData, encoding: .utf8) {
                let rewritten = html
                    .replacingOccurrences(of: "https://", with: "\(Self.httpsScheme)://")
                    .replacingOccurrences(of: "http://", with: "\(Self.httpScheme)://")
                let modifiedData = rewritten.data(using: .utf8) ?? rawData
                let adjustedResponse = HTTPURLResponse(
                    url: reqURL,
                    statusCode: httpResp.statusCode,
                    httpVersion: "HTTP/1.1",
                    headerFields: httpResp.allHeaderFields as? [String: String]
                ) ?? response
                urlSchemeTask.didReceive(adjustedResponse)
                urlSchemeTask.didReceive(modifiedData)
                urlSchemeTask.didFinish()
                return
            }

            urlSchemeTask.didReceive(response)
            if let data = data {
                urlSchemeTask.didReceive(data)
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
}
