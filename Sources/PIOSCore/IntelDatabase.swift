import Foundation
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Pure Swift wrapper over system `libsqlite3` matching `config/schema.sql`.
public final class IntelDatabase: @unchecked Sendable {
    public let dbURL: URL
    private let schemaSQL: String

    private static let embeddedSchemaSQL = """
    PRAGMA journal_mode=WAL;
    CREATE TABLE IF NOT EXISTS meta (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS samples (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      ts INTEGER NOT NULL,
      wan_uptime_pct REAL,
      wan_peak_down_pct REAL,
      wan_peak_up_pct REAL,
      wan_down_cap_mbps INTEGER,
      wan_up_cap_mbps INTEGER,
      client_count INTEGER,
      wireless_count INTEGER,
      ap_count INTEGER,
      gateway_cpu_pct REAL,
      gateway_mem_pct REAL,
      raw_json TEXT
    );
    CREATE INDEX IF NOT EXISTS idx_samples_ts ON samples(ts);
    CREATE TABLE IF NOT EXISTS clients (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      sample_id INTEGER NOT NULL REFERENCES samples(id) ON DELETE CASCADE,
      ts INTEGER NOT NULL,
      mac TEXT,
      hostname TEXT,
      ip TEXT,
      essid TEXT,
      is_wired INTEGER,
      rssi INTEGER,
      rx_bytes INTEGER,
      tx_bytes INTEGER
    );
    CREATE INDEX IF NOT EXISTS idx_clients_ts ON clients(ts);
    CREATE INDEX IF NOT EXISTS idx_clients_mac_ts ON clients(mac, ts);
    CREATE TABLE IF NOT EXISTS events (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      ts INTEGER NOT NULL,
      kind TEXT NOT NULL,
      severity TEXT,
      message TEXT,
      payload_json TEXT
    );
    CREATE INDEX IF NOT EXISTS idx_events_ts ON events(ts);
    INSERT OR IGNORE INTO meta(key, value) VALUES ('schema_version', '1');
    """

    public init(dbURL: URL, schemaURL: URL? = nil) {
        self.dbURL = dbURL
        if let schemaURL, let text = try? String(contentsOf: schemaURL, encoding: .utf8) {
            self.schemaSQL = text
        } else {
            self.schemaSQL = Self.embeddedSchemaSQL
        }
    }

    public func ensureInitialized() throws {
        try FileManager.default.createDirectory(at: dbURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let db = try openConnection()
        defer { sqlite3_close(db) }
        try exec(schemaSQL, on: db)
    }

    @discardableResult
    public func insertSample(_ sample: IntelSample, clients: [IntelClient]) throws -> Int64 {
        try ensureInitialized()
        let db = try openConnection()
        defer { sqlite3_close(db) }
        try exec("PRAGMA foreign_keys=ON; BEGIN IMMEDIATE TRANSACTION;", on: db)

        do {
            let insertSampleSQL = """
            INSERT INTO samples(
              ts, wan_uptime_pct, wan_peak_down_pct, wan_peak_up_pct,
              wan_down_cap_mbps, wan_up_cap_mbps, client_count, wireless_count,
              ap_count, gateway_cpu_pct, gateway_mem_pct, raw_json
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, insertSampleSQL, -1, &stmt, nil) == SQLITE_OK, let stmt else {
                throw PIOSError.databaseError(lastError(on: db))
            }
            defer { sqlite3_finalize(stmt) }

            sqlite3_bind_int64(stmt, 1, sample.ts)
            bindOptionalDouble(stmt, 2, sample.wanUptimePct)
            bindOptionalDouble(stmt, 3, sample.wanPeakDownPct)
            bindOptionalDouble(stmt, 4, sample.wanPeakUpPct)
            bindOptionalInt(stmt, 5, sample.wanDownCapMbps)
            bindOptionalInt(stmt, 6, sample.wanUpCapMbps)
            bindOptionalInt(stmt, 7, sample.clientCount)
            bindOptionalInt(stmt, 8, sample.wirelessCount)
            bindOptionalInt(stmt, 9, sample.apCount)
            bindOptionalDouble(stmt, 10, sample.gatewayCpuPct)
            bindOptionalDouble(stmt, 11, sample.gatewayMemPct)
            bindOptionalText(stmt, 12, sample.rawJSON)

            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw PIOSError.databaseError(lastError(on: db))
            }
            let sampleID = sqlite3_last_insert_rowid(db)

            let insertClientSQL = """
            INSERT INTO clients(
              sample_id, ts, mac, hostname, ip, essid, is_wired, rssi, rx_bytes, tx_bytes
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
            var cStmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, insertClientSQL, -1, &cStmt, nil) == SQLITE_OK, let cStmt else {
                throw PIOSError.databaseError(lastError(on: db))
            }
            defer { sqlite3_finalize(cStmt) }

            for client in clients {
                sqlite3_reset(cStmt)
                sqlite3_clear_bindings(cStmt)
                sqlite3_bind_int64(cStmt, 1, sampleID)
                sqlite3_bind_int64(cStmt, 2, sample.ts)
                bindOptionalText(cStmt, 3, client.mac)
                bindOptionalText(cStmt, 4, client.hostname)
                bindOptionalText(cStmt, 5, client.ip)
                bindOptionalText(cStmt, 6, client.essid)
                sqlite3_bind_int(cStmt, 7, client.isWired ? 1 : 0)
                bindOptionalInt(cStmt, 8, client.rssi)
                bindOptionalInt64(cStmt, 9, client.rxBytes)
                bindOptionalInt64(cStmt, 10, client.txBytes)
                guard sqlite3_step(cStmt) == SQLITE_DONE else {
                    throw PIOSError.databaseError(lastError(on: db))
                }
            }

            try exec("COMMIT;", on: db)
            return sampleID
        } catch {
            try? exec("ROLLBACK;", on: db)
            throw error
        }
    }

    public func insertEvent(_ event: IntelEvent) throws {
        try ensureInitialized()
        let db = try openConnection()
        defer { sqlite3_close(db) }
        let sql = "INSERT INTO events(ts, kind, severity, message, payload_json) VALUES (?, ?, ?, ?, ?);"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw PIOSError.databaseError(lastError(on: db))
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, event.ts)
        bindOptionalText(stmt, 2, event.kind)
        bindOptionalText(stmt, 3, event.severity)
        bindOptionalText(stmt, 4, event.message)
        bindOptionalText(stmt, 5, event.payloadJSON)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw PIOSError.databaseError(lastError(on: db))
        }
    }

    public func sampleCount() -> Int {
        guard FileManager.default.fileExists(atPath: dbURL.path),
              let db = try? openConnection() else { return 0 }
        defer { sqlite3_close(db) }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM samples;", -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return 0
        }
        defer { sqlite3_finalize(stmt) }
        if sqlite3_step(stmt) == SQLITE_ROW {
            return Int(sqlite3_column_int64(stmt, 0))
        }
        return 0
    }

    public func recentSamples(limit: Int = 50, sinceTimestamp: Int64? = nil) throws -> [IntelSample] {
        guard FileManager.default.fileExists(atPath: dbURL.path) else { return [] }
        let db = try openConnection()
        defer { sqlite3_close(db) }

        let sql: String
        if sinceTimestamp != nil {
            sql = """
            SELECT id, ts, wan_uptime_pct, wan_peak_down_pct, wan_peak_up_pct,
                   wan_down_cap_mbps, wan_up_cap_mbps, client_count, wireless_count,
                   ap_count, gateway_cpu_pct, gateway_mem_pct, raw_json
            FROM samples WHERE ts >= ? ORDER BY ts DESC LIMIT ?;
            """
        } else {
            sql = """
            SELECT id, ts, wan_uptime_pct, wan_peak_down_pct, wan_peak_up_pct,
                   wan_down_cap_mbps, wan_up_cap_mbps, client_count, wireless_count,
                   ap_count, gateway_cpu_pct, gateway_mem_pct, raw_json
            FROM samples ORDER BY ts DESC LIMIT ?;
            """
        }

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw PIOSError.databaseError(lastError(on: db))
        }
        defer { sqlite3_finalize(stmt) }

        if let since = sinceTimestamp {
            sqlite3_bind_int64(stmt, 1, since)
            sqlite3_bind_int(stmt, 2, Int32(limit))
        } else {
            sqlite3_bind_int(stmt, 1, Int32(limit))
        }

        var rows: [IntelSample] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            rows.append(IntelSample(
                id: sqlite3_column_int64(stmt, 0),
                ts: sqlite3_column_int64(stmt, 1),
                wanUptimePct: optDouble(stmt, 2),
                wanPeakDownPct: optDouble(stmt, 3),
                wanPeakUpPct: optDouble(stmt, 4),
                wanDownCapMbps: optInt(stmt, 5),
                wanUpCapMbps: optInt(stmt, 6),
                clientCount: optInt(stmt, 7),
                wirelessCount: optInt(stmt, 8),
                apCount: optInt(stmt, 9),
                gatewayCpuPct: optDouble(stmt, 10),
                gatewayMemPct: optDouble(stmt, 11),
                rawJSON: optText(stmt, 12)
            ))
        }
        return rows
    }

    public func latestClients(limit: Int = 200) throws -> [IntelClient] {
        guard FileManager.default.fileExists(atPath: dbURL.path) else { return [] }
        let db = try openConnection()
        defer { sqlite3_close(db) }

        let sql = """
        SELECT id, sample_id, ts, mac, hostname, ip, essid, is_wired, rssi, rx_bytes, tx_bytes
        FROM clients
        WHERE sample_id = (SELECT id FROM samples ORDER BY ts DESC LIMIT 1)
        ORDER BY is_wired ASC, COALESCE(rssi, 0) ASC, hostname ASC
        LIMIT ?;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw PIOSError.databaseError(lastError(on: db))
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, Int32(limit))

        var rows: [IntelClient] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            rows.append(IntelClient(
                id: sqlite3_column_int64(stmt, 0),
                sampleID: sqlite3_column_int64(stmt, 1),
                ts: sqlite3_column_int64(stmt, 2),
                mac: optText(stmt, 3) ?? "",
                hostname: optText(stmt, 4) ?? "",
                ip: optText(stmt, 5) ?? "",
                essid: optText(stmt, 6) ?? "",
                isWired: sqlite3_column_int(stmt, 7) != 0,
                rssi: optInt(stmt, 8),
                rxBytes: optInt64(stmt, 9),
                txBytes: optInt64(stmt, 10)
            ))
        }
        return rows
    }

    public func recentEvents(limit: Int = 50, sinceTimestamp: Int64? = nil) throws -> [IntelEvent] {
        guard FileManager.default.fileExists(atPath: dbURL.path) else { return [] }
        let db = try openConnection()
        defer { sqlite3_close(db) }

        let sql: String
        if sinceTimestamp != nil {
            sql = "SELECT id, ts, kind, severity, message, payload_json FROM events WHERE ts >= ? ORDER BY ts DESC LIMIT ?;"
        } else {
            sql = "SELECT id, ts, kind, severity, message, payload_json FROM events ORDER BY ts DESC LIMIT ?;"
        }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw PIOSError.databaseError(lastError(on: db))
        }
        defer { sqlite3_finalize(stmt) }

        if let since = sinceTimestamp {
            sqlite3_bind_int64(stmt, 1, since)
            sqlite3_bind_int(stmt, 2, Int32(limit))
        } else {
            sqlite3_bind_int(stmt, 1, Int32(limit))
        }

        var rows: [IntelEvent] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            rows.append(IntelEvent(
                id: sqlite3_column_int64(stmt, 0),
                ts: sqlite3_column_int64(stmt, 1),
                kind: optText(stmt, 2) ?? "",
                severity: optText(stmt, 3) ?? "",
                message: optText(stmt, 4) ?? "",
                payloadJSON: optText(stmt, 5)
            ))
        }
        return rows
    }

    public func buildMorningDigest(hours: Int = 24) throws -> MorningDigest {
        let now = Int64(Date().timeIntervalSince1970)
        let since = now - Int64(hours * 3600)
        let samples = try recentSamples(limit: 5000, sinceTimestamp: since)
        let latest = try samples.first ?? recentSamples(limit: 1).first
        let clients = try latestClients(limit: 500)
        let weak = clients
            .filter { !$0.isWired && ($0.rssi ?? 0) < -75 }
            .prefix(25)
            .map { $0 }
        let events = try recentEvents(limit: 50, sinceTimestamp: since)

        func avgDouble(_ values: [Double?]) -> Double? {
            let valid = values.compactMap { $0 }
            guard !valid.isEmpty else { return nil }
            let mean = valid.reduce(0, +) / Double(valid.count)
            return (mean * 100).rounded() / 100
        }

        func avgInt(_ values: [Int?]) -> Double? {
            avgDouble(values.map { $0.map(Double.init) })
        }

        let avgUptime = avgDouble(samples.map(\.wanUptimePct))
        let avgPeakDown = avgDouble(samples.map(\.wanPeakDownPct))
        let avgPeakUp = avgDouble(samples.map(\.wanPeakUpPct))
        let avgClients = avgInt(samples.map(\.clientCount))
        let avgWireless = avgInt(samples.map(\.wirelessCount))
        let avgCpu = avgDouble(samples.map(\.gatewayCpuPct))
        let avgMem = avgDouble(samples.map(\.gatewayMemPct))

        let score = NetworkScoreEngine.scoreFromIntel(
            wanUptimePct: latest?.wanUptimePct,
            weakClientCount: weak.count
        )

        let isoNow = ISO8601DateFormatter()
        isoNow.timeZone = .current
        let dayFmt = DateFormatter()
        dayFmt.dateFormat = "yyyy-MM-dd"

        var md: [String] = [
            "# PIOS Network Intelligence — Morning Report",
            "",
            "**Date:** \(dayFmt.string(from: Date()))  ",
            "**Generated:** \(isoNow.string(from: Date()))  ",
            "",
            "## Network Score: \(score.networkScore)%",
            "",
        ]
        if !score.notes.isEmpty {
            md.append("Deductions: " + score.notes.joined(separator: "; "))
            md.append("")
        }
        md.append("## Last \(hours)h summary")
        md.append("")
        if let latest {
            func fmtD(_ v: Double?) -> String { v.map { String(format: "%.2f", $0) } ?? "n/a" }
            func fmtI(_ v: Int?) -> String { v.map(String.init) ?? "n/a" }
            md.append("| Metric | Latest | \(hours)h avg |")
            md.append("|--------|--------|---------|")
            md.append("| WAN uptime % | \(fmtD(latest.wanUptimePct)) | \(fmtD(avgUptime)) |")
            md.append("| Peak down % | \(fmtD(latest.wanPeakDownPct)) | \(fmtD(avgPeakDown)) |")
            md.append("| Peak up % | \(fmtD(latest.wanPeakUpPct)) | \(fmtD(avgPeakUp)) |")
            md.append("| Client count | \(fmtI(latest.clientCount)) | \(fmtD(avgClients)) |")
            md.append("| Wireless count | \(fmtI(latest.wirelessCount)) | \(fmtD(avgWireless)) |")
            md.append("| AP count | \(fmtI(latest.apCount)) | — |")
            md.append("| Gateway CPU % | \(fmtD(latest.gatewayCpuPct)) | \(fmtD(avgCpu)) |")
            md.append("| Gateway mem % | \(fmtD(latest.gatewayMemPct)) | \(fmtD(avgMem)) |")
            md.append("| Samples (\(hours)h) | \(samples.count) | — |")
        } else {
            md.append("_No samples yet._")
        }
        md.append("")
        md.append("## Weak Wi-Fi clients (RSSI < -75)")
        md.append("")
        if weak.isEmpty {
            md.append("_None in latest sample (or no wireless RSSI data)._")
        } else {
            md.append("| Hostname | IP | RSSI | ESSID | MAC |")
            md.append("|----------|----|------|-------|-----|")
            for w in weak {
                let host = w.hostname.isEmpty ? "—" : w.hostname
                let ip = w.ip.isEmpty ? "—" : w.ip
                let rssi = w.rssi.map(String.init) ?? "—"
                let essid = w.essid.isEmpty ? "—" : w.essid
                let mac = w.mac.isEmpty ? "—" : w.mac
                md.append("| \(host) | \(ip) | \(rssi) | \(essid) | \(mac) |")
            }
        }
        md.append("")
        md.append("## Events (\(hours)h)")
        md.append("")
        if events.isEmpty {
            md.append("_No events._")
        } else {
            let tf = DateFormatter()
            tf.dateFormat = "HH:mm"
            for e in events {
                let tStr = tf.string(from: Date(timeIntervalSince1970: TimeInterval(e.ts)))
                md.append("- `\(tStr)` **\(e.kind)** (\(e.severity.isEmpty ? "n/a" : e.severity)): \(e.message)")
            }
        }
        md.append("")
        md.append("---")
        md.append("_DB: `\(dbURL.path)`_")
        md.append("")

        return MorningDigest(
            latestSample: latest,
            samplesCount: samples.count,
            avgUptimePct: avgUptime,
            avgPeakDownPct: avgPeakDown,
            avgPeakUpPct: avgPeakUp,
            avgClientCount: avgClients,
            avgWirelessCount: avgWireless,
            avgGatewayCpuPct: avgCpu,
            avgGatewayMemPct: avgMem,
            weakClients: weak,
            recentEvents: events,
            score: score,
            markdown: md.joined(separator: "\n")
        )
    }

    // MARK: - Private SQLite3 Helpers

    private func openConnection() throws -> OpaquePointer {
        var db: OpaquePointer?
        let rc = sqlite3_open_v2(
            dbURL.path,
            &db,
            SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX,
            nil
        )
        guard rc == SQLITE_OK, let db else {
            let msg = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "sqlite3_open failed (\(rc))"
            if let db { sqlite3_close(db) }
            throw PIOSError.databaseError(msg)
        }
        return db
    }

    private func exec(_ sql: String, on db: OpaquePointer) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        if rc != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? lastError(on: db)
            sqlite3_free(errMsg)
            throw PIOSError.databaseError(msg)
        }
    }

    private func lastError(on db: OpaquePointer) -> String {
        String(cString: sqlite3_errmsg(db))
    }

    private func bindOptionalText(_ stmt: OpaquePointer, _ idx: Int32, _ val: String?) {
        if let val {
            sqlite3_bind_text(stmt, idx, val, -1, sqliteTransient)
        } else {
            sqlite3_bind_null(stmt, idx)
        }
    }

    private func bindOptionalDouble(_ stmt: OpaquePointer, _ idx: Int32, _ val: Double?) {
        if let val { sqlite3_bind_double(stmt, idx, val) } else { sqlite3_bind_null(stmt, idx) }
    }

    private func bindOptionalInt(_ stmt: OpaquePointer, _ idx: Int32, _ val: Int?) {
        if let val { sqlite3_bind_int(stmt, idx, Int32(val)) } else { sqlite3_bind_null(stmt, idx) }
    }

    private func bindOptionalInt64(_ stmt: OpaquePointer, _ idx: Int32, _ val: Int64?) {
        if let val { sqlite3_bind_int64(stmt, idx, val) } else { sqlite3_bind_null(stmt, idx) }
    }

    private func optDouble(_ stmt: OpaquePointer, _ idx: Int32) -> Double? {
        sqlite3_column_type(stmt, idx) == SQLITE_NULL ? nil : sqlite3_column_double(stmt, idx)
    }

    private func optInt(_ stmt: OpaquePointer, _ idx: Int32) -> Int? {
        sqlite3_column_type(stmt, idx) == SQLITE_NULL ? nil : Int(sqlite3_column_int(stmt, idx))
    }

    private func optInt64(_ stmt: OpaquePointer, _ idx: Int32) -> Int64? {
        sqlite3_column_type(stmt, idx) == SQLITE_NULL ? nil : sqlite3_column_int64(stmt, idx)
    }

    private func optText(_ stmt: OpaquePointer, _ idx: Int32) -> String? {
        guard sqlite3_column_type(stmt, idx) != SQLITE_NULL,
              let ptr = sqlite3_column_text(stmt, idx) else { return nil }
        return String(cString: ptr)
    }
}
