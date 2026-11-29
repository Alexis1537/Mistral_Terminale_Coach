# Plugin Vibe « coach-hlp »

Plugin **projet** : dès que le repo `Mistral_Terminale_Coach` est ouvert dans Vibe
(et le dossier marqué « trusted » au premier lancement), ce plugin se charge
automatiquement — aucune commande à taper.

## Ce qu'il apporte

- **4 skills**, utilisables via `/coach-hlp:<nom>` :
  - `/coach-hlp:design-interview` — questions de design une par une
  - `/coach-hlp:wow-design` — itération visuelle avec captures Playwright
  - `/coach-hlp:ui-mockup` — maquettes HTML + accessibilité + application du thème
  - `/coach-hlp:feature-wizard` — première fonctionnalité pas à pas
- **Le serveur MCP Playwright** (`mcp.json`) : les outils `playwright_*` apparaissent
  dans `/mcp`, et `playwright_browser_screenshot` renvoie les captures **en image
  inline dans le chat Vibe** (elles peuvent aussi être sauvées sur disque via `path`).
  Chromium s'installe au premier lancement.

## Vérifier

- `/plugins` → `coach-hlp` doit être listé.
- `/mcp` → `playwright` doit apparaître (tagué plugin).
- Si la session était déjà ouverte : `/reload-plugins`.

## Note

Si un serveur `playwright` existe déjà dans le `config.toml` utilisateur, c'est celui-là
qui gagne (le plugin affiche un avertissement) — dans ce cas, supprimer celui du plugin
ou renommer.
