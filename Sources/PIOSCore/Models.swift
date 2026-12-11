import Foundation

/// Typed errors across PIOSCore.
public enum PIOSError: Error, LocalizedError, Equatable, Sendable {
    case workspaceNotFound(String)
    case missingCredentials(String)
    case invalidArguments(String)
    case authenticationFailed(String)
    case networkError(String)
    case databaseError(String)
    case reminderAccessDenied(String)

    public var errorDescription: String? {
        switch self {
        case .workspaceNotFound(let msg),
             .missingCredentials(let msg),
             .invalidArguments(let msg),
             .authenticationFailed(let msg),
             .networkError(let msg),
             .databaseError(let msg),
             .reminderAccessDenied(let msg):
            return msg
        }
    }
}

/// UniFi gateway connection credentials loaded from `config/.unifi.local.env` and/or environment variables.
public struct UniFiCredentials: Equatable, Sendable {
    public var host: String
    public var site: String
    public var username: String
    public var password: String
    public var caCertPath: String?

    public init(
        host: String = "192.168.0.1",
        site: String = "default",
        username: String = "",
        password: String = "",
        caCertPath: String? = nil
    ) {
        self.host = host
        self.site = site
        self.username = username
        self.password = password
        self.caCertPath = caCertPath
    }

    public var hasCredentials: Bool {
        !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Exact JSON schema parity with `scripts/lib/network_score.py` `score_from_report`.
public struct ReportScoreResult: Codable, Equatable, Sendable {
    public struct Checks: Codable, Equatable, Sendable {
        public var passBaseline: Bool
        public var warnNotBehind: Bool
        public var wanAPI: Bool
        public var noHardFail: Bool

        public enum CodingKeys: String, CodingKey {
            case passBaseline = "pass_baseline"
            case warnNotBehind = "warn_not_behind"
            case wanAPI = "wan_api"
            case noHardFail = "no_hard_fail"
        }

        public init(passBaseline: Bool, warnNotBehind: Bool, wanAPI: Bool, noHardFail: Bool) {
            self.passBaseline = passBaseline
            self.warnNotBehind = warnNotBehind
            self.wanAPI = wanAPI
            self.noHardFail = noHardFail
        }
    }

    public var networkScore: Int
    public var uptime24hPct: Double?
    public var checks: Checks
    public var deductions: [String]
    public var notes: [String]

    public enum CodingKeys: String, CodingKey {
        case networkScore = "network_score"
        case uptime24hPct = "uptime_24h_pct"
        case checks
        case deductions
        case notes
    }

    public init(
        networkScore: Int,
        uptime24hPct: Double?,
        checks: Checks,
        deductions: [String],
        notes: [String]
    ) {
        self.networkScore = networkScore
        self.uptime24hPct = uptime24hPct
        self.checks = checks
        self.deductions = deductions
        self.notes = notes
    }
}

/// Exact JSON schema parity with `score_from_intel`.
public struct IntelScoreResult: Codable, Equatable, Sendable {
    public var networkScore: Int
    public var notes: [String]

    public enum CodingKeys: String, CodingKey {
        case networkScore = "network_score"
        case notes
    }

    public init(networkScore: Int, notes: [String]) {
        self.networkScore = networkScore
        self.notes = notes
    }
}

/// SQLite `samples` row.
public struct IntelSample: Codable, Equatable, Identifiable, Sendable {
    public var id: Int64
    public var ts: Int64
    public var wanUptimePct: Double?
    public var wanPeakDownPct: Double?
    public var wanPeakUpPct: Double?
    public var wanDownCapMbps: Int?
    public var wanUpCapMbps: Int?
    public var clientCount: Int?
    public var wirelessCount: Int?
    public var apCount: Int?
    public var gatewayCpuPct: Double?
    public var gatewayMemPct: Double?
    public var rawJSON: String?

    public init(
        id: Int64 = 0,
        ts: Int64,
        wanUptimePct: Double? = nil,
        wanPeakDownPct: Double? = nil,
        wanPeakUpPct: Double? = nil,
        wanDownCapMbps: Int? = nil,
        wanUpCapMbps: Int? = nil,
        clientCount: Int? = nil,
        wirelessCount: Int? = nil,
        apCount: Int? = nil,
        gatewayCpuPct: Double? = nil,
        gatewayMemPct: Double? = nil,
        rawJSON: String? = nil
    ) {
        self.id = id
        self.ts = ts
        self.wanUptimePct = wanUptimePct
        self.wanPeakDownPct = wanPeakDownPct
        self.wanPeakUpPct = wanPeakUpPct
        self.wanDownCapMbps = wanDownCapMbps
        self.wanUpCapMbps = wanUpCapMbps
        self.clientCount = clientCount
        self.wirelessCount = wirelessCount
        self.apCount = apCount
        self.gatewayCpuPct = gatewayCpuPct
        self.gatewayMemPct = gatewayMemPct
        self.rawJSON = rawJSON
    }
}

/// SQLite `clients` row.
public struct IntelClient: Codable, Equatable, Identifiable, Sendable {
    public var id: Int64
    public var sampleID: Int64
    public var ts: Int64
    public var mac: String
    public var hostname: String
    public var ip: String
    public var essid: String
    public var isWired: Bool
    public var rssi: Int?
    public var rxBytes: Int64?
    public var txBytes: Int64?

    public init(
        id: Int64 = 0,
        sampleID: Int64 = 0,
        ts: Int64,
        mac: String,
        hostname: String,
        ip: String,
        essid: String,
        isWired: Bool,
        rssi: Int? = nil,
        rxBytes: Int64? = nil,
        txBytes: Int64? = nil
    ) {
        self.id = id
        self.sampleID = sampleID
        self.ts = ts
        self.mac = mac
        self.hostname = hostname
        self.ip = ip
        self.essid = essid
        self.isWired = isWired
        self.rssi = rssi
        self.rxBytes = rxBytes
        self.txBytes = txBytes
    }
}

/// SQLite `events` row.
public struct IntelEvent: Codable, Equatable, Identifiable, Sendable {
    public var id: Int64
    public var ts: Int64
    public var kind: String
    public var severity: String
    public var message: String
    public var payloadJSON: String?

    public init(
        id: Int64 = 0,
        ts: Int64,
        kind: String,
        severity: String = "info",
        message: String,
        payloadJSON: String? = nil
    ) {
        self.id = id
        self.ts = ts
        self.kind = kind
        self.severity = severity
        self.message = message
        self.payloadJSON = payloadJSON
    }
}

/// Parsed WAN status snapshot from UniFi API.
public struct UniFiWANStatus: Equatable, Sendable {
    public var wanName: String
    public var wanNetworkGroup: String
    public var wanType: String
    public var ispName: String
    public var uptimePercentage: Double?
    public var downCapMbps: Int
    public var upCapMbps: Int
    public var peakDownPct: Double?
    public var peakUpPct: Double?

    public init(
        wanName: String,
        wanNetworkGroup: String,
        wanType: String,
        ispName: String,
        uptimePercentage: Double?,
        downCapMbps: Int,
        upCapMbps: Int,
        peakDownPct: Double?,
        peakUpPct: Double?
    ) {
        self.wanName = wanName
        self.wanNetworkGroup = wanNetworkGroup
        self.wanType = wanType
        self.ispName = ispName
        self.uptimePercentage = uptimePercentage
        self.downCapMbps = downCapMbps
        self.upCapMbps = upCapMbps
        self.peakDownPct = peakDownPct
        self.peakUpPct = peakUpPct
    }
}

/// Full UniFi intel snapshot collected in one cycle.
public struct UniFiSnapshot: Equatable, Sendable {
    public var sample: IntelSample
    public var clients: [IntelClient]
    public var wanStatus: UniFiWANStatus

    public init(sample: IntelSample, clients: [IntelClient], wanStatus: UniFiWANStatus) {
        self.sample = sample
        self.clients = clients
        self.wanStatus = wanStatus
    }
}

/// Snapshot written to `data/intelligence/ha_state.json`.
public struct HAStateSnapshot: Codable, Equatable, Sendable {
    public var ts: Int64
    public var wanUptimePct: Double?
    public var wanPeakDownPct: Double?
    public var wanPeakUpPct: Double?
    public var clientCount: Int?
    public var wirelessCount: Int?
    public var apCount: Int?
    public var gatewayCpuPct: Double?
    public var gatewayMemPct: Double?
    public var networkScore: Int

    public enum CodingKeys: String, CodingKey {
        case ts
        case wanUptimePct = "wan_uptime_pct"
        case wanPeakDownPct = "wan_peak_down_pct"
        case wanPeakUpPct = "wan_peak_up_pct"
        case clientCount = "client_count"
        case wirelessCount = "wireless_count"
        case apCount = "ap_count"
        case gatewayCpuPct = "gateway_cpu_pct"
        case gatewayMemPct = "gateway_mem_pct"
        case networkScore = "network_score"
    }
}

/// Local macOS interface and gateway reachability validation result.
public struct LocalNetworkCheckResult: Equatable, Sendable {
    public var activeInterfaces: [String]
    public var ipv4Addresses: [String]
    public var gatewayHost: String
    public var gatewayReachable: Bool
    public var dnsResolves: Bool
    public var tokens: [String]

    public var isHealthy: Bool {
        gatewayReachable && dnsResolves && !ipv4Addresses.isEmpty
    }
}

/// Morning intelligence digest computed from SQLite.
public struct MorningDigest: Equatable, Sendable {
    public var latestSample: IntelSample?
    public var samplesCount: Int
    public var avgUptimePct: Double?
    public var avgPeakDownPct: Double?
    public var avgPeakUpPct: Double?
    public var avgClientCount: Double?
    public var avgWirelessCount: Double?
    public var avgGatewayCpuPct: Double?
    public var avgGatewayMemPct: Double?
    public var weakClients: [IntelClient]
    public var recentEvents: [IntelEvent]
    public var score: IntelScoreResult
    public var markdown: String
}

/// Saved report metadata for UI/CLI browsing.
public struct ReportFileItem: Identifiable, Equatable, Sendable {
    public var id: String { url.path }
    public var url: URL
    public var name: String
    public var modifiedAt: Date
    public var sizeBytes: Int64
}

/// Overall PIOS status summary.
public struct PIOSStatusSummary: Equatable, Sendable {
    public var workspaceRoot: String
    public var credentialsConfigured: Bool
    public var unifiHost: String
    public var databaseExists: Bool
    public var sampleCount: Int
    public var latestScore: Int?
    public var latestReportName: String?
}
