#!/usr/bin/env bash
set -euo pipefail

# Build, archive, and generate a Sparkle 2 appcast for Coach HLP (macOS).
#
# First-time setup (once per maintainer Mac):
#   1. Run Sparkle's `generate_keys` from DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys
#      (stores private EdDSA key in your login Keychain and prints SUPublicEDKey).
#   2. Export SPARKLE_PUBLIC_ED_KEY="<printed public key>" or set it in scripts/gen_pbxproj.py.
#
# Usage:
#   ./scripts/release_macos.sh 1.1.0 2

VERSION="${1:-}"
BUILD="${2:-}"
if [[ -z "$VERSION" || -z "$BUILD" ]]; then
  echo "Usage: $0 <marketing-version> <build-number>  (ex: $0 1.1.0 2)" >&2
  exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED="${DERIVED_DATA_PATH:-$HOME/Developer/.cache/DerivedData/CoachHLP-release}"
DIST="$ROOT/dist/release-$VERSION"
IDENTITY="${CODE_SIGN_IDENTITY:-Apple Development: Alexis Armstrong (364G8RPMBM)}"
ED_KEY="${SPARKLE_PUBLIC_ED_KEY:-}"
REPO_SLUG="${GITHUB_REPO:-Alexis1537/Mistral_Terminale_Coach}"
FEED_BASE="https://github.com/$REPO_SLUG/releases/download/v$VERSION"

mkdir -p "$DIST"

echo "1/4 Building signed CoachHLP v$VERSION (build $BUILD)..."
BUILD_ARGS=(
  -project "$ROOT/app-macos/CoachHLP.xcodeproj"
  -scheme CoachHLP
  -destination 'platform=macOS'
  -configuration Release
  -jobs 4
  -derivedDataPath "$DERIVED"
  CODE_SIGN_STYLE=Manual
  "CODE_SIGN_IDENTITY=$IDENTITY"
  "MARKETING_VERSION=$VERSION"
  "CURRENT_PROJECT_VERSION=$BUILD"
)
if [[ -n "$ED_KEY" ]]; then
  BUILD_ARGS+=("INFOPLIST_KEY_SUPublicEDKey=$ED_KEY")
fi
xcodebuild build "${BUILD_ARGS[@]}"

APP_PATH="$DERIVED/Build/Products/Release/CoachHLP.app"
ZIP_NAME="CoachHLP-$VERSION.zip"
ZIP_PATH="$DIST/$ZIP_NAME"

echo "2/4 Archiving $ZIP_NAME..."
rm -f "$ZIP_PATH"
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$ZIP_PATH"

SPARKLE_BIN="$(find "$DERIVED/SourcePackages/artifacts" -type d -name bin 2>/dev/null | head -n 1 || true)"
if [[ -n "$SPARKLE_BIN" && -x "$SPARKLE_BIN/generate_appcast" ]]; then
  echo "3/4 Generating signed appcast.xml with Sparkle..."
  "$SPARKLE_BIN/generate_appcast" --download-url-prefix "$FEED_BASE/" "$DIST"
else
  echo "3/4 Sparkle CLI tools not found in $DERIVED/SourcePackages/artifacts — skipping appcast signing."
fi

echo "4/4 Done. Release artifacts in: $DIST"
echo ""
echo "Next step to publish to Claudia's Mac:"
echo "  gh release create v$VERSION \"$ZIP_PATH\" \"$DIST/appcast.xml\" --title \"Coach HLP v$VERSION\" --notes \"Mise à jour Coach HLP v$VERSION (build $BUILD)\""
