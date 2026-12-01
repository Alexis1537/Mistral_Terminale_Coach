# Coach HLP — application native Mac (Swift)

Version **macOS en Swift/SwiftUI** de l'application web (`index.html`), pour Claudia.
Même fonctionnalités, même esprit : le coach (Mistral) questionne et corrige, **ne rédige jamais à sa place**.

Le design suit **les décisions de Claudia** (design-brief du 2026-11-29, branche
`vibe/hlp-coach-47a097` / PR #1) : thème **kawaii v3** — fond dégradé lilac→rose→crème,
cartes blanches très arrondies (26 px), boutons pilule violets avec effet 3D à l'appui,
mascotte **chat gris aux yeux ambre** bien visible, grosses polices lisibles
(Atkinson Hyperlegible en corps, Fredoka en titres), texte grand (18 px), boutons ≥ 44 px.

**Multiplateforme** : une seule base de code SwiftUI pour **Mac (macOS 14+)** et
**iPhone 15 (iOS 17+)** — `NavigationSplitView` sur Mac, `NavigationStack` sur iPhone.
Stack moderne : `@Observable` (Observation), async/await, Keychain, Speech/AVFoundation,
UserNotifications. Voir la spécification complète et les tickets TDD :
[`SPECIFICATION.md`](SPECIFICATION.md) + issues GitHub `app-native` / `tdd`.

## Prérequis

- Un Mac avec **macOS 14 (Sonoma) ou plus récent**
- **Xcode 15 ou plus récent** (gratuit sur le Mac App Store)

## Lancer l'application (zéro terminal)

1. Double-cliquer sur **`CoachHLP.xcodeproj`** (dans ce dossier `app-macos/`) : Xcode s'ouvre.
2. En haut à gauche, vérifier que le schéma indique **CoachHLP** puis appuyer sur le bouton **▶ (Run)**.
3. La première compilation prend quelques minutes ; ensuite l'app se lance toute seule.

Astuce : pour arrêter, appuyer sur **■ (Stop)** dans Xcode.

## Polices (pour le look exact de la maquette)

L'app utilise **Atkinson Hyperlegible** (texte) et **Fredoka** (titres, minuteur, boutons),
les mêmes polices que la version web. Si elles ne sont pas installées sur le Mac,
l'app se replie automatiquement sur la police système — tout reste lisible.
Pour les installer : chercher « Atkinson Hyperlegible » et « Fredoka » sur Google Fonts,
télécharger les fichiers `.ttf`, double-cliquer dessus → « Installer » dans Police.

## Les 7 onglets

| Onglet | Rôle |
|---|---|
| **Session** | Accueil « Bonjour, rêveuse ! » + jours avant le bac + minuteur de bloc de 45 min en 5 phases (mise en route 5 min, lecture active 10 min, production 20 min, auto-évaluation 7 min, bilan 3 min), choix « écrire / parler », bilan enregistré, puis récompense « croquettes » du chat (désactivable dans Réglages) |
| **Coach** | Barre de chat façon agent (champ + « + » photo/scan avec OCR Vision local + micro + envoyer) ; pièce jointe OCR incluse dans le prompt ; puces quiz/plan/devoir/notes ; sans clé API : prompt à copier dans Le Chat + « Ouvrir Le Chat » ; avec clé : chat direct + voix | Chat avec le coach Mistral : puces (quiz, plan, devoir, notes), micro « Parler », « Lire à voix haute » par message. Sans clé API → prompt à copier-coller dans Le Chat + bouton « Ouvrir Le Chat ». Avec clé API → chat direct |
| **Analyser un devoir** | Énoncé + copie + correction du prof → prompt de diagnostic (rubriques, 3 erreurs, 3 actions, exercice de 20 min), copier ou envoyer au Coach |
| **Carnet de bord** | Sessions enregistrées, moyenne, meilleure note, barre de progression vers l'objectif 14/20, export JSON, effacement avec confirmation |
| **Planning** | Planning hebdomadaire (méthode / brouillon / devoir, heure par jour), bannière « aujourd'hui », rappels (notifications), thème d'étude + sujets d'annales indexés |
| **Méthode** | Structure du bloc de 45 min, checklist « passer de 10 à 14-15/20 », grille officielle HLP, règles avec l'IA |
| **Manuels & photos** | Importer une page de manuel/pré-bac (galerie, caméra iPhone, scan Mac) → OCR Vision on-device → texte enregistré localement → « Envoyer au Coach » |
| **Ressources** | Recherche en direct dans le corpus ouvert (Wikidata, data.bnf.fr, Gallica-BnF, data.gouv.fr — aucune clé API requise) + liens officiels BO/éduscol ; « Envoyer au Coach avec cette source » ; sur les résultats Gallica : « Texte brut Gallica » (`.texteBrut`, sans clé) et « OCR Mistral du PDF » (`<ARK>.pdf` envoyé en `document_url` à `mistral-ocr-latest`) — le texte est envoyé au coach avec la source citée |
| **Réglages** | Confort de lecture, animation de récompense de fin de bloc (accessibilité), voix du coach (**Voxtral TTS 3** si clé API, sinon voix du Mac), mode « parler », **OCR Mistral cloud (mistral-ocr-latest) avec repli Vision local**, modèle **Mistral Large 4** par défaut, clé API (trousseau), effacer les données | Confort de lecture (texte plus grand/espacé, police adaptée), voix du coach (voix du Mac hors ligne, ou Voxtral Mistral en ligne avec repli automatique), mode par défaut « parler », clé API, modèle, effacer les données |

## Confidentialité

- Chat, carnet, planning et réglages restent **uniquement sur ce Mac** (UserDefaults).
- La **clé API Mistral est stockée dans le trousseau** du Mac (Keychain), jamais dans un fichier du dépôt.
- Au lancement, l’app cherche la clé en silence et garde le résultat en mémoire pour la session.
  Si le Mac demande une autorisation, « Vérifier la clé » dans Réglages permet de relancer la
  recherche à la demande de l’utilisateur. Le chat et la conversation vocale ne déclenchent
  pas cette demande d’autorisation.
- Sans clé API, rien n'est envoyé : l'app génère des prompts à copier-coller soi-même dans [Le Chat](https://chat.mistral.ai).
- Le micro n'est utilisé que quand on appuie sur « Parler ».

## Structure du code (pour apprendre)

```
app-macos/
├── SPECIFICATION.md         spec produit/technique + exigences TDD (Given/When/Then)
├── README.md                ce guide
├── CoachHLP.xcodeproj/     le projet Xcode (double-clic)
│   └── project.pbxproj      généré par scripts/gen_pbxproj.py
└── CoachHLP/                les sources Swift
    ├── CoachHLPApp.swift    point d'entrée (@main) + navigation
    ├── Models.swift         données + constantes (phases, prompt système, sujets…)
    ├── Store.swift          sauvegarde locale (UserDefaults) + envoi au coach
    ├── MistralAPI.swift     appels API Mistral (chat, vérification clé, Voxtral)
    ├── Speech.swift         voix du Mac (AVSpeech) + micro (Speech) + lecture TTS segmentée/interruptible
    ├── SpeechText.swift     nettoyage markdown et découpe du texte pour la voix (texteParlable)
    ├── KeychainHelper.swift  clé API dans le trousseau
    ├── Theme.swift          couleurs kawaii v3 + polices + styles de boutons/cartes
    ├── CatMascotView.swift  la mascotte chat (SwiftUI)
    └── *View.swift          un fichier par onglet
```

## Version iPhone (iOS 17+) — faite

Une **seule cible app multiplateforme** `CoachHLP` (`SUPPORTED_PLATFORMS = macosx
iphoneos iphonesimulator`) partage tout le dossier `CoachHLP/` : `NavigationSplitView`
sur Mac, `NavigationStack` sur iPhone (`#if os(macOS)`). Schémas : `CoachHLP`,
`CoachHLP (macOS)`, `CoachHLP (iOS)`. Tests : `CoachHLPTests` (unitaires, macOS + iPhone 15)
et `CoachHLPUITests` (navigation, iPhone 15).

```bash
xcodebuild -project CoachHLP.xcodeproj -scheme CoachHLP \
  -destination 'platform=iOS Simulator,name=iPhone 15' build
xcodebuild test -project CoachHLP.xcodeproj -scheme CoachHLP \
  -destination 'platform=iOS Simulator,name=iPhone 15'
```

## Parité avec la version web de Claudia (branche PR #1)

Voir `PARITE-WEB-NATIF.md` (méthode de suivi de sa branche + tableau web ↔ natif + journal).

## Régénérer le projet Xcode (si besoin)

```bash
python3 scripts/gen_pbxproj.py
```

## Icône de l'app (macOS + iPhone)

L'icône est la mascotte chat de Claudia (`design/chat-mascotte.svg`, branche PR #1),
aplatie sur fond crème (pas de transparence — exigé par Apple). Les PNG de toutes les
tailles vivent dans `CoachHLP/Assets.xcassets/AppIcon.appiconset/` ; pour régénérer :
rendre le SVG en 1024×1024 (qlmanage), aplatir sur `#FFF3D6` (PIL), puis redimensionner
chaque taille. `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon` est posé dans le projet
généré — sans lui, actool ne produit pas `AppIcon.icns`.
