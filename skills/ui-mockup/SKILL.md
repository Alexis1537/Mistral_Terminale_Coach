---
name: ui-mockup
description: Crée, compare et itère des maquettes HTML de l'appli Coach HLP dans design/ (thèmes A/B/C + variantes), applique le thème choisi par Claudia à index.html, en respectant les règles d'accessibilité (contraste, gros boutons, une action par écran).
---

# Skill : studio de maquettes UI

## Objectif
Aider Claudia à visualiser et choisir le design de son appli via des maquettes
HTML ouvrables dans le navigateur, puis appliquer le choix final à l'application.

## Règles d'accessibilité obligatoires

- Contraste texte/fond ≥ 4,5:1 (WCAG AA).
- Boutons et zones tactiles ≥ 44 px de haut.
- Une seule action principale par écran (un seul bouton « plein » par carte).
- Police lisible (Atkinson Hyperlegible ou OpenDyslexic), texte aligné à gauche,
  interligne ≥ 1,6, taille ≥ 17 px.
- Minuteur de session toujours visible ; pas d'animations agressives ni de sons imposés.

## Procédure

1. Pour chaque nouvelle idée : dupliquer `design/preview.html` en
   `design/variant-<nom>.html`.
2. Ne modifier que les variables de `design/themes.css`
   (`--bg`, `--card`, `--ink`, `--accent`, `--font`, `--radius`, `--shadow`).
3. Claudia ouvre la page sur son MacBook (luminosité réelle), compare, choisit.
4. Appliquer le thème gagnant : remplacer le bloc `:root` de `index.html` par les
   variables du thème choisi (les noms sont identiques).
5. Si le JavaScript de `index.html` a été modifié : extraire le `<script>` et
   vérifier avec `node --check` ; puis test manuel d'un bloc de 45 min.
6. Commit + push sur la branche en cours (`vibe/<sujet>-47a097`).

## Astuce

Si Claudia veut une image d'ambiance (moodboard) en complément des maquettes HTML :
générer une image avec l'outil de génération d'images, la placer dans `design/`.
