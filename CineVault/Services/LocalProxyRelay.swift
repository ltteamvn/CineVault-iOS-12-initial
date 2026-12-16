import Foundation
import Network

/// In-app loopback HTTP/CONNECT -> Upstream Proxy (HTTP/HTTPS/SOCKS5) relay.
/// Runs strictly on `127.0.0.1` inside the app process so WKWebView never hits
/// `kCFErrorDomainCFNetwork 310` (`407 Proxy Auth` / `CONNECT` failures) while keeping
/// device-wide network settings untouched.
final class LocalProxyRelay {
    static let shared = LocalProxyRelay()

    private let queue = DispatchQueue(label: "com.lytran.cinevault.proxyrelay", qos: .userInitiated)
    private var listener: NWListener?
    private(set) var localPort: UInt16?
    private var currentProfile: ProxyProfile?
    private var isEnabled: Bool = false
    private var activeSessions: [ObjectIdentifier: RelayTunnelSession] = [:]

    private init() {}

    func configure(enabled: Bool, profile: ProxyProfile?) {
        queue.sync {
            self.isEnabled = enabled
            self.currentProfile = profile
        }
        if enabled, let profile = profile, profile.isValid {
            _ = ensureRunning()
        }
    }

    @discardableResult
    func ensureRunning() -> UInt16? {
        if let port = queue.sync(execute: { self.localPort }), listener != nil {
            return port
        }

        let sem = DispatchSemaphore(value: 0)
        var boundPort: UInt16?

        queue.async {
            if let existing = self.localPort, self.listener != nil {
                boundPort = existing
                sem.signal()
                return
            }

            do {
                let params = NWParameters.tcp
                params.acceptLocalOnly = true
                let newListener = try NWListener(using: params, on: .any)

                newListener.stateUpdateHandler = { [weak self] state in
                    guard let self = self else { return }
                    switch state {
                    case .ready:
                        if let port = newListener.port?.rawValue {
                            self.localPort = port
                            boundPort = port
                        }
                        sem.signal()
                    case .failed, .cancelled:
                        self.localPort = nil
                        self.listener = nil
                        sem.signal()
                    default:
                        break
                    }
                }

                newListener.newConnectionHandler = { [weak self] clientConn in
                    guard let self = self else {
                        clientConn.cancel()
                        return
                    }
                    let profile = self.currentProfile
                    let enabled = self.isEnabled
                    let session = RelayTunnelSession(
                        client: clientConn,
                        profile: profile,
                        enabled: enabled,
                        queue: self.queue
                    )
                    let key = ObjectIdentifier(session)
                    self.activeSessions[key] = session
                    session.onClosed = { [weak self] in
                        self?.activeSessions.removeValue(forKey: key)
                    }
                    session.start()
                }

                self.listener = newListener
                newListener.start(queue: self.queue)
            } catch {
                self.localPort = nil
                self.listener = nil
                sem.signal()
            }
        }

        _ = sem.wait(timeout: .now() + 1.0)
        return boundPort ?? queue.sync(execute: { self.localPort })
    }
}

private final class RelayTunnelSession {
    private let client: NWConnection
    private var upstream: NWConnection?
    private let profile: ProxyProfile?
    private let enabled: Bool
    private let queue: DispatchQueue

    private var clientBuffer = Data()
    private var upstreamBuffer = Data()
    private var closed = false
    var onClosed: (() -> Void)?

    init(client: NWConnection, profile: ProxyProfile?, enabled: Bool, queue: DispatchQueue) {
        self.client = client
        self.profile = profile
        self.enabled = enabled
        self.queue = queue
    }

    func start() {
        client.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.readInitialClientHeader()
            case .failed, .cancelled:
                self?.closeAll()
            default:
                break
            }
        }
        client.start(queue: queue)
    }

    private func readInitialClientHeader() {
        client.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, isComplete, error in
            guard let self = self, !self.closed else { return }
            if let data = data, !data.isEmpty {
                self.clientBuffer.append(data)
            }

            let delimiter = Data([0x0D, 0x0A, 0x0D, 0x0A])
            if let range = self.clientBuffer.range(of: delimiter) {
                let headerData = self.clientBuffer.subdata(in: 0..<range.lowerBound)
                let extraData = self.clientBuffer.subdata(in: range.upperBound..<self.clientBuffer.count)
                self.clientBuffer.removeAll(keepingCapacity: false)
                self.handleHTTPHeader(headerData: headerData, extraClientData: extraData)
                return
            }

            if isComplete || error != nil || self.clientBuffer.count > 65536 {
                self.closeAll()
                return
            }

            self.readInitialClientHeader()
        }
    }

    private func handleHTTPHeader(headerData: Data, extraClientData: Data) {
        guard let headerText = String(data: headerData, encoding: .utf8) ?? String(data: headerData, encoding: .ascii),
              enabled,
              let profile = profile,
              profile.isValid,
              let proxyPort = NWEndpoint.Port(rawValue: UInt16(profile.port)) else {
            sendClientErrorAndClose("HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n")
            return
        }

        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            closeAll()
            return
        }

        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard parts.count >= 2 else {
            closeAll()
            return
        }

        let method = parts[0].uppercased()
        let target = parts[1]

        let upstreamParams: NWParameters = (profile.protocolType == .httpsTLS) ? .tls : .tcp
        let upstreamConn = NWConnection(
            to: .hostPort(host: NWEndpoint.Host(profile.sanitizedHost), port: proxyPort),
            using: upstreamParams
        )
        self.upstream = upstreamConn

        upstreamConn.stateUpdateHandler = { [weak self] state in
            guard let self = self, !self.closed else { return }
            switch state {
            case .ready:
                if method == "CONNECT" {
                    self.performConnectTunnel(target: target, extraClientData: extraClientData, profile: profile)
                } else {
                    self.performPlainHTTPForward(requestLine: requestLine, headerLines: Array(lines.dropFirst()), target: target, extraClientData: extraClientData, profile: profile)
                }
            case .failed, .cancelled:
                self.sendClientErrorAndClose("HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n")
            default:
                break
            }
        }
        upstreamConn.start(queue: queue)
    }

    // MARK: - HTTPS CONNECT Tunnel
    private func performConnectTunnel(target: String, extraClientData: Data, profile: ProxyProfile) {
        switch profile.protocolType {
        case .httpConnect, .httpsTLS:
            var connectReq = "CONNECT \(target) HTTP/1.1\r\nHost: \(target)\r\n"
            if let authHeader = basicProxyAuthHeader(profile: profile) {
                connectReq += "\(authHeader)\r\n"
            }
            connectReq += "Proxy-Connection: keep-alive\r\n\r\n"

            guard let reqData = connectReq.data(using: .utf8), let up = upstream else {
                closeAll()
                return
            }

            up.send(content: reqData, completion: .contentProcessed { [weak self] err in
                if err != nil {
                    self?.closeAll()
                    return
                }
                self?.readUpstreamConnectResponse(extraClientData: extraClientData)
            })

        case .socks5:
            let parsed = splitHostPort(target, defaultPort: 443)
            performSOCKS5Handshake(host: parsed.host, port: parsed.port, profile: profile) { [weak self] ok in
                guard let self = self, ok else {
                    self?.sendClientErrorAndClose("HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n")
                    return
                }
                self.sendConnectEstablishedAndStartPipe(initialUpstreamExtra: Data(), extraClientData: extraClientData)
            }
        }
    }

    private func readUpstreamConnectResponse(extraClientData: Data) {
        guard let up = upstream, !closed else { return }
        up.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, isComplete, error in
            guard let self = self, !self.closed else { return }
            if let data = data, !data.isEmpty {
                self.upstreamBuffer.append(data)
            }

            let delimiter = Data([0x0D, 0x0A, 0x0D, 0x0A])
            if let range = self.upstreamBuffer.range(of: delimiter) {
                let respHeaderData = self.upstreamBuffer.subdata(in: 0..<range.lowerBound)
                let respExtra = self.upstreamBuffer.subdata(in: range.upperBound..<self.upstreamBuffer.count)
                self.upstreamBuffer.removeAll(keepingCapacity: false)

                let respHeaderStr = String(data: respHeaderData, encoding: .utf8) ?? ""
                let firstLine = respHeaderStr.components(separatedBy: "\r\n").first ?? ""
                if firstLine.contains(" 200 ") || firstLine.hasSuffix(" 200") {
                    self.sendConnectEstablishedAndStartPipe(initialUpstreamExtra: respExtra, extraClientData: extraClientData)
                } else {
                    self.sendClientErrorAndClose("HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n")
                }
                return
            }

            if isComplete || error != nil || self.upstreamBuffer.count > 32768 {
                self.closeAll()
                return
            }
            self.readUpstreamConnectResponse(extraClientData: extraClientData)
        }
    }

    private func sendConnectEstablishedAndStartPipe(initialUpstreamExtra: Data, extraClientData: Data) {
        let okResp = Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8)
        client.send(content: okResp, completion: .contentProcessed { [weak self] err in
            guard let self = self, err == nil, !self.closed else {
                self?.closeAll()
                return
            }
            if !initialUpstreamExtra.isEmpty {
                self.client.send(content: initialUpstreamExtra, completion: .contentProcessed { _ in })
            }
            if !extraClientData.isEmpty {
                self.upstream?.send(content: extraClientData, completion: .contentProcessed { _ in })
            }
            self.startBidirectionalPipe()
        })
    }

    // MARK: - Plain HTTP Forward
    private func performPlainHTTPForward(
        requestLine: String,
        headerLines: [String],
        target: String,
        extraClientData: Data,
        profile: ProxyProfile
    ) {
        switch profile.protocolType {
        case .httpConnect, .httpsTLS:
            var outLines: [String] = [requestLine]
            for line in headerLines {
                let lower = line.lowercased()
                if lower.hasPrefix("proxy-authorization:") || lower.hasPrefix("proxy-connection:") {
                    continue
                }
                outLines.append(line)
            }
            if let authHeader = basicProxyAuthHeader(profile: profile) {
                outLines.append(authHeader)
            }
            outLines.append("Connection: close")
            let rawOut = outLines.joined(separator: "\r\n") + "\r\n\r\n"
            var payload = Data(rawOut.utf8)
            if !extraClientData.isEmpty {
                payload.append(extraClientData)
            }
            upstream?.send(content: payload, completion: .contentProcessed { [weak self] err in
                if err != nil {
                    self?.closeAll()
                    return
                }
                self?.startBidirectionalPipe()
            })

        case .socks5:
            var targetHost = ""
            var targetPort: UInt16 = 80
            var pathPart = target
            if let url = URL(string: target), let h = url.host {
                targetHost = h
                targetPort = UInt16(url.port ?? 80)
                let q = url.query.map { "?\($0)" } ?? ""
                pathPart = (url.path.isEmpty ? "/" : url.path) + q
            } else {
                for line in headerLines where line.lowercased().hasPrefix("host:") {
                    let rawHost = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                    let split = splitHostPort(rawHost, defaultPort: 80)
                    targetHost = split.host
                    targetPort = split.port
                }
            }

            guard !targetHost.isEmpty else {
                closeAll()
                return
            }

            performSOCKS5Handshake(host: targetHost, port: targetPort, profile: profile) { [weak self] ok in
                guard let self = self, ok else {
                    self?.sendClientErrorAndClose("HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n")
                    return
                }
                let reqParts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
                let newReqLine = "\(reqParts.first ?? "GET") \(pathPart) \(reqParts.last ?? "HTTP/1.1")"
                var outLines = [newReqLine]
                for line in headerLines where !line.lowercased().hasPrefix("proxy-") {
                    outLines.append(line)
                }
                var payload = Data((outLines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
                if !extraClientData.isEmpty {
                    payload.append(extraClientData)
                }
                self.upstream?.send(content: payload, completion: .contentProcessed { err in
                    if err != nil {
                        self.closeAll()
                        return
                    }
                    self.startBidirectionalPipe()
                })
            }
        }
    }

    // MARK: - SOCKS5 Handshake (RFC 1928 / RFC 1929)
    private func performSOCKS5Handshake(host: String, port: UInt16, profile: ProxyProfile, completion: @escaping (Bool) -> Void) {
        guard let up = upstream else {
            completion(false)
            return
        }
        let hasCreds = !profile.username.isEmpty
        let greeting: [UInt8] = hasCreds ? [0x05, 0x02, 0x00, 0x02] : [0x05, 0x01, 0x00]

        up.send(content: Data(greeting), completion: .contentProcessed { [weak self] err in
            guard let self = self, err == nil, !self.closed else { completion(false); return }
            up.receive(minimumIncompleteLength: 2, maximumLength: 2) { data, _, _, err2 in
                guard err2 == nil, let data = data, data.count == 2, data[0] == 0x05 else {
                    completion(false)
                    return
                }
                let method = data[1]
                if method == 0x00 {
                    self.sendSOCKS5Connect(host: host, port: port, completion: completion)
                } else if method == 0x02 && hasCreds {
                    let uBytes = Array(profile.username.utf8.prefix(255))
                    let pBytes = Array(profile.password.utf8.prefix(255))
                    var auth = Data([0x01, UInt8(uBytes.count)])
                    auth.append(contentsOf: uBytes)
                    auth.append(UInt8(pBytes.count))
                    auth.append(contentsOf: pBytes)

                    up.send(content: auth, completion: .contentProcessed { err3 in
                        guard err3 == nil, !self.closed else { completion(false); return }
                        up.receive(minimumIncompleteLength: 2, maximumLength: 2) { authResp, _, _, err4 in
                            guard err4 == nil, let authResp = authResp, authResp.count == 2, authResp[1] == 0x00 else {
                                completion(false)
                                return
                            }
                            self.sendSOCKS5Connect(host: host, port: port, completion: completion)
                        }
                    })
                } else {
                    completion(false)
                }
            }
        })
    }

    private func sendSOCKS5Connect(host: String, port: UInt16, completion: @escaping (Bool) -> Void) {
        guard let up = upstream, !closed else { completion(false); return }
        let hostBytes = Array(host.utf8.prefix(255))
        var req = Data([0x05, 0x01, 0x00, 0x03, UInt8(hostBytes.count)])
        req.append(contentsOf: hostBytes)
        req.append(UInt8((port >> 8) & 0xFF))
        req.append(UInt8(port & 0xFF))

        up.send(content: req, completion: .contentProcessed { [weak self] err in
            guard let self = self, err == nil, !self.closed else { completion(false); return }
            up.receive(minimumIncompleteLength: 4, maximumLength: 4) { resp, _, _, err2 in
                guard err2 == nil, let resp = resp, resp.count == 4, resp[0] == 0x05, resp[1] == 0x00 else {
                    completion(false)
                    return
                }
                let atyp = resp[3]
                if atyp == 0x01 {
                    up.receive(minimumIncompleteLength: 6, maximumLength: 6) { _, _, _, err3 in
                        completion(err3 == nil)
                    }
                } else if atyp == 0x04 {
                    up.receive(minimumIncompleteLength: 18, maximumLength: 18) { _, _, _, err3 in
                        completion(err3 == nil)
                    }
                } else if atyp == 0x03 {
                    up.receive(minimumIncompleteLength: 1, maximumLength: 1) { lenData, _, _, err3 in
                        guard err3 == nil, let lenByte = lenData?.first else { completion(false); return }
                        let rem = Int(lenByte) + 2
                        up.receive(minimumIncompleteLength: rem, maximumLength: rem) { _, _, _, err4 in
                            completion(err4 == nil)
                        }
                    }
                } else {
                    completion(false)
                }
            }
        })
    }

    // MARK: - Bidirectional Pipe
    private func startBidirectionalPipe() {
        pump(from: client, to: upstream)
        pump(from: upstream, to: client)
    }

    private func pump(from source: NWConnection?, to destination: NWConnection?) {
        guard let source = source, let destination = destination, !closed else { return }
        source.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self = self, !self.closed else { return }
            if let data = data, !data.isEmpty {
                destination.send(content: data, completion: .contentProcessed { [weak self] sendErr in
                    if sendErr != nil {
                        self?.closeAll()
                    } else if !isComplete && error == nil {
                        self?.pump(from: source, to: destination)
                    } else {
                        self?.closeAll()
                    }
                })
            } else {
                self.closeAll()
            }
        }
    }

    // MARK: - Helpers
    private func basicProxyAuthHeader(profile: ProxyProfile) -> String? {
        guard !profile.username.isEmpty else { return nil }
        let cred = "\(profile.username):\(profile.password)"
        guard let data = cred.data(using: .utf8) else { return nil }
        return "Proxy-Authorization: Basic \(data.base64EncodedString())"
    }

    private func splitHostPort(_ raw: String, defaultPort: UInt16) -> (host: String, port: UInt16) {
        var str = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if str.hasPrefix("["), let closeIdx = str.firstIndex(of: "]") {
            let h = String(str[str.index(after: str.startIndex)..<closeIdx])
            let rest = String(str[str.index(after: closeIdx)...])
            if rest.hasPrefix(":"), let p = UInt16(rest.dropFirst()) {
                return (h, p)
            }
            return (h, defaultPort)
        }
        if let colon = str.lastIndex(of: ":"), let p = UInt16(str[str.index(after: colon)...]) {
            return (String(str[..<colon]), p)
        }
        return (str, defaultPort)
    }

    private func sendClientErrorAndClose(_ text: String) {
        guard !closed else { return }
        client.send(content: Data(text.utf8), completion: .contentProcessed { [weak self] _ in
            self?.closeAll()
        })
    }

    private func closeAll() {
        guard !closed else { return }
        closed = true
        client.stateUpdateHandler = nil
        upstream?.stateUpdateHandler = nil
        client.cancel()
        upstream?.cancel()
        onClosed?()
        onClosed = nil
    }
}
