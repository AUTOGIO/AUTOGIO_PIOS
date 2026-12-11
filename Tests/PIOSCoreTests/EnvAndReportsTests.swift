import Foundation
import PIOSCore
import Testing

@Suite("Env, Reports, and Awake Tests")
struct EnvAndReportsTests {
    @Test("DotEnv parser extracts quoted and unquoted UniFi credentials without shell")
    func dotEnvParsing() {
        let env = """
        # Comment line
        UNIFI_HOST=192.168.0.1
        UNIFI_SITE="default"
        export UNIFI_USERNAME='pios-local-admin'
        UNIFI_PASSWORD="secret-value"
        """
        let parsed = PIOSWorkspace.parseDotEnv(env)
        #expect(parsed["UNIFI_HOST"] == "192.168.0.1")
        #expect(parsed["UNIFI_SITE"] == "default")
        #expect(parsed["UNIFI_USERNAME"] == "pios-local-admin")
        #expect(parsed["UNIFI_PASSWORD"] == "secret-value")
    }

    @Test("Prune reports removes old daily files while preserving executive reports")
    func pruneReportsPreservesExecutiveReports() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pios-prune-\(UUID().uuidString)")
        let configDir = root.appendingPathComponent("config")
        let reportsDir = root.appendingPathComponent("data/reports")
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: reportsDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        try Data("SELECT 1;".utf8).write(to: configDir.appendingPathComponent("schema.sql"))

        let oldDaily = reportsDir.appendingPathComponent("daily_health_20250101.txt")
        let oldExec = reportsDir.appendingPathComponent("executive_report_20250101.md")
        let freshDaily = reportsDir.appendingPathComponent("daily_health_fresh.txt")

        for f in [oldDaily, oldExec, freshDaily] {
            try Data("report".utf8).write(to: f)
        }

        let sixtyDaysAgo = Date().addingTimeInterval(-60 * 86400)
        try FileManager.default.setAttributes([.modificationDate: sixtyDaysAgo], ofItemAtPath: oldDaily.path)
        try FileManager.default.setAttributes([.modificationDate: sixtyDaysAgo], ofItemAtPath: oldExec.path)

        let ws = try PIOSWorkspace(rootURL: root)
        let service = HealthAndReportsService(workspace: ws)

        let dryList = try service.pruneReports(olderThanDays: 30, dryRun: true)
        #expect(dryList.map(\.lastPathComponent) == ["daily_health_20250101.txt"])
        #expect(FileManager.default.fileExists(atPath: oldDaily.path))

        let deletedList = try service.pruneReports(olderThanDays: 30, dryRun: false)
        #expect(deletedList.map(\.lastPathComponent) == ["daily_health_20250101.txt"])
        #expect(!FileManager.default.fileExists(atPath: oldDaily.path))
        #expect(FileManager.default.fileExists(atPath: oldExec.path))
        #expect(FileManager.default.fileExists(atPath: freshDaily.path))
    }

    @Test("AwakeManager toggles power assertions cleanly")
    func awakeManagerToggle() {
        final class MockPowerController: PowerAssertionControlling, @unchecked Sendable {
            var nextID: UInt32 = 100
            var active: Set<UInt32> = []
            func createAssertion(type: String, reason: String) -> UInt32? {
                nextID += 1
                active.insert(nextID)
                return nextID
            }
            func releaseAssertion(_ id: UInt32) {
                active.remove(id)
            }
        }

        let mock = MockPowerController()
        let manager = AwakeManager(controller: mock)
        #expect(!manager.isAwake)
        #expect(manager.toggle(reason: "PIOS Unit Test") == true)
        #expect(manager.isAwake)
        #expect(mock.active.count == 2)
        #expect(manager.toggle(reason: "PIOS Unit Test") == false)
        #expect(!manager.isAwake)
        #expect(mock.active.isEmpty)
    }
}
