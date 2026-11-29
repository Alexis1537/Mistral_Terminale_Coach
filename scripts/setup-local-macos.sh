#!/usr/bin/env bash
# Session locale de Mistral Terminal Coach sur le Mac.
# Amorçage (dossier vide, script pas encore présent) :
#   cd ~/Developer && git clone --branch vibe/swift-macos-app-600e3a https://github.com/Alexis1537/Mistral_Terminale_Coach.git "Mistral HLP Coach"
# Puis, dans ce dossier :
#   bash scripts/setup-local-macos.sh
#   bash scripts/setup-local-macos.sh "/Users/alexisarmstrong/Developer/Mistral HLP Coach" vibe/swift-macos-app-600e3a
set -euo pipefail

DEST="${1:-$HOME/Developer/Mistral HLP Coach}"
BRANCH="${2:-vibe/swift-macos-app-600e3a}"
REPO_URL="https://github.com/Alexis1537/Mistral_Terminale_Coach.git"

echo "==> Dossier local : $DEST"
echo "==> Branche       : $BRANCH"

if [ -d "$DEST/.git" ]; then
  echo "==> Dépôt git déjà présent : mise à jour…"
  git -C "$DEST" fetch origin
  git -C "$DEST" checkout "$BRANCH"
  git -C "$DEST" pull --ff-only origin "$BRANCH"
elif [ -d "$DEST" ] && [ -z "$(ls -A "$DEST")" ]; then
  echo "==> Dossier vide trouvé : clone de la branche $BRANCH…"
  git clone --branch "$BRANCH" "$REPO_URL" "$DEST"
elif [ -e "$DEST" ]; then
  echo "ERREUR : $DEST existe et n'est ni un dépôt git ni un dossier vide." >&2
  echo "Déplace ce dossier ailleurs, ou passe un autre chemin en argument." >&2
  exit 1
else
  echo "==> Clone de la branche $BRANCH…"
  mkdir -p "$(dirname "$DEST")"
  git clone --branch "$BRANCH" "$REPO_URL" "$DEST"
fi

echo
echo "✅ Projet prêt dans : $DEST"
echo
echo "Pour ouvrir une session Vibe locale dans ce dossier :"
echo "   cd \"$DEST\" && vibe"
echo "(ou dans l'app Vibe : File > Open… puis choisir ce dossier)"
echo
echo "Pour lancer l'application Mac (Swift) :"
echo "   open \"$DEST/app-macos/CoachHLP.xcodeproj\"   # puis bouton ▶ dans Xcode"
