import Foundation
import PIOSCore
import Testing

@Suite("IntelDatabase Tests")
struct IntelDatabaseTests {
    @Test("SQLite database initializes schema, inserts sample + clients + events, and builds morning digest")
    func databaseRoundTripAndMorningDigest() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("pios-db-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("unifi_intel.sqlite")
        let db = IntelDatabase(dbURL: dbURL)
        try db.ensureInitialized()

        let now = Int64(Date().timeIntervalSince1970)
        let sample = IntelSample(
            ts: now,
            wanUptimePct: 99.95,
            wanPeakDownPct: 12.5,
            wanPeakUpPct: 6.2,
            wanDownCapMbps: 300,
            wanUpCapMbps: 30,
            clientCount: 3,
            wirelessCount: 2,
            apCount: 1,
            gatewayCpuPct: 18.5,
            gatewayMemPct: 44.0
        )
        let clients = [
            IntelClient(ts: now, mac: "aa:bb:cc:dd:ee:01", hostname: "MacBook-Air", ip: "192.168.0.10", essid: "PIOS-HOME", isWired: false, rssi: -52, rxBytes: 1000, txBytes: 500),
            IntelClient(ts: now, mac: "aa:bb:cc:dd:ee:02", hostname: "Garage-Cam", ip: "192.168.0.11", essid: "PIOS-IOT", isWired: false, rssi: -81, rxBytes: 200, txBytes: 100),
            IntelClient(ts: now, mac: "aa:bb:cc:dd:ee:03", hostname: "AppleTV", ip: "192.168.0.12", essid: "", isWired: true, rssi: nil, rxBytes: 5000, txBytes: 800),
        ]

        let sampleID = try db.insertSample(sample, clients: clients)
        #expect(sampleID > 0)
        #expect(db.sampleCount() == 1)

        try db.insertEvent(IntelEvent(ts: now, kind: "wan_check", severity: "info", message: "Healthy baseline"))

        let recent = try db.recentSamples(limit: 10)
        #expect(recent.count == 1)
        #expect(recent.first?.clientCount == 3)

        let latestClients = try db.latestClients(limit: 10)
        #expect(latestClients.count == 3)

        let digest = try db.buildMorningDigest(hours: 24)
        #expect(digest.samplesCount == 1)
        #expect(digest.weakClients.count == 1)
        #expect(digest.weakClients.first?.hostname == "Garage-Cam")
        #expect(digest.score.networkScore == 98) // 1 weak client -> -2
        #expect(digest.markdown.contains("Garage-Cam"))
        #expect(digest.markdown.contains("Healthy baseline"))
    }
}
