import Foundation

/// Matière active dans Coach HLP et Philo (v1.3.0, #72) :
/// - `.hlp` : Spécialité Humanités, Littérature et Philosophie (coeff. 16, 4 h — Interprétation + Essai)
/// - `.philo` : Philosophie Tronc commun voie générale (coeff. 8, 4 h — Dissertation ou Explication de texte)
enum BacSubject: String, Codable, CaseIterable, Identifiable, Hashable {
    case hlp
    case philo

    var id: String { rawValue }

    var modeLabel: String {
        switch self {
        case .hlp: return "Mode HLP"
        case .philo: return "Mode Philo"
        }
    }

    var shortBadge: String {
        switch self {
        case .hlp: return "HLP"
        case .philo: return "Philo"
        }
    }

    var fullTitle: String {
        switch self {
        case .hlp: return "Spécialité HLP"
        case .philo: return "Philosophie (Tronc commun)"
        }
    }

    var coefficient: Int {
        switch self {
        case .hlp: return 16
        case .philo: return 8
        }
    }

    var icon: String {
        switch self {
        case .hlp: return "books.vertical.fill"
        case .philo: return "brain.head.profile"
        }
    }

    var examSummary: String {
        switch self {
        case .hlp: return "Écrit 4 h · Coeff. 16 · Question d'interprétation (10 pts) + Essai (10 pts)"
        case .philo: return "Écrit 4 h · Coeff. 8 · 1 sujet au choix : Dissertation ou Explication de texte (20 pts)"
        }
    }

    var defaultPrepabacTitle: String {
        switch self {
        case .hlp: return "Prépabac HLP Terminale — Cours & entraînement (Hatier)"
        case .philo: return "Prépabac Philosophie Terminale — Cours & entraînement (Hatier)"
        }
    }
}

/// Les 17 notions officielles du programme de Philosophie — Terminale voie générale (BO spécial n° 8, 25 juillet 2019, MENE1921238A).
let NOTIONS_PHILO: [String] = [
    "L'art",
    "Le bonheur",
    "La conscience",
    "Le devoir",
    "L'État",
    "L'inconscient",
    "La justice",
    "Le langage",
    "La liberté",
    "La nature",
    "La raison",
    "La religion",
    "La science",
    "La technique",
    "Le temps",
    "Le travail",
    "La vérité"
]

/// Une fiche méthode de « La liste des méthodes » du Prépabac Philosophie Terminale (Hatier) (#72).
struct PrepabacPhiloMethod: Identifiable, Codable, Equatable, Hashable {
    enum Category: String, Codable, CaseIterable {
        case outilsBac = "Les outils du bac"
        case dissertation = "La dissertation"
        case explication = "L'explication de texte"
    }

    var titre: String
    var page: Int
    var category: Category
    var skills: [HLPSkill]

    var id: String { "\(category.rawValue)-\(page)" }

    var labelCourt: String {
        "p. \(page)"
    }

    var labelComplet: String {
        "\(titre) (p. \(page))"
    }
}

/// Index complet et exact du Sommaire du « Prépabac Philosophie Terminale — Cours & entraînement (Hatier) » (#72) :
/// 17 chapitres (17 notions officielles), 51 fiches de cours, 17 mémos visuels, 17 blocs Exercices/Sujets & Corrigés,
/// et les 20 fiches de « La liste des méthodes » (p. 21 à p. 310).
/// Ne stocke que les titres et numéros de pages du sommaire (aucun texte de cours protégé).
enum PrepabacPhiloIndex {
    static let bookTitle = "Prépabac Philosophie Terminale — Cours & entraînement (Hatier)"

    static var outilsBac: [PrepabacPhiloMethod] {
        methodes.filter { $0.category == .outilsBac }
    }

    static var methodesDissertation: [PrepabacPhiloMethod] {
        methodes.filter { $0.category == .dissertation }
    }

    static var methodesExplication: [PrepabacPhiloMethod] {
        methodes.filter { $0.category == .explication }
    }

    static let methodes: [PrepabacPhiloMethod] = [
        // Les outils du bac
        PrepabacPhiloMethod(titre: "La dissertation : la méthode générale", page: 306, category: .outilsBac, skills: [.problematisation, .profondeurArgumentation]),
        PrepabacPhiloMethod(titre: "L'explication de texte : la méthode générale", page: 308, category: .outilsBac, skills: [.interpretationFine]),
        PrepabacPhiloMethod(titre: "Les repères du programme", page: 310, category: .outilsBac, skills: [.profondeurArgumentation, .problematisation]),

        // La dissertation (10 fiches)
        PrepabacPhiloMethod(titre: "Analyser les termes d'un sujet de dissertation", page: 21, category: .dissertation, skills: [.problematisation]),
        PrepabacPhiloMethod(titre: "Dégager la problématique et les enjeux d'un sujet de dissertation", page: 74, category: .dissertation, skills: [.problematisation]),
        PrepabacPhiloMethod(titre: "Mobiliser des références philosophiques", page: 109, category: .dissertation, skills: [.lienExempleThese, .profondeurArgumentation]),
        PrepabacPhiloMethod(titre: "Élaborer le plan d'une dissertation", page: 145, category: .dissertation, skills: [.transitions, .profondeurArgumentation]),
        PrepabacPhiloMethod(titre: "Introduire à une dissertation", page: 161, category: .dissertation, skills: [.problematisation]),
        PrepabacPhiloMethod(titre: "Exploiter une citation", page: 195, category: .dissertation, skills: [.lienExempleThese]),
        PrepabacPhiloMethod(titre: "Ménager des transitions", page: 211, category: .dissertation, skills: [.transitions]),
        PrepabacPhiloMethod(titre: "Construire un paragraphe de dissertation", page: 247, category: .dissertation, skills: [.profondeurArgumentation, .lienExempleThese]),
        PrepabacPhiloMethod(titre: "Mobiliser une référence culturelle", page: 265, category: .dissertation, skills: [.lienExempleThese]),
        PrepabacPhiloMethod(titre: "Conclure une dissertation", page: 300, category: .dissertation, skills: [.conclusion]),

        // L'explication de texte (7 fiches)
        PrepabacPhiloMethod(titre: "Repérer le thème et la thèse d'un texte", page: 38, category: .explication, skills: [.interpretationFine]),
        PrepabacPhiloMethod(titre: "Dégager la problématique et les enjeux philosophiques d'un texte", page: 56, category: .explication, skills: [.problematisation, .interpretationFine]),
        PrepabacPhiloMethod(titre: "Repérer les étapes argumentatives d'un texte", page: 92, category: .explication, skills: [.interpretationFine, .transitions]),
        PrepabacPhiloMethod(titre: "Introduire l'explication de texte", page: 128, category: .explication, skills: [.interpretationFine, .problematisation]),
        PrepabacPhiloMethod(titre: "Expliquer un texte sans le paraphraser", page: 178, category: .explication, skills: [.interpretationFine, .profondeurArgumentation]),
        PrepabacPhiloMethod(titre: "Mettre le texte en perspective", page: 230, category: .explication, skills: [.profondeurArgumentation, .lienExempleThese]),
        PrepabacPhiloMethod(titre: "Conclure une explication de texte", page: 284, category: .explication, skills: [.conclusion])
    ]

    static let chapters: [PrepabacChapter] = [
        // 1. L'art
        PrepabacChapter(
            numero: 1, partie: "Philosophie — Notions", theme: "L'art", titreLivre: "L'art",
            fiches: [
                PrepabacFiche(numero: 1, titre: "L'art imite-t-il la nature ?", page: 14, motsCles: ["imite", "nature", "mimésis", "réalité", "artiste"]),
                PrepabacFiche(numero: 2, titre: "Qu'est-ce que le beau ?", page: 16, motsCles: ["beau", "beauté", "plaire", "goût", "esthétique", "œuvre", "oeuvre"]),
                PrepabacFiche(numero: 3, titre: "L'art a-t-il une utilité ?", page: 18, motsCles: ["utilité", "utile", "transforment", "pratiques artistiques", "monde", "technique"])
            ],
            pageMemoVisuel: 12, pageExercicesSujets: 20, pageCorriges: 23,
            motsClesTheme: ["art", "artiste", "œuvre d'art", "oeuvre d'art", "beau", "esthétique", "pratiques artistiques"]
        ),
        // 2. Le bonheur
        PrepabacChapter(
            numero: 2, partie: "Philosophie — Notions", theme: "Le bonheur", titreLivre: "Le bonheur",
            fiches: [
                PrepabacFiche(numero: 4, titre: "En quoi consiste le bonheur ?", page: 30, motsCles: ["bonheur", "heureux", "plaisir", "désir", "joie", "dure"]),
                PrepabacFiche(numero: 5, titre: "Le bonheur est-il une illusion ?", page: 32, motsCles: ["illusion", "raison", "idéal", "impossible", "sagesse"]),
                PrepabacFiche(numero: 6, titre: "Le bonheur est-il une fin morale ?", page: 34, motsCles: ["morale", "vertu", "devoir", "kant", "aristote", "épicure"])
            ],
            pageMemoVisuel: 28, pageExercicesSujets: 36, pageCorriges: 40,
            motsClesTheme: ["bonheur", "heureux", "plaisir", "désir", "sagesse", "épicure"]
        ),
        // 3. La conscience
        PrepabacChapter(
            numero: 3, partie: "Philosophie — Notions", theme: "La conscience", titreLivre: "La conscience",
            fiches: [
                PrepabacFiche(numero: 7, titre: "Qu'est-ce que la conscience ?", page: 48, motsCles: ["conscience", "cogito", "descartes", "sujet", "pensée", "sartre"]),
                PrepabacFiche(numero: 8, titre: "Comment se manifeste la conscience ?", page: 50, motsCles: ["manifeste", "intentionnalité", "corps", "autrui", "perception", "husserl"]),
                PrepabacFiche(numero: 9, titre: "La conscience fonde-t-elle la morale ?", page: 52, motsCles: ["morale", "conscience morale", "responsabilité", "rousseau", "bien", "mal"])
            ],
            pageMemoVisuel: 46, pageExercicesSujets: 54, pageCorriges: 58,
            motsClesTheme: ["conscience", "cogito", "descartes", "sujet", "conscience de soi"]
        ),
        // 4. Le devoir
        PrepabacChapter(
            numero: 4, partie: "Philosophie — Notions", theme: "Le devoir", titreLivre: "Le devoir",
            fiches: [
                PrepabacFiche(numero: 10, titre: "Le devoir est-il une contrainte ou une obligation ?", page: 66, motsCles: ["contrainte", "obligation", "impératif", "kant", "loi morale"]),
                PrepabacFiche(numero: 11, titre: "Le devoir est-il absolu ou relatif ?", page: 68, motsCles: ["absolu", "relatif", "universel", "morale", "juste"]),
                PrepabacFiche(numero: 12, titre: "Est-ce l'intention ou le résultat qui compte ?", page: 70, motsCles: ["intention", "résultat", "responsable", "responsabilité", "conséquence", "mobile"])
            ],
            pageMemoVisuel: 64, pageExercicesSujets: 72, pageCorriges: 76,
            motsClesTheme: ["devoir", "obligation", "morale", "impératif", "responsable", "responsabilité"]
        ),
        // 5. L'État
        PrepabacChapter(
            numero: 5, partie: "Philosophie — Notions", theme: "L'État", titreLivre: "L'État",
            fiches: [
                PrepabacFiche(numero: 13, titre: "Peut-on vivre en société sans État ?", page: 84, motsCles: ["société", "état de nature", "contrat social", "hobbes", "rousseau", "locke"]),
                PrepabacFiche(numero: 14, titre: "L'État fait-il obstacle à ma liberté ?", page: 86, motsCles: ["obstacle", "liberté", "loi", "obéir", "pouvoir", "autorité", "souveraineté"]),
                PrepabacFiche(numero: 15, titre: "L'État peut-il faire le bonheur des citoyens ?", page: 88, motsCles: ["citoyens", "doit-il", "bonheur", "bien-être", "démocratie", "politique"])
            ],
            pageMemoVisuel: 82, pageExercicesSujets: 90, pageCorriges: 94,
            motsClesTheme: ["état", "etat", "politique", "citoyen", "contrat social", "souveraineté", "démocratie", "hobbes"]
        ),
        // 6. L'inconscient
        PrepabacChapter(
            numero: 6, partie: "Philosophie — Notions", theme: "L'inconscient", titreLivre: "L'inconscient",
            fiches: [
                PrepabacFiche(numero: 16, titre: "Peut-on connaître l'inconscient ?", page: 102, motsCles: ["connaître", "connaissance", "échappe", "freud", "rêve", "psychanalyse"]),
                PrepabacFiche(numero: 17, titre: "L'inconscient ruine-t-il la morale ?", page: 104, motsCles: ["morale", "responsabilité", "excuse", "liberté", "pulsion"]),
                PrepabacFiche(numero: 18, titre: "Quelles objections à l'inconscient ?", page: 106, motsCles: ["objections", "mauvaise foi", "sartre", "alain", "popper", "scientifique"])
            ],
            pageMemoVisuel: 100, pageExercicesSujets: 108, pageCorriges: 112,
            motsClesTheme: ["inconscient", "freud", "psychanalyse", "refoulement", "pulsion", "mauvaise foi"]
        ),
        // 7. La justice
        PrepabacChapter(
            numero: 7, partie: "Philosophie — Notions", theme: "La justice", titreLivre: "La justice",
            fiches: [
                PrepabacFiche(numero: 19, titre: "La justice est-elle toujours une affaire d'intérêts ?", page: 120, motsCles: ["intérêts", "intérêt", "force", "platon", "paix", "contrat"]),
                PrepabacFiche(numero: 20, titre: "Toutes les inégalités sont-elles des injustices ?", page: 122, motsCles: ["inégalités", "égalité", "équité", "rawls", "aristote", "sociale"]),
                PrepabacFiche(numero: 21, titre: "La justice peut-elle être injuste ?", page: 124, motsCles: ["injuste", "droit", "légal", "légitime", "loi", "désobéissance", "état"])
            ],
            pageMemoVisuel: 118, pageExercicesSujets: 126, pageCorriges: 130,
            motsClesTheme: ["justice", "juste", "injuste", "inégalités", "droit", "équité", "rawls", "légal", "légitime"]
        ),
        // 8. Le langage
        PrepabacChapter(
            numero: 8, partie: "Philosophie — Notions", theme: "Le langage", titreLivre: "Le langage",
            fiches: [
                PrepabacFiche(numero: 22, titre: "Le langage est-il le propre de l'homme ?", page: 138, motsCles: ["propre de l'homme", "animal", "signe", "communication", "pensée"]),
                PrepabacFiche(numero: 23, titre: "En quoi le langage peut-il être un instrument de domination ?", page: 140, motsCles: ["domination", "violence", "discuter", "pouvoir", "rhétorique", "dialogue"]),
                PrepabacFiche(numero: 24, titre: "Peut-on tout dire par le langage ?", page: 142, motsCles: ["tout dire", "parler", "savoir", "indicible", "bergson", "mots"])
            ],
            pageMemoVisuel: 136, pageExercicesSujets: 144, pageCorriges: 147,
            motsClesTheme: ["langage", "langue", "parler", "discuter", "dialogue", "mots", "communication"]
        ),
        // 9. La liberté
        PrepabacChapter(
            numero: 9, partie: "Philosophie — Notions", theme: "La liberté", titreLivre: "La liberté",
            fiches: [
                PrepabacFiche(numero: 25, titre: "En quoi consiste la liberté ?", page: 154, motsCles: ["liberté", "libre", "libre arbitre", "autonomie", "volonté", "choix"]),
                PrepabacFiche(numero: 26, titre: "La liberté est-elle une illusion ?", page: 156, motsCles: ["illusion", "déterminisme", "spinoza", "nécessité", "causes"]),
                PrepabacFiche(numero: 27, titre: "Sommes-nous condamnés à être libres ?", page: 158, motsCles: ["condamnés", "sartre", "responsabilité", "existence", "angoisse", "engagement"])
            ],
            pageMemoVisuel: 152, pageExercicesSujets: 160, pageCorriges: 164,
            motsClesTheme: ["liberté", "liberte", "libre", "libre arbitre", "déterminisme", "autonomie", "spinoza", "sartre"]
        ),
        // 10. La nature
        PrepabacChapter(
            numero: 10, partie: "Philosophie — Notions", theme: "La nature", titreLivre: "La nature",
            fiches: [
                PrepabacFiche(numero: 28, titre: "Peut-on opposer, en l'homme, la nature et la culture ?", page: 170, motsCles: ["nature", "culture", "lévi-strauss", "inné", "acquis", "prohibition"]),
                PrepabacFiche(numero: 29, titre: "La nature peut-elle être la norme des conduites humaines ?", page: 172, motsCles: ["norme", "conduites", "épictète", "stoïcisme", "naturel", "artificiel"]),
                PrepabacFiche(numero: 30, titre: "La nature est-elle un ensemble de lois ?", page: 174, motsCles: ["lois", "déterminisme", "finalité", "descartes", "maître et possesseur"])
            ],
            pageMemoVisuel: 168, pageExercicesSujets: 176, pageCorriges: 180,
            motsClesTheme: ["nature", "culture", "naturel", "artificiel", "épictète", "lévi-strauss"]
        ),
        // 11. La raison
        PrepabacChapter(
            numero: 11, partie: "Philosophie — Notions", theme: "La raison", titreLivre: "La raison",
            fiches: [
                PrepabacFiche(numero: 31, titre: "La raison est-elle le propre de l'homme ?", page: 188, motsCles: ["propre de l'homme", "raison", "logos", "calcul", "pensée"]),
                PrepabacFiche(numero: 32, titre: "Peut-on rendre raison de tout ?", page: 190, motsCles: ["rendre raison", "irrationnel", "limites", "démonstration", "kant", "pascal"]),
                PrepabacFiche(numero: 33, titre: "Faut-il toujours être raisonnable ?", page: 192, motsCles: ["raisonnable", "rationnel", "passions", "bonheur", "sagesse", "excès"])
            ],
            pageMemoVisuel: 186, pageExercicesSujets: 194, pageCorriges: 197,
            motsClesTheme: ["raison", "raisonnable", "rationnel", "irrationnel", "démonstration", "logique"]
        ),
        // 12. La religion
        PrepabacChapter(
            numero: 12, partie: "Philosophie — Notions", theme: "La religion", titreLivre: "La religion",
            fiches: [
                PrepabacFiche(numero: 34, titre: "La religion est-elle réductible à de la superstition ?", page: 204, motsCles: ["superstition", "illusion", "freud", "spinoza", "peur", "croyance"]),
                PrepabacFiche(numero: 35, titre: "La religion s'oppose-t-elle à la raison ?", page: 206, motsCles: ["foi", "raison", "pascal", "science", "preuve", "croyance"]),
                PrepabacFiche(numero: 36, titre: "Peut-on se passer de religion ?", page: 208, motsCles: ["passer de religion", "sacré", "lien social", "durkheim", "laïcité"])
            ],
            pageMemoVisuel: 202, pageExercicesSujets: 210, pageCorriges: 214,
            motsClesTheme: ["religion", "foi", "croyance", "superstition", "dieu", "sacré", "laïcité"]
        ),
        // 13. La science
        PrepabacChapter(
            numero: 13, partie: "Philosophie — Notions", theme: "La science", titreLivre: "La science",
            fiches: [
                PrepabacFiche(numero: 37, titre: "N'y a-t-il de connaissance que scientifique ?", page: 222, motsCles: ["connaissance", "scientifique", "vérité", "expérience", "cournot", "bachelard"]),
                PrepabacFiche(numero: 38, titre: "Y a-t-il une différence entre sciences naturelles et sciences humaines ?", page: 224, motsCles: ["sciences humaines", "sciences naturelles", "expliquer", "comprendre", "lévi-strauss"]),
                PrepabacFiche(numero: 39, titre: "Peut-on tout attendre de la science ?", page: 226, motsCles: ["utile", "utilité", "attendre", "progrès", "limites", "besoin de vérité"])
            ],
            pageMemoVisuel: 220, pageExercicesSujets: 228, pageCorriges: 232,
            motsClesTheme: ["science", "scientifique", "expérimentation", "théorie", "bachelard", "popper", "cournot"]
        ),
        // 14. La technique
        PrepabacChapter(
            numero: 14, partie: "Philosophie — Notions", theme: "La technique", titreLivre: "La technique",
            fiches: [
                PrepabacFiche(numero: 40, titre: "La valeur d'une civilisation se reconnaît-elle au développement de sa technique ?", page: 240, motsCles: ["civilisation", "progrès", "avenir", "développement", "technique"]),
                PrepabacFiche(numero: 41, titre: "La technique est-elle neutre ?", page: 242, motsCles: ["neutre", "outil", "machine", "aliénation", "heidegger", "jonas", "éthique"]),
                PrepabacFiche(numero: 42, titre: "La technique n'est-elle qu'une application de la science ?", page: 244, motsCles: ["application", "science", "savoir-faire", "art", "invention"])
            ],
            pageMemoVisuel: 238, pageExercicesSujets: 246, pageCorriges: 250,
            motsClesTheme: ["technique", "machine", "outil", "technologie", "progrès technique", "heidegger", "jonas"]
        ),
        // 15. Le temps
        PrepabacChapter(
            numero: 15, partie: "Philosophie — Notions", theme: "Le temps", titreLivre: "Le temps",
            fiches: [
                PrepabacFiche(numero: 43, titre: "Peut-on faire l'expérience du temps ?", page: 258, motsCles: ["expérience du temps", "durée", "bergson", "augustin", "présent", "passé"]),
                PrepabacFiche(numero: 44, titre: "Seul ce qui dure a-t-il de la valeur ?", page: 260, motsCles: ["dure", "valeur", "éphémère", "bonheur", "éternité", "avenir"]),
                PrepabacFiche(numero: 45, titre: "Faut-il craindre de perdre son temps ?", page: 262, motsCles: ["perdre son temps", "mort", "finitude", "sénèque", "ennui", "pascal"])
            ],
            pageMemoVisuel: 256, pageExercicesSujets: 264, pageCorriges: 268,
            motsClesTheme: ["temps", "durée", "avenir", "passé", "présent", "éphémère", "bergson", "sénèque"]
        ),
        // 16. Le travail
        PrepabacChapter(
            numero: 16, partie: "Philosophie — Notions", theme: "Le travail", titreLivre: "Le travail",
            fiches: [
                PrepabacFiche(numero: 46, titre: "À quelles conditions une activité est-elle un travail ?", page: 276, motsCles: ["activité", "travail", "œuvre", "arendt", "effort", "division du travail", "durkheim"]),
                PrepabacFiche(numero: 47, titre: "Le travail libère-t-il l'homme ?", page: 278, motsCles: ["libère", "aliénation", "marx", "hegel", "weil", "condition ouvrière", "esclavage"]),
                PrepabacFiche(numero: 48, titre: "Le travail manuel et le travail intellectuel s'opposent-ils ?", page: 280, motsCles: ["manuel", "intellectuel", "technique", "pensée", "loisir"])
            ],
            pageMemoVisuel: 274, pageExercicesSujets: 282, pageCorriges: 286,
            motsClesTheme: ["travail", "ouvrier", "aliénation", "marx", "simone weil", "division du travail", "loisir"]
        ),
        // 17. La vérité
        PrepabacChapter(
            numero: 17, partie: "Philosophie — Notions", theme: "La vérité", titreLivre: "La vérité",
            fiches: [
                PrepabacFiche(numero: 49, titre: "Peut-on dire « à chacun sa vérité » ?", page: 292, motsCles: ["chacun sa vérité", "relativisme", "opinion", "platon", "convaincante", "persuader"]),
                PrepabacFiche(numero: 50, titre: "La vérité n'est-elle qu'un idéal ?", page: 294, motsCles: ["idéal", "doute", "scepticisme", "science", "besoin de vérité", "erreur"]),
                PrepabacFiche(numero: 51, titre: "Pourquoi dire la vérité ?", page: 296, motsCles: ["dire la vérité", "mensonge", "sincérité", "kant", "nietzsche", "convaincante"])
            ],
            pageMemoVisuel: 290, pageExercicesSujets: 298, pageCorriges: 302,
            motsClesTheme: ["vérité", "verite", "vrai", "opinion", "relativisme", "erreur", "mensonge", "doute", "convaincante"]
        )
    ]

    static func chapter(forNotion notion: String) -> PrepabacChapter {
        let lower = notion.lowercased()
        if let exact = chapters.first(where: { $0.theme.lowercased() == lower || $0.titreLivre.lowercased() == lower }) {
            return exact
        }
        return chapters.first(where: { ch in
            ch.motsClesTheme.contains { lower.contains($0) }
        }) ?? chapters[16] // La vérité par défaut
    }

    static func bestMethod(for skill: HLPSkill, exercisePart: AtelierExercisePart? = nil) -> PrepabacPhiloMethod {
        let isExplication = (exercisePart == .interpretation) || (exercisePart == nil && skill == .interpretationFine)
        if isExplication {
            switch skill {
            case .problematisation:
                return methodes.first { $0.page == 56 } ?? methodes[1]
            case .transitions:
                return methodes.first { $0.page == 92 } ?? methodes[1]
            case .conclusion:
                return methodes.first { $0.page == 284 } ?? methodes[1]
            case .lienExempleThese, .profondeurArgumentation:
                return methodes.first { $0.page == 230 } ?? methodes[1]
            case .interpretationFine:
                return methodes.first { $0.page == 178 } ?? methodes[1]
            }
        } else {
            switch skill {
            case .problematisation:
                return methodes.first { $0.page == 74 } ?? methodes[0]
            case .profondeurArgumentation:
                return methodes.first { $0.page == 247 } ?? methodes[0]
            case .lienExempleThese:
                return methodes.first { $0.page == 109 } ?? methodes[0]
            case .transitions:
                return methodes.first { $0.page == 211 } ?? methodes[0]
            case .conclusion:
                return methodes.first { $0.page == 300 } ?? methodes[0]
            case .interpretationFine:
                return methodes.first { $0.page == 21 } ?? methodes[0]
            }
        }
    }

    /// Recommande les pages exactes du Prépabac Philosophie (Hatier) pour un Atelier ciblé (#72).
    static func recommend(
        forNotion notion: String,
        skill: HLPSkill,
        exercisePart: AtelierExercisePart? = nil,
        questionText: String = ""
    ) -> PrepabacRecommendation {
        let ch = chapter(forNotion: notion)
        let specificMethod = bestMethod(for: skill, exercisePart: exercisePart)
        let methodAsFiche = PrepabacFiche(
            numero: specificMethod.page,
            titre: specificMethod.titre,
            page: specificMethod.page
        )
        let lowerQ = questionText.lowercased()
        let scored = ch.fiches.map { f -> (PrepabacFiche, Int) in
            let hits = f.motsCles.reduce(0) { acc, kw in acc + (lowerQ.contains(kw) ? (kw.count > 5 ? 3 : 2) : 0) }
            return (f, hits)
        }
        .sorted { a, b in a.1 != b.1 ? a.1 > b.1 : a.0.numero < b.0.numero }

        let topFiches: [PrepabacFiche] = (scored.first?.1 ?? 0) > 0
            ? Array(scored.prefix(2).map(\.0))
            : Array(ch.fiches.prefix(2))

        return PrepabacRecommendation(
            subject: .philo,
            chapter: ch,
            methodeFiche: methodAsFiche,
            topFiches: topFiches,
            pageMemoVisuel: ch.pageMemoVisuel,
            pageExercicesSujets: ch.pageExercicesSujets,
            pageCorriges: ch.pageCorriges
        )
    }

    /// Bloc compact du Sommaire Prépabac Philosophie injecté dans le Coach uniquement quand pertinent.
    static func contextForCoachMessage(_ message: String, currentNotion: String) -> String? {
        let lower = message.lowercased()
        let asksPrepabac = lower.contains("prépabac") || lower.contains("prepabac") || lower.contains("manuel") || lower.contains("hatier") || lower.contains("repères") || lower.contains("reperes")
        let asksDissert = lower.contains("dissertation") || lower.contains("problématique") || lower.contains("problematique") || lower.contains("plan")
        let asksExplication = lower.contains("explication de texte") || lower.contains("paraphrase") || lower.contains("thèse du texte")

        var scoredChapters: [(chapter: PrepabacChapter, score: Int)] = []
        for ch in chapters {
            var score = 0
            for kw in ch.motsClesTheme where lower.contains(kw) { score += 2 }
            for f in ch.fiches {
                for kw in f.motsCles where kw.count >= 4 && lower.contains(kw) { score += 3 }
            }
            if score > 0 {
                scoredChapters.append((ch, score))
            }
        }
        scoredChapters.sort { a, b in
            a.score != b.score ? a.score > b.score : a.chapter.numero < b.chapter.numero
        }
        let bestScore = scoredChapters.first?.score ?? 0

        guard asksPrepabac || asksDissert || asksExplication || bestScore >= 2 else { return nil }

        let primary = scoredChapters.first?.chapter ?? chapter(forNotion: currentNotion)
        let secondary: PrepabacChapter? = scoredChapters.dropFirst().first(where: { $0.score >= 2 && $0.chapter.numero != primary.numero })?.chapter

        let rec = recommend(
            forNotion: primary.theme,
            skill: asksExplication ? .interpretationFine : .problematisation,
            exercisePart: asksExplication ? .interpretation : (asksDissert ? .essai : nil),
            questionText: message
        )
        func formatChapterBlock(_ ch: PrepabacChapter) -> String {
            let fichesLines = ch.fiches.map { "  - Fiche \($0.numero) — \($0.titre) (dès p. \($0.page))" }.joined(separator: "\n")
            return """
            Chapitre \(ch.numero) — \(ch.titreLivre) :
              - Mémo visuel : dès p. \(ch.pageMemoVisuel)
            \(fichesLines)
              - Exercices & sujets : dès p. \(ch.pageExercicesSujets) · Corrigés expliqués : dès p. \(ch.pageCorriges)
            """
        }
        var chaptersSection = formatChapterBlock(primary)
        if let secondary {
            chaptersSection += "\n" + formatChapterBlock(secondary)
        }
        let topFichesList = rec.topFiches.map { "Fiche \($0.numero) (dès p. \($0.page))" }.joined(separator: ", ")
        return """
        [Sommaire exact — \(bookTitle)]
        \(chaptersSection)
        Méthodes du bac Philo :
          - Méthode ciblée : \(rec.methodeFiche.titre) (dès p. \(rec.methodeFiche.page))
          - Outils du bac : Dissertation générale (dès p. 306) · Explication générale (dès p. 308) · Repères du programme (dès p. 310)
        Conseil : oriente Claudia vers \(topFichesList), le Mémo visuel dès p. \(primary.pageMemoVisuel), ou la méthode dès p. \(rec.methodeFiche.page) (ne confonds JAMAIS un numéro de chapitre Ch. 1–17 avec un numéro de fiche Fiches 1–51, ni la page du Mémo visuel avec celle d'une fiche), et précise-lui de photographier au moins la page indiquée (et les pages suivantes si la fiche continue sur plusieurs pages) via `📎`. Ne révèle jamais un corrigé s'il est photographié avant qu'elle ait essayé.
        """
    }
}

/// Banque vérifiée d'annales officielles du Bac Philosophie Tronc commun (voie générale, 2021–2026),
/// couvrant les 17 notions officielles (Dissertation & Explication de texte) (#72).
let ANNALES_BAC_PHILO: [SujetAnnale] = [
    SujetAnnale(
        code: "philo-2025-metropole-d1", subject: .philo,
        annee: "Bac Philo 2025 Métropole", entree: "La technique", auteur: "Sujet de dissertation 1",
        interp: "Explication : John Rawls, Théorie de la justice (1971) — démocratie, information des citoyens et justice.",
        essai: "Notre avenir dépend-il de la technique ?",
        targetSkills: [.problematisation, .profondeurArgumentation, .transitions], difficulte: 2,
        repereLecture: "Croise déterminisme technique (dépendance, autonomie des machines) et responsabilité politique/éthique (Jonas, liberté humaine)."
    ),
    SujetAnnale(
        code: "philo-2025-metropole-d2", subject: .philo,
        annee: "Bac Philo 2025 Métropole", entree: "La vérité", auteur: "Sujet de dissertation 2",
        interp: "Explication : John Rawls, Théorie de la justice (1971) — le jugement éclairé des citoyens dans le débat public.",
        essai: "La vérité est-elle toujours convaincante ?",
        targetSkills: [.problematisation, .profondeurArgumentation, .conclusion], difficulte: 2,
        repereLecture: "Utilise le repère persuader / convaincre (Pascal, Platon) et distingue vérité démontrée, adhésion rationnelle et résistance des passions."
    ),
    SujetAnnale(
        code: "philo-2025-metropole-ex", subject: .philo,
        annee: "Bac Philo 2025 Métropole", entree: "La justice", auteur: "John Rawls, Théorie de la justice (1971)",
        interp: "Expliquez cet extrait de John Rawls sur le droit des citoyens à être informés et à juger les projets politiques affectant leur bien-être.",
        essai: "Toutes les inégalités sont-elles contraires à la justice ?",
        targetSkills: [.interpretationFine, .profondeurArgumentation, .transitions], difficulte: 2,
        repereLecture: "Dégage le problème politique (égalité formelle vs accès réel à l'information) et suis les articulations logiques du texte sans paraphraser."
    ),
    SujetAnnale(
        code: "philo-2024-metropole-d1", subject: .philo,
        annee: "Bac Philo 2024 Métropole", entree: "La science", auteur: "Sujet de dissertation 1",
        interp: "Explication : Simone Weil, La Condition ouvrière (1943) — mobile de l'action humaine et travail.",
        essai: "La science peut-elle satisfaire notre besoin de vérité ?",
        targetSkills: [.problematisation, .lienExempleThese, .conclusion], difficulte: 2,
        repereLecture: "Distingue la vérité scientifique (vérifiable, provisoire, « comment ? ») et la quête de sens existentielle ou morale (« pourquoi ? »)."
    ),
    SujetAnnale(
        code: "philo-2024-metropole-d2", subject: .philo,
        annee: "Bac Philo 2024 Métropole", entree: "L'État", auteur: "Sujet de dissertation 2",
        interp: "Explication : Simone Weil, La Condition ouvrière (1943) — travail, énergie morale et liberté.",
        essai: "L'État nous doit-il quelque chose ?",
        targetSkills: [.problematisation, .profondeurArgumentation, .transitions], difficulte: 1,
        repereLecture: "Interroge la réciprocité du contrat social (Hobbes, Locke, Rousseau) : sécurité et droits d'un côté, limites de l'État-providence de l'autre."
    ),
    SujetAnnale(
        code: "philo-2024-metropole-ex", subject: .philo,
        annee: "Bac Philo 2024 Métropole", entree: "Le travail", auteur: "Simone Weil, La Condition ouvrière (1943)",
        interp: "Expliquez cet extrait de Simone Weil : « Toute action humaine exige un mobile qui fournisse l'énergie nécessaire pour l'accomplir… »",
        essai: "Le travail peut-il libérer l'homme ?",
        targetSkills: [.interpretationFine, .lienExempleThese, .conclusion], difficulte: 2,
        repereLecture: "Analyse la distinction entre mobiles élevés (sens, dignité) et mobiles bas (contrainte, salaire), puis relie-la à l'aliénation du travail."
    ),
    SujetAnnale(
        code: "philo-2023-metropole-d1", subject: .philo,
        annee: "Bac Philo 2023 Métropole", entree: "Le bonheur", auteur: "Sujet de dissertation 1",
        interp: "Explication : Claude Lévi-Strauss, La Pensée sauvage (1962) — technique, science et pensée.",
        essai: "Le bonheur est-il affaire de raison ?",
        targetSkills: [.problematisation, .profondeurArgumentation, .transitions], difficulte: 1,
        repereLecture: "Oppose la maîtrise rationnelle des désirs (Épicure, stoïciens) et la thèse kantienne : le bonheur est un idéal de l'imagination, non de la raison."
    ),
    SujetAnnale(
        code: "philo-2023-metropole-d2", subject: .philo,
        annee: "Bac Philo 2023 Métropole", entree: "La justice", auteur: "Sujet de dissertation 2",
        interp: "Explication : Claude Lévi-Strauss, La Pensée sauvage (1962) — savoir technique et culture.",
        essai: "Vouloir la paix, est-ce vouloir la justice ?",
        targetSkills: [.problematisation, .transitions, .conclusion], difficulte: 2,
        repereLecture: "Distingue la paix apparente (ordre imposé par la force, Spinoza / Pascal) de la paix véritable fondée sur le droit et la justice."
    ),
    SujetAnnale(
        code: "philo-2023-metropole-ex", subject: .philo,
        annee: "Bac Philo 2023 Métropole", entree: "La nature", auteur: "Claude Lévi-Strauss, La Pensée sauvage (1962)",
        interp: "Expliquez cet extrait de Claude Lévi-Strauss comparant la pensée mythique, la technique et la démarche scientifique.",
        essai: "Peut-on opposer, en l'homme, la nature et la culture ?",
        targetSkills: [.interpretationFine, .profondeurArgumentation, .lienExempleThese], difficulte: 3,
        repereLecture: "Montre comment Lévi-Strauss récuse le préjugé d'une pensée « primitive » irrationnelle et analyse ses distinctions conceptuelles."
    ),
    SujetAnnale(
        code: "philo-2022-metropole-d1", subject: .philo,
        annee: "Bac Philo 2022 Métropole", entree: "L'art", auteur: "Sujet de dissertation 1",
        interp: "Explication : A. A. Cournot, Essai sur les fondements de nos connaissances (1851) — science et vérité.",
        essai: "Les pratiques artistiques transforment-elles le monde ?",
        targetSkills: [.problematisation, .lienExempleThese, .transitions], difficulte: 2,
        repereLecture: "Distingue transformer matériellement le réel (technique/politique) et transformer notre perception ou notre rapport sensible au monde (art)."
    ),
    SujetAnnale(
        code: "philo-2022-metropole-d2", subject: .philo,
        annee: "Bac Philo 2022 Métropole", entree: "L'État", auteur: "Sujet de dissertation 2",
        interp: "Explication : A. A. Cournot (1851) — critique philosophique et progrès scientifique.",
        essai: "Revient-il à l'État de décider de ce qui est juste ?",
        targetSkills: [.problematisation, .profondeurArgumentation, .conclusion], difficulte: 2,
        repereLecture: "Mobilise le repère légal / légitime : l'État garantit le droit positif, mais la conscience morale et la justice peuvent juger une loi injuste (Antigone)."
    ),
    SujetAnnale(
        code: "philo-2021-metropole-d1", subject: .philo,
        annee: "Bac Philo 2021 Métropole", entree: "Le langage", auteur: "Sujet de dissertation 1",
        interp: "Explication : Émile Durkheim, De la division du travail social (1893) — morale et lien social.",
        essai: "Discuter, est-ce renoncer à la violence ?",
        targetSkills: [.problematisation, .transitions, .profondeurArgumentation], difficulte: 1,
        repereLecture: "Oppose la parole rationnelle qui substitue l'argument à la force (Platon, Habermas) et les violences symboliques/rhétoriques du langage."
    ),
    SujetAnnale(
        code: "philo-2021-metropole-d2", subject: .philo,
        annee: "Bac Philo 2021 Métropole", entree: "L'inconscient", auteur: "Sujet de dissertation 2",
        interp: "Explication : Émile Durkheim (1893) — division du travail et solidarité.",
        essai: "L'inconscient échappe-t-il à toute forme de connaissance ?",
        targetSkills: [.problematisation, .profondeurArgumentation, .lienExempleThese], difficulte: 2,
        repereLecture: "Pose le paradoxe : par définition hors conscience, l'inconscient résiste à l'introspection directe mais laisse des indices interprétables (Freud) — jusqu'où est-ce scientifique (Popper) ?"
    ),
    SujetAnnale(
        code: "philo-2021-metropole-d3", subject: .philo,
        annee: "Bac Philo 2021 Métropole", entree: "Le devoir", auteur: "Sujet de dissertation 3",
        interp: "Explication : Émile Durkheim, De la division du travail social (1893).",
        essai: "Sommes-nous responsables de l'avenir ?",
        targetSkills: [.problematisation, .transitions, .conclusion], difficulte: 2,
        repereLecture: "Croise liberté, temps et devoir : l'imprévisibilité du futur limite notre maîtrise, mais nos choix présents engagent les générations futures (Hans Jonas)."
    ),
    SujetAnnale(
        code: "philo-2026-amnord-d1", subject: .philo,
        annee: "Bac Philo 2026 Amérique du Nord", entree: "La science", auteur: "Sujet de dissertation 1",
        interp: "Explication : Sigmund Freud, L'Avenir d'une illusion — religion, désir et culture.",
        essai: "La science doit-elle être utile ?",
        targetSkills: [.problematisation, .profondeurArgumentation, .lienExempleThese], difficulte: 1,
        repereLecture: "Distingue la recherche désintéressée du vrai (Aristote) et les applications techniques utiles (Descartes), sans réduire la science à la rentabilité."
    ),
    SujetAnnale(
        code: "philo-2026-amnord-d2", subject: .philo,
        annee: "Bac Philo 2026 Amérique du Nord", entree: "L'art", auteur: "Sujet de dissertation 2",
        interp: "Explication : Sigmund Freud, L'Avenir d'une illusion — illusion religieuse et raison.",
        essai: "L'artiste sait-il ce qu'il fait ?",
        targetSkills: [.problematisation, .profondeurArgumentation, .transitions], difficulte: 2,
        repereLecture: "Croise maîtrise technique / travail lucide (Alain, Nietzsche) et part d'inspiration ou d'inconscient qui dépasse l'intention consciente (Platon, Kant)."
    ),
    SujetAnnale(
        code: "philo-2026-amnord-ex", subject: .philo,
        annee: "Bac Philo 2026 Amérique du Nord", entree: "La religion", auteur: "Sigmund Freud, L'Avenir d'une illusion",
        interp: "Expliquez cet extrait de Sigmund Freud analysant la religion comme illusion enracinée dans les désirs humains.",
        essai: "La religion s'oppose-t-elle à la raison ?",
        targetSkills: [.interpretationFine, .profondeurArgumentation, .conclusion], difficulte: 2,
        repereLecture: "Distingue rigoureusement « erreur » et « illusion » chez Freud (une illusion dérive d'un désir, indépendamment de sa vérité ou fausseté)."
    ),
    SujetAnnale(
        code: "philo-2025-amnord-d1", subject: .philo,
        annee: "Bac Philo 2025 Amérique du Nord", entree: "L'art", auteur: "Sujet de dissertation 1",
        interp: "Explication : Jean-Paul Sartre, L'Être et le Néant (1943) — conscience, liberté et projet.",
        essai: "Une œuvre d'art doit-elle toujours plaire ?",
        targetSkills: [.problematisation, .lienExempleThese, .conclusion], difficulte: 1,
        repereLecture: "Distingue l'agréable (plaisir subjectif immédiat) et le beau / le sublime (Kant), puis montre comment l'art moderne peut déranger pour faire penser."
    ),
    SujetAnnale(
        code: "philo-2025-amnord-d2", subject: .philo,
        annee: "Bac Philo 2025 Amérique du Nord", entree: "Le devoir", auteur: "Sujet de dissertation 2",
        interp: "Explication : Jean-Paul Sartre, L'Être et le Néant (1943).",
        essai: "Suffit-il de faire son devoir pour être juste ?",
        targetSkills: [.problematisation, .transitions, .profondeurArgumentation], difficulte: 2,
        repereLecture: "Examine le mot « suffit-il » : obéir à ses devoirs légaux ou sociaux ne garantit pas la justice si la norme elle-même est injuste."
    ),
    SujetAnnale(
        code: "philo-2025-amnord-ex", subject: .philo,
        annee: "Bac Philo 2025 Amérique du Nord", entree: "La liberté", auteur: "Jean-Paul Sartre, L'Être et le Néant (1943)",
        interp: "Expliquez cet extrait de Jean-Paul Sartre sur la conscience, la liberté et le rapport au passé/futur.",
        essai: "Sommes-nous condamnés à être libres ?",
        targetSkills: [.problematisation, .interpretationFine, .profondeurArgumentation, .transitions], difficulte: 2,
        repereLecture: "Suis le mouvement de la thèse existentialiste (existence avant essence, responsabilité totale, refus des excuses déterministes)."
    ),
    SujetAnnale(
        code: "philo-2024-amnord-d1", subject: .philo,
        annee: "Bac Philo 2024 Amérique du Nord", entree: "Le temps", auteur: "Sujet de dissertation 1",
        interp: "Explication : Épictète, Entretiens — ce qui dépend de nous, nature et raison.",
        essai: "Comment être heureux si rien ne dure ?",
        targetSkills: [.problematisation, .profondeurArgumentation, .conclusion], difficulte: 1,
        repereLecture: "Articule le temps (fugacité, finitude) et le bonheur (attachement à ce qui passe vs sagesse du présent chez Épicure et les stoïciens)."
    ),
    SujetAnnale(
        code: "philo-2024-amnord-d2", subject: .philo,
        annee: "Bac Philo 2024 Amérique du Nord", entree: "La raison", auteur: "Sujet de dissertation 2",
        interp: "Explication : Épictète, Entretiens — usage de la raison face à la nature.",
        essai: "Peut-on parler sans savoir ?",
        targetSkills: [.problematisation, .lienExempleThese, .transitions], difficulte: 2,
        repereLecture: "Distingue l'opinion (doxa, parole sans fondement chez Platon) du savoir justifié par la raison, tout en examinant le rôle du dialogue pour chercher le vrai."
    ),
    SujetAnnale(
        code: "philo-2024-amnord-ex", subject: .philo,
        annee: "Bac Philo 2024 Amérique du Nord", entree: "La conscience", auteur: "Épictète, Entretiens",
        interp: "Expliquez cet extrait des Entretiens d'Épictète sur la faculté de juger, la raison et ce qui dépend de nous.",
        essai: "La conscience de soi est-elle la condition de la liberté ?",
        targetSkills: [.interpretationFine, .profondeurArgumentation, .conclusion], difficulte: 2,
        repereLecture: "Clarifie la distinction stoïcienne entre ce qui dépend de nous (jugements, désirs) et ce qui n'en dépend pas, et montre son enjeu pour la liberté."
    )
]
