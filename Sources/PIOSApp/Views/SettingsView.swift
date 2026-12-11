import PIOSCore
import SwiftUI

struct SettingsView: View {
    @Bindable var model: PIOSAppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                GroupBox("Workspace & Credentials") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(model.workspacePath.isEmpty ? "Not resolved" : model.workspacePath)
                                .font(.callout.monospaced())
                                .textSelection(.enabled)
                            Spacer()
                            Button("Choose Folder…") {
                                model.chooseWorkspaceFolder()
                            }
                        }

                        if let status = model.statusSummary {
                            LabeledContent("UniFi Host", value: status.unifiHost)
                            LabeledContent("Credentials (.unifi.local.env)", value: status.credentialsConfigured ? "Configured" : "Not configured")
                            LabeledContent("Intel SQLite DB", value: status.databaseExists ? "Present (\(status.sampleCount) samples)" : "Not created yet")
                        }
                    }
                    .padding(8)
                }

                GroupBox("Apple Reminders (EventKit)") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Creates daily 10am & 10pm reminders in the 'PIOS Network' list using native EventKit.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Button("Install Daily Health Reminders") {
                            Task { await model.installReminders() }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.isBusy)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                }
            }
            .padding(24)
        }
        .navigationTitle("Settings")
    }
}
