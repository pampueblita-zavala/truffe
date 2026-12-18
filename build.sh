#!/bin/bash
# Compile Truffe.app et l'installe dans ~/Applications, avec le script de capture.
set -e
cd "$(dirname "$0")"
APP="$HOME/Applications/Truffe.app"
mkdir -p "$APP/Contents/MacOS" "$HOME/.claude/truffe"

swiftc -O -swift-version 5 -target arm64-apple-macos14.0 \
  main.swift Store.swift PanelView.swift Dog.swift \
  -o "$APP/Contents/MacOS/Truffe"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Truffe</string>
  <key>CFBundleIdentifier</key><string>local.truffe.panneau</string>
  <key>CFBundleExecutable</key><string>Truffe</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
EOF

codesign --force -s - "$APP"
install -m 755 hook.sh "$HOME/.claude/truffe/hook.sh"
echo "OK : $APP"
