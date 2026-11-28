# Coach HLP — Terminale

Mini-application pour travailler l'HLP (Humanités, Littérature, Philosophie) en blocs de
45 minutes, avec Mistral Large 4 (Le Chat, version étudiant) comme coach — jamais comme
rédacteur.

Objectif : progresser d'environ 10/20 vers 14-15/20 en travaillant la méthode.

## Contenu

- `index.html` — l'application web (un seul fichier, aucune installation, fonctionne hors ligne)
- `PROMPT_SYSTEME.md` — le prompt système à épingler dans le projet Le Chat

## Utilisation

1. Ouvrir `index.html` dans un navigateur (téléphone ou ordinateur).
2. Dans [Le Chat](https://chat.mistral.ai), créer un projet « Coach HLP » et y coller le
   prompt système contenu dans `PROMPT_SYSTEME.md`.
3. Pendant chaque bloc de 45 min : onglet « Session 45 min » pour le minuteur et les phases.
4. Onglets « Analyser un devoir », « Vérifier mon plan » et « Quiz » : remplir les champs,
   cliquer sur « Copier le prompt », puis coller ce prompt dans le projet Le Chat.
5. Onglet « Carnet de bord » : enregistrer chaque session (objectif, compétence, note, bilan)
   pour visualiser la progression vers 14-15/20.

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
