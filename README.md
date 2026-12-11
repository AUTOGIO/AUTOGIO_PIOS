# AUTOGIO_PIOS

100% Apple-native Swift 6.2 (macOS 26+ Tahoe, zero external dependencies) tooling for home UniFi / Starlink networking, SQLite network intelligence, and native IOKit keep-awake.

**Zero external dependencies:** no `python3`, no `curl`, no `sqlite3` CLI, no `ripgrep` (`rg`), no `caffeinate` subprocesses, and no third-party Swift packages.

## Quick Start (Installed `my-apps` Runner)

- **App bundle:** `~/Applications/my-apps/PIOS.app`
- **CLI binary:** `~/Applications/my-apps/bin/pios`

```zsh
open ~/Applications/my-apps/PIOS.app
pios status --repo .
pios health --repo .
pios collect --repo .
pios morning --repo .
```

## Build, Test & Re-install

```zsh
swift test
./scripts/build_app.sh                              # outputs dist/PIOS.app and dist/pios
~/Workspace/10-19_Operations/11_mac-config/install-my-apps.sh --build --write
```

## Secrets

- `config/.unifi.local.env.example` → `config/.unifi.local.env` (gitignored)
- `config/.pios_wifi.env.example` → `config/.pios_wifi.env` (gitignored)
- Optional TLS: set `UNIFI_CA_CERT` to a PEM trust bundle for the local gateway.

## Layout

- `Package.swift` — SwiftPM manifest (`PIOSCore`, `pios`, `PIOSApp`, `PIOSCoreTests`; `dependencies: []`)
- `Sources/PIOSCore/` — pure Swift modules (`PIOSWorkspace`, `NetworkScoreEngine`, `AwakeManager` via `IOKit.pwr_mgt`, `IntelDatabase` via `libsqlite3`, `UniFiClient` via `URLSession`, `HealthAndReportsService`, `ReminderService` via `EventKit`)
- `Sources/PIOSCLI/` — native `pios` CLI
- `Sources/PIOSApp/` — unified SwiftUI Dashboard + MenuBarExtra (`PIOS.app`)
- `Tests/PIOSCoreTests/` — Swift Testing suite
- `scripts/` — `build_app.sh`
- `config/`, `data/`, `docs/` — guides, checklists, env templates, SQLite schema, and [`APPLE_NATIVE_UPGRADE.md`](docs/APPLE_NATIVE_UPGRADE.md)
