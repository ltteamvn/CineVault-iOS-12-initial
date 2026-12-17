import Foundation
import Darwin

/// Pure BSD-socket loopback HTTP/CONNECT -> Upstream Proxy (HTTP/HTTPS-CONNECT/SOCKS5) relay.
/// Binds strictly to `127.0.0.1` (no wildcard `0.0.0.0`, no Local Network prompt, works on iOS 12–18+).
final class LocalProxyRelay {
    static let shared = LocalProxyRelay()

    private let lock = NSLock()
    private var listenFD: Int32 = -1
    private(set) var localPort: UInt16?
    private var currentProfile: ProxyProfile?
    private var isEnabled: Bool = false
    private(set) var lastDiagnostic: String = "Chưa khởi chạy"
    private(set) var totalConnections: Int = 0

    private init() {}

    func configure(enabled: Bool, profile: ProxyProfile?) {
        lock.lock()
        self.isEnabled = enabled
        self.currentProfile = profile
        lock.unlock()

        if enabled, let profile = profile, profile.isValid {
            _ = ensureRunning()
        }
    }

    @discardableResult
    func ensureRunning() -> UInt16? {
        lock.lock()
        if listenFD >= 0, let port = localPort {
            lock.unlock()
            return port
        }

        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            lastDiagnostic = "Socket error: \(errno)"
            lock.unlock()
            return nil
        }

        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0 // ephemeral free port
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let bindRes = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        guard bindRes == 0 else {
            lastDiagnostic = "Bind 127.0.0.1 failed: \(errno)"
            Darwin.close(fd)
            lock.unlock()
            return nil
        }

        guard Darwin.listen(fd, 128) == 0 else {
            lastDiagnostic = "Listen failed: \(errno)"
            Darwin.close(fd)
            lock.unlock()
            return nil
        }

        var boundAddr = sockaddr_in()
        var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameRes = withUnsafeMutablePointer(to: &boundAddr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.getsockname(fd, $0, &addrLen)
            }
        }

        guard nameRes == 0 else {
            lastDiagnostic = "getsockname failed: \(errno)"
            Darwin.close(fd)
            lock.unlock()
            return nil
        }

        let port = UInt16(bigEndian: boundAddr.sin_port)
        self.listenFD = fd
        self.localPort = port
        self.lastDiagnostic = "Relay sẵn sàng tại 127.0.0.1:\(port)"
        lock.unlock()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.acceptLoop(listenFD: fd)
        }

        return port
    }

    private func acceptLoop(listenFD: Int32) {
        while true {
            var clientAddr = sockaddr_storage()
            var clientLen = socklen_t(MemoryLayout<sockaddr_storage>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.accept(listenFD, $0, &clientLen)
                }
            }
            if clientFD < 0 {
                if errno == EINTR { continue }
                break
            }

            var yes: Int32 = 1
            setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))

            lock.lock()
            totalConnections += 1
            let profile = self.currentProfile
            let enabled = self.isEnabled
            lock.unlock()

            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                self?.handleClient(clientFD: clientFD, enabled: enabled, profile: profile)
            }
        }
    }

    private func recordDiag(_ msg: String) {
        lock.lock()
        lastDiagnostic = msg
        lock.unlock()
    }

    private func handleClient(clientFD: Int32, enabled: Bool, profile: ProxyProfile?) {
        defer { Darwin.close(clientFD) }

        guard enabled, let profile = profile, profile.isValid else {
            sendString(clientFD, "HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n")
            recordDiag("Proxy đang tắt hoặc chưa hợp lệ")
            return
        }

        // 1. Read HTTP request header from local client (WKWebView)
        var headerBuf = Data()
        let delimiter = Data([0x0D, 0x0A, 0x0D, 0x0A])
        var tmp = [UInt8](repeating: 0, count: 8192)
        var headerRange: Range<Data.Index>?

        while headerRange == nil {
            if !waitReadable(fd: clientFD, timeoutMs: 10000) {
                recordDiag("Client timeout khi đọc header")
                return
            }
            let n = Darwin.recv(clientFD, &tmp, tmp.count, 0)
            if n <= 0 { return }
            headerBuf.append(tmp, count: n)
            headerRange = headerBuf.range(of: delimiter)
            if headerBuf.count > 65536 { return }
        }

        guard let range = headerRange else { return }
        let headerData = headerBuf.subdata(in: 0..<range.lowerBound)
        let extraClientData = headerBuf.subdata(in: range.upperBound..<headerBuf.count)

        guard let headerText = String(data: headerData, encoding: .utf8) ?? String(data: headerData, encoding: .ascii) else {
            return
        }

        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return }
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard parts.count >= 2 else { return }

        let method = parts[0].uppercased()
        let target = parts[1]

        // 2. Connect upstream TCP socket to Proxy Server (IPv4 or IPv6)
        let upstreamFD = connectTCP(host: profile.sanitizedHost, port: profile.port, timeoutMs: 12000)
        guard upstreamFD >= 0 else {
            sendString(clientFD, "HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n")
            recordDiag("Không kết nối TCP được tới proxy \(profile.sanitizedHost):\(profile.port)")
            return
        }
        defer { Darwin.close(upstreamFD) }

        if method == "CONNECT" {
            switch profile.protocolType {
            case .httpConnect, .httpsTLS:
                var req = "CONNECT \(target) HTTP/1.1\r\nHost: \(target)\r\n"
                if let auth = basicAuthHeader(profile: profile) {
                    req += "\(auth)\r\n"
                }
                req += "Proxy-Connection: keep-alive\r\n\r\n"

                guard sendAll(upstreamFD, Data(req.utf8)) else {
                    sendString(clientFD, "HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n")
                    recordDiag("Gửi CONNECT tới proxy thất bại")
                    return
                }

                // Read upstream CONNECT response header
                var upBuf = Data()
                var upRange: Range<Data.Index>?
                while upRange == nil {
                    if !waitReadable(fd: upstreamFD, timeoutMs: 15000) {
                        sendString(clientFD, "HTTP/1.1 504 Gateway Timeout\r\nConnection: close\r\n\r\n")
                        recordDiag("Proxy timeout phản hồi CONNECT cho \(target)")
                        return
                    }
                    let n = Darwin.recv(upstreamFD, &tmp, tmp.count, 0)
                    if n <= 0 {
                        sendString(clientFD, "HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n")
                        recordDiag("Proxy đóng kết nối sớm khi CONNECT \(target)")
                        return
                    }
                    upBuf.append(tmp, count: n)
                    upRange = upBuf.range(of: delimiter)
                    if upBuf.count > 32768 { return }
                }

                guard let uRange = upRange else { return }
                let respHeader = upBuf.subdata(in: 0..<uRange.lowerBound)
                let respExtra = upBuf.subdata(in: uRange.upperBound..<upBuf.count)
                let respStr = String(data: respHeader, encoding: .utf8) ?? ""
                let firstLine = respStr.components(separatedBy: "\r\n").first ?? ""

                guard firstLine.contains(" 200 ") || firstLine.hasSuffix(" 200") else {
                    sendString(clientFD, "HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n")
                    recordDiag("Proxy từ chối CONNECT \(target): \(firstLine)")
                    return
                }

                guard sendString(clientFD, "HTTP/1.1 200 Connection Established\r\n\r\n") else { return }
                if !respExtra.isEmpty {
                    _ = sendAll(clientFD, respExtra)
                }
                if !extraClientData.isEmpty {
                    _ = sendAll(upstreamFD, extraClientData)
                }
                recordDiag("Tunnel OK -> \(target)")
                pipeBidirectional(fdA: clientFD, fdB: upstreamFD)

            case .socks5:
                let hp = splitHostPort(target, defaultPort: 443)
                guard performSOCKS5Handshake(fd: upstreamFD, host: hp.host, port: hp.port, profile: profile) else {
                    sendString(clientFD, "HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n")
                    recordDiag("SOCKS5 handshake thất bại cho \(target)")
                    return
                }
                guard sendString(clientFD, "HTTP/1.1 200 Connection Established\r\n\r\n") else { return }
                if !extraClientData.isEmpty {
                    _ = sendAll(upstreamFD, extraClientData)
                }
                recordDiag("SOCKS5 Tunnel OK -> \(target)")
                pipeBidirectional(fdA: clientFD, fdB: upstreamFD)
            }
        } else {
            // Plain HTTP request
            switch profile.protocolType {
            case .httpConnect, .httpsTLS:
                var outLines = [requestLine]
                for line in lines.dropFirst() {
                    let l = line.lowercased()
                    if l.hasPrefix("proxy-authorization:") || l.hasPrefix("proxy-connection:") { continue }
                    outLines.append(line)
                }
                if let auth = basicAuthHeader(profile: profile) {
                    outLines.append(auth)
                }
                outLines.append("Connection: close")
                var payload = Data((outLines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
                if !extraClientData.isEmpty {
                    payload.append(extraClientData)
                }
                guard sendAll(upstreamFD, payload) else { return }
                recordDiag("HTTP Forward OK -> \(target)")
                pipeBidirectional(fdA: clientFD, fdB: upstreamFD)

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
                    for line in lines.dropFirst() where line.lowercased().hasPrefix("host:") {
                        let rawHost = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        let split = splitHostPort(rawHost, defaultPort: 80)
                        targetHost = split.host
                        targetPort = split.port
                    }
                }
                guard !targetHost.isEmpty,
                      performSOCKS5Handshake(fd: upstreamFD, host: targetHost, port: targetPort, profile: profile) else {
                    sendString(clientFD, "HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n")
                    return
                }
                let newReq = "\(parts[0]) \(pathPart) \(parts.count >= 3 ? parts[2] : "HTTP/1.1")"
                var outLines = [newReq]
                for line in lines.dropFirst() where !line.lowercased().hasPrefix("proxy-") {
                    outLines.append(line)
                }
                var payload = Data((outLines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
                if !extraClientData.isEmpty {
                    payload.append(extraClientData)
                }
                guard sendAll(upstreamFD, payload) else { return }
                pipeBidirectional(fdA: clientFD, fdB: upstreamFD)
            }
        }
    }

    // MARK: - POSIX TCP Connect & Poll Pipe
    private func connectTCP(host: String, port: Int, timeoutMs: Int32) -> Int32 {
        var hints = addrinfo()
        hints.ai_socktype = SOCK_STREAM
        hints.ai_family = AF_UNSPEC

        var res: UnsafeMutablePointer<addrinfo>?
        let portStr = "\(port)"
        guard getaddrinfo(host, portStr, &hints, &res) == 0, let first = res else {
            return -1
        }
        defer { freeaddrinfo(res) }

        var ptr: UnsafeMutablePointer<addrinfo>? = first
        while let info = ptr {
            let fd = Darwin.socket(info.pointee.ai_family, info.pointee.ai_socktype, info.pointee.ai_protocol)
            if fd >= 0 {
                var yes: Int32 = 1
                setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))

                let oldFlags = fcntl(fd, F_GETFL, 0)
                _ = fcntl(fd, F_SETFL, oldFlags | O_NONBLOCK)

                let cRes = Darwin.connect(fd, info.pointee.ai_addr, info.pointee.ai_addrlen)
                var connected = (cRes == 0)
                if !connected && errno == EINPROGRESS {
                    var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                    let pRes = Darwin.poll(&pfd, 1, timeoutMs)
                    if pRes > 0 && (pfd.revents & Int16(POLLOUT)) != 0 {
                        var soErr: Int32 = 0
                        var len = socklen_t(MemoryLayout<Int32>.size)
                        getsockopt(fd, SOL_SOCKET, SO_ERROR, &soErr, &len)
                        connected = (soErr == 0)
                    }
                }

                _ = fcntl(fd, F_SETFL, oldFlags)
                if connected {
                    return fd
                }
                Darwin.close(fd)
            }
            ptr = info.pointee.ai_next
        }
        return -1
    }

    private func performSOCKS5Handshake(fd: Int32, host: String, port: UInt16, profile: ProxyProfile) -> Bool {
        let hasCreds = !profile.username.isEmpty
        let greeting: [UInt8] = hasCreds ? [0x05, 0x02, 0x00, 0x02] : [0x05, 0x01, 0x00]
        guard sendAll(fd, Data(greeting)), let choice = recvExact(fd, count: 2), choice[0] == 0x05 else {
            return false
        }

        if choice[1] == 0x02 && hasCreds {
            let uBytes = Array(profile.username.utf8.prefix(255))
            let pBytes = Array(profile.password.utf8.prefix(255))
            var auth = Data([0x01, UInt8(uBytes.count)])
            auth.append(contentsOf: uBytes)
            auth.append(UInt8(pBytes.count))
            auth.append(contentsOf: pBytes)
            guard sendAll(fd, auth), let authResp = recvExact(fd, count: 2), authResp[1] == 0x00 else {
                return false
            }
        } else if choice[1] != 0x00 {
            return false
        }

        let hostBytes = Array(host.utf8.prefix(255))
        var req = Data([0x05, 0x01, 0x00, 0x03, UInt8(hostBytes.count)])
        req.append(contentsOf: hostBytes)
        req.append(UInt8((port >> 8) & 0xFF))
        req.append(UInt8(port & 0xFF))

        guard sendAll(fd, req), let hdr = recvExact(fd, count: 4), hdr[0] == 0x05, hdr[1] == 0x00 else {
            return false
        }

        switch hdr[3] {
        case 0x01:
            return recvExact(fd, count: 6) != nil
        case 0x04:
            return recvExact(fd, count: 18) != nil
        case 0x03:
            guard let lenByte = recvExact(fd, count: 1)?.first else { return false }
            return recvExact(fd, count: Int(lenByte) + 2) != nil
        default:
            return false
        }
    }

    private func pipeBidirectional(fdA: Int32, fdB: Int32) {
        var buf = [UInt8](repeating: 0, count: 32768)
        while true {
            var pfds = [
                pollfd(fd: fdA, events: Int16(POLLIN), revents: 0),
                pollfd(fd: fdB, events: Int16(POLLIN), revents: 0)
            ]
            let r = Darwin.poll(&pfds, 2, 60000)
            if r <= 0 { break }

            var dataMoved = false
            if (pfds[0].revents & Int16(POLLIN)) != 0 {
                let n = Darwin.recv(fdA, &buf, buf.count, 0)
                if n <= 0 { break }
                if !sendAll(fdB, Data(buf[0..<n])) { break }
                dataMoved = true
            }
            if (pfds[1].revents & Int16(POLLIN)) != 0 {
                let n = Darwin.recv(fdB, &buf, buf.count, 0)
                if n <= 0 { break }
                if !sendAll(fdA, Data(buf[0..<n])) { break }
                dataMoved = true
            }
            if !dataMoved && ((pfds[0].revents & Int16(POLLERR | POLLHUP | POLLNVAL)) != 0 ||
                              (pfds[1].revents & Int16(POLLERR | POLLHUP | POLLNVAL)) != 0) {
                break
            }
        }
    }

    private func waitReadable(fd: Int32, timeoutMs: Int32) -> Bool {
        var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        let r = Darwin.poll(&pfd, 1, timeoutMs)
        return r > 0 && (pfd.revents & Int16(POLLIN)) != 0
    }

    private func recvExact(_ fd: Int32, count: Int) -> [UInt8]? {
        var out = [UInt8]()
        out.reserveCapacity(count)
        var buf = [UInt8](repeating: 0, count: count)
        while out.count < count {
            if !waitReadable(fd: fd, timeoutMs: 12000) { return nil }
            let n = Darwin.recv(fd, &buf, count - out.count, 0)
            if n <= 0 { return nil }
            out.append(contentsOf: buf[0..<n])
        }
        return out
    }

    @discardableResult
    private func sendString(_ fd: Int32, _ s: String) -> Bool {
        sendAll(fd, Data(s.utf8))
    }

    private func sendAll(_ fd: Int32, _ data: Data) -> Bool {
        return data.withUnsafeBytes { rawBuf -> Bool in
            guard let base = rawBuf.baseAddress else { return true }
            var sent = 0
            while sent < data.count {
                let n = Darwin.send(fd, base.advanced(by: sent), data.count - sent, 0)
                if n <= 0 {
                    if errno == EINTR { continue }
                    return false
                }
                sent += n
            }
            return true
        }
    }

    private func basicAuthHeader(profile: ProxyProfile) -> String? {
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
}
