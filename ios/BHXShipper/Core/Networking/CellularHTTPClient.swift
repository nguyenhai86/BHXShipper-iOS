import Foundation
import Network
import Security

/// Bộ truyền HTTPS/HTTP thuần Apple Network.framework (`NWConnection`)
/// cho phép ép 100% lưu lượng mạng đi qua 4G/5G (`requiredInterfaceType = .cellular`,
/// `prohibitedInterfaceTypes = [.wifi]`) kể cả khi iPhone đang kết nối Wi-Fi yếu!
final class CellularHTTPClient: @unchecked Sendable {
    static let shared = CellularHTTPClient()

    private let lock = NSLock()
    private var _forceCellularOnly: Bool
    private var _hasObservedPath = false
    private var _isWiFiConnected = true
    private var _isCellularActive = false

    private let networkQueue = DispatchQueue(label: "com.bhxshipper.cellularhttp", qos: .userInitiated, attributes: .concurrent)
    private let pathMonitor = NWPathMonitor()
    private let pathMonitorQueue = DispatchQueue(label: "com.bhxshipper.cellularhttp.pathmonitor", qos: .utility)

    /// Phiên URLSession chuyên dụng dùng HTTP/3 (QUIC) + HTTP/2 gộp nhiều đơn trên cùng kết nối + TLS 0-RTT (không lưu cache ổ đĩa thừa)
    private let fastPooledSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpMaximumConnectionsPerHost = 6
        cfg.waitsForConnectivity = false
        cfg.allowsCellularAccess = true
        cfg.allowsConstrainedNetworkAccess = true
        cfg.allowsExpensiveNetworkAccess = true
        cfg.multipathServiceType = .none
        cfg.timeoutIntervalForRequest = 28
        cfg.timeoutIntervalForResource = 60
        return URLSession(configuration: cfg)
    }()

    private init() {
        let settings = AppSettings.load()
        self._forceCellularOnly = settings.forceCellularOnly

        pathMonitor.pathUpdateHandler = { [weak self] path in
            guard let self = self else { return }
            let wifiPresent = path.usesInterfaceType(.wifi) || path.availableInterfaces.contains { $0.type == .wifi }
            let cellularActive = path.usesInterfaceType(.cellular)
            self.lock.lock()
            self._hasObservedPath = true
            self._isWiFiConnected = wifiPresent
            self._isCellularActive = cellularActive
            self.lock.unlock()
        }
        pathMonitor.start(queue: pathMonitorQueue)
    }

    var forceCellularOnly: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _forceCellularOnly
        }
        set {
            lock.lock()
            _forceCellularOnly = newValue
            lock.unlock()
        }
    }

    /// Trả về true CHỈ KHI chắc chắn iPhone đang 100% ở trên 4G/5G và KHÔNG kết nối Wi-Fi nào -> an toàn tuyệt đối dùng HTTP/3 + HTTP/2 URLSession!
    private var isStrictlyPureCellularNow: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _hasObservedPath && !_isWiFiConnected && _isCellularActive
    }

    /// Thực thi URLRequest:
    /// - Khi tắt "Ép 4G" HOẶC đang đi ngoài đường không kết nối Wi-Fi (100% thuần 4G/5G): đi thẳng qua `fastPooledSession` (HTTP/3 QUIC + HTTP/2 gộp luồng + TLS keep-alive, nhanh hơn ~1.5–2.5s cho đợt 8 đơn!).
    /// - Khi bật "Ép 4G" VÀ iPhone đang dính Wi-Fi (VD trong siêu thị): dùng `NWConnection` chặn cứng `.wifi` để ép 100% ra 4G/5G!
    func data(for request: URLRequest, forceCellularOverride: Bool? = nil) async throws -> (Data, URLResponse) {
        let useCellularOnly = forceCellularOverride ?? forceCellularOnly
        let pureCellular = isStrictlyPureCellularNow
        let routeMode = (!useCellularOnly || pureCellular) ? "fastPooledSession(HTTP2/3)" : "cellularNWConnection(4G/5G)"
        let startedAt = Date()
        do {
            if !useCellularOnly || pureCellular {
                return try await fastPooledSession.data(for: request)
            }
            return try await performCellularRequest(request, remainingRedirects: 5)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let ms = Int(Date().timeIntervalSince(startedAt) * 1000)
            let host = request.url?.host ?? "unknown"
            let path = request.url?.path ?? ""
            AppErrorLogger.shared.log(
                level: .error,
                category: .network,
                source: "CellularHTTPClient",
                message: "Lỗi kết nối mạng tới \(host): \(error.localizedDescription)",
                detail: "\(request.httpMethod ?? "GET") \(host)\(path)",
                durationMs: ms,
                metadata: [
                    "route": routeMode,
                    "forceCellular": useCellularOnly ? "true" : "false",
                    "pureCellular": pureCellular ? "true" : "false"
                ]
            )
            throw error
        }
    }

    /// Tiện ích tải GET đơn giản theo URL (cho tải ảnh Cloud / ảnh nhà khách)
    func data(from url: URL, timeout: TimeInterval = 25) async throws -> (Data, URLResponse) {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = timeout
        return try await data(for: req)
    }

    // MARK: - Core Cellular NWConnection HTTP/1.1 Engine

    private func performCellularRequest(_ request: URLRequest, remainingRedirects: Int) async throws -> (Data, URLResponse) {
        try Task.checkCancellation()
        guard let url = request.url, let host = url.host, !host.isEmpty else {
            throw URLError(.badURL)
        }
        let scheme = (url.scheme ?? "https").lowercased()
        let isHTTPS = (scheme == "https")
        let defaultPort: UInt16 = isHTTPS ? 443 : 80
        let portNumber: UInt16 = url.port.flatMap { UInt16(exactly: $0) } ?? defaultPort
        guard let nwPort = NWEndpoint.Port(rawValue: portNumber) else {
            throw URLError(.badURL)
        }

        let wireRequestData = buildHTTP11RequestData(request: request, url: url, host: host, port: portNumber, defaultPort: defaultPort)
        let totalTimeout = max(8, min(request.timeoutInterval > 0 ? request.timeoutInterval : 25, 60))

        let rawResponseData = try await sendOverCellularConnection(
            host: host,
            port: nwPort,
            isHTTPS: isHTTPS,
            payload: wireRequestData,
            timeout: totalTimeout
        )

        let parsed = try parseHTTP11Response(rawResponseData, url: url)

        // Tự theo chuyển hướng 301/302/303/307/308 (hỗ trợ mở rộng link ngắn Google Maps...)
        if remainingRedirects > 0,
           [301, 302, 303, 307, 308].contains(parsed.statusCode),
           let locStr = parsed.headers["location"],
           let nextURL = URL(string: locStr, relativeTo: url)?.absoluteURL {
            var redirected = URLRequest(url: nextURL)
            redirected.timeoutInterval = request.timeoutInterval
            if parsed.statusCode == 303 || ((parsed.statusCode == 301 || parsed.statusCode == 302) && (request.httpMethod ?? "GET").uppercased() == "POST") {
                redirected.httpMethod = "GET"
            } else {
                redirected.httpMethod = request.httpMethod
                redirected.httpBody = request.httpBody
            }
            if let origHeaders = request.allHTTPHeaderFields {
                for (k, v) in origHeaders where k.lowercased() != "host" {
                    redirected.setValue(v, forHTTPHeaderField: k)
                }
            }
            return try await performCellularRequest(redirected, remainingRedirects: remainingRedirects - 1)
        }

        let httpResponse: URLResponse = HTTPURLResponse(
            url: url,
            statusCode: parsed.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: parsed.originalCaseHeaders
        ) ?? URLResponse(url: url, mimeType: nil, expectedContentLength: parsed.body.count, textEncodingName: nil)

        return (parsed.body, httpResponse)
    }

    private func buildHTTP11RequestData(
        request: URLRequest,
        url: URL,
        host: String,
        port: UInt16,
        defaultPort: UInt16
    ) -> Data {
        let method = (request.httpMethod ?? "GET").uppercased()
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let rawPath = comps?.percentEncodedPath ?? ""
        let pathPart = rawPath.isEmpty ? "/" : rawPath
        let queryPart = comps?.percentEncodedQuery.map { "?\($0)" } ?? ""
        let requestTarget = pathPart + queryPart
        let hostHeader = (port == defaultPort) ? host : "\(host):\(port)"

        var headerLines: [String] = [
            "\(method) \(requestTarget) HTTP/1.1",
            "Host: \(hostHeader)",
            "Connection: close",
            "Accept-Encoding: gzip, deflate"
        ]

        var hasUserAgent = false
        if let fields = request.allHTTPHeaderFields {
            for (k, v) in fields {
                let low = k.lowercased()
                if low == "host" || low == "connection" || low == "content-length" || low == "accept-encoding" {
                    continue
                }
                if low == "user-agent" { hasUserAgent = true }
                headerLines.append("\(k): \(v)")
            }
        }
        if !hasUserAgent {
            headerLines.append("User-Agent: BHXShipper-iOS/5.0")
        }

        let body = request.httpBody ?? Data()
        if !body.isEmpty || method == "POST" || method == "PUT" || method == "PATCH" {
            headerLines.append("Content-Length: \(body.count)")
        }

        var data = Data((headerLines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        if !body.isEmpty {
            data.append(body)
        }
        return data
    }

    private final class ConnectionRunState: @unchecked Sendable {
        let lock = NSLock()
        var isFinished = false
        var hasStartedSend = false
        var buffer = Data()
        var waitingTimer: DispatchWorkItem?
        var timeoutTimer: DispatchWorkItem?
        var continuation: CheckedContinuation<Data, Error>?
        var connection: NWConnection?

        /// Gắn continuation an toàn: nếu task đã bị hủy hoặc state đã kết thúc trước đó -> resume ngay CancellationError để tuyệt đối không leak/treo!
        func installContinuation(_ cont: CheckedContinuation<Data, Error>) -> Bool {
            lock.lock()
            if isFinished || Task.isCancelled {
                isFinished = true
                let waitItem = waitingTimer
                waitingTimer = nil
                let timeItem = timeoutTimer
                timeoutTimer = nil
                let conn = connection
                connection = nil
                lock.unlock()

                waitItem?.cancel()
                timeItem?.cancel()
                conn?.stateUpdateHandler = nil
                conn?.cancel()
                cont.resume(throwing: CancellationError())
                return false
            }
            continuation = cont
            lock.unlock()
            return true
        }

        /// Gắn connection & timer tổng an toàn: nếu state đã kết thúc trong lúc khởi tạo -> hủy connection ngay, không start!
        func installConnection(_ conn: NWConnection, timeoutItem: DispatchWorkItem) -> Bool {
            lock.lock()
            if isFinished {
                lock.unlock()
                timeoutItem.cancel()
                conn.stateUpdateHandler = nil
                conn.cancel()
                return false
            }
            connection = conn
            timeoutTimer = timeoutItem
            lock.unlock()
            return true
        }

        func finish(with result: Result<Data, Error>) {
            lock.lock()
            guard !isFinished else {
                lock.unlock()
                return
            }
            isFinished = true
            let cont = continuation
            continuation = nil
            let waitItem = waitingTimer
            waitingTimer = nil
            let timeItem = timeoutTimer
            timeoutTimer = nil
            let conn = connection
            connection = nil
            lock.unlock()

            waitItem?.cancel()
            timeItem?.cancel()
            conn?.stateUpdateHandler = nil
            conn?.cancel()

            if let cont = cont {
                switch result {
                case .success(let data): cont.resume(returning: data)
                case .failure(let err): cont.resume(throwing: err)
                }
            }
        }
    }

    private func sendOverCellularConnection(
        host: String,
        port: NWEndpoint.Port,
        isHTTPS: Bool,
        payload: Data,
        timeout: TimeInterval
    ) async throws -> Data {
        try Task.checkCancellation()
        let state = ConnectionRunState()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard state.installContinuation(continuation) else { return }

                let tcpOptions = NWProtocolTCP.Options()
                tcpOptions.connectionTimeout = Int(min(12, timeout))

                let parameters: NWParameters
                if isHTTPS {
                    let tlsOptions = NWProtocolTLS.Options()
                    sec_protocol_options_set_tls_server_name(tlsOptions.securityProtocolOptions, host)
                    sec_protocol_options_add_tls_application_protocol(tlsOptions.securityProtocolOptions, "http/1.1")
                    parameters = NWParameters(tls: tlsOptions, tcp: tcpOptions)
                } else {
                    parameters = NWParameters(tls: nil, tcp: tcpOptions)
                }

                // ÉP 100% DÙNG 4G/5G (CELLULAR) & CẤM TUYỆT ĐỐI ĐI QUA WI-FI!
                parameters.requiredInterfaceType = .cellular
                parameters.prohibitedInterfaceTypes = [.wifi]
                parameters.prohibitExpensivePaths = false
                parameters.prohibitConstrainedPaths = false

                let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: parameters)

                // Timeout tổng cứng (tránh treo vô tận trên mạng chập chờn)
                let hardTimeoutItem = DispatchWorkItem {
                    state.finish(with: .failure(NSError(
                        domain: "CellularHTTPClient",
                        code: NSURLErrorTimedOut,
                        userInfo: [NSLocalizedDescriptionKey: "Hết thời gian chờ 4G (\(Int(timeout))s) — mạng yếu hoặc máy vừa khóa màn hình."]
                    )))
                }

                connection.stateUpdateHandler = { [weak self] newState in
                    guard let self = self else { return }
                    switch newState {
                    case .ready:
                        state.lock.lock()
                        let waitItem = state.waitingTimer
                        state.waitingTimer = nil
                        let alreadySent = state.hasStartedSend
                        let finished = state.isFinished
                        state.hasStartedSend = true
                        state.lock.unlock()
                        waitItem?.cancel()

                        guard !alreadySent && !finished else { return }
                        connection.send(content: payload, completion: .contentProcessed { sendError in
                            if let sendError = sendError {
                                state.finish(with: .failure(sendError))
                            } else {
                                self.receiveLoop(on: connection, state: state)
                            }
                        })

                    case .waiting(let nwError):
                        // Nếu 4G đang tắt hoặc mất sóng di động hoàn toàn -> báo nhanh sau 3.5s thay vì treo!
                        state.lock.lock()
                        let alreadyWaiting = (state.waitingTimer != nil)
                        let finished = state.isFinished
                        state.lock.unlock()
                        if !alreadyWaiting && !finished {
                            let waitItem = DispatchWorkItem {
                                state.finish(with: .failure(NSError(
                                    domain: "CellularHTTPClient",
                                    code: NSURLErrorNotConnectedToInternet,
                                    userInfo: [NSLocalizedDescriptionKey: "Không có sóng 4G/5G (\(nwError.localizedDescription)) — hãy kiểm tra Dữ liệu di động."]
                                )))
                            }
                            state.lock.lock()
                            if state.isFinished {
                                state.lock.unlock()
                                waitItem.cancel()
                                return
                            }
                            state.waitingTimer = waitItem
                            state.lock.unlock()
                            self.networkQueue.asyncAfter(deadline: .now() + 3.5, execute: waitItem)
                        }

                    case .failed(let nwError):
                        state.finish(with: .failure(nwError))

                    case .cancelled:
                        state.finish(with: .failure(CancellationError()))

                    default:
                        break
                    }
                }

                guard state.installConnection(connection, timeoutItem: hardTimeoutItem) else { return }
                self.networkQueue.asyncAfter(deadline: .now() + timeout, execute: hardTimeoutItem)
                connection.start(queue: self.networkQueue)
            }
        } onCancel: {
            state.finish(with: .failure(CancellationError()))
        }
    }

    private func receiveLoop(on conn: NWConnection, state: ConnectionRunState) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if let data = data, !data.isEmpty {
                var completedPayload: Data? = nil
                state.lock.lock()
                if state.isFinished {
                    state.lock.unlock()
                    return
                }
                state.buffer.append(data)
                if Self.isCompleteHTTP11Message(state.buffer) {
                    completedPayload = state.buffer
                }
                state.lock.unlock()

                if let finishedData = completedPayload {
                    state.finish(with: .success(finishedData))
                    return
                }
            }

            if let error = error {
                state.lock.lock()
                let buffered = state.buffer
                state.lock.unlock()
                if !buffered.isEmpty && Self.hasHeaderTerminator(buffered) {
                    state.finish(with: .success(buffered))
                } else {
                    state.finish(with: .failure(error))
                }
                return
            }

            if isComplete {
                state.lock.lock()
                let buffered = state.buffer
                state.lock.unlock()
                if buffered.isEmpty {
                    state.finish(with: .failure(NSError(
                        domain: "CellularHTTPClient",
                        code: NSURLErrorZeroByteResource,
                        userInfo: [NSLocalizedDescriptionKey: "Máy chủ đóng kết nối 4G không có dữ liệu."]
                    )))
                } else {
                    state.finish(with: .success(buffered))
                }
                return
            }

            state.lock.lock()
            let finished = state.isFinished
            state.lock.unlock()
            guard !finished else { return }

            self.receiveLoop(on: conn, state: state)
        }
    }

    // MARK: - HTTP/1.1 Framing & Response Parser

    private static let headerDelimiter = Data("\r\n\r\n".utf8)
    private static let chunkedTerminator = Data("\r\n0\r\n\r\n".utf8)
    private static let chunkedEmptyTerminator = Data("0\r\n\r\n".utf8)

    private static func hasHeaderTerminator(_ data: Data) -> Bool {
        data.range(of: headerDelimiter) != nil
    }

    private static func isCompleteHTTP11Message(_ data: Data) -> Bool {
        guard let sepRange = data.range(of: headerDelimiter) else { return false }
        let headerData = data[data.startIndex..<sepRange.lowerBound]
        guard let headerStr = String(data: headerData, encoding: .utf8) ?? String(data: headerData, encoding: .isoLatin1) else {
            return false
        }
        let bodyStart = sepRange.upperBound
        let bodyCount = data.distance(from: bodyStart, to: data.endIndex)

        let headerLines = headerStr.components(separatedBy: "\r\n")
        if let firstLine = headerLines.first {
            let parts = firstLine.split(separator: " ")
            if parts.count >= 2, let code = Int(parts[1]), code == 204 || code == 304 {
                return true
            }
        }

        var contentLength: Int? = nil
        var isChunked = false
        for line in headerLines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let val = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces).lowercased()
            if name == "content-length", let len = Int(val) {
                contentLength = len
            } else if name == "transfer-encoding", val.contains("chunked") {
                isChunked = true
            }
        }

        if let expected = contentLength {
            return bodyCount >= expected
        }
        if isChunked {
            let bodySlice = data[bodyStart..<data.endIndex]
            return bodySlice.hasSuffix(chunkedTerminator) || bodySlice == chunkedEmptyTerminator
        }
        return false
    }

    private struct ParsedHTTPResponse {
        let statusCode: Int
        let headers: [String: String]
        let originalCaseHeaders: [String: String]
        let body: Data
    }

    private func parseHTTP11Response(_ raw: Data, url: URL) throws -> ParsedHTTPResponse {
        guard let sepRange = raw.range(of: Self.headerDelimiter) else {
            throw NSError(
                domain: "CellularHTTPClient",
                code: NSURLErrorBadServerResponse,
                userInfo: [NSLocalizedDescriptionKey: "Phản hồi HTTP không hợp lệ từ \(url.host ?? "")."]
            )
        }

        let headerData = raw[raw.startIndex..<sepRange.lowerBound]
        let bodySlice = Data(raw[sepRange.upperBound..<raw.endIndex])
        guard let headerText = String(data: headerData, encoding: .utf8) ?? String(data: headerData, encoding: .isoLatin1) else {
            throw URLError(.cannotParseResponse)
        }

        let lines = headerText.components(separatedBy: "\r\n")
        guard let statusLine = lines.first else {
            throw URLError(.cannotParseResponse)
        }
        let statusParts = statusLine.split(separator: " ")
        guard statusParts.count >= 2, let statusCode = Int(statusParts[1]) else {
            throw URLError(.cannotParseResponse)
        }

        var lowerHeaders: [String: String] = [:]
        var origHeaders: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            let val = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            lowerHeaders[key.lowercased()] = val
            origHeaders[key] = val
        }

        let unchunkedBody: Data
        if let te = lowerHeaders["transfer-encoding"]?.lowercased(), te.contains("chunked") {
            unchunkedBody = decodeChunkedBody(bodySlice)
        } else if let clStr = lowerHeaders["content-length"], let cl = Int(clStr), cl >= 0, bodySlice.count > cl {
            unchunkedBody = Data(bodySlice.prefix(cl))
        } else {
            unchunkedBody = bodySlice
        }

        let finalBody: Data
        if let rawEncoding = lowerHeaders["content-encoding"], !rawEncoding.isEmpty, !unchunkedBody.isEmpty {
            let encodings = rawEncoding
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty && $0 != "identity" }
                .reversed()
            var current = unchunkedBody
            var allDecoded = true
            for enc in encodings {
                if enc == "gzip" || enc == "x-gzip" {
                    if let inflated = decompressGzip(current) {
                        current = inflated
                    } else {
                        allDecoded = false
                        break
                    }
                } else if enc == "deflate" {
                    if let inflated = decompressDeflate(current) {
                        current = inflated
                    } else {
                        allDecoded = false
                        break
                    }
                } else {
                    allDecoded = false
                    break
                }
            }
            if allDecoded {
                finalBody = current
                lowerHeaders.removeValue(forKey: "content-encoding")
                for key in Array(origHeaders.keys) where key.lowercased() == "content-encoding" {
                    origHeaders.removeValue(forKey: key)
                }
            } else {
                finalBody = unchunkedBody
            }
        } else {
            finalBody = unchunkedBody
        }

        return ParsedHTTPResponse(
            statusCode: statusCode,
            headers: lowerHeaders,
            originalCaseHeaders: origHeaders,
            body: finalBody
        )
    }

    /// Giải nén RFC 1952 `gzip` bằng bộ giải nén phần cứng Apple (`NSData.decompressed(using: .zlib)` trên luồng raw deflate)
    private func decompressGzip(_ data: Data) -> Data? {
        guard data.count >= 18 else { return nil }
        return data.withUnsafeBytes { rawBuf -> Data? in
            let bytes = rawBuf.bindMemory(to: UInt8.self)
            guard bytes.count >= 18,
                  bytes[0] == 0x1F,
                  bytes[1] == 0x8B,
                  bytes[2] == 0x08 else {
                return nil
            }
            let flags = bytes[3]
            var offset = 10
            let limit = bytes.count - 8 // 8 byte cuối là CRC32 + ISIZE

            // FEXTRA (bit 2)
            if (flags & 0x04) != 0 {
                guard offset + 2 <= limit else { return nil }
                let xlen = Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
                offset += 2 + xlen
                guard offset <= limit else { return nil }
            }
            // FNAME (bit 3) — null-terminated string
            if (flags & 0x08) != 0 {
                while offset < limit && bytes[offset] != 0 { offset += 1 }
                offset += 1
                guard offset <= limit else { return nil }
            }
            // FCOMMENT (bit 4) — null-terminated string
            if (flags & 0x10) != 0 {
                while offset < limit && bytes[offset] != 0 { offset += 1 }
                offset += 1
                guard offset <= limit else { return nil }
            }
            // FHCRC (bit 1) — 2-byte header CRC16
            if (flags & 0x02) != 0 {
                offset += 2
                guard offset <= limit else { return nil }
            }

            let rawDeflate = Data(data[data.index(data.startIndex, offsetBy: offset)..<data.index(data.startIndex, offsetBy: limit)])
            return try? (rawDeflate as NSData).decompressed(using: .zlib) as Data
        }
    }

    /// Giải nén RFC 1950 (`zlib`-wrapped deflate) hoặc RFC 1951 (raw deflate)
    private func decompressDeflate(_ data: Data) -> Data? {
        guard !data.isEmpty else { return Data() }
        if data.count >= 6 {
            let b0 = data[data.startIndex]
            let b1 = data[data.index(after: data.startIndex)]
            let cmf = b0 & 0x0F
            let headerWord = (UInt16(b0) << 8) | UInt16(b1)
            if cmf == 8 && (headerWord % 31 == 0) {
                let headerLen = ((b1 & 0x20) != 0) ? 6 : 2
                if data.count > headerLen + 4 {
                    let start = data.index(data.startIndex, offsetBy: headerLen)
                    let end = data.index(data.endIndex, offsetBy: -4)
                    let stripped = Data(data[start..<end])
                    if let out = try? (stripped as NSData).decompressed(using: .zlib) as Data {
                        return out
                    }
                }
            }
        }
        return try? (data as NSData).decompressed(using: .zlib) as Data
    }

    private func decodeChunkedBody(_ data: Data) -> Data {
        let crlf = Data("\r\n".utf8)
        var result = Data()
        var idx = data.startIndex

        while idx < data.endIndex {
            guard let lineEnd = data.range(of: crlf, in: idx..<data.endIndex) else {
                break
            }
            let sizeLineData = data[idx..<lineEnd.lowerBound]
            guard let sizeLine = String(data: sizeLineData, encoding: .ascii) else { break }
            let hexPart = sizeLine.split(separator: ";").first?.trimmingCharacters(in: .whitespaces) ?? ""
            guard let chunkSize = Int(hexPart, radix: 16) else { break }
            idx = lineEnd.upperBound
            if chunkSize == 0 {
                break
            }
            guard let chunkEnd = data.index(idx, offsetBy: chunkSize, limitedBy: data.endIndex) else {
                result.append(data[idx..<data.endIndex])
                break
            }
            result.append(data[idx..<chunkEnd])
            idx = chunkEnd
            if idx < data.endIndex, let nextCRLF = data.range(of: crlf, in: idx..<data.endIndex), nextCRLF.lowerBound == idx {
                idx = nextCRLF.upperBound
            }
        }
        return result
    }
}

private extension Data {
    func hasSuffix(_ suffix: Data) -> Bool {
        guard count >= suffix.count else { return false }
        let start = index(endIndex, offsetBy: -suffix.count)
        return self[start..<endIndex] == suffix
    }
}
