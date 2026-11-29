# Parité version web (PR #1) ↔ app native Mac/iPhone (PR #18)

Objectif : à chaque session, relever **discrètement** ce qui change sur la branche de
Claudia (`vibe/hlp-coach-47a097`, PR #1 — version web HTML) et tracer ici les actions à
mener côté macOS/iPhone pour garder la parité **interface + fonctionnalités**, dans la
mesure où ce n'est pas antinomique avec le travail natif.

Règles :
- **On ne pousse jamais sur la branche de Claudia** ; on l'observe seulement (lecture seule).
- Les **décisions design de Claudia priment** (design-brief 2026-11-29, kawaii v3 : chat gris
  yeux ambre, aucun emoji, boutons pilule 3D, texte 18 px, cibles ≥ 44 px, Atkinson
  Hyperlegible + Fredoka).
- Contrat de sa branche : lire `HANDOFF.md` en début de session, jamais écrire ses devoirs,
  zéro terminal pour Claudia.

## Méthode de suivi (à chaque session)

```bash
git fetch origin vibe/hlp-coach-47a097
git log origin/main..origin/vibe/hlp-coach-47a097 --oneline          # commits de sa branche
git diff origin/vibe/hlp-coach-47a097~1..origin/vibe/hlp-coach-47a097 -- index.html design/
```

Puis renseigner le **journal de parité** ci-dessous (date | commit | changement observé |
action côté natif). Si un changement touche l'UI ou une feature, on l'applique dans
`app-macos/CoachHLP/` (branche `vibe/swift-macos-app-600e3a`) dès que possible.

## Tableau de parité actuel

| Version web (PR #1, onglet) | App native (PR #18, onglet) | État / notes |
|---|---|---|
| `session` (bloc 45 min, 5 phases) | Session | ✅ en place |
| `coach` (chat texte/vocal, clé API ou prompt copier-coller) | Coach | ✅ + F16 gros bouton « Discuter avec mon coach », F17 barre façon agent (+ photo/scan OCR, micro), F18 Voxtral/Large 4 |
| `devoir` (analyse de devoir) | Analyser un devoir | ✅ en place |
| `carnet` (carnet de bord) | Carnet de bord | ✅ en place |
| `methode` | Méthode | ✅ en place |
| `planning` (+ rappels) | Planning | ✅ en place (UserNotifications) |
| `reglages` (confort, voix, clé) | Réglages | ✅ + confort de lecture, OCR auto/mistral/vision, modèle, clé Keychain |
| — (ajout natif F14) | Manuels & photos (caméra/galerie/scan + OCR) | ➕ natif seul pour l'instant ; à remonter côté web si Claudia le souhaite |
| — (ajout natif F15/F19) | Ressources (corpus ouvert via API + pont Gallica→OCR Mistral) | ➕ natif seul pour l'instant ; la liste des sources est aussi dans `knowledge/sources-ouvertes-coach-hlp.md` (branche PR #1) |
| Règles du prompt (anti-complaisance ≥ 2 sources, manuels proactif) | Règles 6–8 du `PROMPT_SYSTEME.md` + `SYS_PROMPT` natif | ✅ synchronisées (règles 8–9 côté PR #1, règles 6–8 côté natif) |
| Bouton fixe « Discuter avec mon coach » (F16) | Hero Session + barre Coach | ✅ web (commit `acb2384` PR #1) + natif (`04942e4`) |

## Journal de parité (observations branche PR #1 → actions natif)

| Date | Commit branche PR #1 | Changement observé | Action côté natif (branche PR #18) |
|---|---|---|---|
| 2026-11-29 | (design-brief) | Décisions design kawaii v3 | ✅ appliqué dès le commit initial `4147365` (Theme.swift, CatMascotView, boutons pilule) |
| (session courante) | `30641a7` | `knowledge/sources-ouvertes-coach-hlp.md` + règles 8–9 du prompt (sources ouvertes, anti-complaisance, manuels) | ✅ F15 onglet Ressources + « Mes sources » (`74234eb`), règles 6–8 du prompt natif |
| (session courante) | `acb2384` | Gros bouton « Discuter avec mon coach » sur la web app + réparation du `<script>` tronqué (aucun JS ne s'exécutait) | ✅ F16 natif (`04942e4`) : hero + barre Coach, auto-lancement du micro |
| (session courante) | — | — | ✅ F19 pont Gallica → Mistral OCR (`83fb5c0`) : natif seul, à proposer à Claudia côté web si utile |

*Compléter ce tableau à chaque session après `git fetch` de la branche PR #1.*
