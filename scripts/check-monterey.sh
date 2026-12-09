#!/bin/zsh
# Required native verification for the Monterey port. Does not open a user session.
set -euo pipefail
cd "$(dirname "$0")/.."

xcode-select -p
xcrun --show-sdk-version
swift --version
swift package --version
XCODE_VERSION="$(xcodebuild -version 2>/dev/null)" || {
    echo "error: select full Xcode 14.2; Command Line Tools alone do not include XCTest" >&2
    exit 2
}
if [[ "$XCODE_VERSION" != *"Xcode 14.2"* || "$(swift --version)" != *"Swift version 5.7"* ]]; then
    echo "error: Monterey acceptance requires Xcode 14.2 and Swift 5.7" >&2
    exit 2
fi
python3 scripts/check-test-parity.py
swift build
swift test
./scripts/make-app.sh debug
./scripts/make-app.sh release
python3 scripts/verify-app.py build/Olaz.app
echo "Build checks passed. Live acceptance remains in monterey-acceptance.md."
