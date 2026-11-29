# Coach HLP — Terminale

Mini-application pour travailler l'HLP (Humanités, Littérature, Philosophie) en blocs de
45 minutes, avec Mistral Large 4 (Le Chat, version étudiant) comme coach — jamais comme
rédacteur.

Objectif : progresser d'environ 10/20 vers 14-15/20 en travaillant la méthode.

## Contenu

- `index.html` — l'application web (un seul fichier, aucune installation, fonctionne hors ligne)
- `PROMPT_SYSTEME.md` — le prompt système à épingler dans le projet Le Chat
- `app-macos/` — l'application native **Swift/SwiftUI** (macOS 14+ et iPhone 15 / iOS 17+) :
  projet Xcode, sources multiplateformes, `SPECIFICATION.md` (direction produit de Claudia +
  exigences testables), `README.md` (lancement zéro terminal)
- `scripts/setup-local-macos.sh` — installe une **session locale** du projet sur un Mac
  (dossier `~/Developer/Mistral HLP Coach` par défaut, branche `vibe/swift-macos-app-600e3a`)
- `scripts/gen_pbxproj.py` — régénère le projet Xcode de `app-macos/` si besoin

## Utilisation

1. Ouvrir `index.html` dans un navigateur (téléphone ou ordinateur).
2. Dans [Le Chat](https://chat.mistral.ai), créer un projet « Coach HLP » et y coller le
   prompt système contenu dans `PROMPT_SYSTEME.md`.
3. Pendant chaque bloc de 45 min : onglet « Session 45 min » pour le minuteur et les phases.
4. Onglets « Analyser un devoir », « Vérifier mon plan » et « Quiz » : remplir les champs,
   cliquer sur « Copier le prompt », puis coller ce prompt dans le projet Le Chat.
5. Onglet « Carnet de bord » : enregistrer chaque session (objectif, compétence, note, bilan)
   pour visualiser la progression vers 14-15/20.

## Application native Mac / iPhone (branche `vibe/swift-macos-app-600e3a`)

En parallèle de la version web, une version **native Swift** existe dans `app-macos/` :
mêmes fonctionnalités (session 45 min, coach texte/vocal, analyse de devoir, carnet de
bord, planning, méthode, réglages), design kawaii v3 choisi par Claudia, une seule base de
code pour **Mac (macOS 14+)** et **iPhone 15 (iOS 17+)**. La spécification produit/technique
et les tickets TDD sont dans `app-macos/SPECIFICATION.md` (issues GitHub `app-native`/`tdd`).
Lancement : ouvrir `app-macos/CoachHLP.xcodeproj` dans Xcode, bouton ▶. Voir
[`app-macos/README.md`](app-macos/README.md).

## Session locale sur Mac

**Premier lancement** (le dossier `~/Developer/Mistral HLP Coach` est vide, le script n'y est pas encore) :

```bash
cd ~/Developer
git clone --branch vibe/swift-macos-app-600e3a https://github.com/Alexis1537/Mistral_Terminale_Coach.git "Mistral HLP Coach"
cd "Mistral HLP Coach" && vibe   # session Vibe locale, déjà sur la bonne branche
```

**Mises à jour ultérieures** : `bash scripts/setup-local-macos.sh` (depuis le dossier, ou avec le chemin en argument).

Astuce : `vibe` ne prend **pas** de branche en argument (`vibe vibe/...` provoque une erreur) — on choisit la branche avec `git checkout vibe/swift-macos-app-600e3a` avant de lancer `vibe` ; un texte après `vibe` est le prompt initial (ex. `vibe "résume la spec"`).

## Confidentialité

- Rien n'est envoyé automatiquement : l'application génère des textes que l'on copie-colle
  soi-même dans Le Chat. Aucune clé API n'est nécessaire.
- Les sessions et les notes sont stockées uniquement dans le navigateur de l'appareil
  (localStorage) et ne quittent pas l'appareil.

## Partage avec l'élève

Le repo est privé : ajouter son compte GitHub comme collaborateur
(Settings → Collaborators → Add people) pour qu'elle puisse y accéder, ou rendre le repo
public. Pour héberger l'application en ligne : activer GitHub Pages
(Settings → Pages → Deploy from a branch).

## Structure d'un bloc de 45 minutes

| Phase | Durée | Activité |
|---|---|---|
| Mise en route | 5 min | Objectif du bloc en une phrase + compétence choisie |
| Lecture active | 10 min | Lire l'énoncé/le texte avec un crayon, souligner, formuler la problématique |
| Production | 20 min | Rédiger le plan ou 2-3 paragraphes ; le coach vérifie sans rédiger |
| Auto-évaluation | 7 min | Comparer au barème : 3 points à garder, 3 à corriger |
| Bilan | 3 min | Une phrase « ce que je retiens », enregistrée dans le carnet de bord |

Rythme conseillé : 3 blocs de 45 min par semaine (ex. lundi dissertation, mercredi
commentaire, vendredi quiz + relecture des bilans).
