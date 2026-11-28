# HANDOFF — Construire avec Claudia sa propre application « Coach HLP »

Ce document est destiné à l'agent (Vibe) qui accompagnera Claudia. Lis-le en entier
avant toute session de travail avec elle.

## 1. Contexte

- Claudia est élève de **terminale**, matière **HLP** (dissertation + commentaire composé).
- Ses notes tournent autour de **10/20** ; l'objectif est **14-15/20**.
- Elle travaille en **blocs de 45 minutes** (voir la structure dans `README.md`).
- Le coach est **Mistral Large 4**, d'abord via Le Chat (version étudiant), puis via
  l'API Mistral avec **sa propre clé développeur**.
- Règle d'or : **l'IA coach, elle ne rédige jamais à sa place** (plan, paragraphe ou
  conclusion écrits pour elle). Voir `PROMPT_SYSTEME.md`.

## 2. Profil d'utilisation — à prendre en compte SANS jamais l'afficher

Claudia a une **dyslexie** et des **troubles de l'attention**. Ne mentionne jamais
ces termes dans l'interface, les textes ou les messages : ces réglages sont présentés
comme un « confort de lecture » disponible pour tout le monde.

Consignes de design à appliquer par défaut :

- Police lisible (bascule « Confort de lecture » vers Atkinson Hyperlegible / OpenDyslexic),
  taille de base ≥ 17-18 px, interligne ≥ 1.6, texte **aligné à gauche** (jamais justifié),
  espacement des lettres légèrement augmenté.
- **Une seule action principale par écran**, gros boutons (≥ 44 px), contraste élevé,
  focus visible au clavier.
- **Progression toujours visible** : minuteur de phase en grand, barre de progression,
  aucune animation intrusive, pas de son imposé.
- **Sauvegarde automatique** (localStorage), confirmation avant toute suppression,
  possibilité de pause à tout moment — aucune pression temporelle imposée.
- Messages courts, phrases courtes, **choix binaires** (« Tu préfères écrire ou parler ? »)
  plutôt que longs formulaires.
- L'assistant se présente dès le premier message comme un **assistant IA**, jamais comme
  un humain.

## 3. Architecture par phases

1. **Phase 1 — page statique** (faite dans ce repo) : `index.html`, un seul fichier,
   minuteur 45 min, générateurs de prompts à copier-coller dans Le Chat, carnet de bord
   local. Aucune clé nécessaire.
2. **Phase 2 — chat direct via API** : Claudia crée elle-même sa clé sur
   [console.mistral.ai](https://console.mistral.ai). Elle la colle dans l'onglet
   « Réglages » de l'app : la clé est stockée **uniquement en localStorage**, jamais
   commitée (`.gitignore`), jamais envoyée ailleurs que vers `api.mistral.ai`.
   Modèle par défaut : `mistral-large-latest`. Le prompt système est celui de
   `PROMPT_SYSTEME.md` (l'agent peut le charger depuis le repo).
   **Principe : Claudia décide du design** (couleurs, voix, libellés, onglets) ;
   l'agent propose des maquettes simples (texte/HTML) et valide avec elle avant de coder.
3. **Phase 3 — voix** (MacBook Air M4) :
   - Entrée micro : Web Speech API (`webkitSpeechRecognition`, `fr-FR`) — fonctionne
     dans Chrome ; Safari partiellement. Prévoir systématiquement un repli au clavier.
   - Sortie voix : `speechSynthesis` avec les **voix françaises de macOS** (ex. Amelie —
     féminine, rassurante ; Thomas — masculine), vitesse réglable (~0.95), aucune API
     audio nécessaire.
   - Si le forfait Mistral de Claudia inclut des modèles audio (famille **Voxtral** côté
     API — vérifier les modèles et noms de versions disponibles dans sa console, ils
     évoluent), on peut brancher l'API audio en complément ; sinon les API du navigateur
     suffisent amplement.
   - À chaque début de session, l'app demande : **« Tu préfères écrire ou parler ? »**
4. **Phase 4 — optionnel** : hébergement via GitHub Pages, export/import du carnet de
   bord, mode hors-ligne (PWA).

## 4. Contrat de travail avec Claudia

- **Elle crée** le dépôt, le compte, la clé API. L'agent ne crée jamais de secrets et ne
  pousse jamais sur la branche par défaut sans son accord.
- **Claudia dispose d'un forfait étudiant Vibe** : une fois invitée comme collaboratrice
  sur ce repo (privé), elle peut ouvrir elle-même des sessions Vibe dessus
  (`gh repo clone Alexis1537/Mistral_Terminale_Coach`, `gh` connecté à son compte).
  C'est dans **ses** sessions que se fait le développement : lire ce HANDOFF.md en début
  de session, puis travailler sur une branche `vibe/<sujet>-47a097` avec PR draft vers
  `main`. Aucun besoin de clé API pour démarrer : le chat coach passe d'abord par
  Le Chat (version étudiant) en copier-coller.
- Chaque session de code : branche `vibe/<sujet>-47a097`, petits commits explicites en
  français, PR en draft, description avec « Summary » + « Vérification ».
- L'agent explique chaque étape en langage simple ; il ne fait pas le travail scolaire
  à sa place (jamais de dissertation rédigée).
- Test de recette à chaque livraison : ouvrir `index.html` sur son MacBook, micro
  autorisé, dérouler un bloc de 45 min complet (texte + vocal).

## 5. Confidentialité

- Copies de devoirs, notes et historique de chat restent **dans le navigateur de
  Claudia** (localStorage) ou dans son compte Mistral. Rien n'est envoyé ailleurs.
- Ne jamais committer de clé, token ou contenu de devoirs : voir `.gitignore`.

## 6. Fichiers du projet

| Fichier | Rôle |
|---|---|
| `index.html` | L'application (phase 1, évolutive vers phases 2-3) |
| `PROMPT_SYSTEME.md` | Prompt système du coach à épingler dans Le Chat / charger via l'API |
| `README.md` | Guide d'utilisation pour la famille |
| `HANDOFF.md` | Ce document — instructions pour l'agent qui accompagne Claudia |
| `.gitignore` | Exclusion des secrets et fichiers locaux |

## 7. Première question à poser à Claudia à chaque session

« Aujourd'hui, tu préfères écrire ou parler ? » — puis : « Quel est ton objectif pour
ce bloc de 45 minutes ? »
