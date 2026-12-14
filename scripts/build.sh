#!/bin/zsh
set -euo pipefail
TASK_APP_ROOT="$(cd -- "$(dirname -- "$0")/.." && pwd)"
TASK_APP_BUNDLE="$TASK_APP_ROOT/.build/LiteIsland.app"
mkdir -p "$TASK_APP_BUNDLE/Contents/MacOS" "$TASK_APP_BUNDLE/Contents/Resources"
swiftc -file-prefix-map "$TASK_APP_ROOT"=. -swift-version 5 -parse-as-library -O -target arm64-apple-macos26.0 "$TASK_APP_ROOT"/Sources/NotchCore/*.swift "$TASK_APP_ROOT"/Sources/NotchTodo/*.swift -o "$TASK_APP_BUNDLE/Contents/MacOS/NotchTodo"
cat > "$TASK_APP_BUNDLE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>NotchTodo</string>
<key>CFBundleIdentifier</key><string>io.github.zrj544979382-rgb.LiteIsland</string>
<key>CFBundleName</key><string>LiteIsland</string>
<key>CFBundleDisplayName</key><string>LiteIsland</string>
<key>CFBundleVersion</key><string>8</string>
<key>CFBundleIconFile</key><string>LiteIsland</string>
<key>CFBundleShortVersionString</key><string>0.6.0</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
cp "$TASK_APP_ROOT/ThirdParty/NotchIsland/LICENSE" "$TASK_APP_BUNDLE/Contents/Resources/NotchIsland-LICENSE"
if [[ -f "$TASK_APP_ROOT/Resources/Completion.png" ]]; then
    cp "$TASK_APP_ROOT/Resources/Completion.png" "$TASK_APP_BUNDLE/Contents/Resources/"
fi
swift "$TASK_APP_ROOT/scripts/Icon.swift" "$TASK_APP_ROOT/.build/LiteIsland.iconset"
iconutil -c icns "$TASK_APP_ROOT/.build/LiteIsland.iconset" -o "$TASK_APP_BUNDLE/Contents/Resources/LiteIsland.icns"
codesign --force --sign - "$TASK_APP_BUNDLE"
print -r -- "$TASK_APP_BUNDLE"
