#!/bin/zsh
# Bundles the swift-build output into Olaz.app
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
if [[ "$CONFIG" != debug && "$CONFIG" != release ]]; then
    echo "usage: $0 [debug|release]" >&2
    exit 2
fi
# Bundle id. Cookies, WebKit storage (the synced message DB), preferences and privacy permissions are keyed by it;
# LegacyMigration.swift brings the session over from the SwiftZalo builds' `dev.swiftzalo.app`.
BUNDLE_ID="app.olaz.mac"
# Marketing version and build number; scripts/release.sh sets them for a tagged release.
VERSION="${OLAZ_VERSION:-1.0}"
BUILD_NUMBER="${OLAZ_BUILD:-$VERSION}"
DEST="build/Olaz.app"
PREVIOUS="build/Olaz.app.previous"
mkdir -p build
# Recover before building, so a compiler failure cannot strand the last bundle.
if [[ -d "$PREVIOUS" && ! -e "$DEST" ]]; then
    mv "$PREVIOUS" "$DEST"
fi
swift build -c "$CONFIG" --arch x86_64
BIN_DIR="$(swift build -c "$CONFIG" --arch x86_64 --show-bin-path)"
BIN="$BIN_DIR/Olaz"

# The fingerprint helper (Chromium's TLS/HTTP2 for all requests); its absence is survivable —
# Olaz falls back to URLSession. Monterey uses that fallback until a compatible helper is verified.
# Core messaging starts with URLSession on Monterey. The Go 1.27 helper requires macOS 13.
# Opt in after a compatible helper/toolchain has been verified on the target Mac.
if [[ "${OLAZ_BUILD_FINGERPRINT_HELPER:-0}" == 1 ]]; then
    scripts/build-fingerprint-helper.sh
fi

# Keep the last bundle until the replacement has been copied, signed and validated.
# A failed build/sign/probe leaves build/Olaz.app usable.
STAGE="$(mktemp -d build/.olaz-package.XXXXXX)"
APP="$STAGE/Olaz.app"
cleanup() { rm -rf "$STAGE"; }
trap cleanup EXIT
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN" "$APP/Contents/MacOS/Olaz"
if [[ "${OLAZ_BUILD_FINGERPRINT_HELPER:-0}" == 1 && -x FingerprintHelper/build/olaz-fingerprint-helper ]]; then
    cp FingerprintHelper/build/olaz-fingerprint-helper "$APP/Contents/MacOS/olaz-fingerprint-helper"
else
    echo "Using URLSession (fingerprint helper disabled or unavailable)"
fi
cp Assets/olaz.icns "$APP/Contents/Resources/AppIcon.icns"

# SwiftPM resource bundle (JSModules/, Resources/) — found via ResourceLocator.
RES_BUNDLE="$BIN_DIR/Olaz_Olaz.bundle"
if [[ -d "$RES_BUNDLE" ]]; then
    cp -R "$RES_BUNDLE" "$APP/Contents/Resources/"
else
    echo "error: $RES_BUNDLE missing — JS modules will not load" >&2
    exit 1
fi

cat > "$APP/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Olaz</string>
    <key>CFBundleDisplayName</key><string>Olaz</string>
    <key>CFBundleExecutable</key><string>Olaz</string>
    <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
    <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>LSMinimumSystemVersion</key><string>12.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.social-networking</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key><true/>
    <!-- Calls: the native call helper (ZaloCall, from the Zalo runtime Olaz installs) is started by Olaz, so macOS attributes
         its microphone / camera access to Olaz and shows these texts in the permission prompts. -->
    <key>NSMicrophoneUsageDescription</key>
    <string>Olaz cần dùng micro để bạn nói chuyện trong cuộc gọi Zalo. / Olaz needs the microphone so people can hear you in Zalo calls.</string>
    <key>NSCameraUsageDescription</key>
    <string>Olaz cần dùng camera để người khác nhìn thấy bạn trong cuộc gọi video Zalo. / Olaz needs the camera so people can see you in Zalo video calls.</string>
</dict>
</plist>
PLIST

# Sign with the JIT entitlement so JavaScriptCore can JIT the JS modules.
# The fingerprint helper is its own executable: signed first (hardened runtime, no entitlements),
# then the app signature seals it.
# OLAZ_SIGN_IDENTITY="Developer ID Application: ..." (set by scripts/release.sh) signs for distribution:
# hardened runtime + secure timestamp are what notarization requires. Unset = ad-hoc dev build.
if [[ -n "${OLAZ_SIGN_IDENTITY:-}" ]]; then
    if [[ -x "$APP/Contents/MacOS/olaz-fingerprint-helper" ]]; then
        codesign --force --timestamp --options runtime --sign "$OLAZ_SIGN_IDENTITY" "$APP/Contents/MacOS/olaz-fingerprint-helper"
    fi
    codesign --force --timestamp --options runtime --sign "$OLAZ_SIGN_IDENTITY" \
        --entitlements scripts/Olaz.entitlements "$APP"
else
    if [[ -x "$APP/Contents/MacOS/olaz-fingerprint-helper" ]]; then
        codesign --force --sign - "$APP/Contents/MacOS/olaz-fingerprint-helper"
    fi
    codesign --force --sign - --entitlements scripts/Olaz.entitlements "$APP"
fi

python3 scripts/verify-app.py "$APP"

if [[ -e "$PREVIOUS" ]]; then rm -rf "$PREVIOUS"; fi
if [[ -e "$DEST" ]]; then mv "$DEST" "$PREVIOUS"; fi
if ! mv "$APP" "$DEST"; then
    if [[ -d "$PREVIOUS" ]]; then mv "$PREVIOUS" "$DEST"; fi
    exit 1
fi
if [[ -e "$PREVIOUS" ]]; then rm -rf "$PREVIOUS"; fi

echo "Bundled $DEST"
echo "Launch with: open $DEST"
