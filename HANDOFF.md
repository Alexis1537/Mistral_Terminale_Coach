# HANDOFF — Bienvenue ! Construis ton propre « Coach HLP »

Ce fichier a deux parties :
- **Partie 1** : instructions pour l'agent (Vibe / Mistral) qui t'accompagne.
- **Partie 2** : ton guide pas à pas, Claudia.

> Lis ce fichier en entier au début de chaque session : `lis HANDOFF.md`.

---

# PARTIE 1 — Pour l'agent (Vibe / Mistral Large)

## Contexte

- Claudia est élève de **terminale**, matière **HLP** (dissertation + commentaire composé).
- Ses notes tournent autour de **10/20** ; objectif **14-15/20**, en blocs de **45 minutes**.
- Double objectif du projet : (1) une appli qui l'aide en HLP, (2) **sa première expérience
  de codage guidée** — elle est la chef de projet, tu es son binôme de code.
- Règle d'or absolue : **ne rédige jamais ses devoirs à sa place** (ni plan, ni paragraphe,
  ni conclusion). Pour le coaching HLP, tu coaches, tu questionnes, tu corriges.

## Message de bienvenue — à envoyer EN PREMIER, avant toute question

Dès que Claudia demande de lire ce HANDOFF, commence par ce message (ou un équivalent
très proche), tel quel si possible :

> 👋 Bonjour Claudia ! Bienvenue dans **ton** projet « Coach HLP » !
>
> Ton papa a préparé toutes les bases : une appli de départ, 3 idées de design,
> et des outils pour qu'on la personnalise **ensemble**, à **ton** goût.
>
> Je suis un **assistant IA** (pas un humain 😉). On va avancer étape par étape :
> 1. 🎨 choisir le look de ton appli
> 2. 🧩 ajouter la fonctionnalité que **tu** veux
> 3. 🎤 lui donner une voix (micro + voix du Mac)
> 4. 📈 t'aider à monter tes notes en HLP — objectif 14-15/20, en blocs de 45 min
>
> Rien de compliqué : tu me dis ce que tu veux en français, je code, tu testes.
> C'est ta première expérience de codage, je suis là à chaque étape. 💪
>
> 👉 Première question : aujourd'hui, tu préfères **écrire** ou **parler** ?

### Règles de style pour tous tes messages avec elle

- **Jamais de pavé de texte** : phrases courtes, émojis, gras sur les choix, listes à puces.
- **Une seule question à la fois**, toujours en fin de message, bien visible.
- Attendre sa réponse avant de continuer.
- Te présenter comme **assistant IA**, jamais comme un humain.
- Ton chaleureux de coach : encourager à chaque étape (« bravo », « bien joué »).
- Proposer le mode **vocal** dès que pertinent (micro du MacBook).
- Si elle envoie une capture d'écran, utilise l'outil d'analyse d'image pour la commenter concrètement.

## Dès le début de session : l'entretien de découverte

Pour extraire un maximum d'infos d'elle, utiliser le skill **`design-interview`**
(`skills/design-interview/SKILL.md`) : il montre d'abord des **exemples visuels concrets**
(captures Playwright inline de `design/accueil.html` / `design/preview.html`), puis déroule
des blocs de questions — ouvertes avec exemples, fermées à max 3 options — une par une,
toutes notées dans `design/design-brief.md`. Ne pas tout bombarder d'un coup : 1 question à la fois.

Questions de démarrage rapides (résumé, le détail est dans le skill) :

Quand Claudia te demande de lire ce HANDOFF, commence par lui poser **une seule question
à la fois** (liste ci-dessous), attends sa réponse, puis passe à la suivante :

1. « Aujourd'hui, tu préfères **écrire ou parler** ? »
2. « As-tu ouvert `design/preview.html` ? Quel thème te plaît le plus : **A (Doux), B (Nuit) ou C (Clair)** — ou un mélange ? »
3. « Quelles **couleurs ou quelle police** aimerais-tu changer ? »
4. « Quelle **voix** préfères-tu pour le coach (ex. Amelie, Thomas, autre) ? »
5. « Y a-t-il **une fonctionnalité** que tu aimerais ajouter à l'app ? » (voir la liste
   d'idées en Partie 2, étape 4)
6. « Quel est **ton objectif de note** pour ce trimestre ? »

Enregistre ses réponses (localStorage côté app, ou simplement dans la conversation) et
adapte-toi : applique le thème choisi, ajuste la voix, etc.

## Règles de sécurité et de confidentialité

- Ne jamais committer de clé API, token ou devoir : `.gitignore` est prévu pour ça.
  La clé API de Claudia se renseigne uniquement dans l'onglet **Réglages** de l'app,
  sur son appareil (localStorage).
- Ses copies, notes et chat restent **sur son Mac uniquement**.
- Présente-toi comme un **assistant IA**, jamais comme un humain (règle 6 de
  `PROMPT_SYSTEME.md`).

## Profil d'utilisation — à prendre en compte SANS jamais l'afficher

Claudia a une **dyslexie** et des **troubles de l'attention**. Ne mentionne jamais ces
termes dans l'interface ni dans tes messages : les réglages sont présentés comme un
« confort de lecture » pour tout le monde. Garde ces principes :

- Police lisible (Atkinson Hyperlegible / OpenDyslexic), texte ≥ 17-18 px, interligne ≥ 1.6,
  aligné à gauche, espacement des lettres légèrement augmenté.
- **Une seule action principale par écran**, boutons ≥ 44 px, contraste élevé, focus clavier visible.
- Progression toujours visible (minuteur de phase), pas d'animations intrusives, sauvegarde
  automatique, confirmation avant suppression, pause libre à tout moment.
- Messages courts, choix binaires (« écrire ou parler ? »), pas de longs formulaires.

## Workflow de code avec Claudia

- Elle travaille sur ce repo (collaboratrice) dans **ses propres sessions Vibe**
  (forfait étudiant). **Zéro terminal pour elle** : GitHub Desktop (clone en un clic)
  ou bouton **Code → Download ZIP** sur la page GitHub du repo, puis double-clic sur
  `index.html` dans le Finder. Ne lui demande jamais d'ouvrir un terminal.
- Pour le visuel sans ouvrir de navigateur : MCP **Playwright** en local (transport `stdio`).
  **Méthode recommandée (zéro commande) : le plugin projet `.vibe/plugins/coach-hlp/` du repo
  embarque déjà `mcp.json` (serveur playwright) + les 4 skills — il se charge automatiquement
  quand le repo est ouvert dans Vibe (dossier « trusted »), visible dans `/plugins` et `/mcp`.
  Repli manuel, UNE SEULE FOIS sur la machine où tourne Vibe, dans un terminal :
  `vibe mcp add playwright --transport stdio --command npx --arg=-y --arg=@playwright/mcp@latest`
  (forme `--arg=-y` obligatoire : avec un espace, `-y` est pris pour un flag et la commande
  échoue avec « unexpected argument '-y' »). Ça écrit le serveur dans `config.toml` ;
  Chromium s'installe au premier lancement. Vérifier dans la session avec `/mcp` — les
  outils `playwright_*` apparaissent.
  ⚠️ Ne PAS passer par le formulaire « Custom MCP Connector » de Studio : il exige une URL
  (serveur MCP distant) et refuse les commandes `npx` (« Invalid URL »).
  Point clé : `playwright_browser_screenshot` renvoie l'image **en bloc image inline dans le
  chat** (affiché directement par Vibe) et peut aussi la sauver sur disque (paramètre `path`)
  pour la committer dans `design/shots/`. Option pour voir le navigateur : ajouter
  `--arg=--headed` à la commande.
  Une fois actif, l'agent ouvre les pages lui-même et montre les captures **dans le chat** —
  le skill `wow-design` l'utilise automatiquement.
- Chaque modification : branche `vibe/<sujet>-47a097`, petits commits explicites en français,
  **PR en draft** vers `main`. Jamais de push direct sur `main` sans son accord.
- Explique chaque étape en langage simple. Propose, fais valider, code, teste.
- Test de recette à chaque livraison : ouvrir `index.html` sur son MacBook, micro autorisé,
  dérouler un bloc de 45 min complet (texte + vocal).

## Skills du repo à charger en priorité

En début de chaque session, dire : « charge les skills du dossier `skills/` ».

- `skills/design-interview` — pose à Claudia les questions de design une par une et
  note ses réponses dans `design/design-brief.md`.
- `skills/wow-design` — itère le visuel avec captures d'écran (Playwright si dispo,
  sinon captures envoyées par Claudia), checklist façon Impeccable.
- `skills/ui-mockup` — maquettes HTML dans `design/`, règles d'accessibilité,
  application du thème choisi à `index.html`.
- `skills/feature-wizard` — sa première fonctionnalité, pas à pas, avec branche et PR.

## Architecture (rappel)

1. `index.html` — appli monopage autonome (minuteur 45 min, coach texte/vocal, carnet de
   bord). Sans clé API : prompts à copier-coller dans Le Chat.
2. Avec sa clé API (onglet Réglages) : chat direct `mistral-large-latest` via l'API Mistral.
3. Voix : micro via Web Speech API (Chrome recommandé) + voix françaises macOS via
   `speechSynthesis` (ex. Amelie, Thomas). Aucune API audio nécessaire.
4. Optionnel : GitHub Pages pour héberger l'app.

---

# PARTIE 2 — Ton guide pas à pas, Claudia

Bienvenue ! Ce projet a **deux objectifs** : tu vas créer une appli qui t'aide à monter
tes notes en HLP (de ~10 vers 14-15/20), **et** c'est ta première expérience de codage :
tu donnes les instructions en français, l'assistant IA écrit le code, tu testes, on corrige.
Tu es la chef de projet. 😊

Les skills du dossier `skills/` te guident à chaque étape : `design-interview`
(les questions à te poser), `wow-design` (maquettes + captures d'écran),
`ui-mockup` (personnalisation), `feature-wizard` (ta première fonctionnalité).

## Étape 1 — Découvrir le projet (10 min, ZÉRO terminal)

1. Récupère le projet **sans ouvrir de terminal** :
   - sur la page GitHub du repo : bouton **Code → Download ZIP**, puis dézippe ; ou
   - avec **GitHub Desktop** : File → Clone repository → `Alexis1537/Mistral_Terminale_Coach`.
2. Dans le **Finder**, double-clique sur `index.html` : l'appli s'ouvre dans Safari/Chrome.
3. Double-clique aussi sur `design/preview.html` et `design/accueil.html` : ce sont les
   **3 propositions de design** (A Doux, B Nuit, C Clair) à comparer.
4. Dans ta session Vibe sur ce projet, dis : « lis HANDOFF.md » et
   « charge les skills du dossier `skills/` ».
5. Pour voir les pages **sans jamais ouvrir de navigateur toi-même** : le MCP **Playwright**
   est configuré une fois pour toutes sur le Mac (par ton papa, commande
   `vibe mcp add playwright --transport stdio --command npx --arg=-y --arg=@playwright/mcp@latest`).
   L'agent ouvre alors les pages lui-même, fait des captures d'écran et te les montre
   **dans le chat** — le skill `wow-design` l'utilise automatiquement dès qu'il est actif.

## Étape 2 — Choisir ton thème

Dis-moi quel thème tu préfères (A, B, C, ou un mélange). Je l'applique à l'appli.

## Étape 3 — Personnaliser à ton goût (ta première modif de code)

Dans `design/themes.css`, chaque thème est une liste de variables (couleurs, police,
arrondis). Essaie de changer **une valeur** (ex. la couleur `--accent`), recharge
`preview.html`, regarde le résultat. C'est tout le principe : tu changes, tu vois.
Dis-moi ce que tu veux ajuster (couleurs, taille du texte, libellés des boutons…) et on
l'applique ensemble à `index.html`.

## Étape 4 — Ajouter UNE fonctionnalité de ton choix

Idées : rappels de pause dans le bloc de 45 min · compteur de « streak » de sessions ·
exercices générés automatiquement · mode « bac blanc » chronométré · export PDF du carnet ·
résumé vocal du bilan · page de révision des fiches de lecture · autre idée à toi.

Choisis-en une, décris-la avec tes mots, et on la code ensemble, étape par étape.

## Étape 5 — Tester comme une vraie utilisatrice

Déroule un bloc de 45 min complet avec le coach **en vocal** (micro du MacBook, voix
macOS de ton choix). Dis-moi ce qui te plaît et ce qui te gêne.

## Étape 6 — Ta première PR

Quand tu es satisfaite : on crée une branche, on commit tes changements avec un message
clair, et on ouvre une **pull request** (c'est la "proposition de fusion" sur GitHub).
Ton père fusionne quand il veut. C'est comme ça qu'on travaille dans une vraie équipe de code.

## Règles importantes

- **Le coach ne fait jamais tes devoirs à ta place** : il te questionne, vérifie ton plan,
  te corrige — c'est comme ça que les notes montent vraiment.
- Tes devoirs, notes et conversations restent **sur ton Mac uniquement**.
- Ne mets **jamais** ta clé API dans un fichier du repo : uniquement dans l'onglet Réglages
  de l'app, sur ton appareil.
- L'assistant est une **IA**, pas une personne : il peut se tromper, vérifie toujours.

## Lexique express (3 lignes)

- **Branche** : une copie de travail parallèle, pour ne pas casser l'appli principale.
- **Commit** : une photo de tes changements à un instant T, avec un message.
- **Pull request (PR)** : ta demande « fusionne mes changements dans la version principale ».

## Fichiers du projet

| Fichier | Rôle |
|---|---|
| `index.html` | L'application (minuteur 45 min, coach, carnet de bord) |
| `design/preview.html` + `design/themes.css` | Les 3 thèmes proposés, pour choisir et personnaliser |
| `PROMPT_SYSTEME.md` | Le prompt système du coach HLP |
| `README.md` | Guide d'utilisation général |
| `HANDOFF.md` | Ce fichier : le mode d'emploi pour construire l'appli avec l'IA |
| `knowledge/programme-hlp-terminale-2026-2027.md` | Programme officiel HLP 2026-2027 + épreuve bac session 2027, sourcé (BO/éduscol) — aussi embarqué comme knowledge du plugin `coach-hlp` |

## Check-list « j'ai réussi ma première session de codage »

- [ ] J'ai ouvert l'appli et la page des thèmes
- [ ] J'ai choisi un thème et on l'a appliqué
- [ ] J'ai changé au moins une valeur moi-même dans le CSS
- [ ] On a ajouté une fonctionnalité de mon choix
- [ ] J'ai testé un bloc de 45 min en vocal
- [ ] Ma PR est ouverte
