#!/usr/bin/env bash
set -euo pipefail

# Build, Developer ID sign (Hardened Runtime), Apple-notarize, staple, archive,
# and generate a Sparkle 2 appcast for Coach HLP (macOS).
#
# One-time setup (once per maintainer Mac with a paid Apple Developer account):
#   1. In Xcode -> Settings -> Accounts -> Manage Certificates -> "+" -> Developer ID Application.
#   2. Store notarytool credentials in your login Keychain:
#        xcrun notarytool store-credentials "CoachHLP-Notary" \
#          --apple-id "<your-apple-id>" \
#          --team-id "<YOUR_TEAM_ID>" \
#          --password "<app-specific-password-from-account.apple.com>"
#   3. Ensure your Sparkle EdDSA private key is in your login Keychain
#      (generated via Sparkle's `generate_keys`, public key set in scripts/gen_pbxproj.py).
#
# Usage:
#   ./scripts/release_macos.sh 1.0.2 3
#
# Optional environment overrides:
#   CODE_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
#   NOTARY_PROFILE="CoachHLP-Notary"
#   SKIP_NOTARIZATION=1   # for local unsigned/dev smoke tests only

VERSION="${1:-}"
BUILD="${2:-}"
if [[ -z "$VERSION" || -z "$BUILD" ]]; then
  echo "Usage: $0 <marketing-version> <build-number>  (ex: $0 1.0.2 3)" >&2
  exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED="${DERIVED_DATA_PATH:-$HOME/Developer/.cache/DerivedData/CoachHLP-release}"
DIST="$ROOT/dist/release-$VERSION"
ENTITLEMENTS="$ROOT/app-macos/CoachHLP/CoachHLP.entitlements"
NOTARY_PROFILE="${NOTARY_PROFILE:-CoachHLP-Notary}"
SKIP_NOTARIZATION="${SKIP_NOTARIZATION:-0}"
ED_KEY="${SPARKLE_PUBLIC_ED_KEY:-}"
REPO_SLUG="${GITHUB_REPO:-Alexis1537/Mistral_Terminale_Coach}"
FEED_BASE="https://github.com/$REPO_SLUG/releases/download/v$VERSION"

# Auto-detect installed "Developer ID Application" certificate if CODE_SIGN_IDENTITY is not set.
if [[ -z "${CODE_SIGN_IDENTITY:-}" ]]; then
  DETECTED_DEV_ID="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -n 1 || true)"
  if [[ -n "$DETECTED_DEV_ID" ]]; then
    IDENTITY="$DETECTED_DEV_ID"
  elif [[ "$SKIP_NOTARIZATION" == "1" ]]; then
    IDENTITY="-"
  else
    echo "ERROR: No 'Developer ID Application' certificate found in Keychain." >&2
    echo "Create one in Xcode -> Settings -> Accounts -> Manage Certificates -> '+' -> Developer ID Application," >&2
    echo "or set CODE_SIGN_IDENTITY explicitly (or SKIP_NOTARIZATION=1 for an unnotarized local build)." >&2
    exit 1
  fi
else
  IDENTITY="$CODE_SIGN_IDENTITY"
fi

if [[ "$SKIP_NOTARIZATION" != "1" && "$IDENTITY" != Developer\ ID\ Application:* ]]; then
  echo "ERROR: Apple notarization requires a 'Developer ID Application' certificate (got: $IDENTITY)." >&2
  echo "Pass SKIP_NOTARIZATION=1 if you intentionally want an unnotarized dev build." >&2
  exit 1
fi

mkdir -p "$DIST"

echo "1/6 Building CoachHLP v$VERSION (build $BUILD) with identity: $IDENTITY..."
BUILD_ARGS=(
  -project "$ROOT/app-macos/CoachHLP.xcodeproj"
  -scheme CoachHLP
  -destination 'platform=macOS'
  -configuration Release
  -jobs 4
  -derivedDataPath "$DERIVED"
  CODE_SIGN_STYLE=Manual
  "CODE_SIGN_IDENTITY=$IDENTITY"
  ENABLE_HARDENED_RUNTIME=YES
  "MARKETING_VERSION=$VERSION"
  "CURRENT_PROJECT_VERSION=$BUILD"
)
if [[ "$IDENTITY" != "-" ]]; then
  BUILD_ARGS+=("OTHER_CODE_SIGN_FLAGS=--timestamp")
fi
if [[ -n "$ED_KEY" ]]; then
  BUILD_ARGS+=("INFOPLIST_KEY_SUPublicEDKey=$ED_KEY")
fi
xcodebuild build "${BUILD_ARGS[@]}"

APP_PATH="$DERIVED/Build/Products/Release/CoachHLP.app"

# Sanity-check that Sparkle keys actually made it into the merged Info.plist
if ! /usr/libexec/PlistBuddy -c "Print :SUFeedURL" "$APP_PATH/Contents/Info.plist" >/dev/null 2>&1 || \
   ! /usr/libexec/PlistBuddy -c "Print :SUPublicEDKey" "$APP_PATH/Contents/Info.plist" >/dev/null 2>&1; then
  echo "ERROR: SUFeedURL or SUPublicEDKey missing from $APP_PATH/Contents/Info.plist!" >&2
  exit 1
fi

if [[ "$IDENTITY" != "-" ]]; then
  echo "2/6 Signing Sparkle 2 nested components + CoachHLP.app (Hardened Runtime + timestamp)..."
  SPARKLE_FW="$APP_PATH/Contents/Frameworks/Sparkle.framework"
  if [[ -d "$SPARKLE_FW" ]]; then
    for nested in \
      "$SPARKLE_FW/Versions/B/XPCServices/Installer.xpc" \
      "$SPARKLE_FW/Versions/B/XPCServices/Downloader.xpc" \
      "$SPARKLE_FW/Versions/B/Autoupdate" \
      "$SPARKLE_FW/Versions/B/Updater.app" \
      "$SPARKLE_FW"; do
      if [[ -e "$nested" ]]; then
        codesign --force --options runtime --timestamp --sign "$IDENTITY" "$nested"
      fi
    done
  fi
  codesign --force --options runtime --timestamp --entitlements "$ENTITLEMENTS" --sign "$IDENTITY" "$APP_PATH"
  codesign --verify --deep --strict --verbose=2 "$APP_PATH"
else
  echo "2/6 Skipping Developer ID nested signing (ad-hoc build)."
fi

if [[ "$SKIP_NOTARIZATION" != "1" ]]; then
  NOTARY_ZIP="$DIST/.CoachHLP-$VERSION-notary.zip"
  echo "3/6 Submitting to Apple Notary Service (profile: $NOTARY_PROFILE)..."
  rm -f "$NOTARY_ZIP"
  ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$NOTARY_ZIP"

  SUBMIT_OUT="$(xcrun notarytool submit "$NOTARY_ZIP" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json)"
  rm -f "$NOTARY_ZIP"
  STATUS="$(printf '%s' "$SUBMIT_OUT" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("status",""))')"
  SUBMISSION_ID="$(printf '%s' "$SUBMIT_OUT" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("id",""))')"
  echo "Notarization status: $STATUS (id: $SUBMISSION_ID)"
  if [[ "$STATUS" != "Accepted" ]]; then
    echo "Fetching notarization error log..." >&2
    xcrun notarytool log "$SUBMISSION_ID" --keychain-profile "$NOTARY_PROFILE" >&2 || true
    exit 1
  fi

  echo "4/6 Stapling notarization ticket & verifying Gatekeeper acceptance..."
  xcrun stapler staple "$APP_PATH"
  xcrun stapler validate "$APP_PATH"
  spctl --assess --type execute -vvv "$APP_PATH"
else
  echo "3/6 Skipping Apple notarization (SKIP_NOTARIZATION=1)."
  echo "4/6 Skipping stapling."
fi

ZIP_NAME="CoachHLP-$VERSION.zip"
ZIP_PATH="$DIST/$ZIP_NAME"

echo "5/6 Archiving final $ZIP_NAME (post-staple)..."
rm -f "$ZIP_PATH"
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$ZIP_PATH"

SPARKLE_BIN="$(find "$DERIVED/SourcePackages/artifacts" -type d -name bin 2>/dev/null | head -n 1 || true)"
if [[ -n "$SPARKLE_BIN" && -x "$SPARKLE_BIN/generate_appcast" ]]; then
  echo "6/6 Generating signed appcast.xml with Sparkle..."
  rm -f "$DIST/appcast.xml"
  "$SPARKLE_BIN/generate_appcast" --download-url-prefix "$FEED_BASE/" "$DIST"
  if ! grep -q "sparkle:edSignature=" "$DIST/appcast.xml"; then
    echo "ERROR: appcast.xml is missing sparkle:edSignature! Check SUPublicEDKey & Keychain." >&2
    exit 1
  fi
  if [[ -n "${RELEASE_NOTES_HTML:-}" && -f "${RELEASE_NOTES_HTML}" ]]; then
    echo "    Embedding HTML release notes into appcast.xml from $RELEASE_NOTES_HTML..."
    python3 - "$DIST/appcast.xml" "$RELEASE_NOTES_HTML" <<'PY'
import sys
appcast_path, notes_path = sys.argv[1], sys.argv[2]
xml = open(appcast_path, encoding="utf-8").read()
notes = open(notes_path, encoding="utf-8").read().strip()
block = f"\n            <description><![CDATA[\n{notes}\n            ]]></description>"
if "<description>" in xml:
    import re
    xml = re.sub(r"<description>[\s\S]*?</description>", block.strip(), xml, count=1)
else:
    xml = xml.replace("<enclosure ", block + "\n            <enclosure ", 1)
open(appcast_path, "w", encoding="utf-8").write(xml)
PY
  fi
else
  echo "6/6 Sparkle CLI tools not found in $DERIVED/SourcePackages/artifacts — skipping appcast signing."
fi

echo ""
echo "Done. Release artifacts in: $DIST"
echo "Next step to publish to Claudia's Mac:"
echo "  gh release create v$VERSION \"$ZIP_PATH\" \"$DIST/appcast.xml\" --title \"Coach HLP v$VERSION\" --notes \"Mise à jour Coach HLP v$VERSION (build $BUILD)\""
