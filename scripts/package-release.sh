#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Build a fresh bundle without replacing a running development app.
mkdir -p .tmp/release build/releases
STAGING=$(mktemp -d .tmp/release/package.XXXXXX)
trap 'rm -rf "$STAGING"' EXIT
WINK_BUILD_DIR="$STAGING" bash scripts/build.sh
APP="$STAGING/Wink.app"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")
ARCH=$(lipo -archs "$APP/Contents/MacOS/Wink")
case "$ARCH" in
    arm64|x86_64) ;;
    *) echo "Unexpected binary architecture: $ARCH" >&2; exit 1 ;;
esac
OUTPUT="build/releases/Wink-$VERSION-macos-$ARCH.zip"
if [[ -e "$OUTPUT" || -e "$OUTPUT.sha256" ]]; then
    echo "Release already exists; refusing to overwrite: $OUTPUT" >&2
    exit 1
fi
codesign --verify --deep --strict "$APP"

HAS_NOTARY=0
KEY_FILE=""
if [[ -n "${APPLE_SIGN_IDENTITY:-}" && -n "${APPLE_API_KEY_ID:-}" && -n "${APPLE_API_ISSUER_ID:-}" ]]; then
    KEY_FILE="${APPLE_API_KEY_PATH:-}"
    if [[ -z "$KEY_FILE" && -n "${APPLE_API_KEY_P8_BASE64:-}" ]]; then
        KEY_FILE="$STAGING/AuthKey.p8"
        printf '%s' "$APPLE_API_KEY_P8_BASE64" | base64 --decode > "$KEY_FILE"
        chmod 600 "$KEY_FILE"
    fi
    if [[ -n "$KEY_FILE" && -f "$KEY_FILE" ]]; then
        HAS_NOTARY=1
    else
        echo "APPLE_API_KEY_PATH / APPLE_API_KEY_P8_BASE64 missing; cannot notarize." >&2
        exit 1
    fi
fi

if [[ "$HAS_NOTARY" == "1" ]]; then
    NOTARY_ZIP="$STAGING/Wink-notarize.zip"
    echo "Submitting Wink.app for Apple notarization..."
    COPYFILE_DISABLE=1 ditto -c -k --keepParent "$APP" "$NOTARY_ZIP"
    xcrun notarytool submit "$NOTARY_ZIP" \
        --key "$KEY_FILE" \
        --key-id "$APPLE_API_KEY_ID" \
        --issuer "$APPLE_API_ISSUER_ID" \
        --wait
    echo "Stapling notarization ticket to Wink.app..."
    xcrun stapler staple "$APP"
    xcrun stapler validate "$APP"
fi

COPYFILE_DISABLE=1 ditto -c -k --norsrc --noextattr --keepParent "$APP" "$OUTPUT"
(cd build/releases && shasum -a 256 "$(basename "$OUTPUT")" > "$(basename "$OUTPUT").sha256")
printf 'Packaged: %s\n' "$OUTPUT"
