import SwiftUI

struct MethodeView: View {
    @Environment(AppStore.self) var store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                CatMascotView(size: 60)
                Text("Méthode").displayFont(19, .bold)
            }
            .card()

            VStack(alignment: .leading, spacing: 10) {
                Text("Le bloc de 45 minutes").font(.system(size: 17, weight: .bold))
                ForEach(Phase.allCases) { phase in
                    HStack(alignment: .top, spacing: 10) {
                        Text(phase.nom)
                            .fontWeight(.semibold)
                            .frame(width: 120, alignment: .leading)
                        Text("\(phase.duree / 60) min")
                            .foregroundColor(AppTheme.muted)
                            .frame(width: 60, alignment: .leading)
                        Text(phase.desc)
                            .font(.footnote)
                            .foregroundColor(AppTheme.muted)
                    }
                    .padding(.vertical, 4)
                    Divider()
                }
            }
            .card()

            VStack(alignment: .leading, spacing: 8) {
                Text("Ce qui fait passer de 10 à 14-15/20").font(.system(size: 17, weight: .bold))
                ForEach(Array(CHECKLIST_ITEMS.enumerated()), id: \.offset) { index, item in
                    Toggle(isOn: Binding(
                        get: { index < store.checklist.count ? store.checklist[index] : false },
                        set: { newValue in
                            if index < store.checklist.count {
                                store.checklist[index] = newValue
                            } else {
                                store.checklist.append(newValue)
                            }
                            store.saveChecklist()
                        }
                    )) {
                        Text(item).font(.subheadline)
                    }
                    #if os(macOS)
                    .toggleStyle(.checkbox)
                    .tint(AppTheme.ok)
                    #else
                    .toggleStyle(.switch)
                    .tint(AppTheme.ok)
                    #endif
                }
            }
            .card()

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    SubjectBadgePill(subject: .hlp)
                    Text("Grille officielle d'évaluation — Spécialité HLP (coeff. 16 · 4 h)").font(.system(size: 17, weight: .bold))
                }
                Text("Interprétation (10 pts) : comprendre et élucider le sens du texte (ses éléments significatifs) ; réponse précise à la question posée, justifiée par le texte ; organisation claire (intro qui articule la question au texte, développement progressif, conclusion qui répond).")
                    .font(.footnote)
                Text("Essai / question de réflexion (10 pts) : prise de position personnelle ; thèse défendue et argumentée ; appui sur le texte + illustrations ; organisation claire et progressive, conclusion avec réponse précise et enjeux.")
                    .font(.footnote)
                Text("Valorisé : précision de la lecture et de la langue · citations pertinentes et analysées · jamais de paraphrase : identifier les procédés (figures, vocabulaire, effets de langue, connecteurs logiques, modalisation, temps) au service du sens ; en philosophie, enchaînement logique des arguments, sens des termes, analyse conceptuelle.")
                    .font(.footnote)
                    .foregroundColor(AppTheme.muted)
            }
            .card()

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    SubjectBadgePill(subject: .philo)
                    Text("Grille officielle — Philosophie Tronc commun (coeff. 8 · 4 h)").font(.system(size: 17, weight: .bold))
                }
                Text("1 sujet au choix parmi 3 (noté sur 20) : 2 sujets de dissertation OU 1 explication de texte philosophique, portant sur les 17 notions du programme (BO spécial n° 8, NOR MENE1921238A).")
                    .font(.footnote)
                Text("Dissertation (Prépabac Philo p. 306) : analyser chaque terme et présupposé du sujet ; dégager un vrai problème philosophique (tension/paradoxe) ; bâtir un plan progressif en 3 temps (thèse → limite / objection → dépassement) relié par des transitions explicites et étayé par des auteurs et exemples analysés.")
                    .font(.footnote)
                Text("Explication de texte (Prépabac Philo p. 308) : dégager thème, thèse, problème et étapes argumentatives ; expliquer linéairement ou par mouvements la logique interne du texte, sans jamais paraphraser ni plaquer un cours extérieur.")
                    .font(.footnote)
                Text("Repères du programme (Prépabac Philo p. 310) : mobiliser des distinctions conceptuelles précises (absolu/relatif, légal/légitime, en acte/en puissance, persuader/convaincre, cause/fin, croire/savoir…) pour faire progresser la réflexion.")
                    .font(.footnote)
                    .foregroundColor(AppTheme.muted)
            }
            .card()

            VStack(alignment: .leading, spacing: 8) {
                Text("Règles avec l'IA").font(.system(size: 17, weight: .bold))
                Text("• Le coach est une IA : il questionne, vérifie, corrige — il ne rédige jamais à ta place.")
                Text("• Prompt système à épingler dans Le Chat : voir PROMPT_SYSTEME.md.")
                Text("• Rythme conseillé : 3 blocs de 45 min par semaine (lundi dissertation, mercredi commentaire, vendredi quiz).")
            }
            .font(.subheadline)
            .card()
        }
    }
}
