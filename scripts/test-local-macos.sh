#!/usr/bin/env bash
# Tests complets de l'app native Coach HLP — À LANCER SUR LE MAC (Mac Mini M2 Pro ou autre).
# Usage :  bash scripts/test-local-macos.sh [chemin-du-depot]
#         (par défaut : ~/Developer/Mistral HLP Coach)
set -euo pipefail

REPO="${1:-$HOME/Developer/Mistral HLP Coach}"
BRANCHE="vibe/swift-macos-app-600e3a"

echo "== 1/5 : dépôt =="
if [ -d "$REPO/.git" ]; then
  cd "$REPO"
  git fetch origin
  git checkout "$BRANCHE"
  git pull --ff-only origin "$BRANCHE"
else
  echo "Dépôt introuvable : $REPO"
  echo "Lance d'abord : bash scripts/setup-local-macos.sh '$REPO'"
  exit 1
fi

echo "== 2/5 : vérifications statiques (sans Xcode) =="
python3 scripts/check_static.py

echo "== 3/5 : présence de Xcode =="
if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "xcodebuild introuvable : installe Xcode 15+ depuis l'App Store, relance ce script."
  exit 1
fi
xcodebuild -version

PROJ="app-macos/CoachHLP.xcodeproj"
SCHEME="CoachHLP"

echo "== 4/5 : build macOS (le vrai test de compilation) =="
xcodebuild -project "$PROJ" -scheme "$SCHEME" -destination "platform=macOS" build

echo "== 5/5 : build + tests iPhone 15 (simulateur iOS) =="
if xcodebuild -project "$PROJ" -showdestinations 2>/dev/null | grep -q "iPhone 15"; then
  xcodebuild -project "$PROJ" -scheme "$SCHEME" -destination "platform=iOS Simulator,name=iPhone 15" build
  if [ -d app-macos/CoachHLPTests ]; then
    xcodebuild -project "$PROJ" -scheme "$SCHEME" -destination "platform=iOS Simulator,name=iPhone 15" test
  else
    echo "Pas encore de cible de tests (tickets TDD #3-#24) : build iPhone 15 OK, tests à venir."
  fi
else
  echo "Simulateur 'iPhone 15' absent : dans Xcode > Settings > Platforms, télécharge la plateforme iOS, ou lance :"
  echo "  xcodebuild -downloadPlatform iOS"
fi

if [ -d app-macos/CoachHLPTests ]; then
  echo "== tests macOS =="
  xcodebuild -project "$PROJ" -scheme "$SCHEME" -destination "platform=macOS" test
fi

echo ""
echo "TOUT EST VERT (ou les warnings ci-dessus)."
echo "Ensuite : ouvre app-macos/CoachHLP.xcodeproj dans Xcode et appuie sur ▶ pour lancer l'app."
