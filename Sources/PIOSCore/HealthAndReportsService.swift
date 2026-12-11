import Darwin
import Foundation

/// Orchestrates local network validation, UniFi daily health reports, intel collection, morning digests, and report pruning.
public struct HealthAndReportsService: Sendable {
    public let workspace: PIOSWorkspace
    public let unifi: any UniFiFetching

    public init(workspace: PIOSWorkspace, unifi: any UniFiFetching = LiveUniFiClient()) {
        self.workspace = workspace
        self.unifi = unifi
    }

    // MARK: - Local Network Validation

    public func checkLocalNetwork(gatewayHost: String = "192.168.0.1") -> LocalNetworkCheckResult {
        var interfaces: [String] = []
        var ips: [String] = []

        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&ifaddr) == 0, let first = ifaddr {
            defer { freeifaddrs(first) }
            var ptr: UnsafeMutablePointer<ifaddrs>? = first
            while let current = ptr {
                let flags = Int32(current.pointee.ifa_flags)
                let isUp = (flags & IFF_UP) != 0
                let isLoopback = (flags & IFF_LOOPBACK) != 0
                if isUp && !isLoopback,
                   let addr = current.pointee.ifa_addr,
                   addr.pointee.sa_family == UInt8(AF_INET) {
                    let name = String(cString: current.pointee.ifa_name)
                    var hostBuf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostBuf, socklen_t(hostBuf.count), nil, 0, NI_NUMERICHOST) == 0 {
                        let ip = String(decoding: hostBuf.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
                        interfaces.append(name)
                        ips.append(ip)
                    }
                }
                ptr = current.pointee.ifa_next
            }
        }

        let gatewayReachable = probeTCPPort(host: gatewayHost, port: 443, timeoutMs: 1200)
        let dnsResolves = probeDNS(hostname: "one.one.one.one")

        var tokens: [String] = []
        if ips.isEmpty || !dnsResolves {
            tokens.append("FAIL_NETWORK_UNSTABLE")
        } else if gatewayReachable {
            tokens.append("PASS_UNIFI_BASELINE_READY")
        } else {
            tokens.append("WARN_CLIENT_NOT_BEHIND_UNIFI")
        }

        return LocalNetworkCheckResult(
            activeInterfaces: interfaces,
            ipv4Addresses: ips,
            gatewayHost: gatewayHost,
            gatewayReachable: gatewayReachable,
            dnsResolves: dnsResolves,
            tokens: tokens
        )
    }

    // MARK: - Daily Health

    public func runDailyHealth() async throws -> (reportURL: URL, scoreURL: URL, score: ReportScoreResult, reportText: String) {
        try FileManager.default.createDirectory(at: workspace.reportsDirURL, withIntermediateDirectories: true)

        let creds = workspace.loadUniFiCredentials()
        let local = checkLocalNetwork(gatewayHost: creds.host)

        var lines: [String] = []
        let ts = Self.fileTimestampNow()
        lines.append("==================================================")
        lines.append("Date")
        lines.append("==================================================")
        lines.append(ISO8601DateFormatter().string(from: Date()))
        lines.append(ProcessInfo.processInfo.hostName)
        lines.append("")
        lines.append("==================================================")
        lines.append("Network Validation")
        lines.append("==================================================")
        lines.append("Interfaces: \(local.activeInterfaces.joined(separator: ", "))")
        lines.append("IPv4: \(local.ipv4Addresses.joined(separator: ", "))")
        lines.append("Gateway (\(creds.host):443): \(local.gatewayReachable ? "reachable" : "unreachable")")
        lines.append("DNS (one.one.one.one): \(local.dnsResolves ? "ok" : "failed")")
        for token in local.tokens {
            lines.append(token)
        }
        lines.append("")
        lines.append("==================================================")
        lines.append("WAN API Status (local admin)")
        lines.append("==================================================")

        var wanOK = false
        if creds.hasCredentials {
            do {
                let wan = try await unifi.fetchWANStatus(credentials: creds)
                wanOK = true
                lines.append("WAN name:           \(wan.wanName)")
                lines.append("WAN networkgroup:   \(wan.wanNetworkGroup)")
                lines.append("WAN type:           \(wan.wanType)")
                lines.append("ISP:                \(wan.ispName)")
                lines.append("Uptime (24h):       \(wan.uptimePercentage.map { String(format: "%.1f", $0) } ?? "n/a")%")
                lines.append("ISP cap download:   \(wan.downCapMbps) Mbps")
                lines.append("ISP cap upload:     \(wan.upCapMbps) Mbps")
                lines.append("Peak download:      \(wan.peakDownPct.map { String(format: "%.1f", $0) } ?? "n/a")%")
                lines.append("Peak upload:        \(wan.peakUpPct.map { String(format: "%.1f", $0) } ?? "n/a")%")
                lines.append("PASS_WAN_STATUS_READ")
            } catch {
                lines.append("WARN: WAN API status failed (\(error.localizedDescription))")
            }
        } else {
            lines.append("SKIP: No .unifi.local.env — create from .unifi.local.env.example after local admin setup")
        }

        let partialBody = lines.joined(separator: "\n")
        let score = NetworkScoreEngine.scoreFromReport(partialBody, wanOK: wanOK)

        lines.append("")
        lines.append("==================================================")
        lines.append("Network Score (structured)")
        lines.append("==================================================")
        lines.append("Network Score:     \(score.networkScore)%")
        lines.append("Uptime (24h):      \(score.uptime24hPct.map { String(format: "%.1f", $0) } ?? "n/a")%")
        lines.append("WAN API:           \(score.checks.wanAPI ? "ok" : "fail/skip")")
        lines.append("Deductions:        \(score.deductions.isEmpty ? "none" : score.deductions.joined(separator: ", "))")

        let fullText = lines.joined(separator: "\n") + "\n"
        let reportURL = workspace.reportsDirURL.appendingPathComponent("daily_health_\(ts).txt")
        let scoreURL = workspace.reportsDirURL.appendingPathComponent("daily_health_\(ts).score.json")

        try Data(fullText.utf8).write(to: reportURL, options: .atomic)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        var scoreData = try encoder.encode(score)
        scoreData.append(0x0A)
        try scoreData.write(to: scoreURL, options: .atomic)

        return (reportURL, scoreURL, score, fullText)
    }

    // MARK: - Intel Collection

    public func collectIntel() async throws -> (sampleID: Int64, snapshot: UniFiSnapshot, haState: HAStateSnapshot) {
        let creds = workspace.loadUniFiCredentials()
        let snapshot = try await unifi.collectSnapshot(credentials: creds)
        let db = IntelDatabase(dbURL: workspace.intelDBURL, schemaURL: workspace.schemaURL)
        let sampleID = try db.insertSample(snapshot.sample, clients: snapshot.clients)

        let weakCount = snapshot.clients.filter { !$0.isWired && ($0.rssi ?? 0) < -75 }.count
        let score = NetworkScoreEngine.scoreFromIntel(
            wanUptimePct: snapshot.sample.wanUptimePct,
            weakClientCount: weakCount
        )

        let haState = HAStateSnapshot(
            ts: snapshot.sample.ts,
            wanUptimePct: snapshot.sample.wanUptimePct,
            wanPeakDownPct: snapshot.sample.wanPeakDownPct,
            wanPeakUpPct: snapshot.sample.wanPeakUpPct,
            clientCount: snapshot.sample.clientCount,
            wirelessCount: snapshot.sample.wirelessCount,
            apCount: snapshot.sample.apCount,
            gatewayCpuPct: snapshot.sample.gatewayCpuPct,
            gatewayMemPct: snapshot.sample.gatewayMemPct,
            networkScore: score.networkScore
        )

        try FileManager.default.createDirectory(at: workspace.intelligenceDirURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        var haData = try encoder.encode(haState)
        haData.append(0x0A)
        try haData.write(to: workspace.haStateURL, options: .atomic)

        return (sampleID, snapshot, haState)
    }

    // MARK: - Morning Digest & Pruning

    public func generateMorningDigest(hours: Int = 24, writeToFile: Bool = true) throws -> (digest: MorningDigest, reportURL: URL?) {
        let db = IntelDatabase(dbURL: workspace.intelDBURL, schemaURL: workspace.schemaURL)
        let digest = try db.buildMorningDigest(hours: hours)
        guard writeToFile else {
            return (digest, nil)
        }
        try FileManager.default.createDirectory(at: workspace.reportsDirURL, withIntermediateDirectories: true)
        let reportURL = workspace.reportsDirURL.appendingPathComponent("intel_morning_\(Self.fileTimestampNow()).md")
        try Data(digest.markdown.utf8).write(to: reportURL, options: .atomic)
        return (digest, reportURL)
    }

    /// Prunes generated reports older than `olderThanDays` (default 30), preserving `executive_report_*.md`.
    public func pruneReports(olderThanDays: Int = 30, dryRun: Bool = false) throws -> [URL] {
        let fm = FileManager.default
        try fm.createDirectory(at: workspace.reportsDirURL, withIntermediateDirectories: true)
        let cutoff = Date().addingTimeInterval(-Double(olderThanDays) * 86400.0)

        let items = try fm.contentsOfDirectory(
            at: workspace.reportsDirURL,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )

        var removed: [URL] = []
        for url in items {
            let name = url.lastPathComponent
            if name.hasPrefix("executive_report_") && name.hasSuffix(".md") {
                continue
            }
            let vals = try url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey])
            guard vals.isRegularFile == true, let mdate = vals.contentModificationDate else { continue }
            if mdate < cutoff {
                if !dryRun {
                    try fm.removeItem(at: url)
                }
                removed.append(url)
            }
        }
        return removed.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    public func listReports() -> [ReportFileItem] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: workspace.reportsDirURL,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return urls.compactMap { url -> ReportFileItem? in
            guard let vals = try? url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey]),
                  vals.isRegularFile == true else { return nil }
            return ReportFileItem(
                url: url,
                name: url.lastPathComponent,
                modifiedAt: vals.contentModificationDate ?? .distantPast,
                sizeBytes: Int64(vals.fileSize ?? 0)
            )
        }
        .sorted { $0.modifiedAt > $1.modifiedAt }
    }

    public func statusSummary() -> PIOSStatusSummary {
        let creds = workspace.loadUniFiCredentials()
        let dbExists = FileManager.default.fileExists(atPath: workspace.intelDBURL.path)
        let db = IntelDatabase(dbURL: workspace.intelDBURL, schemaURL: workspace.schemaURL)
        let count = db.sampleCount()

        let reports = listReports()
        let latestScoreItem = reports.first { $0.name.hasSuffix(".score.json") }
        var latestScore: Int?
        if let scoreURL = latestScoreItem?.url,
           let data = try? Data(contentsOf: scoreURL),
           let decoded = try? JSONDecoder().decode(ReportScoreResult.self, from: data) {
            latestScore = decoded.networkScore
        }

        return PIOSStatusSummary(
            workspaceRoot: workspace.rootURL.path,
            credentialsConfigured: creds.hasCredentials,
            unifiHost: creds.host,
            databaseExists: dbExists,
            sampleCount: count,
            latestScore: latestScore,
            latestReportName: reports.first?.name
        )
    }

    // MARK: - Private Network Probes

    private func probeDNS(hostname: String) -> Bool {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var res: UnsafeMutablePointer<addrinfo>?
        let rc = getaddrinfo(hostname, "443", &hints, &res)
        if let res { freeaddrinfo(res) }
        return rc == 0
    }

    private func probeTCPPort(host: String, port: UInt16, timeoutMs: Int32) -> Bool {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_STREAM
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, String(port), &hints, &res) == 0, let info = res else {
            return false
        }
        defer { freeaddrinfo(info) }

        let sock = Darwin.socket(info.pointee.ai_family, info.pointee.ai_socktype, info.pointee.ai_protocol)
        guard sock >= 0 else { return false }
        defer { Darwin.close(sock) }

        let flags = fcntl(sock, F_GETFL, 0)
        _ = fcntl(sock, F_SETFL, flags | O_NONBLOCK)

        let rc = Darwin.connect(sock, info.pointee.ai_addr, info.pointee.ai_addrlen)
        if rc == 0 { return true }
        if errno != EINPROGRESS { return false }

        var pfd = pollfd(fd: sock, events: Int16(POLLOUT), revents: 0)
        let pollRC = Darwin.poll(&pfd, 1, timeoutMs)
        guard pollRC > 0 else { return false }

        var soError: Int32 = 0
        var len = socklen_t(MemoryLayout<Int32>.size)
        getsockopt(sock, SOL_SOCKET, SO_ERROR, &soError, &len)
        return soError == 0
    }

    private static func fileTimestampNow() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: Date())
    }
}
