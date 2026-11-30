#!/bin/zsh
# Builds build/NotchStatus.app (the notch UI, with the notch-hook helper inside it) as a universal app
# for Apple Silicon and Intel Macs.
#
#   ./build.sh          build the app
#   ./build.sh dmg      build it and package dist/NotchStatus-<version>.dmg for download
#
# Signing: ad-hoc by default. To sign for distribution, set SIGN_ID to a "Developer ID Application"
# identity; for a notarized DMG also set NOTARY_PROFILE to a notarytool keychain profile.
set -e
cd "$(dirname "$0")"

VERSION=1.0.0
BUILD=1
BUNDLE_ID=io.github.notchstatus
APP=build/NotchStatus.app

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/arm64 build/x86_64

FLAGS=(-O -swift-version 5)
for arch in arm64 x86_64; do
  swiftc $FLAGS -target $arch-apple-macos14.0 Sources/Shared/*.swift Sources/App/*.swift -o build/$arch/NotchStatus
  swiftc $FLAGS -target $arch-apple-macos14.0 Sources/Shared/*.swift Sources/Hook/main.swift -o build/$arch/notch-hook
done
lipo -create build/arm64/NotchStatus build/x86_64/NotchStatus -output "$APP/Contents/MacOS/NotchStatus"
lipo -create build/arm64/notch-hook build/x86_64/notch-hook -output "$APP/Contents/MacOS/notch-hook"

[[ -f Resources/AppIcon.icns ]] || swift scripts/make-icon.swift
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>NotchStatus</string>
  <key>CFBundleDisplayName</key><string>Notch Status</string>
  <key>CFBundleExecutable</key><string>NotchStatus</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>Shows your Claude Code sessions in the notch.</string>
</dict></plist>
PLIST

if [[ -n "$SIGN_ID" ]]; then
  # Sign the helper first, then the app, with the hardened runtime notarization requires.
  codesign --force --options runtime --timestamp -s "$SIGN_ID" "$APP/Contents/MacOS/notch-hook"
  codesign --force --options runtime --timestamp -s "$SIGN_ID" "$APP"
else
  codesign --force -s - "$APP/Contents/MacOS/notch-hook"
  codesign --force -s - "$APP"
fi
echo "built $APP ($VERSION, $(lipo -archs "$APP/Contents/MacOS/NotchStatus"))"

[[ "$1" == "dmg" ]] || exit 0

# A DMG with the app and a shortcut to /Applications to drag it onto.
DMG=dist/NotchStatus-$VERSION.dmg
STAGE=build/dmg
rm -rf "$STAGE" "$DMG"; mkdir -p "$STAGE" dist
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "Notch Status" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"
rm -rf "$STAGE"
if [[ -n "$SIGN_ID" ]]; then
  codesign --force --timestamp -s "$SIGN_ID" "$DMG"
  if [[ -n "$NOTARY_PROFILE" ]]; then
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
  fi
fi
echo "packaged $DMG ($(du -h "$DMG" | cut -f1))"
