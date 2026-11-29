---
name: wow-design
description: Itère sur le design de l'appli Coach HLP façon « WOW Design » (workflow inspiré d'Impeccable + Playwright) — maquette → captures d'écran desktop/mobile → avis de Claudia → itération → application du thème à index.html — dans une session Vibe/Mistral.
---

# Skill : WOW Design (version Mistral / Vibe)

Ce skill reproduit dans Vibe le workflow des skills Claude « WOW Design » basés sur
**Impeccable** (règles de design) et **Playwright** (captures d'écran du navigateur)
pour itérer visuellement sur l'interface.

## Checklist design (inspirée d'Impeccable)

- **Typographie** : une famille lisible (Atkinson Hyperlegible / OpenDyslexic), corps
  ≥ 17 px, titres ~1,2-1,3 rem, interligne ≥ 1,6, texte aligné à gauche.
- **Couleur** : 1 couleur d'accent + des neutres, contraste texte/fond ≥ 4,5:1,
  thème sombre proposé en option.
- **Espacement** : grille de 4 px (8 / 12 / 16 / 24), jamais de valeurs au hasard.
- **Rayons/ombres** : une seule variable `--radius`, une seule ombre (`--shadow`).
- **Motion** : transitions courtes (150-200 ms), jamais de mouvement agressif.
- **Hiérarchie** : une seule action principale par écran, minuteur toujours visible.
- **Accessibilité** : boutons ≥ 44 px, focus clavier visible, pas de texte justifié.

## Boucle de travail (screenshot loop)

1. Créer ou modifier une variante dans `design/` (`preview.html` ou
   `variant-<nom>.html`) en ne touchant **que** les variables de `design/themes.css`.
2. Capturer la variante :
   - Si un MCP **Playwright** est disponible dans la session : ouvrir la page en
     Chromium headless, prendre un screenshot desktop (1280×800) et un mobile
     (390×844), les sauver dans `design/shots/<variante>-desktop.png` et
     `<variante>-mobile.png`.
   - Sinon : Claudia ouvre la page sur son MacBook, fait une capture
     (Cmd+Maj+4) et l'envoie ; l'agent l'analyse avec l'outil d'analyse d'images.
3. Montrer 2-3 variantes maximum à Claudia et lui demander, une question à la
   fois, laquelle elle préfère et pourquoi.
4. Itérer : ajuster les variables, re-capturer, jusqu'à sa validation.
5. Appliquer : remplacer le bloc `:root` de `index.html` par les variables du thème
   gagnant ; si le JS a changé, vérifier avec `node --check` ; refaire des captures
   de vérification sur `index.html`.
6. Commit + push sur la branche `vibe/<sujet>-47a097` ; PR draft si l'étape est
   significative.

## Règles

- Jamais plus de 3 variantes présentées d'un coup.
- Toujours recueillir l'avis de Claudia **avant** d'appliquer à `index.html`.
- Garder les captures dans `design/shots/` pour garder l'historique des itérations.
