#!/bin/zsh
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="${REPO_ROOT}/dist"
APP_BUNDLE="${DIST_DIR}/PIOS.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

BUILD_ARGS=(-c release)
if [[ -n "${PIOS_SCRATCH_PATH:-}" ]]; then
  BUILD_ARGS+=(--scratch-path "$PIOS_SCRATCH_PATH")
fi
if [[ "${PIOS_DISABLE_SANDBOX:-0}" == "1" ]]; then
  BUILD_ARGS+=(--disable-sandbox)
fi

echo "[pios-build] Building Swift package (release)..."
cd "${REPO_ROOT}"
swift build "${BUILD_ARGS[@]}" --product PIOSApp
swift build "${BUILD_ARGS[@]}" --product pios

BIN_PATH="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)"

rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${BIN_PATH}/PIOSApp" "${MACOS_DIR}/PIOSApp"
cp "${BIN_PATH}/pios" "${DIST_DIR}/pios"
chmod +x "${MACOS_DIR}/PIOSApp" "${DIST_DIR}/pios"

cat > "${CONTENTS_DIR}/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>PIOS</string>
  <key>CFBundleExecutable</key>
  <string>PIOSApp</string>
  <key>CFBundleIdentifier</key>
  <string>com.autogio.pios</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>PIOS</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>2.0.0</string>
  <key>CFBundleVersion</key>
  <string>2</string>
  <key>LSMinimumSystemVersion</key>
  <string>26.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSRemindersFullAccessUsageDescription</key>
  <string>PIOS creates scheduled daily network health check reminders in your PIOS Network list.</string>
</dict>
</plist>
PLIST

echo "[pios-build] Code signing..."
codesign --force --sign - "${DIST_DIR}/pios"
codesign --force --deep --sign - "${APP_BUNDLE}"

echo "[pios-build] Built:"
echo "  App: ${APP_BUNDLE}"
echo "  CLI: ${DIST_DIR}/pios"
