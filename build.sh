#!/bin/zsh
# Builds a universal (Apple Silicon + Intel) "QuadCast Light.app" and the qcrgb CLI.
# Сборка универсального приложения и CLI qcrgb.
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${VERSION:-1.0.0}"
APP="dist/QuadCast Light.app"

for arch in arm64 x86_64; do
  swift build -c release --triple "$arch-apple-macosx13.0"
done
ARM=.build/arm64-apple-macosx/release
X86=.build/x86_64-apple-macosx/release

rm -rf dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "$ARM/QuadCastLight" "$X86/QuadCastLight" -output "$APP/Contents/MacOS/QuadCastLight"
lipo -create "$ARM/qcrgb" "$X86/qcrgb" -output "$APP/Contents/MacOS/qcrgb"
cp "$APP/Contents/MacOS/qcrgb" dist/qcrgb

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.quadcastlight</string>
  <key>CFBundleName</key><string>QuadCast Light</string>
  <key>CFBundleDisplayName</key><string>QuadCast Light</string>
  <key>CFBundleExecutable</key><string>QuadCastLight</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP"
(cd dist && ditto -c -k --keepParent "QuadCast Light.app" "QuadCastLight-$VERSION-macos-universal.zip")
echo "Done: $PWD/$APP"
echo "Zip:  $PWD/dist/QuadCastLight-$VERSION-macos-universal.zip"
