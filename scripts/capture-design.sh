#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/design/shots"
mkdir -p "$OUT"
npx -y playwright install chromium >/dev/null 2>&1 || true
for f in accueil preview; do
  npx -y playwright screenshot --viewport-size=1280,800 "file://$ROOT/design/$f.html" "$OUT/$f-desktop.png"
  npx -y playwright screenshot --viewport-size=390,844 "file://$ROOT/design/$f.html" "$OUT/$f-mobile.png"
done
npx -y playwright screenshot --viewport-size=1280,800 "file://$ROOT/index.html" "$OUT/app-desktop.png"
npx -y playwright screenshot --viewport-size=390,844 "file://$ROOT/index.html" "$OUT/app-mobile.png"
echo "Captures déposées dans $OUT (à committer ensuite)"
