#!/bin/bash
# Builds the release downloads into dist/:
#   QuietDM-<version>-mac.dmg          Mac app (Apple silicon + Intel), ad-hoc signed
#   QuietDM-<version>-unsigned.ipa     (with --ipa) unsigned iPhone app, for
#                                      AltStore / SideStore to sign with a free Apple ID
#
# Usage: scripts/package.sh [version] [--ipa]        (version defaults to 1.0.0)
# No Apple developer account required. The --ipa part needs Xcode.
set -euo pipefail

VERSION="1.0.0"
WITH_IPA=0
for arg in "$@"; do
  case "$arg" in
    --ipa) WITH_IPA=1 ;;
    *) VERSION="$arg" ;;
  esac
done
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$ROOT/dist"
WORK="$DIST/.work"

# Use the full Xcode even if xcode-select still points at the command line tools.
if [[ -z "${DEVELOPER_DIR:-}" && "$(xcode-select -p)" == *CommandLineTools* && -d /Applications/Xcode.app ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

rm -rf "$DIST"
mkdir -p "$WORK"

# ---------------------------------------------------------------- Mac (.dmg)
echo "==> Building the Mac app"
APP="$WORK/QuietDM.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
for arch in arm64 x86_64; do
  swiftc -O -target "$arch-apple-macos13.0" \
    -o "$WORK/QuietDM-$arch" \
    "$ROOT/Mac/main.swift" "$ROOT/Shared/Services.swift" \
    -framework AppKit -framework WebKit -framework UserNotifications
done
lipo -create -output "$APP/Contents/MacOS/QuietDM" "$WORK/QuietDM-arm64" "$WORK/QuietDM-x86_64"
cp "$ROOT/Mac/Info.plist" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
cp "$ROOT/Shared/guard.js" "$ROOT/assets/AppIcon.icns" "$APP/Contents/Resources/"
# Ad-hoc signature: free, no developer account. macOS will ask you to approve
# the app once (System Settings → Privacy & Security → Open Anyway).
codesign --force --deep --sign - "$APP"

echo "==> Making the disk image"
DMG_SRC="$WORK/dmg"
mkdir -p "$DMG_SRC"
cp -R "$APP" "$DMG_SRC/"
ln -s /Applications "$DMG_SRC/Applications"
hdiutil create -quiet -volname "QuietDM" -srcfolder "$DMG_SRC" -ov -format UDZO \
  "$DIST/QuietDM-$VERSION-mac.dmg"

# ------------------------------------------------------------- iPhone (.ipa)
if [[ $WITH_IPA == 1 ]]; then
echo "==> Building the iPhone app (unsigned)"
xcodebuild -quiet \
  -project "$ROOT/iOS/QuietDM.xcodeproj" -scheme QuietDM \
  -configuration Release -sdk iphoneos -destination "generic/platform=iOS" \
  -derivedDataPath "$WORK/ios" \
  MARKETING_VERSION="$VERSION" \
  DEVELOPMENT_TEAM="" PRODUCT_BUNDLE_IDENTIFIER=io.github.quietdm \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  build
mkdir -p "$WORK/ipa/Payload"
cp -R "$WORK/ios/Build/Products/Release-iphoneos/QuietDM.app" "$WORK/ipa/Payload/"
(cd "$WORK/ipa" && zip -qry "$DIST/QuietDM-$VERSION-unsigned.ipa" Payload)
fi

rm -rf "$WORK"
echo "==> Done"
ls -lh "$DIST"
(cd "$DIST" && shasum -a 256 * > SHA256SUMS.txt && cat SHA256SUMS.txt)
