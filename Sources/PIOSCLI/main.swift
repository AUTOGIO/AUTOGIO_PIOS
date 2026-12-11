import Foundation
import PIOSCore

@main
struct PIOSCLI {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        let code = await run(arguments: args)
        Foundation.exit(code)
    }

    static func run(arguments: [String]) async -> Int32 {
        let (repoPath, cleanedArgs) = extractRepoFlag(from: arguments)
        let command = cleanedArgs.first ?? "help"
        let rest = Array(cleanedArgs.dropFirst())

        if command == "help" || command == "--help" || command == "-h" {
            printUsage()
            return 0
        }

        if command == "score" {
            return handleScore(args: rest)
        }

        if command == "awake" {
            return await handleAwake(args: rest)
        }

        do {
            let rootURL = try PIOSWorkspace.resolveRootURL(explicitPath: repoPath)
            let workspace = try PIOSWorkspace(rootURL: rootURL)
            let service = HealthAndReportsService(workspace: workspace)

            switch command {
            case "status":
                let s = service.statusSummary()
                print("PIOS Status (100% Apple Native)")
                print("Workspace:   \(s.workspaceRoot)")
                print("UniFi Host:  \(s.unifiHost)")
                print("Credentials: \(s.credentialsConfigured ? "configured" : "missing (config/.unifi.local.env)")")
                print("Intel DB:    \(s.databaseExists ? "present (\(s.sampleCount) samples)" : "not initialized yet")")
                print("Latest Score: \(s.latestScore.map { "\($0)%" } ?? "n/a")")
                print("Latest File: \(s.latestReportName ?? "none")")
                return 0

            case "health":
                let (reportURL, scoreURL, score, text) = try await service.runDailyHealth()
                print(text)
                print("Report: \(reportURL.path)")
                print("Score:  \(scoreURL.path) (\(score.networkScore)%)")
                return 0

            case "collect":
                let (sampleID, snap, haState) = try await service.collectIntel()
                print("Sample #\(sampleID) saved: clients=\(snap.sample.clientCount ?? 0), wireless=\(snap.sample.wirelessCount ?? 0), aps=\(snap.sample.apCount ?? 0), score=\(haState.networkScore)%")
                return 0

            case "morning":
                var hours = 24
                var stdoutOnly = false
                var i = 0
                while i < rest.count {
                    if rest[i] == "--hours", i + 1 < rest.count, let h = Int(rest[i + 1]) {
                        hours = max(1, h)
                        i += 2
                    } else if rest[i] == "--stdout-only" {
                        stdoutOnly = true
                        i += 1
                    } else {
                        i += 1
                    }
                }
                let (digest, reportURL) = try service.generateMorningDigest(hours: hours, writeToFile: !stdoutOnly)
                print(digest.markdown)
                if let reportURL {
                    print("Report path: \(reportURL.path)")
                }
                return 0

            case "wan":
                let creds = workspace.loadUniFiCredentials()
                let wan = try await LiveUniFiClient().fetchWANStatus(credentials: creds)
                print("WAN name:         \(wan.wanName)")
                print("WAN type:         \(wan.wanType)")
                print("ISP:              \(wan.ispName)")
                print("Uptime (24h):     \(wan.uptimePercentage.map { String(format: "%.1f", $0) } ?? "n/a")%")
                print("ISP cap down/up:  \(wan.downCapMbps) / \(wan.upCapMbps) Mbps")
                print("Peak down/up:     \(wan.peakDownPct.map { String(format: "%.1f", $0) } ?? "n/a")% / \(wan.peakUpPct.map { String(format: "%.1f", $0) } ?? "n/a")%")
                print("PASS_WAN_STATUS_READ")
                return 0

            case "prune":
                var days = 30
                var dryRun = false
                var i = 0
                while i < rest.count {
                    if rest[i] == "--days", i + 1 < rest.count, let d = Int(rest[i + 1]) {
                        days = max(1, d)
                        i += 2
                    } else if rest[i] == "--dry-run" {
                        dryRun = true
                        i += 1
                    } else {
                        i += 1
                    }
                }
                let pruned = try service.pruneReports(olderThanDays: days, dryRun: dryRun)
                let verb = dryRun ? "Would remove" : "Removed"
                print("\(verb) \(pruned.count) report file(s) older than \(days) days.")
                for url in pruned {
                    print("  - \(url.lastPathComponent)")
                }
                return 0

            default:
                stderr("pios: unknown command '\(command)'")
                printUsage(toStderr: true)
                return 64
            }
        } catch let error as PIOSError {
            stderr("ERROR: \(error.localizedDescription)")
            return 1
        } catch {
            stderr("ERROR: \(error.localizedDescription)")
            return 1
        }
    }

    // MARK: - Standalone Subcommands

    private static func handleScore(args: [String]) -> Int32 {
        var reportPath: String?
        var wanOK = false
        var i = 0
        while i < args.count {
            if args[i] == "--report", i + 1 < args.count {
                reportPath = args[i + 1]
                i += 2
            } else if args[i] == "--wan-ok" {
                wanOK = true
                i += 1
            } else {
                i += 1
            }
        }
        guard let reportPath else {
            stderr("Usage: pios score --report <FILE> [--wan-ok]")
            return 64
        }
        do {
            let text = try String(contentsOfFile: PIOSWorkspace.expandTilde(reportPath), encoding: .utf8)
            let result = NetworkScoreEngine.scoreFromReport(text, wanOK: wanOK)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(result)
            if let str = String(data: data, encoding: .utf8) {
                print(str)
            }
            return 0
        } catch {
            stderr("ERROR: \(error.localizedDescription)")
            return 1
        }
    }

    private static func handleAwake(args: [String]) async -> Int32 {
        var minutes: Int?
        if args.count >= 2, args[0] == "--minutes", let m = Int(args[1]) {
            minutes = max(1, m)
        }
        let manager = AwakeManager()
        guard manager.start(reason: "PIOS CLI keep-awake") else {
            stderr("ERROR: Failed to acquire IOKit power assertion.")
            return 1
        }
        defer { manager.stop() }

        if let minutes {
            print("PIOS Awake active (IOKit assertion) for \(minutes) minute(s)…")
            try? await Task.sleep(for: .seconds(minutes * 60))
            print("PIOS Awake assertion released.")
            return 0
        } else {
            print("PIOS Awake active (IOKit assertion). Press Ctrl-C to stop…")
            while true {
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    // MARK: - Helpers

    private static func extractRepoFlag(from args: [String]) -> (String?, [String]) {
        var repo: String?
        var rest: [String] = []
        var i = 0
        while i < args.count {
            if args[i] == "--repo", i + 1 < args.count {
                repo = args[i + 1]
                i += 2
            } else {
                rest.append(args[i])
                i += 1
            }
        }
        return (repo, rest)
    }

    private static func stderr(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }

    private static func printUsage(toStderr: Bool = false) {
        let text = """
        pios — 100% Apple-native UniFi/Starlink ops + IOKit Awake CLI

        Usage:
          pios status [--repo PATH]
          pios health [--repo PATH]
          pios collect [--repo PATH]
          pios morning [--hours 24] [--stdout-only] [--repo PATH]
          pios wan [--repo PATH]
          pios score --report <FILE> [--wan-ok]
          pios prune [--days 30] [--dry-run] [--repo PATH]
          pios awake [--minutes N]
          pios help
        """
        if toStderr {
            stderr(text)
        } else {
            print(text)
        }
    }
}
