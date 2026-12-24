#!/bin/bash
set -euo pipefail

if [[ $# -ne 1 || ! $1 =~ ^[[:xdigit:]]{8}(-[[:xdigit:]]{4}){3}-[[:xdigit:]]{12}$ ]]; then
    echo "Usage: bash tests/run-photo-restore-sim.sh <booted iOS simulator UDID>" >&2
    exit 1
fi

device=$1
repo=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo"
bundle=com.yunxin.saibopanchuan.restoretests
if xcrun simctl get_app_container "$device" "$bundle" >/dev/null 2>&1; then
    echo "Test bundle $bundle is already installed on $device" >&2
    exit 1
fi
build=$(mktemp -d "${TMPDIR:-/tmp}/saibo-photo-restore.XXXXXXXX")
installed=false
cleanup() {
    if "$installed"; then
        xcrun simctl uninstall "$device" "$bundle" || true
    fi
    rm -rf "$build"
}
trap cleanup EXIT

app="$build/PhotoRestoreTests.app"
mkdir "$app"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>com.yunxin.saibopanchuan.restoretests</string>
    <key>CFBundleExecutable</key><string>PhotoRestoreTests</string>
    <key>CFBundleName</key><string>Photo Restore Tests</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleSupportedPlatforms</key><array><string>iPhoneSimulator</string></array>
    <key>CFBundleVersion</key><string>1</string>
    <key>MinimumOSVersion</key><string>17.0</string>
    <key>UIApplicationSceneManifest</key>
    <dict>
        <key>UIApplicationSupportsMultipleScenes</key><false/>
    </dict>
    <key>UIDeviceFamily</key><array><integer>1</integer></array>
</dict>
</plist>
PLIST

sources=(Shared/*.swift iOS/Stage3D/*.swift)
for source in iOS/Sources/*.swift; do
    [[ $source == iOS/Sources/SaiboPanchuanApp.swift ]] || sources+=("$source")
done
xcrun --sdk iphonesimulator swiftc -parse-as-library -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
    -target "$(uname -m)-apple-ios17.0-simulator" "${sources[@]}" tests/PhotoRestoreTests.swift \
    -o "$app/PhotoRestoreTests"

xcrun simctl install "$device" "$app"
installed=true

for phase in two-restores resume-tagged resume-legacy new-phone; do
    xcrun simctl launch --console --terminate-running-process "$device" "$bundle" "$phase" | tee "$build/run.log"
    grep -Fxq "PhotoRestoreTests passed: $phase" "$build/run.log"
done
