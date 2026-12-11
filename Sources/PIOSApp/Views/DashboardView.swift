import Charts
import PIOSCore
import SwiftUI

struct DashboardView: View {
    @Bindable var model: PIOSAppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                topCards
                actionsBar
                chartCard
            }
            .padding(24)
        }
        .navigationTitle("PIOS Dashboard")
    }

    private var topCards: some View {
        HStack(spacing: 16) {
            GroupBox("Network Score") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.latestScore.map { "\($0)%" } ?? "n/a")
                        .font(.largeTitle.bold())
                        .foregroundStyle(scoreColor)
                    Text(model.localCheck?.tokens.joined(separator: ", ") ?? "Checking local network…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
            }

            GroupBox("PIOS Awake (Native IOKit)") {
                VStack(alignment: .leading, spacing: 8) {
                    Text(model.isAwake ? "Active (Preventing Sleep)" : "Idle (Normal Sleep)")
                        .font(.headline)
                    Button(model.isAwake ? "Disable Awake" : "Keep Mac Awake") {
                        model.toggleAwake()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
            }

            GroupBox("Latest Intel Sample") {
                VStack(alignment: .leading, spacing: 4) {
                    if let s = model.samples.first {
                        Text("Clients: \(s.clientCount ?? 0) (Wireless: \(s.wirelessCount ?? 0))")
                        Text("WAN Uptime: \(s.wanUptimePct.map { String(format: "%.2f%%", $0) } ?? "n/a")")
                        Text("Gateway CPU/Mem: \(s.gatewayCpuPct.map { String(format: "%.0f%%", $0) } ?? "n/a") / \(s.gatewayMemPct.map { String(format: "%.0f%%", $0) } ?? "n/a")")
                    } else {
                        Text("No SQLite samples yet.")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
            }
        }
    }

    private var actionsBar: some View {
        HStack(spacing: 12) {
            Button {
                Task { await model.runDailyHealth() }
            } label: {
                Label("Run Daily Health", systemImage: "stethoscope")
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.isBusy)

            Button {
                Task { await model.collectIntel() }
            } label: {
                Label("Collect UniFi Intel", systemImage: "arrow.down.circle")
            }
            .buttonStyle(.bordered)
            .disabled(model.isBusy)

            if model.isBusy {
                ProgressView().controlSize(.small)
            }
            Spacer()
        }
    }

    private var chartCard: some View {
        GroupBox("Client Count Trend (SQLite Samples)") {
            let ordered = model.samples.reversed()
            if ordered.isEmpty {
                Text("Run Collect UniFi Intel to populate SQLite time-series samples.")
                    .foregroundStyle(.secondary)
                    .padding(16)
            } else {
                Chart(Array(ordered)) { sample in
                    LineMark(
                        x: .value("Time", Date(timeIntervalSince1970: TimeInterval(sample.ts))),
                        y: .value("Clients", sample.clientCount ?? 0)
                    )
                    .foregroundStyle(.blue)
                    PointMark(
                        x: .value("Time", Date(timeIntervalSince1970: TimeInterval(sample.ts))),
                        y: .value("Clients", sample.clientCount ?? 0)
                    )
                    .foregroundStyle(.blue)
                }
                .frame(height: 240)
                .padding(8)
            }
        }
    }

    private var scoreColor: Color {
        guard let s = model.latestScore else { return .secondary }
        if s >= 90 { return .green }
        if s >= 70 { return .orange }
        return .red
    }
}
