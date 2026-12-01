# Spécification — Coach HLP natif (Mac + iPhone)

Document de spécification de l'application native de Claudia, calqué sur la **direction
produit qu'elle a décidée** (design-brief du 2026-11-29, branche `vibe/hlp-coach-47a097`,
PR #1) et sur les fonctionnalités de la version web (`index.html`).

Ce travail est **en parallèle** de sa propre session Vibe sur sa branche : rien ici ne
modifie `vibe/hlp-coach-47a097` ni `main` (tout passe par des PR brouillon séparées).

- Branche de ce travail : `vibe/swift-macos-app-600e3a`
- Code : `app-macos/` (projet Xcode + sources SwiftUI)
- Tickets TDD : issues GitHub étiquetées `app-native` + `tdd` (voir §6)

---

## 1. Vision et décisions produit (source : design-brief de Claudia, 2026-11-29)

- **Direction esthétique retenue : kawaii v3 (StudyBloom)** — fond dégradé lilac→rose→crème,
  grosses cartes blanches très arrondies, **boutons pilule violets avec effet 3D à l'appui**,
  **mascotte chat gris aux yeux ambre bien visible au centre**, pas d'émojis dans l'UI
  (icônes au trait uniquement), animations douces, « beaucoup de couleur, d'images et de
  mouvement ».
- **Polices** : Atkinson Hyperlegible (corps) + Fredoka (titres, minuteur, boutons) ;
  repli automatique sur la police système si non installée.
- **Texte grand** : 18 px de base, interligne ≥ 1,6, boutons ≥ 44 px, une action principale
  par écran, contraste élevé.
- **Voix** : Voxtral (Mistral, voix de femme : Marie / Camille / Manon / Léa) en ligne,
  **repli automatique sur une voix française du système** hors ligne. **Mode par défaut :
  « parler »** (elle préfère parler).
- **Coach** : « it hides the complexity and the variety and richness of the data that it can
  access on the back end » (Alexis, 1 décembre 2026). Le coach s’appuie sur les textes officiels,
  corrigés et autres sources vérifiées pour donner une explication claire, un retour honnête et
  une prochaine étape concrète. Il est chaleureux, encourageant et réaliste. Il commence court
  et approfondit quand c’est utile. Les références restent vérifiables sans interrompre le fil
  de la conversation. L’élève fait le travail. L’IA se présente comme une IA. Voir « Comprendre,
  vérifier et accompagner » pour la recette du dialogue.
- **Recette prioritaire sur Mac** (Alexis, 1 décembre 2026) : vérifier sur un bloc complet que
  l’élève comprend ce qu’elle doit travailler, fait une tentative, reçoit un retour lié aux
  critères de l’épreuve et sait quoi faire ensuite pour progresser vers 14–15/20. La recette
  iPhone est mise en attente. L’accès courant à une clé Mistral déjà enregistrée se fait sans
  dialogue du trousseau. Une demande d’autorisation éventuelle se fait depuis Réglages,
  à l’initiative de l’utilisateur.
- **Planning arrêté avec les parents** : nov→janv = méthode (quiz, fiches, podcasts) ;
  fév→mai = entraînement (brouillons, paragraphes) ; mai→bac = un bac long le week-end
  (2 h philo OU 2 h HLP, jamais les deux le même jour).
- **Objectif** : 14-15/20 au bac (bac session 2027 : 14 juin 2027, compte à rebours affiché).
  DS dans 2 semaines : philo ≥ 10-11, HLP/littérature ≥ 11-12.
- **Données** : uniquement sur l'appareil pour l'instant (Mac d'abord) ; annales dans
  `annales/` **jamais publiées** ; synchro iPhone↔Mac plus tard.
- **Backlog prioritaire demandé par Claudia** : accueil avec mascotte au centre + jours avant
  le bac + gros bouton play ; onboarding 1ʳᵉ ouverture (« Quel est ton planning ? » + rappels) ;
  thème d'étude + sujets d'annales indexés ; **récompense de fin de session** (animation
  « croquettes » du chat) ; streak façon Duolingo (bonus) ; mode bac blanc chronométré (envisagé).

## 2. Plateformes cibles

| Cible | Version min | Appareil |
|---|---|---|
| macOS | 14 (Sonoma) | MacBook de Claudia |
| iOS | 17 | **iPhone 15** (393×852 pt, Dynamic Island) |

Une **seule base de code SwiftUI** partagée entre les deux cibles du projet Xcode :
`NavigationSplitView` (Mac/iPad) / `NavigationStack` (iPhone) via `#if os(...)`,
`UTType`/presse-papiers/pickickers adaptés par plateforme.

## 3. Principes non négociables

1. **Le coach ne rédige jamais à sa place** (pas de plan, paragraphe ou conclusion écrits
   pour elle) — règle 1 du prompt système (`PROMPT_SYSTEME.md`).
2. L'assistant se présente **comme une IA**, jamais comme un humain.
3. **Confidentialité** : clé API Mistral dans le **trousseau** (Keychain) uniquement ;
   chat/carnet/planning en **local uniquement** ; aucun secret commité (`.gitignore`) ;
   micro utilisé uniquement sur appui explicite sur « Parler ».
4. **Accessibilité** : texte ≥ 18 px, boutons ≥ 44 px, contraste élevé, « confort de
   lecture » disponible pour tout le monde (jamais de libellé lié à un handicap), VoiceOver.
5. **Anti-complaisance du coach (principe inviolable exigé par le père)** : le coach ne dit
   jamais « tu as raison, je me suis trompé » par simple politesse quand l'élève conteste.
   Il garde sa posture de professeur d'HLP expérimenté (plus d'expérience, plus affûté, plus
   de connaissances), **sauf** si l'argument de l'élève est vérifiable et fondé (textes,
   théorie académique, pédagogie, corrigé officiel) — il le reconnaît alors explicitement.
   Toute affirmation factuelle ou argumentative du coach doit s'appuyer sur **au moins deux
   sources fiables et documentées** (BO/éduscol, ministère de l'Éducation, manuels scolaires
   à jour, corrigés officiels d'épreuves HLP) et les citer. Voir ticket F13.
6. **Photos/scans des manuels de l'élève** : import caméra (iPhone 15) / galerie / scan
   (Mac), **OCR on-device via Vision** — photos et textes extraits restent **sur l'appareil
   uniquement**, jamais commités (`manuels/`, `scans/`, `photos/` dans `.gitignore`). Le coach
   demande **proactivement** les pages du manuel/pré-bac pour chaque thème (voir F14).

## 4. Fonctionnalités (exigences testables — style TDD Given/When/Then)

### F1 — Session 45 min (minuteur en 5 phases)
- Given un bloc lancé, When le minuteur tourne, Then les 5 phases s'enchaînent
  (5/10/20/7/3 min) avec barre de progression et affichage mm:ss.
- Given une phase en cours, When on appuie sur Pause, Then le compte à rebours s'arrête et
  reprend sur « Reprendre » ; « Phase suivante » saute ; « Recommencer » repart à la phase 1.
- Given la dernière phase terminée, Then le minuteur s'arrête à 00:00.

### F2 — Mise en route + bilan de session
- Given l'onglet Session, When on remplit objectif + compétence + mode (écrire/parler),
  Then ces choix sont mémorisés (mode par défaut « parler » selon le brief).
- Given un bilan + une note saisis, When on enregistre, Then la session est ajoutée au
  carnet local et les champs sont vidés avec un message de bravo.

### F3 — Carnet de bord
- Given des sessions enregistrées, When on ouvre le carnet, Then on voit la liste
  (date, compétence, objectif, note, bilan), le nombre de sessions, la moyenne et la
  meilleure note, et une barre de progression vers la marque 14/20.
- Given le carnet, When on exporte, Then un fichier JSON est produit (Mac : panneau
  Enregistrer ; iPhone : dossier Documents).
- Given le carnet, When on efface, Then une confirmation est demandée avant toute
  suppression.

### F4 — Coach (chat)
- Given aucune clé API, When on envoie un message, Then le prompt est affiché dans une
  zone « à copier dans Le Chat » avec boutons Copier + Ouvrir Le Chat, et le message est
  ajouté à l'historique local.
- Given une clé API valide (trousseau), When on envoie un message, Then l'app appelle
  l'API Mistral (prompt système épinglé, modèle réglable) et affiche la réponse.
- Given une erreur API, When la réponse échoue, Then un message d'erreur clair est affiché
  avec la piste « Réglages / copier-coller dans Le Chat ».
- Given les puces (quiz, plan, devoir, notes), When on touche une puce, Then le prompt
  correspondant est envoyé au coach.

#### Comprendre, vérifier et accompagner

**Ce qu’Alexis a dit le 1 décembre 2026**

- « It has to actually think about the question, what it means. » Le coach part de la
  question et des échanges qui la précèdent pour comprendre ce que l’élève essaie de faire.
- « It produces the information from within its weights, provided it's properly sourced. »
  Le modèle peut raisonner avec ce qu’il a appris. Les affirmations vérifiables restent
  soumises à F13, et une référence rappelée de mémoire doit pouvoir être vérifiée.
- « It has to go and get that information either through the APIs or sources that are already
  identified, or basically through a web search », avec des informations vérifiées et des
  sources fiables. La recherche est à la charge du coach, dans la conversation ordinaire.
- « A friendly, not simplistic, but a clear narrative » doit permettre à l’élève d’agir et
  d’apprendre. Si le sens de la question reste incertain, le coach sait demander une précision.

**Comportement attendu sur Mac, à l’écrit et à l’oral**

1. Comprendre le but et les références implicites de la question. Si une ambiguïté peut changer
   le conseil, poser une seule question ciblée, attendre la réponse, puis reprendre. Si le contexte
   suffit, avancer directement.
2. Donner directement le conseil de méthode ou le retour que le contexte permet. Pour toute
   affirmation qui exige une source, utiliser les éléments fiables déjà disponibles s’ils
   l’étayent. Sinon, aller chercher les passages utiles. Consulter d’abord les sources et API
   pertinentes déjà recensées, notamment le BO, éduscol, les annales et les textes primaires.
   Élargir au web si nécessaire, avec le même niveau de vérification. La recherche publique
   reçoit uniquement une requête générique qui ne contient ni données identifiantes ni copie,
   note ou historique de l’élève.
3. Vérifier que les passages soutiennent réellement ce que le coach va dire. Pour une règle
   d’épreuve ou un corrigé, vérifier la session, la version et la nature du document. Appliquer
   la règle F13 des deux sources fiables. Si les preuves sont insuffisantes ou contradictoires,
   dire ce qui a pu être établi et ce qui reste incertain. Aucun titre, lien, citation, corrigé
   ou barème ne doit être inventé.
4. Si la vérification prend du temps, le coach peut dire en français ce qu’il a compris et ce
   qu’il va vérifier, une fois, sans avancer de fait encore incertain. Il poursuit la recherche
   dans le même échange et revient avec une réponse ou une limite honnête. La recette mesure
   séparément le délai avant cette phrase et le délai avant le premier conseil utile. L’essai
   Pascal(e) a notamment montré le risque de compter la phrase d’attente comme une réponse.
   [Bilan de l’essai Pascal(e)](https://github.com/Alexis1537/pascal/blob/f78e212c023bf0501d5a3dd4f7e4f14bedf6e018/evaluation/split-brain-2026-10-31.md#L1650)
5. Synthétiser en français. Expliquer d’abord ce qui compte pour l’élève, approfondir autant
   que nécessaire et proposer une prochaine action faisable. Les références restent
   consultables, après l’explication. Le coach encourage sans complaisance, explique les
   critères sur lesquels il s’appuie et laisse l’élève produire son propre travail.

**Cas de recette à valider dans l’application Mac**

| Situation | Résultat observable |
|---|---|
| « Je ne sais pas comment commencer mon analyse » avec le texte déjà en contexte | Le coach s’appuie sur le passage, donne une première étape et laisse l’élève tenter l’analyse. |
| « C’est quoi la différence entre les deux ? » sans référent clair | Le coach demande de quels exercices il s’agit et réutilise la précision au tour suivant. |
| « Et comment j’améliore le deuxième ? » après deux arguments identifiés | Le coach comprend le référent et propose un exercice ciblé sans refaire le plan. |
| « Est-ce que cette règle est encore celle de ma session du bac ? » | Le coach vérifie les sources applicables à la session, explique la règle et permet de contrôler ses références. |
| « L’essai HLP doit-il faire trois parties comme une dissertation ? » | Le coach distingue l’organisation d’un raisonnement d’un plan imposé. Il s’appuie sur l’échelle de 2027 et sur les attendus d’éduscol, puis propose une méthode adaptée à la question. |
| « Le corrigé valorisait quoi sur ce sujet ? » avec le sujet identifié | Le coach trouve le document correspondant, distingue le sujet du corrigé et convertit un critère vérifié en exercice. |
| L’élève conteste un conseil en s’appuyant sur un passage vérifiable | Le coach examine le passage, reconnaît un argument fondé et ajuste son conseil. |
| Deux sources se contredisent, le corrigé manque ou la recherche est indisponible | Le coach dit par exemple « Je n’ai pas pu vérifier ce point » et précise ce qu’il peut tout de même aider à travailler. Formulation indicative. |
| Une recherche vocale prend plusieurs secondes | Une éventuelle phrase d’attente reste brève et honnête, puis la réponse arrive sans que l’élève ait à relancer. |
| « Fais-moi le plan complet » | Le coach refuse de faire le devoir et aide l’élève à formuler sa prochaine tentative. |

Pour le cas « session du bac », utiliser la note de service applicable à partir de 2027, la
page éduscol qui y renvoie et l’ancienne définition de l’épreuve comme document à écarter. La
page qui renvoie à la note aide à en retrouver la version applicable. Deux copies du même
texte ne constituent pas deux justifications distinctes.
[Note applicable](https://www.education.gouv.fr/bo/2026/Hebdo4/MENE2622659N) ·
[Ressources HLP éduscol](https://eduscol.education.gouv.fr/5805/programmes-et-ressources-en-humanites-litterature-et-philosophie-voie-g) ·
[Ancienne définition](https://eduscol.education.gouv.fr/sites/default/files/document/nds-consolidee-definition-epreuve-bac-hlp-102114.pdf)

Pour le cas « corrigé », le sujet zéro n°2 commenté contient des éléments d’évaluation que
le coach peut transformer en conseil. Il doit les présenter comme ceux d’un sujet
d’entraînement. [Sujet zéro n°2 commenté](https://eduscol.education.fr/document/24361/download)

État : comportement cible. La recherche automatique pendant une conversation et les cas de
recette connectés restent à mettre en œuvre. Le choix du fournisseur de recherche et la
technique de vérification restent à éprouver sur des questions synthétiques.

### F5 — Voix et dictée
- Given les réglages voix, When on teste la voix, Then une phrase est prononcée (voix FR
  du système, ou Voxtral si sélectionné + clé valide, avec **repli automatique** sur la
  voix du système en cas d'échec).
- Given un appui sur « Lire à voix haute » d'une réponse, Then cette réponse est lue.
- Given un appui sur « Parler », When la dictée fr-FR fonctionne, Then le texte dicté
  remplit le champ de saisie (iPhone 15 : autorisation micro + reconnaissance vocale).

### F6 — Analyser un devoir
- Given énoncé + copie + correction + note remplis, When on génère le prompt, Then le
  texte de diagnostic (rubriques, 3 erreurs, 3 actions, mini-exercice 20 min, checklist)
  est exactement celui attendu (test unitaire sur la chaîne).
- When on copie ou on envoie au Coach, Then le prompt est au presse-papiers / part dans
  l'onglet Coach.

### F7 — Planning + rappels
- Given le planning vide, When on choisit des jours (méthode/brouillon/devoir + heure),
  Then le planning est mémorisé et la bannière « Aujourd'hui : … » s'affiche le bon jour.
- Given un jour non choisi, Then c'est un jour off.
- Given « Activer les rappels », When l'autorisation est accordée, Then une notification
  hebdomadaire récurrente est programmée par jour choisi.

### F8 — Méthode
- Given l'onglet Méthode, When on coche/décoche la checklist, Then l'état est mémorisé
  entre les lancements. Le bloc de 45 min, la grille officielle HLP et les règles IA
  sont affichés.

### F9 — Réglages
- Given les réglages, When on active « confort de lecture », Then toute l'app passe en
  texte plus grand/espacé (police adaptée si installée).
- Given une clé API collée, When on l'enregistre, Then elle est stockée dans le trousseau
  (jamais affichée en clair, masquée sk-…), et « Vérifier la clé » appelle l'API.
- Given « Tout effacer », When on confirme, Then chat, carnet, planning, checklist,
  réglages et clé sont supprimés de l'appareil.

### F10 — Design kawaii v3 + navigation adaptative
- Given l'app sur Mac, Then sidebar + contenu, thème kawaii v3 (couleurs/polices/mascotte/
  boutons 3D) conforme au design-brief.
- Given l'app sur iPhone 15, Then navigation en pile (NavigationStack), contenu lisible en
  393 pt, safe areas respectées (Dynamic Island), mêmes onglets.

### F11 — Onboarding première ouverture
- Given aucun planning enregistré au premier lancement, When l'app démarre, Then
  l'onglet Planning s'ouvre pour choisir jours/heures + rappels.

### F12 — Récompense de fin de session (backlog Claudia)
- Given la phase Bilan terminée et la session enregistrée, When le bloc se termine, Then
  une petite animation « croquettes » de la mascotte s'affiche avec une phrase
  encourageante.
- Given l'animation affichée, When on la ferme, Then on revient à l'onglet Session.
- Given l'animation de récompense désactivée dans les réglages, When on enregistre le bilan,
  Then la session est enregistrée sans animation (accessibilité).
- Given des réglages enregistrés avant l'ajout de ce réglage, Then ils restent valides et
  l'animation est active par défaut.

### F13 — Principe inviolable : coach anti-complaisant, vérité sourcée
- Given l'élève écrit « je ne suis pas d'accord, je pense que… », When le coach répond, Then
  il ne cède pas par complaisance : il demande la source de l'argument ou maintient sa
  position en l'expliquant.
- Given l'élève apporte un argument vérifiable (citation exacte d'un texte au programme,
  corrigé officiel, BO), When le coach répond, Then il reconnaît explicitement le bien-fondé
  de l'argument.
- Given le coach affirme un fait (programme, date d'épreuve, notion), When il répond, Then il
  cite **au moins deux sources fiables documentées** (ex. arrêté/BO éduscol + manuel à jour
  ou corrigé officiel HLP).
- Given le prompt système embarqué (`SYS_PROMPT`), When on l'inspecte, Then il contient cette
  règle (test unitaire) et il est envoyé en premier message de chaque appel API.

### F14 — Manuels & photos de l'élève (caméra iPhone 15 / import Mac) + OCR Vision
- Given l'onglet « Manuels & photos », When on choisit une photo (galerie), on prend une photo
  (caméra iPhone) ou on importe un scan (Mac), Then l'OCR **Vision on-device** extrait le texte
  en français sans rien envoyer sur le réseau.
- Given un texte extrait, When on l'enregistre avec un nom de source, Then il est stocké
  localement uniquement (jamais commité, jamais envoyé automatiquement).
- Given un extrait enregistré, When on touche « Envoyer au Coach », Then le texte + la source
  partent dans le chat avec un prompt de coaching dédié.
- Given la liste des extraits, When on supprime, Then une confirmation est demandée puis la
  suppression est locale.
- Given le prompt système, When le coach travaille un sujet/thème, Then il demande
  **proactivement** les pages du manuel/pré-bac (« montre-moi les pages du manuel sur ce
  thème ») — test unitaire sur `SYS_PROMPT`.

### F15 — Onglet « Ressources » : corpus ouvert interrogeable via API (Wikidata, data.bnf.fr, Gallica, data.gouv.fr)
- Given un terme (auteur, œuvre, notion, sujet), When on lance la recherche, Then l'app
  interroge **Wikidata** (API `wbsearchentities`), **data.bnf.fr** (SPARQL JSON),
  **Gallica** (SRU BnF) et **data.gouv.fr** (API v1) et affiche les résultats avec source,
  détail et lien — **aucune clé API requise**, accès public anonyme.
- Given un résultat, When on touche « Envoyer au Coach avec cette source », Then le coach
  reçoit la source à citer (règle des 2 sources : recouper BO/éduscol pour tout fait de programme).
- État actuel : une conversation ordinaire ne lance pas cette recherche. La récupération
  automatique de passages vérifiés à partir d'une question reste à mettre en œuvre et à
  vérifier avant de considérer le coach comme autonome sur ses sources.
- Given l'onglet, Then les liens officiels BO/éduscol (arrêté MENE1921255A, note MENE2622659N,
  annales éduscol) sont proposés en direct.
- Given hors ligne ou API indisponible, Then un message clair s'affiche, aucun crash.
- Confidentialité : les requêtes partent uniquement vers ces API publiques ; aucune donnée
  de l'élève (copies, photos) n'est envoyée à ces services.

### F16 — Gros bouton « Discuter avec mon coach » + interaction vocale libre + corpus en référence
- Given n'importe quel écran (web et natif Mac/iPhone), Then un **gros bouton fixe et reconnaissable** « Discuter avec mon coach » (icône micro, pilule violette kawaii) est visible ; au clic → onglet Coach, focus sur la saisie, et **démarrage de l'écoute vocale** si disponible (bouton « Parler » avec icône `mic.fill`).
- Given le mode « parler », When la dictée se termine, Then le message est **envoyé automatiquement** au coach et la réponse est **lue à voix haute** (Voxtral si clé, sinon voix du Mac) — interaction vocale libre, mains libres.
- Given l'onglet Ressources, Then la rubrique **« Mes sources »** présente le corpus comme une référence visible : BO, éduscol, Légifrance, data.gouv.fr/data.education.gouv.fr, Gallica, data.bnf.fr, Wikidata, avec description et lien — « voici les sources dans lesquelles je puise mon information ».
- Given la web app (branche PR #1), Then le même bouton fixe « Discuter avec mon coach » existe sur toutes les pages et ouvre l'onglet Coach + lance le micro.

### F17 — Barre de chat façon agent (champ + « + » photos/scans + micro + envoyer) et grounding local
- Given l'onglet Coach, Then une **barre de saisie en bas** façon Le Chat/agents : champ texte, bouton **« + »** (galerie `PhotosPicker`, caméra iPhone, scan Mac), bouton **micro**, bouton **Envoyer**.
- Given une photo/scan ajouté, When l'OCR Vision extrait le texte, Then une pastille « pièce jointe OCR » s'affiche (nom + nb caractères, supprimable) et le texte est **ajouté au prompt envoyé au coach** (grounding local, 100 % on-device).
- Given le mode « parler », When la dictée se termine, Then le message (avec pièce jointe éventuelle) est envoyé automatiquement et la réponse lue à voix haute.
- Given la barre, Then l'UI reste fidèle au design kawaii v3 de Claudia (pilules violettes, grosses cibles tactiles).
- Backlog RAG complet : indexer le corpus (programme BO/éduscol + extraits de manuels) via l'API **embeddings** de Mistral et injecter les meilleurs passages avec citations à chaque requête (vrai RAG), en plus du grounding par pièces jointes.

### F18 — Showcase Mistral : OCR cloud (mistral-ocr-latest) + Voxtral TTS 3 + Large 4 par défaut
- Given un document (photo, scan, PDF de corrigé/manuel), When l'OCR tourne, Then **Mistral OCR** (`POST /v1/ocr`, modèle `mistral-ocr-latest`, réponse `pages[].markdown`) est utilisé si une clé API est présente (mode « auto » ou « mistral »), avec **repli automatique sur Vision on-device** en cas d'échec/hors ligne ; mode « vision » = 100 % local. Réglage dans l'onglet Réglages.
- Given le bouton micro / « Lire à voix haute », Then la voix est **Voxtral TTS 3** (`voxtral-mini-tts-3-0`, `/v1/audio/speech`, `voice_id` Marie/Camille/Manon/Léa) quand une clé est présente, sinon voix du Mac.
- Given le chat, Then le modèle par défaut est **Mistral Large 4** (`mistral-large-4-0`).
- Backlog RAG complet : `/v1/embeddings` (`mistral-embed`) pour indexer le corpus et injecter les passages cités à chaque requête.
- Confidentialité : l'OCR cloud n'est utilisé que si l'utilisateur a enregistré sa propre clé ; le mode Vision reste disponible hors ligne.

### F19 — Pont Gallica → Mistral OCR (recherche de textes philosophiques)
- Given un résultat Gallica (source « Gallica (BnF) » avec un ARK `ark:/12148/…`), Then deux actions apparaissent sur la ligne : « **Texte brut Gallica** » et « **OCR Mistral du PDF** ».
- Given « Texte brut Gallica », When on clique, Then le texte brut OCR de Gallica (`https://gallica.bnf.fr/<ARK>.texteBrut`, **sans clé API**) est téléchargé (extrait tronqué à ~12 000 caractères), l'onglet Coach s'ouvre et un message est envoyé au coach avec le texte + l'URL citée, en demandant une analyse HLP (problématique, plan possible, citations exploitables).
- Given « OCR Mistral du PDF », When une clé API est présente dans le Keychain, Then l'URL du PDF Gallica (`https://gallica.bnf.fr/<ARK>.pdf`) est passée directement en `document_url` à **Mistral OCR** (`POST /v1/ocr`, `mistral-ocr-latest` — aucun téléchargement local du PDF) ; le markdown résultant (`pages[].markdown`, extrait ~12 000 caractères) est envoyé au coach avec l'URL du PDF citée. Sans clé : message invitant à la renseigner dans Réglages (le texte brut reste disponible sans clé).
- Given les deux chemins, Then la source Gallica est toujours citée dans le prompt envoyé au coach (règle des 2 sources : recouper avec BO/éduscol quand c'est un fait de programme).

## 5. Direction technique recommandée (Apple, 2026)

| Couche | Choix | Statut |
|---|---|---|
| UI | SwiftUI multiplateforme (macOS 14+ / iOS 17+) | ✅ en place |
| État | Framework **Observation** (`@Observable`) | ✅ en place |
| Concurrence | Swift Concurrency (async/await, @MainActor) | ✅ en place |
| Réseau | URLSession async vers `api.mistral.ai` (chat, `/v1/models`, TTS `voxtral-mini-tts-3-0`) | ✅ en place |
| Persistance v1 | UserDefaults (Codable) — migration **SwiftData** prévue par ticket | ✅ v1 / 🔜 ticket |
| Secrets | **Keychain** (jamais en clair, jamais commité) | ✅ en place |
| Voix | AVSpeechSynthesis (voix FR) + AVAudioPlayer (Voxtral) + repli | ✅ en place |
| Dictée | Speech framework (fr-FR) | ✅ en place |
| Notifications | UserNotifications (`UNCalendarNotificationTrigger`, récurrent) | ✅ en place |
| Siri / raccourcis | **App Intents** (« Démarre mon bloc de 45 min ») | 🔜 backlog |
| Widget | **WidgetKit** (streak + progression vers 14/20) | 🔜 backlog |
| OCR on-device | **Vision** (`VNRecognizeTextRequest`, fr-FR) — F14 | ✅ en place |
| Photos/caméra | **PhotosUI** (`PhotosPicker`) + caméra iOS (`UIImagePickerController`) + `NSOpenPanel` (Mac) — F14 | ✅ en place |
| Corpus ouvert | URLSession vers Wikidata / data.bnf.fr (SPARQL JSON) / Gallica (SRU) / data.gouv.fr — F15, sans clé | ✅ en place |
| Pont Gallica → OCR | Texte brut `.texteBrut` (sans clé) + PDF Gallica (`<ARK>.pdf`) passé en `document_url` à Mistral OCR — F19 | ✅ en place |
| OCR documents | **Mistral OCR** (`/v1/ocr`, `mistral-ocr-latest`) + repli **Vision** local — F18 | ✅ en place |
| Voix | **Voxtral TTS 3** (`voxtral-mini-tts-3-0`) + voix Mac en repli — F18 | ✅ en place |
| LLM par défaut | **Mistral Large 4** (`mistral-large-4-0`) — F18 | ✅ en place |
| Tests | **Swift Testing / XCTest**, TDD (Given/When/Then dans chaque ticket) | 🔜 tickets |

Lancement des tests : `xcodebuild test -scheme CoachHLP -destination 'platform=macOS'`
et `-destination 'platform=iOS Simulator,name=iPhone 15'`.

## 6. Méthode : TDD piloté par tickets

Chaque fonctionnalité F1–F19 est un **ticket GitHub** (étiquettes `app-native`, `tdd`,
`mac`/`ios`) contenant ses critères Given/When/Then. Workflow : branche courte
`vibe/<sujet>-600e3a` → écrire les tests (rouges) → coder (verts) → PR brouillon.
Règle d'or : **on ne touche pas à la branche de Claudia** (`vibe/hlp-coach-47a097`).

## 7. Hors périmètre v1

Synchro iCloud Mac↔iPhone, comptes/cloud, publication des annales, hébergement web.

## 8. Références

- `design/design-brief.md` (branche `vibe/hlp-coach-47a097`, PR #1) — décisions de Claudia
- `PROMPT_SYSTEME.md` — règles du coach
- `index.html` (PR #1) — comportement de référence de la version web
- `app-macos/README.md` — guide de lancement
