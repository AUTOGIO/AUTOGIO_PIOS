import Foundation

/// Pure Swift advisory network score calculator (100% parity with `scripts/lib/network_score.py`).
public enum NetworkScoreEngine {
    public static func scoreFromReport(_ report: String, wanOK: Bool) -> ReportScoreResult {
        let passBaseline = report.contains("PASS_UNIFI_BASELINE_READY")
        let warnNotBehind = report.contains("WARN_CLIENT_NOT_BEHIND_UNIFI")
        let wanAPI = wanOK || report.contains("PASS_WAN_STATUS_READ")
        let noHardFail = !report.contains("FAIL_NETWORK_UNSTABLE")

        var uptime: Double?
        let pattern = /Uptime \(24h\):\s+([0-9.]+)%/
        if let match = report.firstMatch(of: pattern) {
            uptime = Double(match.1)
        }

        var score = 100
        var deductions: [String] = []

        if !noHardFail {
            score -= 40
            deductions.append("network_unstable:-40")
        }
        if warnNotBehind {
            score -= 15
            deductions.append("not_behind_unifi:-15")
        }
        if !wanAPI {
            score -= 10
            deductions.append("wan_api_unavailable:-10")
        }
        if let uptime, uptime < 99.9 {
            let pen = min(20, Int((99.9 - uptime) * 10.0))
            score -= pen
            deductions.append("uptime_\(uptime):-\(pen)")
        }

        score = max(0, min(100, score))

        return ReportScoreResult(
            networkScore: score,
            uptime24hPct: uptime,
            checks: .init(
                passBaseline: passBaseline,
                warnNotBehind: warnNotBehind,
                wanAPI: wanAPI,
                noHardFail: noHardFail
            ),
            deductions: deductions,
            notes: [
                "Score is advisory for PIOS ops; UniFi UI remains source of truth for Topology events.",
                "Weak Wi-Fi clients / DFS / AP util appear in intelligence reports when collector is running.",
            ]
        )
    }

    public static func scoreFromIntel(wanUptimePct: Double?, weakClientCount: Int) -> IntelScoreResult {
        var score = 100
        var notes: [String] = []

        if let u = wanUptimePct, u < 99.9 {
            let pen = min(25, Int((99.9 - u) * 10.0))
            score -= pen
            notes.append("uptime \(u)% → -\(pen)")
        }
        if weakClientCount > 0 {
            let pen = min(15, weakClientCount * 2)
            score -= pen
            notes.append("\(weakClientCount) weak clients → -\(pen)")
        }

        score = max(0, min(100, score))
        return IntelScoreResult(networkScore: score, notes: notes)
    }
}
