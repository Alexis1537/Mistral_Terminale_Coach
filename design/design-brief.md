# Design brief — Coach HLP de Claudia

Rempli pendant l'entretien (skill `design-interview`). Une ligne par réponse.

Date de l'entretien : 2026-11-29

## 1. Façon de travailler aujourd'hui
- Meilleur moment pour travailler :
- Support préféré (papier / ordi / téléphone) :
- Contexte (seule / musique / avec d'autres) :
- Ce qui bloque le plus dans les devoirs d'HLP :

## 2. Interface
- Thème choisi (A Doux / B Nuit / C Clair / mélange) : aucun des 3 — « trop basique, pas beau »
- Direction esthétique : style Study Bunny mais « plus mignon » : couleurs douces (le violet actuel ne plaît pas), animations, dessins, ambiance kawaii qui donne envie de travailler
- **Pas d'émojis** : icônes au trait (SVG) uniquement. Référence Pinterest analysée (image `-101.jpg`) : fond crème, gros titres/chiffres noirs, anneau de pastilles pastel (rose/olive/bleu/lilas/jaune), boutons pilule noirs, bottom nav noire avec bouton central rond rose, cartes très arrondies → maquette `design/variant-kawaii.html` v2 dans ce style
- **Affinage 20:17** : base = Study Bunny avec le chat à la place du lapin ; **beaucoup plus coloré/vif** (v2 encore trop sobre) ; **boutons tactiles façon Minecraft/CityMapper** (effet 3D à l'appui, ombre qui rétrécit) ; **interactivité** : récompenses/prizes + rappels de pause interactifs (ex. après 45 min → « 5 min : verre d'eau ou goûter ? » puis reprise). Nouvelles références Pinterest en préparation dans `design/shots/`
- **Réf 20:18 (capture "Collé 29-11-2026…tiff", style StudyBloom)** : fond dégradé lilac→rose, grosses cartes blanches arrondies, boutons pilule violets pleins, bottom nav avec gros « + » central, chat sur des livres, streak flamme, anneau de progression %, phrases encourageantes, déco fleurs/étincelles en SVG, typo script pour le titre → **direction retenue pour la maquette v3** (`design/variant-kawaii-v3.html`) : validée par Claudia à 20:23, avec demande de « vraiment beaucoup de couleur, d'images et de mouvement »
- Mode par défaut (écrire / parler / les deux) : **parler** (elle préfère parler)
- Taille du texte : **grande**
- Boutons (gros et espacés / compacts) : **gros et bien espacés**
- Animations (oui douces / non) : **oui, douces** (style kawaii, donne envie de travailler)
- Mascotte (oui / non / plus tard) : **oui — son chat gris (yeux ambre), version cartoon kawaii**, photos de référence dans `design/shots/` (NE PAS committer les photos, seulement le SVG final, avec accord)

## 3. Le coach
- Voix choisie (ou texte seul) : **Voxtral (Mistral), voix de femme** — clé API uniquement dans Réglages (localStorage, jamais commitée) ; voix du Mac en repli hors ligne
- **⏸️ En pause jusqu'à demain (avec le père)** : 401 Invalid API Key — la clé a été créée dans le workspace du père ; soit il vérifie qu'elle est active, soit Claudia crée sa propre clé dans son compte console. Modèle à jour : voxtral-mini-tts-3-0 ; voix dispos : Marie/Camille/Manon/Léa
- Palette préférée : **rose, vert olive, bleu clair, beau violet (lilas)** — en **pastel**, style kawaii ; le violet indigo actuel ne plaît pas
- Ton du coach : **entre les deux** — sérieux mais gentil ; plus décontracté et encourageant quand elle ne comprend pas (jamais décourageant)
- Longueur des réponses préférée : **courtes (3-4 lignes)** ; **plus longue avec un exemple concret** quand elle a bloqué puis compris

## 4. Fonctionnalité prioritaire
- **Emploi du temps + rappels/notifications** pour se rappeler de travailler (streak façon Duolingo en bonus ; mode bac blanc aussi envisagé)
- **Récompense de fin de session** : animation « croquettes » du chat mascotte + suggestion « temps avec le chat »
- **Annales HLP** : Claudia déposera les annales dans `annales/` (LOCAL uniquement, jamais commitées) ; l'agent fournit le sujet du thème terminé (thème en cours : *l'expression de la sensibilité*)
- **Jours de travail HLP** : à définir avec Claudia, intégrés au Planning
- Planning arrêté avec ses parents : nov→janv = **méthodologie** (quiz, fiches, podcasts) ; fév→mai = **entraînement** (écrits, petits paragraphes, brouillons) ; mai→bac = **un bac long le week-end, philo OU HLP (2 h chacun), jamais les deux en même temps**

## 5. Objectif
- Pourquoi 14-15/20 : le bac en fin d'année + Parcoursup (les bonnes notes comptent) + se voir progresser concrètement
- Note visée au prochain devoir : DS dans 2 semaines — **philo ≥ 10-11**, **HLP/littérature 11-12** (réaliste)

## 6. Compte et données
- Chat coach (clé API locale / copier-coller Le Chat) : **clé API dans l'app** (Voxtral, voix de femme) — reste sur ce Mac uniquement
- Données (uniquement sur ce Mac / synchro plus tard) : **uniquement sur ce Mac pour l'instant** ; synchro téléphone plus tard ; usage visé sur téléphone, dans l'app (interactif)

## 7. Backlog fonctionnalités (demandé le 2026-11-29 soir)
- **Chat mascotte bien visible, au centre** de l'accueil (trop petit actuellement)
- **Accueil façon maquette v3** : « Bonjour, rêveuse » + jours avant le bac + cartes Coach/Planning/Carnet + gros bouton play
- **Onboarding 1re ouverture** : « Quel est ton planning ? » → choix des jours et heures de travail → rappels/notifications (« N'oublie pas aujourd'hui… ») + bouton **« Changer mon planning »**
- **Thème d'étude** : bouton « Changer mon thème » → annales fournies par Claudia (dossier local `annales/`, jamais commitées) → sujets d'interprétation (textes réels) + problématiques d'essai inventées par le coach pour s'entraîner
- Rappel des phases : nov→janv = **méthode (quiz, fiches, podcasts)**

## Validation
- Brief relu et validé par Claudia le : 2026-11-29
