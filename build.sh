#!/bin/sh
# build.sh: Slimblade Controller (Mantra).app. Runs ONLY in GitHub Actions (never on the Mac). swiftc straight, no Xcode.
set -e
cd "$(dirname "$0")"
V=$(sed -n 's/^let VERSION = \([0-9]*\)/\1/p' app/Version.swift)
APP="build/Slimblade Controller (Mantra).app"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -swift-version 5 -o "$APP/Contents/MacOS/SlimbladeController" app/*.swift
cp icon/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Slimblade Controller</string>
<key>CFBundleDisplayName</key><string>Kensington Slimblade Pro Trackball Controller</string>
<key>CFBundleIdentifier</key><string>community.auroville.slimbladecontroller</string>
<key>CFBundleExecutable</key><string>SlimbladeController</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$V</string>
<key>CFBundleVersion</key><string>$V</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PL
# "Mantra Apps" on the Mac (install step); ad hoc (-) on the GitHub runner.
codesign --force -s "${SIGN:-Mantra Apps}" "$APP"
echo "built $APP (v$V)"
