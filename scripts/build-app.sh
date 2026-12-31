#!/bin/bash
# Builds "build/Sort Buddy.app". Needs a Mac with Xcode or its command line tools.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product SortBuddy
app="build/Sort Buddy.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/SortBuddy" "$app/Contents/MacOS/"
cp Support/Info.plist "$app/Contents/"
cp -R Support/AppIcon.icns Support/en.lproj Support/de.lproj "$app/Contents/Resources/"
# Releases are signed with a certificate. The app only installs updates that have it, and macOS keeps the
# access to the folders after an update. Without one ("-") the app is only good for this Mac.
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
echo "Built $app"
