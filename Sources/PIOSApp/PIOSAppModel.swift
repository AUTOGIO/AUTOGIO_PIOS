import AppKit
import Foundation
import Observation
import PIOSCore

@MainActor
@Observable
public final class PIOSAppModel {
    public var workspacePath: String = ""
    public var statusSummary: PIOSStatusSummary?
    public var isAwake: Bool = false

    public var samples: [IntelSample] = []
    public var clients: [IntelClient] = []
    public var events: [IntelEvent] = []
    public var reports: [ReportFileItem] = []
    public var selectedReportText: String = ""
    public var selectedReportURL: URL?

    public var localCheck: LocalNetworkCheckResult?
    public var latestScore: Int?
    public var isBusy: Bool = false
    public var lastMessage: String?
    public var lastError: String?

    private let awakeManager = AwakeManager()
    private var workspace: PIOSWorkspace?

    public init() {
        reloadWorkspace()
    }

    public func reloadWorkspace(explicitPath: String? = nil) {
        do {
            let root = try PIOSWorkspace.resolveRootURL(explicitPath: explicitPath)
            let ws = try PIOSWorkspace(rootURL: root)
            self.workspace = ws
            self.workspacePath = root.path
            self.lastError = nil
            refreshData()
        } catch {
            self.lastError = error.localizedDescription
        }
    }

    public func refreshData() {
        guard let ws = workspace else { return }
        let service = HealthAndReportsService(workspace: ws)
        let summary = service.statusSummary()
        statusSummary = summary
        latestScore = summary.latestScore
        reports = service.listReports()

        if selectedReportURL == nil, let first = reports.first {
            selectReport(first)
        }

        let db = IntelDatabase(dbURL: ws.intelDBURL, schemaURL: ws.schemaURL)
        samples = (try? db.recentSamples(limit: 48)) ?? []
        clients = (try? db.latestClients(limit: 250)) ?? []
        events = (try? db.recentEvents(limit: 50)) ?? []

        let host = ws.loadUniFiCredentials().host
        Task.detached(priority: .utility) { [weak self] in
            let local = service.checkLocalNetwork(gatewayHost: host)
            await MainActor.run {
                self?.localCheck = local
            }
        }
    }

    public func toggleAwake() {
        isAwake = awakeManager.toggle(reason: "PIOS Awake Menu Bar Toggle")
        lastMessage = isAwake ? "PIOS Awake enabled (IOKit assertion active)" : "PIOS Awake disabled"
    }

    public func stopAwakeOnQuit() {
        awakeManager.stop()
        isAwake = false
    }

    public func runDailyHealth() async {
        guard let ws = workspace, !isBusy else { return }
        isBusy = true
        lastError = nil
        lastMessage = nil
        do {
            let (reportURL, _, score, _) = try await HealthAndReportsService(workspace: ws).runDailyHealth()
            latestScore = score.networkScore
            lastMessage = "Daily health complete: \(score.networkScore)% (\(reportURL.lastPathComponent))"
            refreshData()
        } catch {
            lastError = error.localizedDescription
        }
        isBusy = false
    }

    public func collectIntel() async {
        guard let ws = workspace, !isBusy else { return }
        isBusy = true
        lastError = nil
        lastMessage = nil
        do {
            let (sampleID, snap, haState) = try await HealthAndReportsService(workspace: ws).collectIntel()
            lastMessage = "Sample #\(sampleID): \(snap.sample.clientCount ?? 0) clients, score \(haState.networkScore)%"
            refreshData()
        } catch {
            lastError = error.localizedDescription
        }
        isBusy = false
    }

    public func pruneOldReports(days: Int = 30) {
        guard let ws = workspace else { return }
        do {
            let removed = try HealthAndReportsService(workspace: ws).pruneReports(olderThanDays: days, dryRun: false)
            lastMessage = "Pruned \(removed.count) report file(s) older than \(days) days."
            refreshData()
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func installReminders() async {
        isBusy = true
        lastError = nil
        do {
            let created = try await ReminderService().installDailyHealthReminders()
            lastMessage = "Installed reminders: \(created.joined(separator: ", "))"
        } catch {
            lastError = error.localizedDescription
        }
        isBusy = false
    }

    public func selectReport(_ item: ReportFileItem) {
        selectedReportURL = item.url
        selectedReportText = (try? String(contentsOf: item.url, encoding: .utf8)) ?? ""
    }

    public func chooseWorkspaceFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Select AUTOGIO_PIOS folder (containing config/schema.sql)"
        if panel.runModal() == .OK, let url = panel.url {
            reloadWorkspace(explicitPath: url.path)
        }
    }
}
