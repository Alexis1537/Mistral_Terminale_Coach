# Propositions de design pour Claudia

Ouvrir **`preview.html`** dans le navigateur du MacBook et comparer les trois thèmes :

| Thème | Ambiance | Pourquoi |
|---|---|---|
| **A — Doux** (`theme-doux`) | Pastel chaud, accent indigo, police Atkinson Hyperlegible | Accueillant, moderne, très lisible |
| **B — Nuit** (`theme-nuit`) | Fond sombre, texte clair, contraste élevé | Moins de fatigue visuelle, moins de distractions |
| **C — Clair** (`theme-clair`) | Fond blanc, encre très foncée, accent bleu franc, police OpenDyslexic | Lisibilité maximale, interface minimaliste |

Tous les thèmes respectent les règles d'accessibilité : boutons ≥ 44 px, contraste élevé,
une seule action principale par écran, minuteur bien visible, pas d'animations agressives.

## Comment choisir

1. Ouvrir `preview.html`, tester les trois sur l'écran du MacBook (luminosité réelle).
2. Noter le thème préféré (A, B ou C) — ou mélanger des éléments de plusieurs.
3. Dire lequel est choisi : le bloc `.theme-*` correspondant dans `themes.css` sera
   appliqué tel quel dans le `:root` de `index.html` (les variables CSS portent les mêmes
   noms), donc le changement est immédiat.

Claudia peut aussi modifier les valeurs directement dans `themes.css` (couleurs, rayons,
police) et recharger `preview.html` pour voir le résultat en direct.
