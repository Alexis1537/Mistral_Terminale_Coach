# F12 — récompense de fin de session « croquettes » (issue #14)

Branche : `vibe/f12-croquettes-600e3a` — PR brouillon vers `main`.
La branche `vibe/hlp-coach-47a097` (Claudia) n'a pas été touchée : aucun fetch en écriture,
aucun commit dessus.

## Ce qui est livré

| Élément | Fichier |
|---|---|
| Vue récompense : croquettes qui tombent vers le chat, phrase encourageante, bouton « Retour à la session » | `app-macos/CoachHLP/RewardView.swift` (nouveau) |
| Réglage « Animation de récompense en fin de bloc », actif par défaut, désactivable | `Models.swift` (`Settings.animationRecompense`), `ReglagesView.swift` |
| Déclenchement à l'enregistrement du bilan quand le minuteur a atteint la phase Bilan | `SessionView.swift` (`SessionTimer.blocTermine`), `Store.swift` (`addSession(blocTermine:)`) |
| Affichage au-dessus de tous les onglets, fermeture → retour à l'onglet Session | `CoachHLPApp.swift` (`ContentView`) |
| Réglages enregistrés avant F12 toujours valides (décodage tolérant) | `Models.swift` (`Settings.init(from:)`) |
| Projet Xcode | `scripts/gen_pbxproj.py` (SOURCES) + `project.pbxproj` régénéré |
| Docs | `app-macos/README.md`, `app-macos/SPECIFICATION.md` (critères F12) |

## Critères d'acceptation et preuves

| Critère (issue #14 / ticket) | Preuve |
|---|---|
| Given la phase Bilan terminée, When on enregistre la session, Then une animation kawaii (croquettes vers le chat) s'affiche avec un message encourageant | Test unitaire `testEnregistrerLaSessionApresLeBilanAfficheLaRecompense` (état « récompense affichée » + message non vide) ; test UI `testLaRecompenseDeFinDeBlocAfficheLaMascotteEtSeFerme` (titre, mascotte, bouton) ; capture d'écran vérifiée sur iPhone 15 (croquettes autour du chat, message, bouton pilule) |
| Given l'animation affichée, When on la ferme, Then on revient à l'onglet Session | Test unitaire `testFermerLaRecompenseRevientALaSession` ; test UI : après appui sur « Retour à la session », la récompense disparaît et « Bonjour, rêveuse ! » (onglet Session) est visible |
| Animation douce, désactivable dans les réglages (accessibilité) | Test unitaire `testLaRecompenseSeDesactiveDansLesReglages` (session enregistrée, aucune animation) ; `testLeReglageAnimationDeRecompenseEstActifParDefautEtPersiste` ; `testLesReglagesEnregistresAvantF12RestentValides` ; vue : `accessibilityReduceMotion` respecté, animation jouée une seule fois, bouton ≥ 44 px, messages sans émoji (`testLesMessagesDeRecompenseSontEncourageantsEtSansEmoji`) |

## Vérifications exécutées (30 novembre 2026, Mac M5 Pro, Xcode 27.2)

| Commande | Résultat |
|---|---|
| `python3 scripts/gen_pbxproj.py` | projet régénéré ; `git diff` du `project.pbxproj` : 4 lignes ajoutées, rien d'autre |
| `python3 scripts/check_static.py` | `RESULTAT: OK` (23 fichiers Swift équilibrés, 23 sources listées = 23 sur disque, aucun secret) |
| `xcodebuild test -scheme CoachHLP -destination 'platform=macOS' -configuration Debug -jobs 4 -derivedDataPath ~/Developer/.cache/DerivedData/CoachHLP-local-f12` | `** TEST SUCCEEDED **` — 14 tests unitaires, 0 échec (les tests UI ne s'exécutent pas sur Mac : plateforme non prise en charge, comportement d'origine) |
| idem `-destination 'platform=iOS Simulator,name=iPhone 15'` | `** TEST SUCCEEDED **` — 14 tests unitaires + 3 tests UI, 0 échec |
| `git fetch origin main && git merge-tree --write-tree origin/main HEAD` | code de sortie 0 (aucun conflit) |

Avant/après : au départ, 6 tests unitaires et 2 tests UI passaient ; aucun test existant n'a
été supprimé, renommé ni affaibli — les 6 + 2 sont toujours là et verts.

## Interprétation retenue (à valider par Alexis)

Le ticket dit « phase Bilan terminée et session enregistrée ». Le minuteur passe
automatiquement à la phase Bilan (dernière des 5) ; c'est pendant cette phase que le bilan est
écrit et enregistré. La récompense s'affiche donc quand la session est enregistrée **et** que
le minuteur a atteint la phase Bilan. Un enregistrement plus tôt (bloc interrompu) enregistre
la session comme avant, sans animation : rien n'est bloqué, rien n'est perdu.
Si Alexis préfère une récompense à **chaque** enregistrement, c'est une ligne à changer dans
`SessionView.swift` (`blocTermine: true`).

## Choix de conception

- La mascotte est la même vue que dans l'onglet Session (`CatMascotView`, taille 84), agrandie
  1,5 fois pour la fête : le dessin kawaii v3 reste identique, rien n'est redessiné.
- Aucun émoji (règle du design de Claudia) : croquettes et chat sont dessinés en SwiftUI.
- L'animation ne dure qu'une fois (~1,3 s) et se termine : elle ne tourne pas en boucle, donc
  elle ne bloque ni la lecture ni les tests UI.
- Fermeture possible par le bouton, par un clic sur le fond, et par Échap sur Mac.
- Un argument de lancement `UITEST_RECOMPENSE` affiche la récompense au démarrage : il sert
  uniquement au test UI, qui n'a pas à attendre 45 minutes. Sans cet argument, rien ne change.

## Limites connues

- Le réglage désactive l'animation ; le bouton « Enregistrer » et le message « Session
  enregistrée » existants restent inchangés.
- Pas de retour haptique ni sonore (l'app n'en utilise pas ailleurs).
- Le test UI dépend de l'argument `UITEST_RECOMPENSE` : c'est un point d'entrée de test, pas
  un chemin utilisateur.
