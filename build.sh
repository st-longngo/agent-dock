#!/usr/bin/env bash
# Builds build/Agent Dock.app: a universal (arm64 + x86_64) release binary,
# Info.plist, and the hook scripts under Contents/Resources/hooks. Ad-hoc signed.
#
#   ./build.sh               build the app
#   ./build.sh --test        run the Node hook tests first
#   ./build.sh --dmg         also package build/AgentDock-<version>.dmg (drag-to-Applications)
#   ./build.sh --test --dmg  both
set -euo pipefail
cd "$(dirname "$0")"

RUN_TESTS=0; MAKE_DMG=0
for arg in "$@"; do
  case "$arg" in
    --test) RUN_TESTS=1 ;;
    --dmg)  MAKE_DMG=1 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

if [[ $RUN_TESTS == 1 ]]; then
  node --test tests/*.test.js
  swift test
fi

swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/AgentDock"

APP="build/Agent Dock.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/hooks"
cp "$BIN" "$APP/Contents/MacOS/AgentDock"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp LICENSE THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"   # regenerate with: swift tools/make-icon.swift
cp hooks/common.js hooks/update.js hooks/lifecycle.js hooks/statusline.js \
   hooks/install.js hooks/uninstall.js "$APP/Contents/Resources/hooks/"

codesign --force --sign - "$APP"
echo "Built: $APP"
lipo -archs "$APP/Contents/MacOS/AgentDock"

if [[ $MAKE_DMG == 1 ]]; then
  VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
  DMG="build/AgentDock-$VERSION.dmg"
  STAGE="build/dmg-stage"
  rm -rf "$STAGE" "$DMG"
  mkdir -p "$STAGE"
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications"
  # Give the mounted volume the app icon: build read-write, set the custom-icon flag, then compress.
  cp Resources/AppIcon.icns "$STAGE/.VolumeIcon.icns"
  RW="build/dmg-rw.dmg"
  rm -f "$RW"
  hdiutil create -volname "Agent Dock" -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$RW" >/dev/null
  MNT=$(mktemp -d)
  hdiutil attach -nobrowse -noautoopen -mountpoint "$MNT" "$RW" >/dev/null
  xcrun SetFile -a C "$MNT" || echo "warning: could not set the volume icon"
  hdiutil detach "$MNT" >/dev/null
  rmdir "$MNT" 2>/dev/null || true
  hdiutil convert "$RW" -format UDZO -o "$DMG" >/dev/null
  rm -rf "$STAGE" "$RW"
  echo "Built: $DMG"
fi
