#!/bin/zsh
set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd)"
app_bundle="$project_root/outputs/T-MenuBar.app"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

cd "$project_root"
swift build -c release --product TMenuBar

mkdir -p "$project_root/outputs"
# Sign before moving to a workspace folder where Finder or a file provider
# can attach metadata that strict code-signature validation rejects.
staging="$(mktemp -d /private/tmp/t-menubar-build.XXXXXX)"
trap 'rm -rf -- "$staging"' EXIT
staged_app="$staging/T-MenuBar.app"
contents="$staged_app/Contents"

mkdir -p "$contents/MacOS" "$contents/Resources"
cp -X "$project_root/.build/release/TMenuBar" "$contents/MacOS/TMenuBar"
swiftc -O "$project_root/Sources/MenuBarCore/BrandMark.swift" "$project_root/script/render-app-icon.swift" \
    -o "$staging/render-app-icon"
"$staging/render-app-icon" "$staging/AppIcon.iconset"
/usr/bin/iconutil -c icns "$staging/AppIcon.iconset" -o "$contents/Resources/AppIcon.icns"
cp -X "$project_root/script/homebrew/UpdateWithHomebrew.command" "$contents/Resources/UpdateWithHomebrew.command"
chmod 0755 "$contents/Resources/UpdateWithHomebrew.command"
cat > "$contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>TMenuBar</string>
    <key>CFBundleIdentifier</key>
    <string>local.tumowuh.TMenuBar</string>
    <key>CFBundleName</key>
    <string>T-MenuBar</string>
    <key>CFBundleDisplayName</key>
    <string>T-MenuBar</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon.icns</string>
    <key>CFBundleShortVersionString</key>
    <string>0.7.3</string>
    <key>CFBundleVersion</key>
    <string>28</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSUIElement</key>
    <true/>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>
            <string>local.tumowuh.TMenuBar.automation</string>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>CFBundleURLSchemes</key>
            <array><string>tmenubar</string></array>
        </dict>
    </array>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>T‑MenuBar снимает только верхнюю строку меню для предпросмотра значков. Кадры не сохраняются.</string>
    <key>UTExportedTypeDeclarations</key>
    <array>
        <dict>
            <key>UTTypeIdentifier</key>
            <string>local.tumowuh.tmenubar.group-order-row</string>
            <key>UTTypeConformsTo</key>
            <array><string>public.data</string></array>
        </dict>
    </array>
</dict>
</plist>
PLIST

/usr/bin/plutil -lint "$contents/Info.plist"
/usr/bin/codesign --force --sign - "$staged_app"
/usr/bin/codesign --verify --deep --strict "$staged_app"

if [[ -e "$app_bundle" ]]; then
    mv "$app_bundle" "$staging/previous.app"
fi
if ! mv "$staged_app" "$app_bundle"; then
    if [[ -e "$staging/previous.app" ]]; then
        if ! mv "$staging/previous.app" "$app_bundle"; then
            trap - EXIT
            echo "Previous build preserved at $staging/previous.app" >&2
        fi
    fi
    exit 1
fi

echo "Built $app_bundle"
