# AGENTS.md — AUTOGIO_PIOS

Personal Mac / home-network tooling (100% Apple-native Swift 6.2 targeting macOS 26+ Tahoe, zero external dependencies).

## Folder rules

| Folder | Put here |
|---|---|
| `Sources/` | Swift targets (`PIOSCore`, `PIOSCLI`, `PIOSApp`) |
| `Tests/` | Swift Testing suites (`PIOSCoreTests`) |
| `scripts/` | Build/packaging helper (`build_app.sh`) |
| `config/` | Non-secret settings and examples (env *examples*, `schema.sql`, LaunchAgent samples) |
| `data/` | Generated or local data (`data/reports/`, `data/intelligence/`, inventory) |
| `docs/` | Guides, checklists, design notes, and `APPLE_NATIVE_UPGRADE.md` |
| `archive/` | Obsolete files kept for reference (gitignored) |
| Root | Only `README.md`, `AGENTS.md`, `.gitignore`, `Package.swift`, audit/toolchain files |

## Rules & Verification

1. Do not add third-party Swift packages, Python scripts, `curl`, `sqlite3` CLI calls, or `rg` dependencies.
2. Keep paths portable (`~/` or relative; never hardcode `/Users/<name>/`).
3. Never commit `.env`, `.unifi.local.env`, `.pios_wifi.env`, cookies, or passwords. Keep real secrets under `config/` (gitignored); commit only `*.example` files.
4. Verify every change:
   ```zsh
   swift test
   ./scripts/build_app.sh
   ~/Workspace/10-19_Operations/11_mac-config/install-my-apps.sh --build --write
   ```
