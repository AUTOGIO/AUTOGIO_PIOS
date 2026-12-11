import Foundation
import PIOSCore
import Testing

@Suite("NetworkScore Tests")
struct NetworkScoreTests {
    @Test("Perfect baseline scores 100 with no deductions")
    func perfectBaseline() {
        let report = "PASS_UNIFI_BASELINE_READY\nPASS_WAN_STATUS_READ\nUptime (24h): 100.0%\n"
        let out = NetworkScoreEngine.scoreFromReport(report, wanOK: true)
        #expect(out.networkScore == 100)
        #expect(out.deductions.isEmpty)
    }

    @Test("Unstable and not behind UniFi deducts 40 + 15 + 10 = 65 -> score 35")
    func unstableAndNotBehind() {
        let report = "FAIL_NETWORK_UNSTABLE\nWARN_CLIENT_NOT_BEHIND_UNIFI\n"
        let out = NetworkScoreEngine.scoreFromReport(report, wanOK: false)
        #expect(out.networkScore == 35)
    }

    @Test("Uptime below 99.9 deducts proportionally")
    func uptimePenalty() {
        let report = "PASS_UNIFI_BASELINE_READY\nUptime (24h): 99.0%\n"
        let out = NetworkScoreEngine.scoreFromReport(report, wanOK: true)
        #expect(out.networkScore < 100)
        #expect(out.deductions.contains(where: { $0.hasPrefix("uptime_") }))
    }

    @Test("Intel score with no penalties returns 100")
    func intelNoPenalties() {
        let out = NetworkScoreEngine.scoreFromIntel(wanUptimePct: 100.0, weakClientCount: 0)
        #expect(out.networkScore == 100)
    }

    @Test("Intel weak clients penalty caps at 15 -> score 85")
    func intelWeakClientsCap() {
        let out = NetworkScoreEngine.scoreFromIntel(wanUptimePct: 100.0, weakClientCount: 20)
        #expect(out.networkScore == 85)
    }
}
