WAITING: revue de la PR (brouillon)

# STATUS — F11 : onboarding première ouverture (issue GitHub #13)

Branche : `vibe/f11-onboarding-600e3a` — PR **brouillon** vers `main`.

## État : travail terminé, en attente de revue

- `WAITING: revue de la PR (brouillon)`

## Ce qui a été fait (TDD)

1. **Tests d'abord (rouges)** : `StoreTests` ajouté à `app-macos/CoachHLPTests/CoachHLPTests.swift` —
   3 tests sur l'état « premier lancement » (`needsOnboarding`), le choix du planning et la
   persistance du flag après relance. Phase rouge confirmée par compilation (l'API n'existait pas).
2. **Code (verts)** :
   - `Store.swift` : propriété persistée `hasCompletedOnboarding` (clé `coachHLP.hasCompletedOnboarding`),
     état calculé `needsOnboarding` (planning vide + flag non posé), méthode `completeOnboarding()`
     (pose le flag et le persiste), injection du domaine `UserDefaults` pour les tests.
   - `CoachHLPApp.swift` : `ContentView` reçoit `ongletInitial` calculé depuis le store —
     Planning si aucun planning enregistré, Session sinon (macOS : la sélection ; iOS : la pile de navigation).
   - `PlanningView.swift` : le bouton « Enregistrer » du jour appelle `store.completeOnboarding()`.
   - `CoachHLPUITests.swift` : les deux tests existants lancent l'app avec
     `-uitest-onboarding-done` (état « onboarding fait », comme avant) ; un troisième test vérifie
     que le premier lancement ouvre bien le Planning.

## Critères d'acceptation (issue #13) → preuves

| Critère | Preuve | Résultat |
|---|---|---|
| Aucun planning enregistré → l'onglet Planning s'ouvre | `StoreTests/testPremierLancementSansPlanningProposeOnboarding` + test d'interface `testLOnboardingProposeLePlanningAuPremierLancement` | VERT |
| Planning déjà enregistré → on arrive sur Session | `StoreTests/testUnPlanningDejaEnregistreNeProposePasOnboarding` | VERT |
| Planning défini pendant l'onboarding → plus de proposition | `StoreTests/testLeChoixDuPlanningPersisteApresUneRelance` | VERT |

Commandes de vérification passées sur ce Mac (M5) :

```
nice -n 10 xcodebuild test -project app-macos/CoachHLP.xcodeproj -scheme CoachHLP -destination 'platform=macOS' -derivedDataPath ~/Developer/.cache/DerivedData/CoachHLP-local-f11   # 9/9 verts
nice -n 10 xcodebuild test -project app-macos/CoachHLP.xcodeproj -scheme CoachHLP -destination 'platform=iOS Simulator,name=iPhone 15' -derivedDataPath ~/Developer/.cache/DerivedData/CoachHLP-local-f11   # 11/11 verts (2 UI + 9 unitaires)
nice -n 10 xcodebuild build -project app-macos/CoachHLP.xcodeproj -scheme CoachHLP -destination 'platform=macOS' -derivedDataPath ~/Developer/.cache/DerivedData/CoachHLP-local-f11   # BUILD SUCCEEDED
nice -n 10 xcodebuild build -project app-macos/CoachHLP.xcodeproj -scheme CoachHLP -destination 'platform=iOS Simulator,name=iPhone 15' -derivedDataPath ~/Developer/.cache/DerivedData/CoachHLP-local-f11   # BUILD SUCCEEDED
```

## Aucun test affaibli

Les 6 tests existants (`CoachHLPTests`) sont inchangés. Les 2 tests d'interface existants gardent
toutes leurs assertions ; ils reçoivent seulement l'argument de lancement `-uitest-onboarding-done`
pour se placer dans l'état « onboarding fait » (l'app ouvre désormais le Planning au premier
lancement quand aucun planning n'est enregistré — comportement nouveau voulu par F11).
