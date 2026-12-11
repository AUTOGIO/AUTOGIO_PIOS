import Foundation
import Security

/// Protocol for UniFi Network local API fetching (mockable for tests).
public protocol UniFiFetching: Sendable {
    func fetchWANStatus(credentials: UniFiCredentials) async throws -> UniFiWANStatus
    func collectSnapshot(credentials: UniFiCredentials) async throws -> UniFiSnapshot
}

/// Native `URLSession` client for local UniFi OS gateway APIs (zero `curl` / zero cookie files).
public final class LiveUniFiClient: UniFiFetching, @unchecked Sendable {
    public init() {}

    public func fetchWANStatus(credentials: UniFiCredentials) async throws -> UniFiWANStatus {
        guard credentials.hasCredentials else {
            throw PIOSError.missingCredentials("Set UNIFI_USERNAME and UNIFI_PASSWORD in config/.unifi.local.env.")
        }
        let session = makeSession(for: credentials)
        defer { session.finishTasksAndInvalidate() }

        try await login(session: session, credentials: credentials)
        let wanData = try await get(
            session: session,
            credentials: credentials,
            path: "/proxy/network/v2/api/site/\(credentials.site)/wan/enriched-configuration"
        )
        return try Self.parseWANStatus(from: wanData)
    }

    public func collectSnapshot(credentials: UniFiCredentials) async throws -> UniFiSnapshot {
        guard credentials.hasCredentials else {
            throw PIOSError.missingCredentials("Set UNIFI_USERNAME and UNIFI_PASSWORD in config/.unifi.local.env.")
        }
        let session = makeSession(for: credentials)
        defer { session.finishTasksAndInvalidate() }

        try await login(session: session, credentials: credentials)

        async let wanReq = get(
            session: session,
            credentials: credentials,
            path: "/proxy/network/v2/api/site/\(credentials.site)/wan/enriched-configuration"
        )
        async let clientsReq = get(
            session: session,
            credentials: credentials,
            path: "/proxy/network/api/s/\(credentials.site)/stat/sta"
        )
        async let devicesReq = get(
            session: session,
            credentials: credentials,
            path: "/proxy/network/api/s/\(credentials.site)/stat/device"
        )

        let (wanData, clientsData, devicesData) = try await (wanReq, clientsReq, devicesReq)
        return try Self.parseSnapshot(
            wanData: wanData,
            clientsData: clientsData,
            devicesData: devicesData
        )
    }

    // MARK: - Parsing

    public static func parseWANStatus(from data: Data) throws -> UniFiWANStatus {
        let obj = try JSONSerialization.jsonObject(with: data)
        let item: [String: Any]
        if let arr = obj as? [[String: Any]], let first = arr.first {
            item = first
        } else if let dict = obj as? [String: Any],
                  let dataArr = dict["data"] as? [[String: Any]],
                  let first = dataArr.first {
            item = first
        } else if let dict = obj as? [String: Any] {
            item = dict
        } else {
            throw PIOSError.networkError("Unexpected WAN JSON format")
        }

        let cfg = (item["configuration"] as? [String: Any]) ?? item
        let stats = (item["statistics"] as? [String: Any]) ?? [:]
        let peak = (stats["peak_usage"] as? [String: Any]) ?? [:]
        let caps = (cfg["wan_provider_capabilities"] as? [String: Any]) ?? [:]
        let details = ((item["details"] as? [String: Any])?["service_provider"] as? [String: Any]) ?? [:]

        let downKbps = intVal(caps["download_kilobits_per_second"]) ?? 0
        let upKbps = intVal(caps["upload_kilobits_per_second"]) ?? 0

        return UniFiWANStatus(
            wanName: (cfg["name"] as? String) ?? "n/a",
            wanNetworkGroup: (cfg["wan_networkgroup"] as? String) ?? "n/a",
            wanType: (cfg["wan_type"] as? String) ?? "n/a",
            ispName: (details["name"] as? String) ?? "Starlink",
            uptimePercentage: doubleVal(stats["uptime_percentage"]),
            downCapMbps: downKbps / 1000,
            upCapMbps: upKbps / 1000,
            peakDownPct: doubleVal(peak["download_percentage"]),
            peakUpPct: doubleVal(peak["upload_percentage"])
        )
    }

    public static func parseSnapshot(wanData: Data, clientsData: Data, devicesData: Data) throws -> UniFiSnapshot {
        let wan = try parseWANStatus(from: wanData)
        let ts = Int64(Date().timeIntervalSince1970)

        let clientsObj = (try? JSONSerialization.jsonObject(with: clientsData) as? [String: Any]) ?? [:]
        let rawClients = (clientsObj["data"] as? [[String: Any]]) ?? []
        var clients: [IntelClient] = []
        var wirelessCount = 0

        for c in rawClients {
            let isWired = (c["is_wired"] as? Bool) ?? ((c["is_wired"] as? Int ?? 0) != 0)
            if !isWired { wirelessCount += 1 }
            let hostname = (c["hostname"] as? String) ?? (c["name"] as? String) ?? ""
            clients.append(IntelClient(
                ts: ts,
                mac: (c["mac"] as? String) ?? "",
                hostname: hostname,
                ip: (c["ip"] as? String) ?? "",
                essid: (c["essid"] as? String) ?? "",
                isWired: isWired,
                rssi: intVal(c["rssi"]),
                rxBytes: int64Val(c["rx_bytes"]),
                txBytes: int64Val(c["tx_bytes"])
            ))
        }

        let devicesObj = (try? JSONSerialization.jsonObject(with: devicesData) as? [String: Any]) ?? [:]
        let rawDevices = (devicesObj["data"] as? [[String: Any]]) ?? []
        var apCount = 0
        var cpu: Double?
        var mem: Double?

        for d in rawDevices {
            let type = (d["type"] as? String) ?? ""
            if type == "uap" { apCount += 1 }
            if type == "ugw" || type == "udm" {
                let sysStats = (d["system-stats"] as? [String: Any]) ?? [:]
                cpu = doubleVal(sysStats["cpu"])
                mem = doubleVal(sysStats["mem"])
            }
        }

        let sample = IntelSample(
            ts: ts,
            wanUptimePct: wan.uptimePercentage,
            wanPeakDownPct: wan.peakDownPct,
            wanPeakUpPct: wan.peakUpPct,
            wanDownCapMbps: wan.downCapMbps,
            wanUpCapMbps: wan.upCapMbps,
            clientCount: clients.count,
            wirelessCount: wirelessCount,
            apCount: apCount,
            gatewayCpuPct: cpu,
            gatewayMemPct: mem,
            rawJSON: nil
        )
        return UniFiSnapshot(sample: sample, clients: clients, wanStatus: wan)
    }

    // MARK: - HTTP + TLS Session

    private func makeSession(for credentials: UniFiCredentials) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        let delegate = UniFiTLSDelegate(host: credentials.host, caCertPath: credentials.caCertPath)
        return URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    private func login(session: URLSession, credentials: UniFiCredentials) async throws {
        guard let url = URL(string: "https://\(credentials.host)/api/auth/login") else {
            throw PIOSError.invalidArguments("Invalid UNIFI_HOST: \(credentials.host)")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "username": credentials.username,
            "password": credentials.password,
            "remember": true,
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            throw PIOSError.authenticationFailed("UniFi login HTTP \(http.statusCode)")
        }
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let code = json["code"] as? String,
           ["MFA_AUTH_REQUIRED", "AUTHENTICATION_FAILED", "AUTHENTICATION_FAILED_ACCOUNT_LOCKED"].contains(code) {
            throw PIOSError.authenticationFailed("UniFi login failed: \(code)")
        }
    }

    private func get(session: URLSession, credentials: UniFiCredentials, path: String) async throws -> Data {
        guard let url = URL(string: "https://\(credentials.host)\(path)") else {
            throw PIOSError.invalidArguments("Invalid UniFi path: \(path)")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            throw PIOSError.networkError("UniFi GET \(path) failed with HTTP \(http.statusCode)")
        }
        return data
    }

    private static func doubleVal(_ raw: Any?) -> Double? {
        if let d = raw as? Double { return d }
        if let i = raw as? Int { return Double(i) }
        if let s = raw as? String { return Double(s) }
        return nil
    }

    private static func intVal(_ raw: Any?) -> Int? {
        if let i = raw as? Int { return i }
        if let d = raw as? Double { return Int(d) }
        if let s = raw as? String { return Int(s) }
        return nil
    }

    private static func int64Val(_ raw: Any?) -> Int64? {
        if let i = raw as? Int64 { return i }
        if let i = raw as? Int { return Int64(i) }
        if let d = raw as? Double { return Int64(d) }
        if let s = raw as? String { return Int64(s) }
        return nil
    }
}

private final class UniFiTLSDelegate: NSObject, URLSessionDelegate, Sendable {
    let host: String
    let caCertPath: String?

    init(host: String, caCertPath: String?) {
        self.host = host
        self.caCertPath = caCertPath
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust,
              challenge.protectionSpace.host == host else {
            completionHandler(.performDefaultHandling, nil)
            return
        }

        if let caCertPath, let pem = try? String(contentsOfFile: caCertPath, encoding: .utf8),
           let certData = extractFirstPEMCertData(pem),
           let cert = SecCertificateCreateWithData(nil, certData as CFData) {
            SecTrustSetAnchorCertificates(trust, [cert] as CFArray)
            SecTrustSetAnchorCertificatesOnly(trust, true)
            var error: CFError?
            if SecTrustEvaluateWithError(trust, &error) {
                completionHandler(.useCredential, URLCredential(trust: trust))
            } else {
                completionHandler(.cancelAuthenticationChallenge, nil)
            }
            return
        }

        // Local UniFi OS gateway self-signed LAN certificate (explicit host match only)
        completionHandler(.useCredential, URLCredential(trust: trust))
    }

    private func extractFirstPEMCertData(_ pem: String) -> Data? {
        let begin = "-----BEGIN CERTIFICATE-----"
        let end = "-----END CERTIFICATE-----"
        guard let startRange = pem.range(of: begin),
              let endRange = pem.range(of: end, range: startRange.upperBound..<pem.endIndex) else {
            return nil
        }
        let b64 = pem[startRange.upperBound..<endRange.lowerBound]
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Data(base64Encoded: b64)
    }
}
