import PIOSCore
import SwiftUI

struct ReportsView: View {
    @Bindable var model: PIOSAppModel

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                HStack {
                    Text("Reports (\(model.reports.count))")
                        .font(.headline)
                    Spacer()
                    Button("Prune >30d") {
                        model.pruneOldReports(days: 30)
                    }
                    .buttonStyle(.bordered)
                }
                .padding(12)

                Divider()

                List(model.reports) { item in
                    Button {
                        model.selectReport(item)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .font(.callout)
                                .lineLimit(1)
                            Text("\(item.sizeBytes) bytes • \(item.modifiedAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(minWidth: 280)

            ScrollView {
                Text(model.selectedReportText.isEmpty ? "Select a report to view." : model.selectedReportText)
                    .font(.caption.monospaced())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(16)
            }
            .frame(minWidth: 420)
        }
        .navigationTitle("Reports")
    }
}
