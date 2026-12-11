# AUTOGIO_PIOS

100% Apple-native Swift (macOS 26+ Tahoe, zero external dependencies) tooling for home UniFi / Starlink networking, SQLite network intelligence, and native IOKit keep-awake.

**Zero external dependencies:** no `python3`, no `curl`, no `sqlite3` CLI, no `ripgrep` (`rg`), no `caffeinate` subprocesses, and no third-party Swift packages.

## Run

```zsh
./scripts/build_app.sh
./dist/pios status --repo .
./dist/pios health --repo .
./dist/pios collect --repo .
./dist/pios morning --repo .
```

Or open the unified SwiftUI + Menu Bar app:
- `open ~/Applications/my-apps/PIOS.app`
- `pios status`

## Secrets

- `config/.unifi.local.env.example` → `config/.unifi.local.env` (gitignored)
- `config/.pios_wifi.env.example` → `config/.pios_wifi.env` (gitignored)
- Optional TLS: set `UNIFI_CA_CERT` to a PEM trust bundle for the local gateway.

## Tests

```zsh
swift test
```

## Layout

- `Package.swift` — SwiftPM manifest (`PIOSCore`, `pios`, `PIOSApp`, `PIOSCoreTests`; `dependencies: []`)
- `Sources/PIOSCore/` — pure Swift modules (`PIOSWorkspace`, `NetworkScoreEngine`, `AwakeManager` via `IOKit.pwr_mgt`, `IntelDatabase` via `libsqlite3`, `UniFiClient` via `URLSession`, `HealthAndReportsService`, `ReminderService` via `EventKit`)
- `Sources/PIOSCLI/` — native `pios` CLI
- `Sources/PIOSApp/` — unified SwiftUI Dashboard + MenuBarExtra (`PIOS.app`)
- `Tests/PIOSCoreTests/` — Swift Testing suite
- `scripts/` — `build_app.sh`
- `config/`, `data/`, `docs/` — guides, checklists, env templates, SQLite schema
