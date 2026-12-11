import PIOSCore
import SwiftUI

struct ClientsView: View {
    @Bindable var model: PIOSAppModel
    @State private var searchText: String = ""
    @State private var weakOnly: Bool = false

    private var filtered: [IntelClient] {
        model.clients.filter { c in
            if weakOnly && (c.isWired || (c.rssi ?? 0) >= -75) { return false }
            if !searchText.isEmpty {
                let q = searchText.lowercased()
                return c.hostname.lowercased().contains(q)
                    || c.ip.lowercased().contains(q)
                    || c.mac.lowercased().contains(q)
                    || c.essid.lowercased().contains(q)
            }
            return true
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                TextField("Filter hostname, IP, MAC, or SSID…", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                Toggle("Weak Wi-Fi Only (RSSI < -75)", isOn: $weakOnly)
            }

            if filtered.isEmpty {
                ContentUnavailableView(
                    "No Clients",
                    systemImage: "wifi",
                    description: Text("Collect a UniFi snapshot or adjust filters.")
                )
            } else {
                Table(filtered) {
                    TableColumn("Hostname") { c in
                        Text(c.hostname.isEmpty ? "—" : c.hostname)
                    }
                    TableColumn("IP", value: \.ip).width(120)
                    TableColumn("MAC", value: \.mac).width(140)
                    TableColumn("SSID") { c in
                        Text(c.isWired ? "Wired" : (c.essid.isEmpty ? "Wi-Fi" : c.essid))
                    }.width(120)
                    TableColumn("RSSI") { c in
                        if let rssi = c.rssi {
                            Text("\(rssi) dBm")
                                .foregroundStyle(rssi < -75 ? .orange : .primary)
                        } else {
                            Text("—")
                        }
                    }.width(85)
                }
            }
        }
        .padding(24)
        .navigationTitle("UniFi Clients")
    }
}
