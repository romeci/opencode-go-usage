#!/bin/zsh
set -e

DIR="${0:A:h}"
APP="$HOME/Applications/OpenCode Go Usage.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$DIR/assets/opencode.png" "$APP/Contents/Resources/opencode.png"
cp "$DIR/assets/opencode@2x.png" "$APP/Contents/Resources/opencode@2x.png"
cp "$DIR/assets/opencode.icns" "$APP/Contents/Resources/opencode.icns"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>OpenCode Go Usage</string>
    <key>CFBundleDisplayName</key>
    <string>Go Usage</string>
    <key>CFBundleIdentifier</key>
    <string>br.com.romeci.opencode-go-usage</string>
    <key>CFBundleVersion</key>
    <string>1.0.0</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleExecutable</key>
    <string>OpenCodeGoUsage</string>
    <key>CFBundleIconFile</key>
    <string>opencode.icns</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsLocalNetworking</key>
        <true/>
    </dict>
</dict>
</plist>
EOF

swiftc -O -framework AppKit -o "$APP/Contents/MacOS/OpenCodeGoUsage" "$DIR/main.swift"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
echo "App instalado em: $APP"
