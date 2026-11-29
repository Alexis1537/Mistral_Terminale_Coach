# Coach HLP — Terminale

Mini-application pour travailler l'HLP (Humanités, Littérature, Philosophie) en blocs de
45 minutes, avec Mistral Large 4 comme coach — jamais comme rédacteur — en mode texte
**ou vocal**.

Objectif : progresser d'environ 10/20 vers 14-15/20 en travaillant la méthode.

## Contenu

- `index.html` — l'application web (un seul fichier, aucune installation, fonctionne hors ligne)
- `PROMPT_SYSTEME.md` — le prompt système du coach (à épingler dans Le Chat, aussi utilisé par l'app)
- `HANDOFF.md` — instructions pour accompagner l'élève dans la création de sa propre version
- `skills/` — skills Mistral prêts à installer dans son workspace (entretien design, itération visuelle façon WOW Design, maquettes UI, assistant de première feature)
- `.vibe/plugins/coach-hlp/` — plugin Vibe projet : les 4 skills + MCP Playwright + la connaissance du programme HLP 2026-2027, chargés automatiquement à l'ouverture du repo
- `knowledge/programme-hlp-terminale-2026-2027.md` — programme officiel HLP terminale 2026-2027 et épreuve du bac session 2027 (sources BO/éduscol, vérifié le 28-11-2026)
- `.gitignore` — exclusion des secrets (clés API, etc.)

## Utilisation

1. Ouvrir `index.html` dans un navigateur (MacBook, iPhone, ordinateur).
2. Onglet **Session** : lancer un bloc de 45 min (minuteur en 5 phases), choisir
   « écrire » ou « parler ».
3. Onglet **Coach** : discuter avec le coach Mistral — en texte, ou à la voix
   (micro du Mac + voix française du système, ex. Amelie ou Thomas).
   - Sans clé API : l'app génère le prompt à copier-coller dans son projet Le Chat.
   - Avec clé API (onglet Réglages, clé stockée uniquement en local) : chat direct
     avec `mistral-large-latest`.
4. Onglet **Analyser un devoir** : coller énoncé + copie + correction du prof → prompt
   de diagnostic (points perdus par rubrique, 3 actions concrètes, exercice ciblé).
5. Onglet **Carnet de bord** : enregistrer chaque session et visualiser la progression
   vers 14-15/20.
6. Onglet **Méthode** : structure du bloc de 45 min, checklist « passer de 10 à 14-15/20 »,
   règles d'utilisation de l'IA.

## Confort de lecture

L'onglet **Réglages** propose une bascule « Confort de lecture » : police adaptée
(Atkinson Hyperlegible / OpenDyslexic), texte plus grand et plus espacé. C'est un
réglage par défaut discret, disponible pour tout le monde.

## Confidentialité

- Rien n'est envoyé automatiquement : sans clé API, l'application génère des textes que
  l'on copie-colle soi-même dans Le Chat.
- Clé API, historique de chat, sessions et notes restent **dans le navigateur de
  l'appareil** (localStorage) et ne sont jamais commités.
- Micro : utilisé uniquement quand on appuie sur « Parler », uniquement dans la page.

## Partage avec l'élève

Le repo est privé : ajouter son compte GitHub comme collaborateur
(Settings → Collaborators → Add people), ou rendre le repo public. Pour héberger
l'application en ligne : activer GitHub Pages (Settings → Pages → Deploy from a branch).

## Structure d'un bloc de 45 minutes

| Phase | Durée | Activité |
|---|---|---|
| Mise en route | 5 min | Objectif du bloc en une phrase + compétence choisie + écrire ou parler ? |
| Lecture active | 10 min | Lire l'énoncé/le texte avec un crayon, souligner, formuler la problématique |
| Production | 20 min | Rédiger le plan ou 2-3 paragraphes ; le coach vérifie sans rédiger |
| Auto-évaluation | 7 min | Comparer au barème : 3 points à garder, 3 à corriger |
| Bilan | 3 min | Une phrase « ce que je retiens », enregistrée dans le carnet de bord |

Rythme conseillé : 3 blocs de 45 min par semaine (ex. lundi dissertation, mercredi
commentaire, vendredi quiz + relecture des bilans).
