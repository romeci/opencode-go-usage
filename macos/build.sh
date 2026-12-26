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
    <string>2.2.0</string>
    <key>CFBundleShortVersionString</key>
    <string>2.2.0</string>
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

swiftc -O -framework AppKit -lsqlite3 -o "$APP/Contents/MacOS/OpenCodeGoUsage" "$DIR/main.swift"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true

# Registra o app como item de login: o medidor sobe junto com a sessao do macOS.
# Idempotente — substitui um item antigo apontando para outro caminho e nao
# duplica o item quando o script roda novamente apos uma recompilacao.
if osascript <<APPLESCRIPT >/dev/null 2>&1
tell application "System Events"
    set appPath to "$APP"
    repeat with i from (count of login items) to 1 by -1
        set itemRef to login item i
        if name of itemRef is "OpenCode Go Usage" and path of itemRef is not appPath then
            delete itemRef
        end if
    end repeat
    if (path of every login item) does not contain appPath then
        make new login item at end of login items with properties {path:appPath, hidden:false}
    end if
end tell
APPLESCRIPT
then
    echo "Item de login registrado: $APP"
else
    echo "Aviso: nao foi possivel registrar o item de login automaticamente." >&2
    echo "Adicione manualmente em Ajustes do Sistema > Geral > Itens de Login e Extensoes." >&2
fi

echo "App instalado em: $APP"
