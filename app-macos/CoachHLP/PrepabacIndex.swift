import Foundation

/// Une fiche numérotée du Sommaire du Prépabac HLP Terminale — Cours & entraînement (Hatier).
/// Ne stocke que les titres et numéros de pages du sommaire (aucun texte de cours protégé).
struct PrepabacFiche: Identifiable, Codable, Equatable, Hashable {
    var numero: Int
    var titre: String
    var page: Int
    var estOeuvreCle: Bool = false
    var motsCles: [String] = []

    var id: Int { numero }

    var labelCourt: String {
        "Fiche \(numero) (p. \(page))"
    }

    var labelComplet: String {
        let prefix = estOeuvreCle ? "Fiche \(numero) · Œuvre clé — " : "Fiche \(numero) — "
        return "\(prefix)\(titre) (p. \(page))"
    }
}

/// Un chapitre du Sommaire du Prépabac HLP Terminale (Hatier), aligné sur les 6 thèmes officiels.
struct PrepabacChapter: Identifiable, Codable, Equatable {
    var numero: Int
    var partie: String
    /// Intitulé canonique aligné sur `THEMES` (Models.swift).
    var theme: String
    /// Intitulé exact imprimé dans le sommaire du livre.
    var titreLivre: String
    var fiches: [PrepabacFiche]
    var pageMemoVisuel: Int
    var pageExercicesSujets: Int
    var pageCorriges: Int
    var motsClesTheme: [String]

    var id: Int { numero }

    var oeuvreCle: PrepabacFiche? {
        fiches.first(where: \.estOeuvreCle)
    }

    var rangeExercicesLabel: String {
        "p. \(pageExercicesSujets)–\(pageCorriges - 1)"
    }
}

/// Recommandation précise de pages du Prépabac Hatier (HLP ou Philosophie) pour un Atelier ou une question Coach (#66 / #72).
struct PrepabacRecommendation: Equatable {
    var subject: BacSubject = .hlp
    var chapter: PrepabacChapter
    var methodeFiche: PrepabacFiche
    var topFiches: [PrepabacFiche]
    var pageMemoVisuel: Int
    var pageExercicesSujets: Int
    var pageCorriges: Int

    /// Liste compacte de puces « page + intitulé » prête pour l'UI de l'Atelier.
    var quickPills: [(label: String, pageLabel: String, suggestedSource: String)] {
        let bookPrefix = subject == .philo ? "Prépabac Philo Hatier" : "Prépabac HLP Hatier"
        var items: [(String, String, String)] = [
            (
                "Méthode · \(methodeFiche.titre)",
                "p. \(methodeFiche.page)",
                "\(bookPrefix) — Méthode : \(methodeFiche.titre) (p. \(methodeFiche.page))"
            ),
            (
                "Mémo visuel · Ch. \(chapter.numero)",
                "p. \(pageMemoVisuel)",
                "\(bookPrefix) — Ch. \(chapter.numero) \(chapter.titreLivre) · Mémo visuel (p. \(pageMemoVisuel))"
            )
        ]
        for fiche in topFiches.prefix(2) {
            items.append((
                fiche.estOeuvreCle ? "Œuvre clé · Fiche \(fiche.numero)" : "Fiche \(fiche.numero) · \(fiche.titre)",
                "p. \(fiche.page)",
                "\(bookPrefix) — Ch. \(chapter.numero) \(fiche.labelComplet)"
            ))
        }
        if subject == .philo {
            items.append((
                "Repères du programme",
                "p. 310",
                "\(bookPrefix) — Les repères du programme (p. 310)"
            ))
        }
        items.append((
            "Sujets & corrigés · Ch. \(chapter.numero)",
            "p. \(pageExercicesSujets) / p. \(pageCorriges)",
            "\(bookPrefix) — Ch. \(chapter.numero) Sujets & corrigés (p. \(pageExercicesSujets), p. \(pageCorriges))"
        ))
        return items
    }

    /// Phrase chaleureuse et précise invitant Claudia à photographier exactement les bonnes pages.
    var atelierPromptText: String {
        let bookLabel = subject == .philo ? "Prépabac Philosophie (Hatier)" : "Prépabac HLP (Hatier)"
        let fichesText = topFiches.prefix(2).map { "« \($0.titre) » (Fiche \($0.numero), p. \($0.page))" }.joined(separator: " ou ")
        let extraPhilo = subject == .philo ? " · Repères du programme p. 310" : ""
        let methodeLine = subject == .philo
            ? "\(methodeFiche.titre) (p. \(methodeFiche.page)) · Méthode générale p. 306 / p. 308"
            : "\(methodeFiche.titre) (Fiche \(methodeFiche.numero), p. \(methodeFiche.page))"
        return """
        Dans ton \(bookLabel), voici les pages exactes pour cet atelier (Ch. \(chapter.numero) — \(chapter.titreLivre)) :
        • Méthode : \(methodeLine)
        • Cours & repères : \(fichesText) · Mémo visuel p. \(pageMemoVisuel)\(extraPhilo)
        • Entraînement : Exercices & sujets p. \(pageExercicesSujets) (et Corrigés p. \(pageCorriges) — si tu en photographies un, je le garde caché jusqu'à la phase 4 !).
        Photographie 1 à 4 de ces pages pour que je structure ton atelier directement dessus.
        """
    }
}

/// Index complet et exact du Sommaire du « Prépabac HLP Terminale générale — Cours & entraînement (Hatier) » (#66).
enum PrepabacIndex {
    static let bookTitle = "Prépabac HLP Terminale — Cours & entraînement (Hatier)"

    static let ficheMethodeInterpretation = PrepabacFiche(
        numero: 35,
        titre: "Traiter une question d'interprétation",
        page: 188,
        motsCles: ["interprétation", "interpretation", "question d'interprétation", "texte", "procédé", "paraphrase", "analyse"]
    )

    static let ficheMethodeEssai = PrepabacFiche(
        numero: 36,
        titre: "Traiter un essai",
        page: 190,
        motsCles: ["essai", "problématique", "problematique", "plan", "transition", "conclusion", "argument", "exemple"]
    )

    static let methodesBac: [PrepabacFiche] = [
        ficheMethodeInterpretation,
        ficheMethodeEssai
    ]

    static let chapters: [PrepabacChapter] = [
        // Chapitre 1 — La recherche de soi
        PrepabacChapter(
            numero: 1,
            partie: "La recherche de soi",
            theme: "Éducation, transmission et émancipation",
            titreLivre: "Éducation, transmission, émancipation",
            fiches: [
                PrepabacFiche(numero: 1, titre: "Éduquer, est-ce éveiller ou transmettre ?", page: 10,
                              motsCles: ["éduquer", "éveiller", "transmettre", "transmission", "contrainte", "interdit", "autorité", "adhésion", "durkheim"]),
                PrepabacFiche(numero: 2, titre: "Comment la littérature rend-elle compte du rôle fondateur de l'école ?", page: 12,
                              motsCles: ["école", "ecole", "littérature", "lecture", "apprendre", "plaisir", "professeur", "maître", "ernaux", "agoult"]),
                PrepabacFiche(numero: 3, titre: "Comment les récits d'apprentissage éclairent-ils la construction de l'individu ?", page: 14,
                              motsCles: ["apprentissage", "récit", "construction", "individu", "roman", "enfant", "liberté", "duras", "grandir"]),
                PrepabacFiche(numero: 4, titre: "Quel est le but de l'éducation ?", page: 16,
                              motsCles: ["but", "émancipation", "emancipation", "liberté", "libération", "autonomie", "condorcet", "voltaire", "kant", "rousseau"]),
                PrepabacFiche(numero: 5, titre: "John Stuart Mill, L'Asservissement des femmes", page: 18, estOeuvreCle: true,
                              motsCles: ["mill", "john stuart mill", "asservissement", "femmes", "égalité", "éducation féminine", "voltaire", "sophronie"])
            ],
            pageMemoVisuel: 20,
            pageExercicesSujets: 22,
            pageCorriges: 29,
            motsClesTheme: ["éducation", "education", "transmission", "émancipation", "emancipation", "école", "apprendre", "éduquer", "mill", "condorcet", "durkheim", "ernaux", "voltaire", "duras"]
        ),

        // Chapitre 2 — La recherche de soi
        PrepabacChapter(
            numero: 2,
            partie: "La recherche de soi",
            theme: "Les expressions de la sensibilité",
            titreLivre: "Les expressions de la sensibilité",
            fiches: [
                PrepabacFiche(numero: 6, titre: "Comment est née l'expression de la sensibilité individuelle ?", page: 38,
                              motsCles: ["sensibilité", "sensibilite", "individuelle", "romantisme", "nature", "rousseau", "noailles", "camus"]),
                PrepabacFiche(numero: 7, titre: "Comment écrire l'intime ?", page: 40,
                              motsCles: ["intime", "écrire", "journal", "lettre", "confession", "amour", "sentiment"]),
                PrepabacFiche(numero: 8, titre: "Nos sentiments sont-ils partageables ?", page: 42,
                              motsCles: ["sentiments", "partageables", "pitié", "pitie", "empathie", "compassion", "autrui", "condorcet", "éduquer à la sensibilité"]),
                PrepabacFiche(numero: 9, titre: "En quoi consiste l'émotion esthétique ?", page: 44,
                              motsCles: ["émotion", "emotion", "esthétique", "esthetique", "art", "beau", "passion", "catharsis", "consolateur", "hegel", "nature"]),
                PrepabacFiche(numero: 10, titre: "Comment la modernité transforme-t-elle la sensibilité des écrivains ?", page: 46,
                              motsCles: ["modernité", "écrivains", "poésie", "baudelaire", "spleen", "sensation"]),
                PrepabacFiche(numero: 11, titre: "Virginia Woolf, Les Vagues", page: 48, estOeuvreCle: true,
                              motsCles: ["woolf", "virginia woolf", "les vagues", "monologue intérieur", "flux de conscience"])
            ],
            pageMemoVisuel: 50,
            pageExercicesSujets: 52,
            pageCorriges: 59,
            motsClesTheme: ["sensibilité", "sensibilite", "sentiment", "émotion", "emotion", "intime", "pitié", "esthétique", "woolf", "hegel", "camus", "noailles"]
        ),

        // Chapitre 3 — La recherche de soi
        PrepabacChapter(
            numero: 3,
            partie: "La recherche de soi",
            theme: "Les métamorphoses du moi",
            titreLivre: "Les métamorphoses du moi",
            fiches: [
                PrepabacFiche(numero: 12, titre: "Qu'est-ce le moi ?", page: 68,
                              motsCles: ["moi", "identité", "identite", "conscience", "sujet", "alain", "descartes", "hume", "pièce unique", "même", "âges"]),
                PrepabacFiche(numero: 13, titre: "Comment faire le récit de soi-même ?", page: 70,
                              motsCles: ["récit de soi", "autobiographie", "mémoires", "beauvoir", "rousseau", "lire", "connaissance de soi", "alphabet"]),
                PrepabacFiche(numero: 14, titre: "Comment l'expérience du monde façonne-t-elle le moi, en littérature ?", page: 72,
                              motsCles: ["expérience", "monde", "façonne", "métamorphose", "passage", "enfance", "adulte", "beauvoir"]),
                PrepabacFiche(numero: 15, titre: "Suis-je étranger à moi-même ?", page: 74,
                              motsCles: ["étranger", "etranger", "inconscient", "paraissons", "masque", "nietzsche", "aurore", "autre chose", "perdre"]),
                PrepabacFiche(numero: 16, titre: "Que révèle la littérature des troubles du moi ?", page: 76,
                              motsCles: ["troubles", "double", "narcisse", "albert-birot", "complexité", "complexite", "déchirement"]),
                PrepabacFiche(numero: 17, titre: "Sigmund Freud, Sur le rêve", page: 78, estOeuvreCle: true,
                              motsCles: ["freud", "sigmund freud", "rêve", "reve", "inconscient", "psychanalyse"])
            ],
            pageMemoVisuel: 80,
            pageExercicesSujets: 82,
            pageCorriges: 90,
            motsClesTheme: ["métamorphoses", "metamorphoses", "moi", "identité", "connaissance de soi", "autobiographie", "inconscient", "freud", "nietzsche", "alain", "beauvoir", "narcisse"]
        ),

        // Chapitre 4 — L'humanité en question
        PrepabacChapter(
            numero: 4,
            partie: "L'humanité en question",
            theme: "Création, continuités et ruptures",
            titreLivre: "Création, continuités, ruptures",
            fiches: [
                PrepabacFiche(numero: 18, titre: "Le progrès n'est-il qu'un mythe ?", page: 100,
                              motsCles: ["progrès", "progres", "mythe", "histoire", "science", "frankenstein", "shelley"]),
                PrepabacFiche(numero: 19, titre: "Qu'est-ce que la modernité en art ?", page: 102,
                              motsCles: ["modernité", "art", "avant-garde", "rupture", "continuité", "tradition", "création", "creation", "figer"]),
                PrepabacFiche(numero: 20, titre: "La rationalité est-elle dépassée ?", page: 104,
                              motsCles: ["rationalité", "raison", "surréalisme", "absurde", "crise", "rupture"]),
                PrepabacFiche(numero: 21, titre: "La littérature du XXe siècle : une littérature en crise ?", page: 106,
                              motsCles: ["xxe", "crise", "littérature", "rivière", "artaud", "marin", "ruptures", "histoires", "construire", "nouveau roman"]),
                PrepabacFiche(numero: 22, titre: "L'œuvre de Raymond Queneau", page: 108, estOeuvreCle: true,
                              motsCles: ["queneau", "raymond queneau", "oulipo", "langage", "jeu", "exercices de style"])
            ],
            pageMemoVisuel: 110,
            pageExercicesSujets: 112,
            pageCorriges: 120,
            motsClesTheme: ["création", "creation", "continuité", "rupture", "ruptures", "avant-garde", "modernité", "progrès", "queneau", "rivière", "artaud", "shelley", "marin"]
        ),

        // Chapitre 5 — L'humanité en question
        PrepabacChapter(
            numero: 5,
            partie: "L'humanité en question",
            theme: "Histoire et violence",
            titreLivre: "Histoire et violence",
            fiches: [
                PrepabacFiche(numero: 23, titre: "Toutes les violences sont-elles comparables ?", page: 128,
                              motsCles: ["violences", "comparables", "guerre", "pouvoir", "force", "weil", "russell", "histoire"]),
                PrepabacFiche(numero: 24, titre: "Comment la violence humaine questionne-t-elle la littérature ?", page: 130,
                              motsCles: ["violence", "littérature", "poème", "aragon", "diop", "mécanismes", "comprendre", "éclairent"]),
                PrepabacFiche(numero: 25, titre: "La violence est-elle irréductible ?", page: 132,
                              motsCles: ["irréductible", "guerre", "folie", "surmonter", "paix", "russell", "histoire"]),
                PrepabacFiche(numero: 26, titre: "Peut-on témoigner de l'inhumain ?", page: 134,
                              motsCles: ["témoigner", "temoigner", "inhumain", "humanité", "perdre son humanité", "victimes", "trace", "szymborska", "aragon", "camarades", "levi"]),
                PrepabacFiche(numero: 27, titre: "Où conduisent les révolutions ?", page: 136,
                              motsCles: ["révolutions", "revolution", "politique", "pouvoir", "oppression", "weil", "histoire"]),
                PrepabacFiche(numero: 28, titre: "Hannah Arendt, Du mensonge à la violence", page: 138, estOeuvreCle: true,
                              motsCles: ["arendt", "hannah arendt", "mensonge", "violence", "pouvoir", "totalitarisme", "mal"])
            ],
            pageMemoVisuel: 140,
            pageExercicesSujets: 142,
            pageCorriges: 150,
            motsClesTheme: ["histoire", "violence", "violences", "guerre", "inhumain", "humanité", "témoigner", "révolution", "arendt", "aragon", "szymborska", "russell", "diop", "weil"]
        ),

        // Chapitre 6 — L'humanité en question
        PrepabacChapter(
            numero: 6,
            partie: "L'humanité en question",
            theme: "L'humain et ses limites",
            titreLivre: "L'humain et ses limites",
            fiches: [
                PrepabacFiche(numero: 29, titre: "Notre monde devient-il inhabitable ?", page: 158,
                              motsCles: ["inhabitable", "écologie", "planète", "monde", "guerre", "crise", "danger"]),
                PrepabacFiche(numero: 30, titre: "Comment la littérature interroge-t-elle notre place dans la nature ?", page: 160,
                              motsCles: ["nature", "littérature", "animal", "vivant", "environnement"]),
                PrepabacFiche(numero: 31, titre: "Les machines sont-elles plus intelligentes que nous ?", page: 162,
                              motsCles: ["machines", "technique", "science", "intelligence", "ia", "barjavel", "ravage", "robot"]),
                PrepabacFiche(numero: 32, titre: "Comment la littérature réfléchit-elle au devenir de l'humanité ?", page: 164,
                              motsCles: ["devenir", "humanité", "dystopie", "société", "bien vivre", "popper", "martin du gard", "science-fiction"]),
                PrepabacFiche(numero: 33, titre: "L'humanité reste-t-elle à inventer ?", page: 166,
                              motsCles: ["inventer", "limites", "transhumanisme", "avenir", "monde sans guerre", "déshumanisante", "popper"]),
                PrepabacFiche(numero: 34, titre: "Aldous Huxley, Le Meilleur des mondes", page: 168, estOeuvreCle: true,
                              motsCles: ["huxley", "aldous huxley", "meilleur des mondes", "dystopie", "conditionnement", "science"])
            ],
            pageMemoVisuel: 170,
            pageExercicesSujets: 172,
            pageCorriges: 180,
            motsClesTheme: ["limites", "humain", "machine", "machines", "technique", "science", "nature", "dystopie", "transhumanisme", "huxley", "barjavel", "popper", "martin du gard"]
        )
    ]

    static func chapter(forTheme theme: String) -> PrepabacChapter {
        let lower = theme.lowercased()
        if let exact = chapters.first(where: { $0.theme.lowercased() == lower || $0.titreLivre.lowercased() == lower }) {
            return exact
        }
        return chapters.first(where: { c in
            c.motsClesTheme.contains { lower.contains($0) }
        }) ?? chapters[1]
    }

    static func methodeFiche(for skill: HLPSkill, exercisePart: AtelierExercisePart? = nil) -> PrepabacFiche {
        if let part = exercisePart {
            return part == .interpretation ? ficheMethodeInterpretation : ficheMethodeEssai
        }
        return skill == .interpretationFine ? ficheMethodeInterpretation : ficheMethodeEssai
    }

    /// Recommande les pages exactes du Prépabac Hatier pour un Atelier ciblé (#66).
    static func recommend(
        forTheme theme: String,
        skill: HLPSkill,
        exercisePart: AtelierExercisePart? = nil,
        questionText: String = ""
    ) -> PrepabacRecommendation {
        let ch = chapter(forTheme: theme)
        let meth = methodeFiche(for: skill, exercisePart: exercisePart)
        let lowerQ = questionText.lowercased()

        // Classe les fiches du chapitre selon les mots-clés présents dans l'énoncé / l'auteur.
        let scored: [(PrepabacFiche, Int)] = ch.fiches.map { fiche in
            var score = 0
            for kw in fiche.motsCles {
                if lowerQ.contains(kw) {
                    score += kw.count > 5 ? 3 : 2
                }
            }
            if fiche.estOeuvreCle { score += 1 }
            return (fiche, score)
        }
        .sorted { a, b in
            if a.1 != b.1 { return a.1 > b.1 }
            return a.0.numero < b.0.numero
        }

        let topFiches: [PrepabacFiche]
        if let best = scored.first, best.1 > 1 {
            topFiches = Array(scored.prefix(2).map(\.0))
        } else {
            // Repli propre : 1ère fiche de cours + Œuvre clé du chapitre
            var picks = [ch.fiches[0]]
            if let oc = ch.oeuvreCle, oc.numero != ch.fiches[0].numero {
                picks.append(oc)
            } else if ch.fiches.count > 1 {
                picks.append(ch.fiches[1])
            }
            topFiches = picks
        }

        return PrepabacRecommendation(
            chapter: ch,
            methodeFiche: meth,
            topFiches: topFiches,
            pageMemoVisuel: ch.pageMemoVisuel,
            pageExercicesSujets: ch.pageExercicesSujets,
            pageCorriges: ch.pageCorriges
        )
    }

    /// Renvoie un bloc compact des pages exactes du Prépabac Hatier à injecter dans le Coach
    /// UNIQUEMENT lorsque le message porte sur un thème HLP, un auteur clé, une méthode bac ou le Prépabac
    /// (ne pollue jamais les petits échanges conversationnels courts).
    static func contextForCoachMessage(_ message: String, currentTheme: String) -> String? {
        let lower = message.lowercased()

        let asksPrepabac = lower.contains("prépabac") || lower.contains("prepabac") || lower.contains("manuel") || lower.contains("hatier")
        let asksInterp = lower.contains("interprétation") || lower.contains("interpretation")
        let asksEssai = lower.contains("essai") || lower.contains("problématique") || lower.contains("problematique") || lower.contains("plan")

        // Cherche quel chapitre correspond le mieux au message.
        var bestChapter: PrepabacChapter?
        var bestScore = 0
        for ch in chapters {
            var score = 0
            for kw in ch.motsClesTheme where lower.contains(kw) {
                score += 2
            }
            for f in ch.fiches {
                for kw in f.motsCles where kw.count >= 4 && lower.contains(kw) {
                    score += 3
                }
            }
            if score > bestScore {
                bestScore = score
                bestChapter = ch
            }
        }

        // Si le message ne mentionne ni Prépabac, ni méthode bac, ni aucun chapitre/auteur du programme → nil.
        guard asksPrepabac || asksInterp || asksEssai || bestScore >= 2 else {
            return nil
        }

        let targetChapter = bestChapter ?? chapter(forTheme: currentTheme)
        let rec = recommend(
            forTheme: targetChapter.theme,
            skill: asksInterp ? .interpretationFine : .problematisation,
            exercisePart: asksInterp ? .interpretation : (asksEssai ? .essai : nil),
            questionText: message
        )

        let fichesLines = targetChapter.fiches.map { "  - \($0.labelComplet)" }.joined(separator: "\n")
        return """
        [Sommaire exact — \(bookTitle)]
        Chapitre \(targetChapter.numero) (« \(targetChapter.titreLivre) », \(targetChapter.partie)) :
        \(fichesLines)
          - Mémo visuel (carte mentale) : p. \(targetChapter.pageMemoVisuel)
          - Exercices & sujets : p. \(targetChapter.pageExercicesSujets) · Corrigés expliqués : p. \(targetChapter.pageCorriges)
        Méthodes du bac :
          - Fiche 35 : Traiter une question d'interprétation (p. 188)
          - Fiche 36 : Traiter un essai (p. 190)
        Conseil prioritaire pour cette question : oriente Claudia vers \(rec.topFiches.map(\.labelCourt).joined(separator: ", ")), le Mémo visuel p. \(rec.pageMemoVisuel), ou la \(rec.methodeFiche.labelCourt), et invite-la à photographier ces pages (`📎`). Ne révèle jamais un corrigé s'il est photographié avant qu'elle ait essayé.
        """
    }
}
