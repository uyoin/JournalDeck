#!/bin/zsh
set -euo pipefail
out=${1:A}
cd "${0:A:h:h}/source"

app="$out/JournalDeck.app"
bin="$app/Contents/MacOS"
res="$app/Contents/Resources"
version=$(head -1 VERSION)
build=$(tail -1 VERSION)
widget="$app/Contents/PlugIns/JournalDeckWidget.appex"
mkdir -p "$bin" "$res" "$widget/Contents/MacOS" "$widget/Contents/Resources"
for arch in arm64 x86_64; do
    flags=(-target "$arch-apple-macosx15.0" -Onone -whole-module-optimization -module-cache-path "$out/modules")
    if [[ ${JOURNALDECK_INBOX:-0} == 1 ]]; then flags+=(-D JOURNALDECK_INBOX); fi
    # Start through AppKit's extension entry point so WidgetKit gets a host context.
    xcrun swiftc "${flags[@]}" -application-extension -Xlinker -e -Xlinker _NSExtensionMain -parse-as-library WidgetSnapshot.swift WidgetPaperViews.swift Widget/JournalDeckWidget.swift -o "$out/widget-$arch"
    xcrun swiftc "${flags[@]}" *.swift -o "$out/app-$arch"
done
lipo -create "$out"/app-{arm64,x86_64} -output "$bin/JournalDeck"
lipo -create "$out"/widget-{arm64,x86_64} -output "$widget/Contents/MacOS/JournalDeckWidget"
base64 -D -i ../brand/icon.b64 -o "$res/JournalDeck.icns"
sips -s format png "$res/JournalDeck.icns" --out "$widget/Contents/Resources/icon.png"
cat > "$widget/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.journaldeck.mac.widget</string>
<key>CFBundleDisplayName</key><string>JournalDeck</string>
<key>CFBundleName</key><string>JournalDeckWidget</string>
<key>CFBundleExecutable</key><string>JournalDeckWidget</string>
<key>CFBundlePackageType</key><string>XPC!</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$build</string>
<key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSExtension</key><dict>
<key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string>
</dict>
</dict></plist>
PLIST
codesign --force --timestamp=none --options runtime --entitlements Widget/Widget.entitlements --sign "${JOURNALDECK_IDENTITY:--}" "$widget"
cp TaylorPortal.js ElsevierPortal.js "$res/"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.journaldeck.mac</string>
<key>CFBundleName</key><string>JournalDeck</string>
<key>CFBundleIconFile</key><string>JournalDeck.icns</string>
<key>CFBundleExecutable</key><string>JournalDeck</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$build</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>CFBundleURLTypes</key><array><dict>
<key>CFBundleURLName</key><string>app.journaldeck.mac.settings</string>
<key>CFBundleURLSchemes</key><array><string>journaldeck</string></array>
</dict></array>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
cp ../LICENSE "$res/"
for file in "$app"; do
    codesign --force --timestamp=none --options runtime --sign "${JOURNALDECK_IDENTITY:--}" "$file"
done
codesign --verify --deep --strict "$app"
lipo -archs "$bin/JournalDeck"
"$bin/JournalDeck" --verify-journal-model
# Check the application resources against the source files before distribution.
cmp TaylorPortal.js "$res/TaylorPortal.js"
cmp ElsevierPortal.js "$res/ElsevierPortal.js"
test -s "$widget/Contents/Resources/icon.png"
