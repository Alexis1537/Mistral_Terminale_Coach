# Coach HLP et Philo — Terminale

Application native **macOS (SwiftUI)** — accompagnée d'une version web autonome — pour préparer la **Spécialité HLP** (Humanités, Littérature et Philosophie, coeff. 16) et la **Philosophie Tronc commun** (coeff. 8) au baccalauréat général en blocs guidés de 45 minutes, avec un objectif clair : **progresser vers 15/20** (et viser l'excellence **16–19/20**) en travaillant la méthode — sans jamais rédiger à la place de l'élève.

Propulsée 100 % par les modèles **Mistral AI** :
- **Mistral Large 4** (`mistral-large-4-0`) pour le coaching, la vérification factuelle stricte, le déchiffrage Vision des annotations manuscrites et la détection dédiée de la note `/20`.
- **Mistral OCR 4.1** (`mistral-ocr-latest`) pour l'extraction fidèle des copies manuscrites multi-pages et des pages de manuels / Prépabac.
- **Voxtral Mini TTS 3** (`voxtral-mini-tts-3-0`, voix native française `fr_marie_neutral`) en flux HTTP/2 MP3 décodé sans coupure dans `AVAudioEngine` + reconnaissance vocale pour un mode conversation mains libres.

---

## Fonctionnalités clés (`v1.0.1`)

- **Bascule Mode HLP / Mode Philo** : deux environnements strictement isolés (prompt système officiel BO / éduscol, fils de discussion, notes, observations longitudinales, ateliers et sommaires Prépabac propres à chaque matière), reliés par un radar partagé de 6 compétences méthodologiques transversales (*Problématisation*, *Interprétation / Explication*, *Profondeur d'argumentation*, *Lien exemple → thèse*, *Transitions*, *Conclusion*).
- **Analyse de copies corrigées (photo / PDF)** :
  - Extraction OCR + déchiffrage Vision parallèle des marges du professeur + lecteur de note dédié sur tout le tiers supérieur de chaque page (indépendant de l'ordre des photos).
  - **Vérification factuelle stricte** : tolérance sur la forme, zéro tolérance sur les erreurs factuelles manifestes (auteurs, œuvres, siècles, thèses), signalées dans un encadré corail dédié.
  - **Mise en page éditoriale structurée** : pastilles de sections colorées (*Ce qui fonctionne déjà bien*, *Annotations clés*, *Pourquoi tu as eu X/20 plutôt que 15/20* + encadré doré *Cap excellence · 16–19/20*, *Priorité n° 1 pour atteindre 15/20*), bouton 1-clic vers un Atelier ciblé et cartes d'approfondissement cliquables.
- **Atelier guidé de 45 minutes (4 étapes)** : *Préparer* (défi ciblé + annale officielle 2021–2026 + pages Prépabac recommandées) → *Réfléchir avec le Coach* → *Rédiger* (clavier ou photo de brouillon papier) → *Corriger & progresser* (note indicative séparée des notes officielles du lycée, micro-exercice et ancre mémorielle).
- **Repères Prépabac Hatier intégrés** : indexation structurée des sommaires officiels (*Prépabac HLP Terminale* — 6 chapitres, 36 fiches ; *Prépabac Philosophie Terminale* — 17 notions, 51 fiches, 20 fiches de *La Liste des Méthodes* ; aucun texte de cours protégé embarqué).
- **Mises à jour automatiques Sparkle 2** : application signée **Developer ID**, notarisée par Apple, vérifiée par Gatekeeper et distribuée avec un flux `appcast.xml` signé EdDSA.

---

## Installation (macOS 14+)

1. Télécharger la dernière archive **`CoachHLP-1.0.1.zip`** depuis la page [GitHub Releases](https://github.com/Alexis1537/Mistral_Terminale_Coach/releases/latest).
2. Décompresser l'archive et glisser **`CoachHLP.app`** (affiché *Coach HLP et Philo*) dans `/Applications`.
3. Au premier lancement, renseigner sa clé API Mistral dans **Réglages** (stockée localement dans le coffre chiffré AES-256-GCM / Trousseau macOS).
4. Les mises à jour ultérieures se font directement dans l'application via **Réglages → Vérifier les mises à jour**.

---

## Développement local & tests

```bash
git clone https://github.com/Alexis1537/Mistral_Terminale_Coach.git "Mistral HLP Coach"
cd "Mistral HLP Coach"

# Vérification statique (syntaxe Swift, cohérence pbxproj, absence de secrets)
python3 scripts/check_static.py

# Suite complète de tests unitaires macOS (132 tests)
xcodebuild -project app-macos/CoachHLP.xcodeproj -scheme CoachHLP \
  -destination 'platform=macOS' -only-testing:CoachHLPTests test
```

Pour lancer dans Xcode : ouvrir [`app-macos/CoachHLP.xcodeproj`](app-macos/CoachHLP.xcodeproj) et cliquer sur **▶**.
Pour régénérer le projet Xcode après ajout/suppression de fichiers Swift : `python3 scripts/gen_pbxproj.py`.
Pour signer, notariser et générer une nouvelle release Sparkle 2 : `./scripts/release_macos.sh <version> <build>`.

---

## Structure du dépôt

- `app-macos/` — Application native **Swift / SwiftUI** (sources, tests unitaires `CoachHLPTests`, tests UI `CoachHLPUITests`, [`app-macos/README.md`](app-macos/README.md) et [`app-macos/SPECIFICATION.md`](app-macos/SPECIFICATION.md)).
- `scripts/` — Outillage de build et de release (`gen_pbxproj.py`, `check_static.py`, `release_macos.sh`).
- `index.html` & `PROMPT_SYSTEME.md` — Prototype web hors-ligne historique (copier-coller manuel vers Le Chat, sans clé API).
- `HANDOFF.md` — Journal technique des évolutions et décisions d'architecture.

---

## Confidentialité & sécurité

- **Dépôt public, zéro donnée personnelle** : aucune copie d'élève, aucune note personnelle, aucun secret ni aucune clé API n'est jamais stocké dans ce dépôt.
- **Stockage 100 % local** : l'historique des échanges, les notes, les extraits de manuels, les noms de professeurs et le profil de progression restent uniquement sur le Mac de l'élève (`UserDefaults` + coffre local chiffré `AES-256-GCM` / Trousseau macOS pour la clé API).
- **Appels réseau strictement limités** : seuls les échanges envoyés volontairement au Coach, à l'OCR/Vision ou à la synthèse vocale transitent directement vers `api.mistral.ai` (et, hors copies jointes, une vérification documentaire ponctuelle sur les sites officiels `education.gouv.fr` / `eduscol.education.gouv.fr`).

---

## Structure d'un bloc de 45 minutes

| Phase | Durée | Activité |
|---|---|---|
| Mise en route | 5 min | Objectif du bloc en une phrase + compétence ciblée |
| Lecture active | 10 min | Analyser les termes, dégager la tension et formuler la problématique |
| Production | 20 min | Construire le plan ou rédiger 2–3 paragraphes ; le coach guide sans rédiger |
| Auto-évaluation | 7 min | Comparer aux critères du bac (objectif 15/20) : points forts et corrections |
| Bilan | 3 min | Ancrer le réflexe méthodologique retenu dans le carnet de bord |

Rythme conseillé : 3 blocs de 45 min par semaine (en alternant Spécialité HLP et Philosophie Tronc commun).
