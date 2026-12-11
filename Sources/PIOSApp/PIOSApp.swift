import AppKit
import PIOSCore
import SwiftUI

enum PIOSTab: String, CaseIterable, Identifiable {
    case dashboard = "Dashboard"
    case clients = "Clients"
    case reports = "Reports"
    case settings = "Settings"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .dashboard: return "waveform.path.ecg"
        case .clients: return "wifi"
        case .reports: return "doc.text"
        case .settings: return "gearshape"
        }
    }
}

@main
struct PIOSApp: App {
    @State private var model = PIOSAppModel()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("PIOS", id: "main") {
            MainPIOSView(model: model)
                .frame(minWidth: 920, minHeight: 600)
        }
        .defaultSize(width: 1080, height: 700)

        MenuBarExtra {
            menuContent
        } label: {
            Label("PIOS", systemImage: model.isAwake ? "bolt.circle.fill" : "network")
        }
    }

    @ViewBuilder
    private var menuContent: some View {
        Text("Awake (IOKit): \(model.isAwake ? "ON" : "OFF")")
        if let score = model.latestScore {
            Text("Network Score: \(score)%")
        } else {
            Text("Network Score: n/a")
        }
        if let local = model.localCheck {
            Text("Gateway (\(local.gatewayHost)): \(local.gatewayReachable ? "Reachable" : "Unreachable")")
        }

        Divider()

        Button(model.isAwake ? "Turn Awake Off" : "Keep Mac Awake (IOKit)") {
            model.toggleAwake()
        }

        Button("Run Daily Health") {
            Task { await model.runDailyHealth() }
        }
        .disabled(model.isBusy)

        Button("Collect UniFi Intel") {
            Task { await model.collectIntel() }
        }
        .disabled(model.isBusy)

        Divider()

        Button("Open PIOS Console…") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }

        Button("Refresh") {
            model.refreshData()
        }

        Divider()

        Button("Quit PIOS") {
            model.stopAwakeOnQuit()
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}

struct MainPIOSView: View {
    @Bindable var model: PIOSAppModel
    @State private var selection: PIOSTab? = .dashboard

    var body: some View {
        NavigationSplitView {
            List(PIOSTab.allCases, selection: $selection) { tab in
                Label(tab.rawValue, systemImage: tab.symbol)
                    .tag(tab)
            }
            .navigationTitle("PIOS")
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(model.isAwake ? .green : .secondary)
                            .frame(width: 8, height: 8)
                        Text(model.isAwake ? "Awake ON (IOKit)" : "Awake OFF")
                            .font(.caption.bold())
                    }
                    if let local = model.localCheck {
                        Text(local.gatewayReachable ? "Gateway OK" : "Gateway unreachable")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            }
        } detail: {
            VStack(spacing: 0) {
                if let msg = model.lastMessage {
                    statusBanner(msg, icon: "checkmark.circle.fill", color: .green)
                }
                if let err = model.lastError {
                    statusBanner(err, icon: "exclamationmark.triangle.fill", color: .red)
                }

                switch selection ?? .dashboard {
                case .dashboard: DashboardView(model: model)
                case .clients: ClientsView(model: model)
                case .reports: ReportsView(model: model)
                case .settings: SettingsView(model: model)
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        model.toggleAwake()
                    } label: {
                        Label(
                            model.isAwake ? "Awake ON" : "Awake OFF",
                            systemImage: model.isAwake ? "bolt.fill" : "bolt.slash"
                        )
                    }
                    Button {
                        model.refreshData()
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .disabled(model.isBusy)
                }
            }
        }
    }

    private func statusBanner(_ text: String, icon: String, color: Color) -> some View {
        HStack {
            Label(text, systemImage: icon)
                .foregroundStyle(color)
                .font(.callout)
                .textSelection(.enabled)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(color.opacity(0.08))
    }
}
