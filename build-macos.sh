#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="Multipad"
APP_BUNDLE="$ROOT_DIR/${APP_NAME}.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES_DIR="$CONTENTS/Resources"

echo "Building ${APP_NAME}.app..."

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RES_DIR"

MODULE_CACHE="/tmp/multipad-module-cache"
mkdir -p "$MODULE_CACHE"

# 1. Compile native macOS Swift executable (whole-module optimization)
CLANG_MODULE_CACHE_PATH="$MODULE_CACHE" swiftc \
  -O \
  -whole-module-optimization \
  -swift-version 5 \
  -module-cache-path "$MODULE_CACHE" \
  -target arm64-apple-macosx13.0 \
  -framework AppKit \
  -framework SwiftUI \
  -framework Combine \
  -framework CoreAudio \
  -framework AudioToolbox \
  -framework CoreGraphics \
  -framework QuartzCore \
  -framework IOKit \
  -framework ApplicationServices \
  -framework ServiceManagement \
  "$ROOT_DIR/Sources/Multipad/Localization.swift" \
  "$ROOT_DIR/Sources/Multipad/Settings.swift" \
  "$ROOT_DIR/Sources/Multipad/HardwareControllers.swift" \
  "$ROOT_DIR/Sources/Multipad/MultitouchMonitor.swift" \
  "$ROOT_DIR/Sources/Multipad/Overlays.swift" \
  "$ROOT_DIR/Sources/Multipad/AppSwitcher.swift" \
  "$ROOT_DIR/Sources/Multipad/GestureEngine.swift" \
  "$ROOT_DIR/Sources/Multipad/MenuBarViews.swift" \
  "$ROOT_DIR/Sources/Multipad/SettingsView.swift" \
  "$ROOT_DIR/Sources/Multipad/main.swift" \
  -o "$MACOS_DIR/$APP_NAME"

# 2. Generate AppIcon.icns
CLANG_MODULE_CACHE_PATH="$MODULE_CACHE" swift \
  -module-cache-path "$MODULE_CACHE" \
  "$ROOT_DIR/Resources/generate_icon.swift" \
  "$RES_DIR/AppIcon.icns"

# 3. Create Info.plist
cat > "$CONTENTS/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleLocalizations</key>
  <array>
    <string>en</string>
    <string>es</string>
  </array>
  <key>CFBundleDisplayName</key>
  <string>Multipad</string>
  <key>CFBundleExecutable</key>
  <string>Multipad</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>com.multipad.app</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>Multipad</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSApplicationCategoryType</key>
  <string>public.app-category.utilities</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>NSAccessibilityUsageDescription</key>
  <string>Multipad needs Accessibility access to read trackpad edge gestures, freeze the cursor while sliding, and operate the app switcher.</string>
</dict>
</plist>
EOF

# 4. Strip local symbols to reduce binary footprint & ad-hoc sign
strip -x "$MACOS_DIR/$APP_NAME" 2>/dev/null || true
codesign --force --deep --sign - "$APP_BUNDLE" 2>/dev/null || true

echo "Done! Built native app at: $APP_BUNDLE"
