#!/bin/sh
set -eu

# Compile the same XCTest sources for the macOS host without launching an iPhone simulator.
cd "$(dirname "$0")/../.."
output=${1:?Pass an absolute path for the host test output directory}
developer="$(xcode-select -p)/Platforms/MacOSX.platform/Developer"
bundle="$output/MoonFinderCoreTests.xctest"
mkdir -p "$bundle/Contents/MacOS"
cat > "$bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>MoonFinderCoreTests</string>
    <key>CFBundleIdentifier</key><string>com.casturm.moonfinder.hosttests</string>
    <key>CFBundlePackageType</key><string>BNDL</string>
</dict>
</plist>
PLIST

xcrun swiftc -module-cache-path "$output/modules" -module-name MoonFinderCoreTests \
    -F "$developer/Library/Frameworks" -I "$developer/usr/lib" -L "$developer/usr/lib" \
    -Xlinker -rpath -Xlinker "$developer/Library/Frameworks" \
    -Xlinker -rpath -Xlinker "$developer/usr/lib" \
    -emit-library ios/Core/*.swift ios/Tests/CoreTests.swift \
    -o "$bundle/Contents/MacOS/MoonFinderCoreTests"
xcrun xctest "$bundle"
