#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c debug --jobs 4
task_bin_dir="$(swift build -c debug --show-bin-path)"
task_app="$PWD/build/Nocturne.app"
mkdir -p "$task_app/Contents/MacOS" "$task_app/Contents/Resources" "$task_app/Contents/Frameworks"
cp "$task_bin_dir/Nocturne" "$task_app/Contents/MacOS/"
cp -R "$task_bin_dir/Nocturne_Nocturne.bundle" "$task_app/Contents/Resources/"
if [[ -d Vendor/MediaLibraries ]]; then
    for task_library in Vendor/MediaLibraries/*.dylib; do
        cp "$task_library" "$task_app/Contents/Frameworks/"
        codesign --force --sign - "$task_app/Contents/Frameworks/$(basename "$task_library")"
    done
fi
cat > "$task_app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Nocturne</string>
<key>CFBundleDisplayName</key><string>Nocturne</string>
<key>CFBundleIdentifier</key><string>dev.nocturne.mac</string>
<key>CFBundleExecutable</key><string>Nocturne</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsArbitraryLoads</key><true/></dict>
</dict></plist>
PLIST
chmod +x "$task_app/Contents/Resources/Nocturne_Nocturne.bundle/Resources/rqbit"
codesign --force --sign - "$task_app/Contents/Resources/Nocturne_Nocturne.bundle/Resources/rqbit"
codesign --force --sign - "$task_app"
print "$task_app"
