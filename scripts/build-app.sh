#!/bin/bash
# Builds "build/Folder Sweep.app". Needs a Mac with Xcode or its command line tools.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product FolderSweep
app="build/Folder Sweep.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/FolderSweep" "$app/Contents/MacOS/"
cp Support/Info.plist "$app/Contents/"
cp -R Support/AppIcon.icns Support/en.lproj Support/de.lproj "$app/Contents/Resources/"
# Without a certificate ("-") macOS may ask again for access to the folders after each
# new version.
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
echo "Built $app"
