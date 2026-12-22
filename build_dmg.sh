#!/bin/bash
set -euo pipefail

APP_NAME="MacDots.app"
VOLUME_NAME="MacDots"
VERSION="${VERSION:-1.0.0}"
SIGN_IDENTITY="${SIGN_IDENTITY:-Developer ID Application: VARTABASE AI inc. (LQR48TF4G6)}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"

OUT_DIR="dist"
DMG_NAME="MacDots-${VERSION}.dmg"
DMG_PATH="${OUT_DIR}/${DMG_NAME}"
STAGING_DIR="$(mktemp -d /tmp/macdots-dmg-XXXXXX)"
RW_DMG="/tmp/MacDots-${VERSION}-rw.dmg"

cleanup() {
    rm -rf "$STAGING_DIR" "$RW_DMG"
}
trap cleanup EXIT

echo "=== 1. Building & signing ${APP_NAME} ==="
SIGN_IDENTITY="$SIGN_IDENTITY" ./build_app.sh

echo "=== 2. Staging DMG contents ==="
mkdir -p "$OUT_DIR"
cp -R "$APP_NAME" "$STAGING_DIR/"
ln -s /Applications "$STAGING_DIR/Applications"

echo "=== 3. Creating compressed DMG (${DMG_PATH}) ==="
rm -f "$DMG_PATH" "$RW_DMG"

# Create temporary read-write DMG to attach volume icon if available
hdiutil create \
    -volname "$VOLUME_NAME" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDRW \
    "$RW_DMG"

if [ -f "AppIcon.icns" ]; then
    MOUNT_DIR="$(mktemp -d /tmp/macdots-mount-XXXXXX)"
    hdiutil attach -readwrite -noverify -noautoopen -mountpoint "$MOUNT_DIR" "$RW_DMG"
    cp AppIcon.icns "$MOUNT_DIR/.VolumeIcon.icns"
    SetFile -c icnC "$MOUNT_DIR/.VolumeIcon.icns" 2>/dev/null || true
    SetFile -a C "$MOUNT_DIR" 2>/dev/null || true
    sync
    hdiutil detach "$MOUNT_DIR"
    rmdir "$MOUNT_DIR" || true
fi

# Convert to compressed read-only DMG
hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$DMG_PATH"

echo "=== 4. Signing DMG ==="
codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG_PATH"
codesign --verify --verbose=2 "$DMG_PATH"

if [ -n "$NOTARY_PROFILE" ]; then
    echo "=== 5. Submitting DMG for Apple Notarization (profile: ${NOTARY_PROFILE}) ==="
    xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait

    echo "=== 6. Stapling notarization ticket ==="
    xcrun stapler staple "$DMG_PATH"
    xcrun stapler validate "$DMG_PATH"

    echo "=== 7. Assessing with Gatekeeper (spctl) ==="
    spctl -a -t open --context context:primary-signature -v "$DMG_PATH"
else
    echo "=== Skipping notarization (set NOTARY_PROFILE=<profile> to notarize & staple) ==="
fi

echo "=== Done: ${DMG_PATH} ==="
ls -lh "$DMG_PATH"
shasum -a 256 "$DMG_PATH"
